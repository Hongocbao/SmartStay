using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize]
public sealed class SocialChatApiController : ControllerBase
{
    private static readonly HttpClient _defaultStorageHttp = new() { Timeout = TimeSpan.FromSeconds(90) };

    private readonly SmartStayDbContext _db;
    private readonly ISpamPenaltyService _penalties;
    private readonly IHubContext<SmartStayHub>? _hubContext;
    private readonly IConfiguration _config;
    private readonly ILogger<SocialChatApiController> _logger;
    private readonly HttpClient _storageHttp;

    public SocialChatApiController(
        SmartStayDbContext db,
        ISpamPenaltyService penalties,
        IConfiguration config,
        ILogger<SocialChatApiController> logger,
        IHubContext<SmartStayHub>? hubContext = null,
        HttpClient? storageHttp = null)
    {
        _db = db;
        _penalties = penalties;
        _config = config;
        _logger = logger;
        _hubContext = hubContext;
        _storageHttp = storageHttp ?? _defaultStorageHttp;
    }

    private int? GetCurrentUserId()
    {
        var raw = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (!int.TryParse(raw, out var id) || id <= 0) return null;
        // Mọi request social/chat đã xác thực đều là "nhịp tim" online (Flutter poll 3.5s–12s)
        SocialPresenceTracker.Touch(id);
        return id;
    }

    private static string BuildDirectKey(int userA, int userB) =>
        userA < userB ? $"{userA}:{userB}" : $"{userB}:{userA}";

    private async Task<Dictionary<int, string>> LoadActiveRoomCodesAsync(IEnumerable<int> userIds, CancellationToken ct)
    {
        var ids = userIds.Distinct().ToList();
        if (ids.Count == 0) return new Dictionary<int, string>();
        var rows = await (
            from c in _db.CuDans.AsNoTracking()
            join ch in _db.CuDanHopDongs.AsNoTracking() on c.MaCuDan equals ch.MaCuDan
            join h in _db.HopDongs.AsNoTracking() on ch.MaHopDong equals h.MaHopDong
            join p in _db.Phongs.AsNoTracking() on h.MaPhong equals p.MaPhong
            where ids.Contains(c.MaNguoiDung) && ch.NgayChuyenRa == null && h.TrangThai == "Đang hiệu lực"
            select new { c.MaNguoiDung, p.KyHieuPhong }
        ).ToListAsync(ct);

        return rows.GroupBy(x => x.MaNguoiDung).ToDictionary(g => g.Key, g => g.First().KyHieuPhong);
    }

    private async Task<Friendship?> FindPairAsync(int userA, int userB, CancellationToken ct)
    {
        return await _db.Friendships.FirstOrDefaultAsync(f =>
            (f.RequesterId == userA && f.AddresseeId == userB)
            || (f.RequesterId == userB && f.AddresseeId == userA), ct);
    }

    private async Task<ChatRoom> EnsureDirectRoomAsync(int userA, int userB, int creatorId, CancellationToken ct)
    {
        var key = BuildDirectKey(userA, userB);
        var existing = await _db.ChatRooms
            .Include(r => r.Members)
            .FirstOrDefaultAsync(r => r.DirectKey == key, ct);
        if (existing != null) return existing;

        var now = DateTime.UtcNow;
        var room = new ChatRoom
        {
            RoomType = "direct",
            DirectKey = key,
            CreatedBy = creatorId,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.ChatRooms.Add(room);
        await _db.SaveChangesAsync(ct);

        _db.ChatRoomMembers.AddRange(
            new ChatRoomMember { RoomId = room.Id, UserId = userA, Role = "member", JoinedAt = now, LastReadAt = now },
            new ChatRoomMember { RoomId = room.Id, UserId = userB, Role = "member", JoinedAt = now, LastReadAt = now }
        );
        await _db.SaveChangesAsync(ct);
        return room;
    }

    private static string MaskPhone(string? rawPhone)
    {
        var digits = Regex.Replace(rawPhone ?? string.Empty, @"\D", "");
        if (string.IsNullOrEmpty(digits)) return string.Empty;
        if (digits.Length >= 8)
            return $"{digits[..3]}***{digits[^4..]}";
        if (digits.Length >= 5)
            return $"{digits[..2]}***{digits[^2..]}";
        return "***";
    }

    private static bool IsResidentRoleName(string? roleName)
    {
        var norm = CallSignalingEngine.NormalizeRole(roleName);
        return string.Equals(norm, "CuDan", StringComparison.OrdinalIgnoreCase);
    }

    private async Task<IActionResult?> EnsureSocialAccessAsync(int userId, CancellationToken ct)
    {
        var currentUser = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == userId && u.DangHoatDong, ct);
        if (currentUser == null)
            return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        if (!IsResidentRoleName(currentUser.MaVaiTroNavigation?.TenVaiTro))
            return null; // Nhân sự được phép

        var roomMap = await LoadActiveRoomCodesAsync(new[] { userId }, ct);
        if (!roomMap.ContainsKey(userId))
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                message = "Tính năng Bạn Bè & Nhắn Tin chỉ mở cho cư dân chính thức đã được gán phòng lưu trú."
            });
        }
        return null;
    }

    // ======================== 1. KẾT BẠN & CHẶN ========================

    /// <summary>
    /// Tìm kiếm cư dân bảo mật:
    /// - Trả rỗng khi chưa nhập từ khóa (không dump danh sách cư dân).
    /// - Chỉ khớp CHÍNH XÁC số điện thoại đầy đủ (9-12 số), email đầy đủ hoặc tên đăng nhập đầy đủ (KHÔNG dùng LIKE/Contains).
    /// - Loại trừ hoàn toàn tài khoản Admin / Ban Quản Lý / Kỹ thuật viên.
    /// - Che SĐT (090***4567) và ẩn số phòng nếu chưa là bạn bè.
    /// </summary>
    [HttpGet("api/social/residents/search")]
    public async Task<IActionResult> SearchResidents([FromQuery] string? q = null, CancellationToken ct = default)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var rawTerm = (q ?? string.Empty).Trim();
        if (string.IsNullOrEmpty(rawTerm))
        {
            return Ok(new { success = true, data = Array.Empty<object>() });
        }

        var digitsOnly = Regex.Replace(rawTerm, @"[\s\-\.\(\)]", "");
        var isExactPhoneQuery = digitsOnly.Length is >= 9 and <= 12 && digitsOnly.All(char.IsDigit);
        var isExactEmailQuery = rawTerm.Contains('@') && rawTerm.Length >= 5;
        var isExactUsernameQuery = !isExactPhoneQuery && !isExactEmailQuery && rawTerm.Length >= 3 && !rawTerm.Contains(' ');

        if (!isExactPhoneQuery && !isExactEmailQuery && !isExactUsernameQuery)
        {
            return Ok(new { success = true, data = Array.Empty<object>() });
        }

        var lowerTerm = rawTerm.ToLowerInvariant();
        var candidates = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .Where(u => u.DangHoatDong && u.MaNguoiDung != uid.Value)
            .Where(u => u.MaVaiTroNavigation != null
                        && (u.MaVaiTroNavigation.TenVaiTro == "CuDan" || u.MaVaiTroNavigation.TenVaiTro == "Cư dân"))
            .Where(u =>
                (isExactPhoneQuery && u.SoDienThoai == digitsOnly)
                || (isExactEmailQuery && u.ThuDienTu != null && u.ThuDienTu.ToLower() == lowerTerm)
                || (isExactUsernameQuery && u.TenDangNhap.ToLower() == lowerTerm))
            .Take(5)
            .ToListAsync(ct);

        if (candidates.Count == 0)
        {
            return Ok(new { success = true, data = Array.Empty<object>() });
        }

        var candidateIds = candidates.Select(u => u.MaNguoiDung).ToList();
        var roomMap = await LoadActiveRoomCodesAsync(candidateIds, ct);
        var relations = await _db.Friendships.AsNoTracking()
            .Where(f => (f.RequesterId == uid.Value && candidateIds.Contains(f.AddresseeId))
                        || (f.AddresseeId == uid.Value && candidateIds.Contains(f.RequesterId)))
            .ToListAsync(ct);

        var items = candidates
            .Where(u => roomMap.ContainsKey(u.MaNguoiDung)) // Chỉ cho phép tìm cư dân chính thức đã có phòng
            .Select(u =>
            {
                var rel = relations.FirstOrDefault(f =>
                    (f.RequesterId == uid.Value && f.AddresseeId == u.MaNguoiDung)
                    || (f.AddresseeId == uid.Value && f.RequesterId == u.MaNguoiDung));

                string relationStatus = "none";
                long? friendshipId = rel?.Id;
                if (rel != null)
                {
                    if (rel.Status == "accepted") relationStatus = "accepted";
                    else if (rel.Status == "blocked") relationStatus = rel.BlockedById == uid.Value ? "blocked_by_me" : "blocked_by_other";
                    else if (rel.Status == "pending") relationStatus = rel.RequesterId == uid.Value ? "pending_sent" : "pending_received";
                }

                var isFriend = relationStatus == "accepted";
                roomMap.TryGetValue(u.MaNguoiDung, out var activeRoom);
                var maskedPhone = MaskPhone(u.SoDienThoai);

                return new
                {
                    userId = u.MaNguoiDung,
                    fullName = u.HoTen,
                    phone = isFriend ? (u.SoDienThoai ?? string.Empty) : maskedPhone,
                    maskedPhone,
                    avatarUrl = u.AvatarUrl,
                    roomCode = isFriend ? (activeRoom ?? string.Empty) : string.Empty,
                    role = "CuDan",
                    relationStatus,
                    friendshipId
                };
            })
            .Where(x => x.relationStatus != "blocked_by_other")
            .ToList();

        return Ok(new { success = true, data = items });
    }

    [HttpGet("api/social/friends")]
    public async Task<IActionResult> GetFriendships(CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var rows = await _db.Friendships.AsNoTracking()
            .Include(f => f.Requester)
            .Include(f => f.Addressee)
            .Where(f => (f.RequesterId == uid.Value || f.AddresseeId == uid.Value) && f.Status != "rejected")
            .OrderByDescending(f => f.UpdatedAt)
            .ToListAsync(ct);

        var peerIds = rows.Select(f => f.RequesterId == uid.Value ? f.AddresseeId : f.RequesterId).Distinct().ToList();
        var roomMap = await LoadActiveRoomCodesAsync(peerIds, ct);

        object MapRow(Friendship f)
        {
            var isRequester = f.RequesterId == uid.Value;
            var peer = isRequester ? f.Addressee : f.Requester;
            var peerId = isRequester ? f.AddresseeId : f.RequesterId;
            var isAccepted = f.Status == "accepted";
            roomMap.TryGetValue(peerId, out var roomCode);
            return new
            {
                friendshipId = f.Id,
                userId = peerId,
                fullName = peer?.HoTen ?? $"Cư dân #{peerId}",
                phone = isAccepted ? (peer?.SoDienThoai ?? string.Empty) : MaskPhone(peer?.SoDienThoai),
                avatarUrl = peer?.AvatarUrl,
                roomCode = isAccepted ? (roomCode ?? string.Empty) : string.Empty,
                status = f.Status,
                blockedByMe = f.Status == "blocked" && f.BlockedById == uid.Value,
                isOnline = isAccepted && SocialPresenceTracker.IsOnline(peerId),
                updatedAtUtc = DateTime.SpecifyKind(f.UpdatedAt, DateTimeKind.Utc)
            };
        }

        var friends = rows.Where(f => f.Status == "accepted").Select(MapRow).ToList();
        var incoming = rows.Where(f => f.Status == "pending" && f.AddresseeId == uid.Value).Select(MapRow).ToList();
        var outgoing = rows.Where(f => f.Status == "pending" && f.RequesterId == uid.Value).Select(MapRow).ToList();
        var blocked = rows.Where(f => f.Status == "blocked" && f.BlockedById == uid.Value).Select(MapRow).ToList();

        return Ok(new
        {
            success = true,
            data = new
            {
                friends,
                incoming,
                outgoing,
                blocked,
                incomingCount = incoming.Count,
                outgoingCount = outgoing.Count
            }
        });
    }

    private async Task BroadcastFriendStatusAsync(
        int requesterId,
        int addresseeId,
        string action,
        long? friendshipId = null,
        long? roomId = null,
        CancellationToken ct = default)
    {
        if (_hubContext == null) return;
        try
        {
            await _hubContext.Clients.All.SendAsync("FriendStatusChanged", new
            {
                requesterId,
                addresseeId,
                action,
                friendshipId,
                roomId,
                updatedAtUtc = DateTime.UtcNow
            }, ct);
        }
        catch
        {
            // Không làm lỗi HTTP response nếu SignalR tạm gián đoạn
        }
    }

    [HttpPost("api/social/friends/requests")]
    public async Task<IActionResult> SendFriendRequest([FromBody] FriendTargetRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        if (req.TargetUserId <= 0 || req.TargetUserId == uid.Value)
            return BadRequest(new { success = false, message = "Người nhận lời mời không hợp lệ." });

        var targetUser = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == req.TargetUserId && u.DangHoatDong, ct);
        if (targetUser == null)
            return NotFound(new { success = false, message = "Không tìm thấy cư dân." });
        if (!IsResidentRoleName(targetUser.MaVaiTroNavigation?.TenVaiTro))
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể gửi lời mời kết bạn tới tài khoản quản trị hoặc nhân sự vận hành." });

        var now = DateTime.UtcNow;
        var existing = await FindPairAsync(uid.Value, req.TargetUserId, ct);
        if (existing != null)
        {
            if (existing.Status == "blocked")
                return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể gửi lời mời kết bạn do đang có trạng thái chặn." });
            if (existing.Status == "accepted")
                return Ok(new { success = true, message = "Hai bạn đã là bạn bè.", friendshipId = existing.Id, status = "accepted" });
            if (existing.Status == "pending" && existing.AddresseeId == uid.Value)
            {
                existing.Status = "accepted";
                existing.UpdatedAt = now;
                await _db.SaveChangesAsync(ct);
                var directRoom = await EnsureDirectRoomAsync(uid.Value, req.TargetUserId, uid.Value, ct);
                await BroadcastFriendStatusAsync(existing.RequesterId, existing.AddresseeId, "accepted", existing.Id, directRoom.Id, ct);
                return Ok(new { success = true, message = "Đã tự động chấp nhận lời mời kết bạn!", friendshipId = existing.Id, status = "accepted", roomId = directRoom.Id });
            }
            existing.RequesterId = uid.Value;
            existing.AddresseeId = req.TargetUserId;
            existing.Status = "pending";
            existing.BlockedById = null;
            existing.UpdatedAt = now;
            await _db.SaveChangesAsync(ct);
            await BroadcastFriendStatusAsync(existing.RequesterId, existing.AddresseeId, "request_sent", existing.Id, null, ct);
            return Ok(new { success = true, message = "Đã gửi lời mời kết bạn.", friendshipId = existing.Id, status = "pending" });
        }

        var entity = new Friendship
        {
            RequesterId = uid.Value,
            AddresseeId = req.TargetUserId,
            Status = "pending",
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.Friendships.Add(entity);
        await _db.SaveChangesAsync(ct);
        await BroadcastFriendStatusAsync(entity.RequesterId, entity.AddresseeId, "request_sent", entity.Id, null, ct);

        return Ok(new { success = true, message = "Đã gửi lời mời kết bạn.", friendshipId = entity.Id, status = "pending" });
    }

    [HttpPost("api/social/friends/{friendshipId:long}/accept")]
    public async Task<IActionResult> AcceptFriendRequest(long friendshipId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var entity = await _db.Friendships.FirstOrDefaultAsync(f => f.Id == friendshipId, ct);
        if (entity == null || entity.AddresseeId != uid.Value || entity.Status != "pending")
            return NotFound(new { success = false, message = "Không tìm thấy lời mời kết bạn hợp lệ." });

        entity.Status = "accepted";
        entity.UpdatedAt = DateTime.UtcNow;
        await _db.SaveChangesAsync(ct);

        var room = await EnsureDirectRoomAsync(entity.RequesterId, entity.AddresseeId, uid.Value, ct);
        await BroadcastFriendStatusAsync(entity.RequesterId, entity.AddresseeId, "accepted", entity.Id, room.Id, ct);
        return Ok(new
        {
            success = true,
            message = "Đã chấp nhận lời mời kết bạn!",
            friendshipId = entity.Id,
            status = "accepted",
            roomId = room.Id
        });
    }

    [HttpPost("api/social/friends/{friendshipId:long}/reject")]
    [HttpPost("api/social/friends/{friendshipId:long}/decline")]
    public async Task<IActionResult> RejectFriendRequest(long friendshipId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var entity = await _db.Friendships.FirstOrDefaultAsync(f => f.Id == friendshipId, ct);
        if (entity == null || entity.AddresseeId != uid.Value || entity.Status != "pending")
            return NotFound(new { success = false, message = "Không tìm thấy lời mời kết bạn." });

        entity.Status = "rejected";
        entity.UpdatedAt = DateTime.UtcNow;
        await _db.SaveChangesAsync(ct);
        await BroadcastFriendStatusAsync(entity.RequesterId, entity.AddresseeId, "declined", entity.Id, null, ct);
        return Ok(new { success = true, message = "Đã từ chối lời mời kết bạn.", status = "rejected" });
    }

    [HttpDelete("api/social/friends/{targetUserId:int}")]
    public async Task<IActionResult> UnfriendOrCancel(int targetUserId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var entity = await FindPairAsync(uid.Value, targetUserId, ct);
        if (entity == null)
            return NotFound(new { success = false, message = "Không có quan hệ bạn bè với tài khoản này." });
        if (entity.Status == "blocked" && entity.BlockedById != uid.Value)
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể thay đổi trạng thái chặn của đối phương." });

        var reqId = entity.RequesterId;
        var addrId = entity.AddresseeId;
        var wasPending = entity.Status == "pending";
        _db.Friendships.Remove(entity);
        await _db.SaveChangesAsync(ct);
        await BroadcastFriendStatusAsync(reqId, addrId, wasPending ? "cancelled" : "unfriended", null, null, ct);
        return Ok(new
        {
            success = true,
            message = wasPending ? "Đã hủy lời mời kết bạn." : "Đã hủy kết bạn."
        });
    }

    [HttpPost("api/social/friends/{targetUserId:int}/block")]
    public async Task<IActionResult> BlockUser(int targetUserId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });
        if (targetUserId <= 0 || targetUserId == uid.Value)
            return BadRequest(new { success = false, message = "Tài khoản không hợp lệ." });

        var now = DateTime.UtcNow;
        var entity = await FindPairAsync(uid.Value, targetUserId, ct);
        if (entity == null)
        {
            entity = new Friendship
            {
                RequesterId = uid.Value,
                AddresseeId = targetUserId,
                Status = "blocked",
                BlockedById = uid.Value,
                CreatedAt = now,
                UpdatedAt = now
            };
            _db.Friendships.Add(entity);
        }
        else
        {
            entity.Status = "blocked";
            entity.BlockedById = uid.Value;
            entity.UpdatedAt = now;
        }
        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, message = "Đã chặn cư dân này." });
    }

    [HttpDelete("api/social/friends/{targetUserId:int}/block")]
    public async Task<IActionResult> UnblockUser(int targetUserId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var entity = await FindPairAsync(uid.Value, targetUserId, ct);
        if (entity == null || entity.Status != "blocked" || entity.BlockedById != uid.Value)
            return NotFound(new { success = false, message = "Không tìm thấy trạng thái chặn." });

        _db.Friendships.Remove(entity);
        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, message = "Đã bỏ chặn cư dân." });
    }

    // ======================== 2. PHÒNG CHAT 1-1 & NHÓM ========================

    [HttpGet("api/chat/rooms")]
    public async Task<IActionResult> GetMyChatRooms(CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var denied = await EnsureSocialAccessAsync(uid.Value, ct);
        if (denied != null) return denied;

        var myRoomIds = await _db.ChatRoomMembers.AsNoTracking()
            .Where(m => m.UserId == uid.Value)
            .Select(m => m.RoomId)
            .ToListAsync(ct);

        if (myRoomIds.Count == 0)
            return Ok(new { success = true, data = Array.Empty<object>() });

        var rooms = await _db.ChatRooms.AsNoTracking()
            .Include(r => r.Members).ThenInclude(m => m.User)
            .Where(r => myRoomIds.Contains(r.Id))
            .OrderByDescending(r => r.UpdatedAt)
            .ToListAsync(ct);

        var lastMessages = await _db.ChatMessages.AsNoTracking()
            .Include(m => m.Sender)
            .Where(m => myRoomIds.Contains(m.RoomId))
            .OrderByDescending(m => m.CreatedAt)
            .ThenByDescending(m => m.Id)
            .Take(300)
            .ToListAsync(ct);

        var lastMsgByRoom = lastMessages
            .GroupBy(m => m.RoomId)
            .ToDictionary(g => g.Key, g => g.First());

        var allMemberIds = rooms.SelectMany(r => r.Members.Select(m => m.UserId)).Distinct().ToList();
        var roomCodeMap = await LoadActiveRoomCodesAsync(allMemberIds, ct);

        var items = rooms.Select(r =>
        {
            var myMembership = r.Members.FirstOrDefault(m => m.UserId == uid.Value);
            var otherMember = r.RoomType == "direct"
                ? r.Members.FirstOrDefault(m => m.UserId != uid.Value)
                : null;
            var displayName = r.RoomType == "direct"
                ? (otherMember?.User?.HoTen ?? "Cư dân SmartStay")
                : (string.IsNullOrWhiteSpace(r.Name) ? $"Nhóm cư dân #{r.Id}" : r.Name);

            lastMsgByRoom.TryGetValue(r.Id, out var lastMsg);
            var unreadCount = lastMessages.Count(m =>
                m.RoomId == r.Id
                && m.SenderId != uid.Value
                && (myMembership?.LastReadAt == null || m.CreatedAt > myMembership.LastReadAt.Value));

            return new
            {
                roomId = r.Id,
                roomType = r.RoomType,
                name = displayName,
                avatarUrl = r.RoomType == "direct" ? otherMember?.User?.AvatarUrl : r.AvatarUrl,
                peerUserId = otherMember?.UserId,
                isOnline = r.RoomType == "direct"
                    ? (otherMember != null && SocialPresenceTracker.IsOnline(otherMember.UserId))
                    : r.Members.Any(m => m.UserId != uid.Value && SocialPresenceTracker.IsOnline(m.UserId)),
                myRole = myMembership?.Role ?? "member",
                memberCount = r.Members.Count,
                members = r.Members.Select(m => new
                {
                    userId = m.UserId,
                    fullName = m.User?.HoTen ?? $"User #{m.UserId}",
                    avatarUrl = m.User?.AvatarUrl,
                    roomCode = roomCodeMap.TryGetValue(m.UserId, out var rc) ? rc : string.Empty,
                    role = m.Role,
                    isOnline = m.UserId == uid.Value || SocialPresenceTracker.IsOnline(m.UserId)
                }).ToList(),
                lastMessage = lastMsg == null ? null : new
                {
                    messageId = lastMsg.Id,
                    senderName = lastMsg.Sender?.HoTen ?? "Cư dân",
                    messageType = lastMsg.MessageType,
                    content = lastMsg.MessageType switch
                    {
                        "image" => "[Hình ảnh]",
                        "video" => "[Video]",
                        RecalledMessageType => "Tin nhắn đã được thu hồi",
                        _ => lastMsg.Content ?? string.Empty
                    },
                    createdAtUtc = DateTime.SpecifyKind(lastMsg.CreatedAt, DateTimeKind.Utc)
                },
                unreadCount,
                updatedAtUtc = DateTime.SpecifyKind(r.UpdatedAt, DateTimeKind.Utc)
            };
        }).ToList();

        return Ok(new { success = true, data = items });
    }

    [HttpPost("api/chat/rooms/direct")]
    public async Task<IActionResult> OpenOrCreateDirectRoom([FromBody] FriendTargetRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });
        if (req.TargetUserId <= 0 || req.TargetUserId == uid.Value)
            return BadRequest(new { success = false, message = "Đối tượng trò chuyện không hợp lệ." });

        var pair = await FindPairAsync(uid.Value, req.TargetUserId, ct);
        if (pair != null && pair.Status == "blocked")
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể mở trò chuyện do tài khoản đang bị chặn." });

        var targetUser = await _db.NguoiDungs.AsNoTracking().FirstOrDefaultAsync(u => u.MaNguoiDung == req.TargetUserId && u.DangHoatDong, ct);
        if (targetUser == null)
            return NotFound(new { success = false, message = "Không tìm thấy cư dân." });

        var room = await EnsureDirectRoomAsync(uid.Value, req.TargetUserId, uid.Value, ct);
        return Ok(new
        {
            success = true,
            data = new
            {
                roomId = room.Id,
                roomType = room.RoomType,
                name = targetUser.HoTen,
                peerUserId = targetUser.MaNguoiDung
            }
        });
    }

    [HttpPost("api/chat/rooms/group")]
    public async Task<IActionResult> CreateGroupRoom([FromBody] CreateGroupRoomRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var name = (req.Name ?? string.Empty).Trim();
        if (string.IsNullOrWhiteSpace(name) || name.Length > 120)
            return BadRequest(new { success = false, message = "Tên nhóm phải có từ 1 đến 120 ký tự." });

        var memberIds = (req.MemberIds ?? new List<int>())
            .Where(id => id > 0 && id != uid.Value)
            .Distinct()
            .ToList();
        if (memberIds.Count < 1)
            return BadRequest(new { success = false, message = "Vui lòng chọn ít nhất 1 cư dân khác để lập nhóm." });

        var validIds = await _db.NguoiDungs.AsNoTracking()
            .Where(u => memberIds.Contains(u.MaNguoiDung) && u.DangHoatDong)
            .Select(u => u.MaNguoiDung)
            .ToListAsync(ct);

        var now = DateTime.UtcNow;
        var room = new ChatRoom
        {
            RoomType = "group",
            Name = name,
            CreatedBy = uid.Value,
            CreatedAt = now,
            UpdatedAt = now
        };
        _db.ChatRooms.Add(room);
        await _db.SaveChangesAsync(ct);

        _db.ChatRoomMembers.Add(new ChatRoomMember
        {
            RoomId = room.Id,
            UserId = uid.Value,
            Role = "owner",
            JoinedAt = now,
            LastReadAt = now
        });
        foreach (var mid in validIds)
        {
            _db.ChatRoomMembers.Add(new ChatRoomMember
            {
                RoomId = room.Id,
                UserId = mid,
                Role = "member",
                JoinedAt = now
            });
        }
        _db.ChatMessages.Add(new ChatMessage
        {
            RoomId = room.Id,
            SenderId = uid.Value,
            MessageType = "system",
            Content = $"Nhóm \"{name}\" đã được tạo ({validIds.Count + 1} thành viên).",
            CreatedAt = now
        });
        await _db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            data = new { roomId = room.Id, roomType = "group", name = room.Name, memberCount = validIds.Count + 1 }
        });
    }

    private async Task BroadcastRoomUpdatedAsync(long roomId, string action, int actorUserId, CancellationToken ct)
    {
        if (_hubContext == null) return;
        try
        {
            await _hubContext.Clients.All.SendAsync("ChatRoomUpdated", new
            {
                roomId,
                action,
                actorUserId,
                updatedAtUtc = DateTime.UtcNow
            }, ct);
        }
        catch
        {
            // Bỏ qua lỗi broadcast tạm thời
        }
    }

    private async Task BroadcastSystemMessageAsync(long roomId, long messageId, int senderId, CancellationToken ct)
    {
        if (_hubContext == null) return;
        try
        {
            await _hubContext.Clients.All.SendAsync("ChatMessageCreated", new
            {
                roomId,
                messageId,
                senderId
            }, ct);
        }
        catch
        {
            // Bỏ qua lỗi broadcast tạm thời
        }
    }

    [HttpPatch("api/chat/rooms/{roomId:long}")]
    [HttpPut("api/chat/rooms/{roomId:long}")]
    public async Task<IActionResult> UpdateGroupRoom(long roomId, [FromBody] UpdateGroupRoomRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var penalty = await _penalties.GetActivePenaltyAsync(uid.Value, "chat", ct);
        if (penalty != null)
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "USER_PENALIZED",
                message = _penalties.FormatBlockedMessage(penalty, "chat"),
                penalty
            });
        }

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || room.RoomType != "group")
            return NotFound(new { success = false, message = "Không tìm thấy nhóm chat." });
        if (!room.Members.Any(m => m.UserId == uid.Value))
            return Forbid();

        var nameChanged = false;
        var avatarChanged = false;

        if (req.Name != null)
        {
            var trimmedName = req.Name.Trim();
            if (string.IsNullOrWhiteSpace(trimmedName) || trimmedName.Length > 120)
                return BadRequest(new { success = false, message = "Tên nhóm phải có từ 1 đến 120 ký tự." });
            if (!string.Equals(room.Name, trimmedName, StringComparison.Ordinal))
            {
                room.Name = trimmedName;
                nameChanged = true;
            }
        }

        if (req.AvatarUrl != null)
        {
            var trimmedAvatar = req.AvatarUrl.Trim();
            if (trimmedAvatar.Length > 500)
                return BadRequest(new { success = false, message = "Đường dẫn ảnh nhóm quá dài." });
            if (trimmedAvatar.Length > 0 &&
                !trimmedAvatar.StartsWith("https://", StringComparison.OrdinalIgnoreCase) &&
                !trimmedAvatar.StartsWith("http://", StringComparison.OrdinalIgnoreCase) &&
                !trimmedAvatar.StartsWith("/", StringComparison.Ordinal))
            {
                return BadRequest(new { success = false, message = "Đường dẫn ảnh đại diện nhóm không hợp lệ." });
            }
            var nextAvatar = trimmedAvatar.Length == 0 ? null : trimmedAvatar;
            if (!string.Equals(room.AvatarUrl, nextAvatar, StringComparison.Ordinal))
            {
                room.AvatarUrl = nextAvatar;
                avatarChanged = true;
            }
        }

        if (!nameChanged && !avatarChanged)
        {
            return Ok(new
            {
                success = true,
                message = "Thông tin nhóm không có thay đổi.",
                data = new { roomId = room.Id, name = room.Name, avatarUrl = room.AvatarUrl }
            });
        }

        var actorName = await _db.NguoiDungs.AsNoTracking()
            .Where(u => u.MaNguoiDung == uid.Value)
            .Select(u => u.HoTen)
            .FirstOrDefaultAsync(ct) ?? "Thành viên";

        var now = DateTime.UtcNow;
        room.UpdatedAt = now;
        var sysText = (nameChanged, avatarChanged) switch
        {
            (true, true) => $"{actorName} đã đổi tên nhóm thành \"{room.Name}\" và cập nhật ảnh đại diện.",
            (true, false) => $"{actorName} đã đổi tên nhóm thành \"{room.Name}\".",
            _ => $"{actorName} đã cập nhật ảnh đại diện nhóm."
        };
        var sysMsg = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = "system",
            Content = sysText,
            CreatedAt = now
        };
        _db.ChatMessages.Add(sysMsg);
        await _db.SaveChangesAsync(ct);

        await BroadcastRoomUpdatedAsync(roomId, "info_updated", uid.Value, ct);
        await BroadcastSystemMessageAsync(roomId, sysMsg.Id, uid.Value, ct);

        return Ok(new
        {
            success = true,
            message = "Đã cập nhật thông tin nhóm.",
            data = new
            {
                roomId = room.Id,
                name = room.Name,
                avatarUrl = room.AvatarUrl,
                updatedAtUtc = DateTime.SpecifyKind(room.UpdatedAt, DateTimeKind.Utc)
            }
        });
    }

    [HttpPost("api/chat/rooms/{roomId:long}/members")]
    public async Task<IActionResult> AddGroupMembers(long roomId, [FromBody] AddGroupMembersRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var penalty = await _penalties.GetActivePenaltyAsync(uid.Value, "chat", ct);
        if (penalty != null)
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "USER_PENALIZED",
                message = _penalties.FormatBlockedMessage(penalty, "chat"),
                penalty
            });
        }

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || room.RoomType != "group")
            return NotFound(new { success = false, message = "Không tìm thấy nhóm chat." });
        if (!room.Members.Any(m => m.UserId == uid.Value))
            return Forbid();

        var existingSet = room.Members.Select(m => m.UserId).ToHashSet();
        var toAdd = (req.UserIds ?? new List<int>()).Where(id => id > 0 && !existingSet.Contains(id)).Distinct().ToList();
        var validUsers = await _db.NguoiDungs.AsNoTracking()
            .Where(u => toAdd.Contains(u.MaNguoiDung) && u.DangHoatDong)
            .Select(u => new { u.MaNguoiDung, u.HoTen })
            .ToListAsync(ct);

        if (validUsers.Count == 0)
        {
            return Ok(new { success = true, addedCount = 0, addedNames = Array.Empty<string>(), message = "Các thành viên đã có trong nhóm." });
        }

        var actorName = await _db.NguoiDungs.AsNoTracking()
            .Where(u => u.MaNguoiDung == uid.Value)
            .Select(u => u.HoTen)
            .FirstOrDefaultAsync(ct) ?? "Thành viên";

        var now = DateTime.UtcNow;
        foreach (var u in validUsers)
        {
            _db.ChatRoomMembers.Add(new ChatRoomMember { RoomId = roomId, UserId = u.MaNguoiDung, Role = "member", JoinedAt = now });
        }
        var addedNames = validUsers.Select(u => u.HoTen).ToList();
        var sysMsg = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = "system",
            Content = $"{actorName} đã thêm {string.Join(", ", addedNames)} vào nhóm.",
            CreatedAt = now
        };
        _db.ChatMessages.Add(sysMsg);
        room.UpdatedAt = now;
        await _db.SaveChangesAsync(ct);

        await BroadcastRoomUpdatedAsync(roomId, "members_added", uid.Value, ct);
        await BroadcastSystemMessageAsync(roomId, sysMsg.Id, uid.Value, ct);

        return Ok(new
        {
            success = true,
            addedCount = validUsers.Count,
            addedNames,
            message = $"Đã thêm {validUsers.Count} thành viên vào nhóm."
        });
    }

    [HttpDelete("api/chat/rooms/{roomId:long}/members/{targetUserId:int}")]
    public async Task<IActionResult> RemoveOrLeaveGroup(long roomId, int targetUserId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || room.RoomType != "group")
            return NotFound(new { success = false, message = "Không tìm thấy nhóm chat." });

        var actor = room.Members.FirstOrDefault(m => m.UserId == uid.Value);
        if (actor == null) return Forbid();
        if (targetUserId != uid.Value && actor.Role != "owner")
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Chỉ trưởng nhóm mới được xóa thành viên khác." });

        var target = room.Members.FirstOrDefault(m => m.UserId == targetUserId);
        if (target == null) return NotFound(new { success = false, message = "Thành viên không có trong nhóm." });

        var lookupIds = new HashSet<int> { uid.Value, targetUserId };
        ChatRoomMember? promotedOwner = null;
        if (target.Role == "owner")
        {
            promotedOwner = room.Members
                .Where(m => m.UserId != targetUserId)
                .OrderBy(m => m.JoinedAt)
                .ThenBy(m => m.UserId)
                .FirstOrDefault();
            if (promotedOwner != null)
            {
                promotedOwner.Role = "owner";
                lookupIds.Add(promotedOwner.UserId);
            }
        }

        var nameMap = await _db.NguoiDungs.AsNoTracking()
            .Where(u => lookupIds.Contains(u.MaNguoiDung))
            .ToDictionaryAsync(u => u.MaNguoiDung, u => u.HoTen, ct);

        var actorName = nameMap.TryGetValue(uid.Value, out var an) ? an : "Thành viên";
        var targetName = nameMap.TryGetValue(targetUserId, out var tn) ? tn : "Thành viên";

        _db.ChatRoomMembers.Remove(target);
        var now = DateTime.UtcNow;
        room.UpdatedAt = now;

        string sysText;
        if (targetUserId == uid.Value)
        {
            if (promotedOwner != null)
            {
                var nextOwnerName = nameMap.TryGetValue(promotedOwner.UserId, out var on) ? on : "Thành viên";
                sysText = $"{actorName} đã rời khỏi nhóm. {nextOwnerName} trở thành trưởng nhóm mới.";
            }
            else
            {
                sysText = $"{actorName} đã rời khỏi nhóm.";
            }
        }
        else
        {
            sysText = $"{actorName} đã mời {targetName} ra khỏi nhóm.";
        }

        var sysMsg = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = "system",
            Content = sysText,
            CreatedAt = now
        };
        _db.ChatMessages.Add(sysMsg);
        await _db.SaveChangesAsync(ct);

        await BroadcastRoomUpdatedAsync(roomId, targetUserId == uid.Value ? "member_left" : "member_removed", uid.Value, ct);
        await BroadcastSystemMessageAsync(roomId, sysMsg.Id, uid.Value, ct);

        return Ok(new
        {
            success = true,
            newOwnerUserId = promotedOwner?.UserId,
            message = targetUserId == uid.Value ? "Bạn đã rời khỏi nhóm." : $"Đã xóa {targetName} khỏi nhóm."
        });
    }

    [HttpPost("api/chat/rooms/{roomId:long}/transfer-owner")]
    public async Task<IActionResult> TransferGroupOwner(long roomId, [FromBody] FriendTargetRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || room.RoomType != "group")
            return NotFound(new { success = false, message = "Không tìm thấy nhóm chat." });

        var actor = room.Members.FirstOrDefault(m => m.UserId == uid.Value);
        if (actor == null) return Forbid();
        if (actor.Role != "owner")
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Chỉ trưởng nhóm hiện tại mới được chuyển quyền trưởng nhóm." });

        if (req.TargetUserId <= 0 || req.TargetUserId == uid.Value)
            return BadRequest(new { success = false, message = "Vui lòng chọn một thành viên khác trong nhóm." });

        var target = room.Members.FirstOrDefault(m => m.UserId == req.TargetUserId);
        if (target == null)
            return NotFound(new { success = false, message = "Thành viên không có trong nhóm." });

        var nameMap = await _db.NguoiDungs.AsNoTracking()
            .Where(u => u.MaNguoiDung == uid.Value || u.MaNguoiDung == req.TargetUserId)
            .ToDictionaryAsync(u => u.MaNguoiDung, u => u.HoTen, ct);

        var actorName = nameMap.TryGetValue(uid.Value, out var an) ? an : "Trưởng nhóm";
        var targetName = nameMap.TryGetValue(req.TargetUserId, out var tn) ? tn : "Thành viên";

        actor.Role = "member";
        target.Role = "owner";
        var now = DateTime.UtcNow;
        room.UpdatedAt = now;

        var sysMsg = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = "system",
            Content = $"{actorName} đã chuyển quyền Trưởng nhóm cho {targetName}.",
            CreatedAt = now
        };
        _db.ChatMessages.Add(sysMsg);
        await _db.SaveChangesAsync(ct);

        await BroadcastRoomUpdatedAsync(roomId, "owner_transferred", uid.Value, ct);
        await BroadcastSystemMessageAsync(roomId, sysMsg.Id, uid.Value, ct);

        return Ok(new { success = true, message = $"Đã chuyển quyền Trưởng nhóm cho {targetName}." });
    }

    [HttpDelete("api/chat/rooms/{roomId:long}")]
    public async Task<IActionResult> DissolveGroupRoom(long roomId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || room.RoomType != "group")
            return NotFound(new { success = false, message = "Không tìm thấy nhóm chat." });

        var actor = room.Members.FirstOrDefault(m => m.UserId == uid.Value);
        if (actor == null || actor.Role != "owner")
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Chỉ trưởng nhóm mới có quyền giải tán nhóm." });

        var msgIds = await _db.ChatMessages.Where(m => m.RoomId == roomId).Select(m => m.Id).ToListAsync(ct);
        if (msgIds.Count > 0)
        {
            var reactions = await _db.ChatMessageReactions.Where(r => msgIds.Contains(r.MessageId)).ToListAsync(ct);
            if (reactions.Count > 0) _db.ChatMessageReactions.RemoveRange(reactions);
            var msgs = await _db.ChatMessages.Where(m => m.RoomId == roomId).ToListAsync(ct);
            _db.ChatMessages.RemoveRange(msgs);
        }
        _db.ChatRoomMembers.RemoveRange(room.Members);
        _db.ChatRooms.Remove(room);
        await _db.SaveChangesAsync(ct);

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("ChatRoomDeleted", new { roomId, dissolvedBy = uid.Value }, ct);
            }
            catch
            {
                // Bỏ qua lỗi broadcast tạm thời
            }
        }

        return Ok(new { success = true, message = "Đã giải tán nhóm chat." });
    }

    // ======================== 3. TIN NHẮN, ẢNH (chat-media) & GỌI VIDEO ========================

    public const string RecalledMessageType = "recalled";
    private static readonly TimeSpan RecallWindow = TimeSpan.FromHours(24);

    /// <summary>Thu hồi tin nhắn của chính mình (trong 24 giờ): xóa nội dung + ảnh, giữ lại dấu vết "đã thu hồi".</summary>
    [HttpDelete("api/chat/messages/{messageId:long}")]
    public async Task<IActionResult> RecallMessage(long messageId, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var msg = await _db.ChatMessages.FirstOrDefaultAsync(m => m.Id == messageId, ct);
        if (msg == null)
            return NotFound(new { success = false, message = "Không tìm thấy tin nhắn." });
        if (msg.SenderId != uid.Value)
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Bạn chỉ có thể thu hồi tin nhắn của chính mình." });
        if (msg.MessageType is not ("text" or "image" or "video"))
            return BadRequest(new { success = false, message = "Loại tin nhắn này không thể thu hồi." });
        if (DateTime.UtcNow - DateTime.SpecifyKind(msg.CreatedAt, DateTimeKind.Utc) > RecallWindow)
            return BadRequest(new { success = false, message = "Chỉ có thể thu hồi tin nhắn trong vòng 24 giờ." });

        var stillMember = await _db.ChatRoomMembers.AnyAsync(m => m.RoomId == msg.RoomId && m.UserId == uid.Value, ct);
        if (!stillMember)
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Bạn không còn thuộc phòng chat này." });

        msg.MessageType = RecalledMessageType;
        msg.Content = null;
        msg.MediaUrl = null;
        var orphanReactions = await _db.ChatMessageReactions
            .Where(r => r.MessageId == msg.Id)
            .ToListAsync(ct);
        if (orphanReactions.Count > 0)
        {
            _db.ChatMessageReactions.RemoveRange(orphanReactions);
        }
        await _db.SaveChangesAsync(ct);

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("ChatMessageRecalled", new { roomId = msg.RoomId, messageId = msg.Id, senderId = uid.Value }, ct);
            }
            catch
            {
                // Bỏ qua lỗi broadcast tạm thời
            }
        }

        return Ok(new { success = true, message = "Đã thu hồi tin nhắn.", data = new { messageId = msg.Id, roomId = msg.RoomId, messageType = RecalledMessageType } });
    }

    /// <summary>Thả hoặc gỡ cảm xúc (emoji reaction) cho một tin nhắn trong phòng chat (toggle).</summary>
    [HttpPost("api/chat/messages/{messageId:long}/reactions")]
    public async Task<IActionResult> ToggleMessageReaction(long messageId, [FromBody] ToggleReactionRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var emoji = (req?.Emoji ?? string.Empty).Trim();
        if (string.IsNullOrWhiteSpace(emoji) || emoji.Length > 32)
            return BadRequest(new { success = false, message = "Biểu tượng cảm xúc không hợp lệ." });

        var msg = await _db.ChatMessages.AsNoTracking().FirstOrDefaultAsync(m => m.Id == messageId, ct);
        if (msg == null)
            return NotFound(new { success = false, message = "Không tìm thấy tin nhắn." });
        if (msg.MessageType == RecalledMessageType || msg.MessageType == "system")
            return BadRequest(new { success = false, message = "Không thể thả cảm xúc cho tin nhắn này." });

        var isMember = await _db.ChatRoomMembers.AsNoTracking()
            .AnyAsync(m => m.RoomId == msg.RoomId && m.UserId == uid.Value, ct);
        if (!isMember)
            return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Bạn không thuộc phòng chat này." });

        var existing = await _db.ChatMessageReactions
            .FirstOrDefaultAsync(r => r.MessageId == messageId && r.UserId == uid.Value && r.Emoji == emoji, ct);

        string action;
        if (existing != null)
        {
            _db.ChatMessageReactions.Remove(existing);
            action = "removed";
        }
        else
        {
            _db.ChatMessageReactions.Add(new ChatMessageReaction
            {
                MessageId = messageId,
                UserId = uid.Value,
                Emoji = emoji,
                CreatedAt = DateTime.UtcNow
            });
            action = "added";
        }
        await _db.SaveChangesAsync(ct);

        var updatedRows = await _db.ChatMessageReactions.AsNoTracking()
            .Where(r => r.MessageId == messageId)
            .OrderBy(r => r.CreatedAt)
            .ToListAsync(ct);

        var grouped = BuildGroupedReactions(updatedRows);

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("ChatMessageReactionUpdated", new
                {
                    roomId = msg.RoomId,
                    messageId = msg.Id,
                    userId = uid.Value,
                    emoji,
                    action,
                    reactions = grouped
                }, ct);
            }
            catch
            {
                // Bỏ qua lỗi broadcast tạm thời
            }
        }

        return Ok(new
        {
            success = true,
            data = new
            {
                messageId = msg.Id,
                roomId = msg.RoomId,
                emoji,
                action,
                reactions = grouped
            }
        });
    }

    private static List<object> BuildGroupedReactions(IEnumerable<ChatMessageReaction> rows)
    {
        return rows
            .GroupBy(r => r.Emoji)
            .Select(g => (object)new
            {
                emoji = g.Key,
                count = g.Count(),
                userIds = g.Select(x => x.UserId).Distinct().ToList()
            })
            .ToList();
    }

    [HttpGet("api/chat/rooms/{roomId:long}/messages")]
    public async Task<IActionResult> GetRoomMessages(long roomId, [FromQuery] int limit = 60, [FromQuery] long? beforeId = null, CancellationToken ct = default)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var membership = await _db.ChatRoomMembers.FirstOrDefaultAsync(m => m.RoomId == roomId && m.UserId == uid.Value, ct);
        if (membership == null)
            return NotFound(new { success = false, message = "Không tìm thấy phòng chat hoặc bạn không thuộc phòng này." });

        var take = Math.Clamp(limit, 1, 150);
        var query = _db.ChatMessages.AsNoTracking()
            .Include(m => m.Sender)
            .Where(m => m.RoomId == roomId);
        if (beforeId.HasValue && beforeId.Value > 0)
        {
            query = query.Where(m => m.Id < beforeId.Value);
        }

        var rows = await query
            .OrderByDescending(m => m.Id)
            .Take(take)
            .ToListAsync(ct);
        rows.Reverse();

        membership.LastReadAt = DateTime.UtcNow;
        await _db.SaveChangesAsync(ct);

        var messageIds = rows.Select(m => m.Id).ToList();
        var reactionRows = messageIds.Count == 0
            ? new List<ChatMessageReaction>()
            : await _db.ChatMessageReactions.AsNoTracking()
                .Where(r => messageIds.Contains(r.MessageId))
                .OrderBy(r => r.CreatedAt)
                .ToListAsync(ct);
        var reactionsByMsg = reactionRows
            .GroupBy(r => r.MessageId)
            .ToDictionary(g => g.Key, g => BuildGroupedReactions(g));

        return Ok(new
        {
            success = true,
            data = rows.Select(m => new
            {
                messageId = m.Id,
                roomId = m.RoomId,
                senderId = m.SenderId,
                senderName = m.Sender?.HoTen ?? $"Cư dân #{m.SenderId}",
                senderAvatarUrl = m.Sender?.AvatarUrl,
                isMine = m.SenderId == uid.Value,
                messageType = m.MessageType,
                content = m.Content ?? string.Empty,
                mediaUrl = NormalizeMediaUrl(m.MediaUrl),
                createdAtUtc = DateTime.SpecifyKind(m.CreatedAt, DateTimeKind.Utc),
                reactions = reactionsByMsg.TryGetValue(m.Id, out var rList) ? rList : new List<object>()
            }).ToList()
        });
    }

    private static string? NormalizeMediaUrl(string? url)
    {
        if (string.IsNullOrWhiteSpace(url)) return url;
        var trimmed = url.Trim();
        if (trimmed.StartsWith("http://smartstay-admin.onrender.com", StringComparison.OrdinalIgnoreCase))
            return "https://" + trimmed["http://".Length..];
        return trimmed;
    }

    [HttpPost("api/chat/rooms/{roomId:long}/messages")]
    public async Task<IActionResult> SendMessage(long roomId, [FromBody] SendChatMessageRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        // 1. Kiểm tra lệnh phạt Spam phạm vi chat / all
        var penalty = await _penalties.GetActivePenaltyAsync(uid.Value, "chat", ct);
        if (penalty != null)
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "USER_PENALIZED",
                message = _penalties.FormatBlockedMessage(penalty, "chat"),
                penalty
            });
        }

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || !room.Members.Any(m => m.UserId == uid.Value))
            return NotFound(new { success = false, message = "Không tìm thấy phòng chat hoặc bạn không có quyền gửi tin." });

        if (room.RoomType == "direct")
        {
            var peer = room.Members.FirstOrDefault(m => m.UserId != uid.Value);
            if (peer != null)
            {
                var pair = await FindPairAsync(uid.Value, peer.UserId, ct);
                if (pair != null && pair.Status == "blocked")
                {
                    return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể gửi tin nhắn vì đang có trạng thái chặn." });
                }
            }
        }

        var msgType = (req.MessageType ?? "text").Trim().ToLowerInvariant();
        if (msgType is not ("text" or "image" or "video")) msgType = "text";

        var content = (req.Content ?? string.Empty).Trim();
        var mediaUrl = string.IsNullOrWhiteSpace(req.MediaUrl) ? null : req.MediaUrl.Trim();

        if (msgType == "text" && (string.IsNullOrWhiteSpace(content) || content.Length > 2000))
            return BadRequest(new { success = false, message = "Nội dung tin nhắn phải từ 1 đến 2000 ký tự." });
        if (msgType == "image" && string.IsNullOrWhiteSpace(mediaUrl))
            return BadRequest(new { success = false, message = "Thiếu đường dẫn hình ảnh." });
        if (msgType == "video" && string.IsNullOrWhiteSpace(mediaUrl))
            return BadRequest(new { success = false, message = "Thiếu đường dẫn video." });

        var now = DateTime.UtcNow;
        var entity = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = msgType,
            Content = string.IsNullOrWhiteSpace(content) ? null : content,
            MediaUrl = mediaUrl,
            CreatedAt = now
        };
        _db.ChatMessages.Add(entity);
        room.UpdatedAt = now;

        var senderMember = room.Members.FirstOrDefault(m => m.UserId == uid.Value);
        if (senderMember != null) senderMember.LastReadAt = now;

        await _db.SaveChangesAsync(ct);

        var sender = await _db.NguoiDungs.AsNoTracking()
            .Where(u => u.MaNguoiDung == uid.Value)
            .Select(u => new { u.HoTen, u.AvatarUrl })
            .FirstOrDefaultAsync(ct);

        var payload = new
        {
            messageId = entity.Id,
            roomId = entity.RoomId,
            senderId = entity.SenderId,
            senderName = sender?.HoTen ?? "Cư dân",
            senderAvatarUrl = sender?.AvatarUrl,
            isMine = true,
            messageType = entity.MessageType,
            content = entity.Content ?? string.Empty,
            mediaUrl = entity.MediaUrl,
            createdAtUtc = DateTime.SpecifyKind(entity.CreatedAt, DateTimeKind.Utc),
            reactions = Array.Empty<object>()
        };

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("ChatMessageCreated", new
                {
                    roomId = entity.RoomId,
                    messageId = entity.Id,
                    senderId = entity.SenderId,
                    mentionedUserIds = req.MentionedUserIds ?? new List<int>(),
                    mentionAll = req.MentionAll
                }, ct);
            }
            catch
            {
                // Không fail request nếu SignalR tạm thời gián đoạn
            }
        }

        return Ok(new { success = true, data = payload });
    }

    [HttpPost("api/chat/media")]
    [RequestSizeLimit(28_000_000)]
    public async Task<IActionResult> UploadChatImage([FromBody] UploadChatImageRequest req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var penalty = await _penalties.GetActivePenaltyAsync(uid.Value, "chat", ct);
        if (penalty != null)
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "USER_PENALIZED",
                message = _penalties.FormatBlockedMessage(penalty, "chat"),
                penalty
            });
        }

        if (string.IsNullOrWhiteSpace(req.Base64Data))
            return BadRequest(new { success = false, message = "Thiếu dữ liệu tệp media." });

        var raw = req.Base64Data.Trim();
        var mimeType = string.IsNullOrWhiteSpace(req.ContentType) ? "image/jpeg" : req.ContentType.Trim().ToLowerInvariant();
        var dataMatch = Regex.Match(raw, @"^data:([^;]+);base64,(.+)$", RegexOptions.Singleline);
        if (dataMatch.Success)
        {
            mimeType = dataMatch.Groups[1].Value.Trim().ToLowerInvariant();
            raw = dataMatch.Groups[2].Value;
        }
        // Chuẩn hóa codec suffix nếu trình duyệt gắn kiểu "video/webm;codecs=vp8,opus"
        var semiIdx = mimeType.IndexOf(';');
        if (semiIdx > 0) mimeType = mimeType[..semiIdx].Trim();

        var isImage = mimeType is "image/jpeg" or "image/jpg" or "image/png" or "image/webp" or "image/gif";
        var isVideo = mimeType is "video/mp4" or "video/webm" or "video/quicktime";
        if (!isImage && !isVideo)
            return BadRequest(new { success = false, message = "Chỉ hỗ trợ ảnh (JPG, PNG, WEBP, GIF) hoặc video (MP4, WebM, MOV)." });
        if (mimeType == "image/jpg") mimeType = "image/jpeg";

        byte[] bytes;
        try
        {
            bytes = Convert.FromBase64String(raw);
        }
        catch
        {
            return BadRequest(new { success = false, message = "Dữ liệu base64 không hợp lệ." });
        }

        var maxBytes = isVideo ? 20 * 1024 * 1024 : 10 * 1024 * 1024;
        if (bytes.Length == 0 || bytes.Length > maxBytes)
            return BadRequest(new { success = false, message = isVideo ? "Kích thước video phải nhỏ hơn 20MB." : "Kích thước ảnh phải nhỏ hơn 10MB." });

        var ext = mimeType switch
        {
            "image/png" => ".png",
            "image/webp" => ".webp",
            "image/gif" => ".gif",
            "video/mp4" => ".mp4",
            "video/webm" => ".webm",
            "video/quicktime" => ".mov",
            _ => ".jpg"
        };
        var mediaKind = isVideo ? "video" : "image";
        var objectPath = $"u-{uid.Value}/{DateTime.UtcNow:yyyyMMddHHmmss}-{Guid.NewGuid():N}{ext}";

        var supabaseUrl = (_config["Supabase:Url"]
            ?? Environment.GetEnvironmentVariable("SUPABASE_URL")
            ?? "https://odasdzyuriucofavonjl.supabase.co").TrimEnd('/');
        var serviceRoleKey = _config["Supabase:ServiceRoleKey"]
            ?? Environment.GetEnvironmentVariable("SUPABASE_SERVICE_ROLE_KEY")
            ?? string.Empty;
        var supabaseKey = !string.IsNullOrWhiteSpace(serviceRoleKey)
            ? serviceRoleKey
            : (_config["Supabase:AnonKey"]
                ?? Environment.GetEnvironmentVariable("SUPABASE_ANON_KEY")
                ?? "sb_publishable_GYfWQ4xJCkpgxjI2XBNVmg_6eWoUWP7");

        if (string.IsNullOrWhiteSpace(supabaseKey))
        {
            _logger.LogError("Cannot upload chat image: Supabase storage key is not configured.");
            return StatusCode(StatusCodes.Status503ServiceUnavailable, new
            {
                success = false,
                errorCode = "STORAGE_NOT_CONFIGURED",
                message = "Chưa cấu hình khóa Supabase Storage (bucket chat-media). Không lưu tệp tạm lên đĩa cục bộ."
            });
        }

        try
        {
            async Task<HttpResponseMessage> UploadToSupabaseAsync(HttpMethod method)
            {
                var uploadUrl = $"{supabaseUrl}/storage/v1/object/chat-media/{objectPath}";
                using var msg = new HttpRequestMessage(method, uploadUrl);
                msg.Headers.Add("apikey", supabaseKey);
                msg.Headers.Authorization = new AuthenticationHeaderValue("Bearer", supabaseKey);
                msg.Headers.Add("x-upsert", "true");
                var content = new ByteArrayContent(bytes);
                content.Headers.ContentType = new MediaTypeHeaderValue(mimeType);
                msg.Content = content;
                return await _storageHttp.SendAsync(msg, ct);
            }

            using var resp = await UploadToSupabaseAsync(HttpMethod.Post);
            if (resp.IsSuccessStatusCode)
            {
                var publicUrl = $"{supabaseUrl}/storage/v1/object/public/chat-media/{objectPath}";
                return Ok(new { success = true, publicUrl, bucket = "chat-media", mediaType = mediaKind, persistent = true });
            }

            // Nếu dùng ServiceRoleKey và bucket chưa tồn tại -> tự tạo public bucket chat-media rồi upload lại
            if (!string.IsNullOrWhiteSpace(serviceRoleKey) && ((int)resp.StatusCode == 404 || (int)resp.StatusCode == 400))
            {
                using var createBucket = new HttpRequestMessage(HttpMethod.Post, $"{supabaseUrl}/storage/v1/bucket");
                createBucket.Headers.Add("apikey", serviceRoleKey);
                createBucket.Headers.Authorization = new AuthenticationHeaderValue("Bearer", serviceRoleKey);
                createBucket.Content = new StringContent(
                    "{\"id\":\"chat-media\",\"name\":\"chat-media\",\"public\":true}",
                    System.Text.Encoding.UTF8,
                    "application/json");
                using var _ = await _storageHttp.SendAsync(createBucket, ct);
                using var retryResp = await UploadToSupabaseAsync(HttpMethod.Post);
                if (retryResp.IsSuccessStatusCode)
                {
                    var publicUrl = $"{supabaseUrl}/storage/v1/object/public/chat-media/{objectPath}";
                    return Ok(new { success = true, publicUrl, bucket = "chat-media", mediaType = mediaKind, persistent = true });
                }
            }

            var errBody = await resp.Content.ReadAsStringAsync(ct);
            _logger.LogError(
                "Supabase Storage chat-media upload failed with HTTP {Status}: {Body}",
                (int)resp.StatusCode,
                errBody.Length > 300 ? errBody[..300] : errBody);

            return StatusCode(StatusCodes.Status503ServiceUnavailable, new
            {
                success = false,
                errorCode = "STORAGE_UPLOAD_FAILED",
                message = $"Tải ảnh lên Supabase Storage (chat-media) thất bại (HTTP {(int)resp.StatusCode}). Vui lòng kiểm tra cấu hình SUPABASE_SERVICE_ROLE_KEY hoặc quyền bucket chat-media."
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "chat-media Supabase Storage upload threw an exception.");
            return StatusCode(StatusCodes.Status503ServiceUnavailable, new
            {
                success = false,
                errorCode = "STORAGE_UPLOAD_FAILED",
                message = "Không thể kết nối kho lưu trữ ảnh Supabase Storage (chat-media). Vui lòng thử lại sau."
            });
        }
    }

    /// <summary>Phục vụ ảnh chat fallback với đầy đủ header CORS/CORP cho Flutter Web CanvasKit.</summary>
    [AllowAnonymous]
    [HttpGet("api/chat/media/{userFolder}/{fileName}")]
    public IActionResult GetLocalChatImage(string userFolder, string fileName)
    {
        if (string.IsNullOrWhiteSpace(userFolder) || string.IsNullOrWhiteSpace(fileName)
            || userFolder.Contains("..") || fileName.Contains("..")
            || userFolder.Contains('/') || userFolder.Contains('\\')
            || fileName.Contains('/') || fileName.Contains('\\'))
        {
            return BadRequest();
        }

        var fullPath = Path.Combine(Directory.GetCurrentDirectory(), "wwwroot", "uploads", "chat-media", userFolder, fileName);
        if (!System.IO.File.Exists(fullPath))
            return NotFound();

        var ext = Path.GetExtension(fileName).ToLowerInvariant();
        var contentType = ext switch
        {
            ".png" => "image/png",
            ".webp" => "image/webp",
            ".gif" => "image/gif",
            _ => "image/jpeg"
        };

        Response.Headers["Access-Control-Allow-Origin"] = "*";
        Response.Headers["Cross-Origin-Resource-Policy"] = "cross-origin";
        Response.Headers["Cache-Control"] = "public, max-age=31536000";
        return PhysicalFile(fullPath, contentType);
    }

    [HttpPost("api/chat/rooms/{roomId:long}/call")]
    public async Task<IActionResult> StartRoomCall(long roomId, [FromBody] StartRoomCallRequest? req, CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        // Kiểm tra lệnh phạt Spam phạm vi call / all
        var penalty = await _penalties.GetActivePenaltyAsync(uid.Value, "call", ct);
        if (penalty != null)
        {
            return StatusCode(StatusCodes.Status403Forbidden, new
            {
                success = false,
                errorCode = "USER_PENALIZED",
                message = _penalties.FormatBlockedMessage(penalty, "call"),
                penalty
            });
        }

        var room = await _db.ChatRooms.Include(r => r.Members).FirstOrDefaultAsync(r => r.Id == roomId, ct);
        if (room == null || !room.Members.Any(m => m.UserId == uid.Value))
            return NotFound(new { success = false, message = "Không tìm thấy phòng chat." });

        if (room.RoomType == "direct")
        {
            var peer = room.Members.FirstOrDefault(m => m.UserId != uid.Value);
            if (peer != null)
            {
                var pair = await FindPairAsync(uid.Value, peer.UserId, ct);
                if (pair != null && pair.Status == "blocked")
                    return StatusCode(StatusCodes.Status403Forbidden, new { success = false, message = "Không thể gọi vì đang có trạng thái chặn." });
            }
        }

        var isVideo = req?.IsVideo ?? true;
        var sender = await _db.NguoiDungs.AsNoTracking()
            .Where(u => u.MaNguoiDung == uid.Value)
            .Select(u => u.HoTen)
            .FirstOrDefaultAsync(ct) ?? "Cư dân";

        var callCode = $"CHATCALL-{roomId}-{DateTime.UtcNow:HHmmss}";
        var now = DateTime.UtcNow;
        var callMsg = new ChatMessage
        {
            RoomId = roomId,
            SenderId = uid.Value,
            MessageType = "call",
            Content = isVideo
                ? $"{sender} đã bắt đầu cuộc gọi Video ({callCode})"
                : $"{sender} đã bắt đầu cuộc gọi Thoại ({callCode})",
            CreatedAt = now
        };
        _db.ChatMessages.Add(callMsg);
        room.UpdatedAt = now;
        await _db.SaveChangesAsync(ct);

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("ChatCallStarted", new
                {
                    roomId,
                    callCode,
                    isVideo,
                    callerUserId = uid.Value,
                    callerName = sender,
                    roomName = room.Name ?? sender
                }, ct);
                await _hubContext.Clients.All.SendAsync("ChatMessageCreated", new { roomId, messageId = callMsg.Id, senderId = uid.Value }, ct);
            }
            catch
            {
                // Bỏ qua lỗi broadcast tạm thời
            }
        }

        return Ok(new
        {
            success = true,
            data = new
            {
                roomId,
                callCode,
                isVideo,
                messageId = callMsg.Id,
                content = callMsg.Content
            }
        });
    }
}

/// <summary>
/// Theo dõi trạng thái online nhẹ (in-memory) dựa trên nhịp request đã xác thực của Social/Chat API.
/// Người dùng được coi là online nếu có request trong 60 giây gần nhất.
/// </summary>
public static class SocialPresenceTracker
{
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<int, DateTime> _lastSeen = new();
    public static readonly TimeSpan OnlineWindow = TimeSpan.FromSeconds(60);

    public static void Touch(int userId) => _lastSeen[userId] = DateTime.UtcNow;

    public static bool IsOnline(int userId) =>
        _lastSeen.TryGetValue(userId, out var seen) && DateTime.UtcNow - seen <= OnlineWindow;

    public static void Reset() => _lastSeen.Clear();
}

public sealed class FriendTargetRequest
{
    public int TargetUserId { get; set; }
}

public sealed class CreateGroupRoomRequest
{
    public string Name { get; set; } = string.Empty;
    public List<int>? MemberIds { get; set; }
}

public sealed class UpdateGroupRoomRequest
{
    public string? Name { get; set; }
    public string? AvatarUrl { get; set; }
}

public sealed class AddGroupMembersRequest
{
    public List<int>? UserIds { get; set; }
}

public sealed class SendChatMessageRequest
{
    public string? MessageType { get; set; } = "text";
    public string? Content { get; set; }
    public string? MediaUrl { get; set; }
    public List<int>? MentionedUserIds { get; set; }
    public bool MentionAll { get; set; }
}

public sealed class UploadChatImageRequest
{
    public string? Base64Data { get; set; }
    public string? FileName { get; set; }
    public string? ContentType { get; set; }
}

public sealed class StartRoomCallRequest
{
    public bool IsVideo { get; set; } = true;
}

public sealed class ToggleReactionRequest
{
    public string? Emoji { get; set; }
}
