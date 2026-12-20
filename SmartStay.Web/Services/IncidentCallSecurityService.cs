using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using SmartStay.Web.Data;
using SmartStay.Web.Dtos;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;

namespace SmartStay.Web.Services;

public class IncidentCallSecurityOptions
{
    public const string SectionName = "IncidentCallSecurity";

    public int IncidentCreateWindowMinutes { get; set; } = 10;
    public int MaxIncidentsPerWindow { get; set; } = 5;
    public int IncidentCreateCooldownSeconds { get; set; } = 20;

    public int CallWindowMinutes { get; set; } = 10;
    public int MaxCallsPerWindow { get; set; } = 3;
    public int CallCooldownSeconds { get; set; } = 60;

    public int ViolationThresholdToAutoBlock { get; set; } = 3;
    public int AutoBlockMinutes { get; set; } = 30;
    public int RingingTimeoutSeconds { get; set; } = 90;
    public int SignalRateWindowSeconds { get; set; } = 10;
    public int MaxSignalsPerWindow { get; set; } = 40;

    public string ChannelTokenSecret { get; set; } = string.Empty;
}

public class UserScopeContext
{
    public int UserId { get; set; }
    public string Username { get; set; } = string.Empty;
    public string FullName { get; set; } = string.Empty;
    public string Role { get; set; } = "CuDan"; // Admin | QuanLy | KyThuat | CuDan
    public bool IsAdmin => Role == "Admin";
    public bool IsStaff => Role is "Admin" or "QuanLy" or "KyThuat";
    public int? ManagedBuildingId { get; set; } // null = toàn hệ thống (Admin hoặc trực ban tổng)
    public int? ActiveCuDanId { get; set; }
    public int? ActiveRoomId { get; set; }
    public int? ActiveBuildingId { get; set; }
    public string? ActiveRoomCode { get; set; }
}

public interface IIncidentCallSecurityService
{
    Task<UserScopeContext?> ResolveUserContextAsync(ClaimsPrincipal principal, CancellationToken ct = default);
    Task<ServiceOperationResult<IncidentSummaryDto>> CreateIncidentAsync(UserScopeContext user, CreateIncidentRequestDto req, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<List<IncidentSummaryDto>>> GetIncidentsAsync(UserScopeContext user, string? statusFilter, string? severityFilter, CancellationToken ct = default);
    Task<ServiceOperationResult<object>> GetIncidentDetailAsync(UserScopeContext user, int incidentId, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<IncidentSummaryDto>> UpdateIncidentStatusAsync(UserScopeContext user, int incidentId, UpdateIncidentStatusRequestDto req, string? ipAddress, CancellationToken ct = default);

    Task<ServiceOperationResult<CallSessionDto>> InitiateCallAsync(UserScopeContext user, InitiateCallRequestDto req, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<CallSessionDto>> AcceptCallAsync(UserScopeContext user, string sessionId, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<CallSessionDto>> RejectCallAsync(UserScopeContext user, string sessionId, CallDecisionRequestDto? req, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<CallSessionDto>> EndCallAsync(UserScopeContext user, string sessionId, CallDecisionRequestDto? req, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<List<CallSessionDto>>> GetActiveCallsAsync(UserScopeContext user, CancellationToken ct = default);
    Task<ServiceOperationResult<List<CallHistoryItemDto>>> GetCallHistoryAsync(UserScopeContext user, string? contextType, string? contextId, CancellationToken ct = default);
    Task<ServiceOperationResult<object>> GetMyCallStatusAsync(UserScopeContext user, CancellationToken ct = default);

    Task<ServiceOperationResult<object>> ManageUserCallRestrictionAsync(UserScopeContext actor, int targetUserId, ManageCallRestrictionRequestDto req, string? ipAddress, CancellationToken ct = default);
    Task<ServiceOperationResult<object>> GetRestrictionsAsync(UserScopeContext actor, bool onlyFlagged, CancellationToken ct = default);
    Task<ServiceOperationResult<object>> GetAuditLogsAsync(UserScopeContext actor, int take, string? actionFilter, CancellationToken ct = default);

    Task<bool> ValidateHubSessionAccessAsync(int userId, string sessionId, string channelToken, CancellationToken ct = default);
    Task<bool> TryAcquireSignalPermitAsync(int userId, CancellationToken ct = default);
    Task<ServiceOperationResult<object>> RelaySecureCallSignalAsync(UserScopeContext user, string sessionId, string channelToken, string signalType, object? payload, string? excludeConnectionId, string? ipAddress, CancellationToken ct = default);
    Task RecordAuditAsync(int? userId, string action, string entityType, string? entityId, object? oldVal, object? newVal, string? ipAddress, CancellationToken ct = default);
}

public class IncidentCallSecurityService : IIncidentCallSecurityService
{
    private static readonly ConcurrentDictionary<string, SemaphoreSlim> _locks = new(StringComparer.Ordinal);

    private readonly SmartStayDbContext _db;
    private readonly IHubContext<SmartStayHub> _hubContext;
    private readonly IncidentCallSecurityOptions _options;
    private readonly IConfiguration _config;
    private readonly ILogger<IncidentCallSecurityService> _logger;
    private readonly ISpamPenaltyService _spamPenalties;

    private bool IsOwnedIncidentMediaUrl(string? rawUrl, int userId)
    {
        if (!Uri.TryCreate(rawUrl, UriKind.Absolute, out var mediaUri)
            || !string.Equals(mediaUri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)
            || !string.IsNullOrEmpty(mediaUri.Query)
            || !string.IsNullOrEmpty(mediaUri.Fragment)) return false;

        var configuredBase = (_config["Supabase:Url"]
            ?? Environment.GetEnvironmentVariable("SUPABASE_URL")
            ?? "https://odasdzyuriucofavonjl.supabase.co").TrimEnd('/');
        if (!Uri.TryCreate(configuredBase, UriKind.Absolute, out var storageUri)
            || !string.Equals(mediaUri.Host, storageUri.Host, StringComparison.OrdinalIgnoreCase)
            || mediaUri.Port != storageUri.Port) return false;

        var requiredPath = $"/storage/v1/object/public/smartstay-media/incident-media/{userId}/";
        return mediaUri.AbsolutePath.StartsWith(requiredPath, StringComparison.Ordinal);
    }

    public IncidentCallSecurityService(
        SmartStayDbContext db,
        IHubContext<SmartStayHub> hubContext,
        IOptions<IncidentCallSecurityOptions> options,
        IConfiguration config,
        ILogger<IncidentCallSecurityService> logger,
        ISpamPenaltyService? spamPenalties = null)
    {
        _db = db;
        _hubContext = hubContext;
        _options = options.Value;
        _config = config;
        _logger = logger;
        _spamPenalties = spamPenalties ?? new SpamPenaltyService(db);
    }

    private static SemaphoreSlim GetLock(string key) => _locks.GetOrAdd(key, _ => new SemaphoreSlim(1, 1));

    private static string Truncate(string? value, int maxLen)
    {
        if (string.IsNullOrEmpty(value)) return string.Empty;
        return value.Length <= maxLen ? value : value[..maxLen];
    }

    private string ResolveHmacSecret()
    {
        if (!string.IsNullOrWhiteSpace(_options.ChannelTokenSecret))
            return _options.ChannelTokenSecret;

        var jwtKey = _config["Jwt:Key"] ?? Environment.GetEnvironmentVariable("JWT_KEY");
        if (!string.IsNullOrWhiteSpace(jwtKey))
            return jwtKey;

        throw new InvalidOperationException("IncidentCallSecurity:ChannelTokenSecret or a configured JWT signing key is required.");
    }

    private (string Token, string GroupHash) GenerateSecureChannelTokens(string sessionId, int initiatorUserId, int buildingId)
    {
        Span<byte> nonce = stackalloc byte[16];
        RandomNumberGenerator.Fill(nonce);
        var nonceHex = Convert.ToHexString(nonce).ToLowerInvariant();
        var payload = $"{sessionId}:{initiatorUserId}:{buildingId}:{nonceHex}";
        var keyBytes = Encoding.UTF8.GetBytes(ResolveHmacSecret());
        using var hmac = new HMACSHA256(keyBytes);
        var sig = hmac.ComputeHash(Encoding.UTF8.GetBytes(payload));
        var token = $"{nonceHex}.{Convert.ToHexString(sig).ToLowerInvariant()[..32]}";

        var groupDigest = SHA256.HashData(Encoding.UTF8.GetBytes($"{sessionId}:{token}"));
        var groupHash = Convert.ToHexString(groupDigest).ToLowerInvariant()[..24];
        return (token, groupHash);
    }

    public async Task<UserScopeContext?> ResolveUserContextAsync(ClaimsPrincipal principal, CancellationToken ct = default)
    {
        if (principal.Identity?.IsAuthenticated != true)
            return null;

        var rawId = principal.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (!int.TryParse(rawId, out var userId) || userId <= 0)
            return null;

        var user = await _db.NguoiDungs
            .AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == userId && u.DangHoatDong, ct);

        if (user == null)
            return null;

        var normRole = CallSignalingEngine.NormalizeRole(user.MaVaiTroNavigation?.TenVaiTro);
        var restriction = await _db.TrangThaiHanCheCuocGois
            .AsNoTracking()
            .FirstOrDefaultAsync(r => r.MaNguoiDung == userId, ct);

        int? resolvedManagedBuildingId = normRole == "Admin" ? null : restriction?.MaToaNhaQuanLy;
        if (normRole is "QuanLy" or "KyThuat" && !resolvedManagedBuildingId.HasValue)
        {
            // Nếu hệ thống chỉ có 1 tòa nhà và tài khoản trực ban chưa được gán thủ công, tự động gắn phạm vi tòa nhà duy nhất đó để tránh lỗi 403.
            // Nếu có nhiều tòa nhà, giữ nguyên yêu cầu gán phạm vi tường minh để bảo vệ cách ly đa tòa nhà.
            var buildingIds = await _db.ToaNhas.AsNoTracking()
                .OrderBy(t => t.MaToaNha)
                .Select(t => t.MaToaNha)
                .Take(2)
                .ToListAsync(ct);
            if (buildingIds.Count == 1)
            {
                resolvedManagedBuildingId = buildingIds[0];
            }
        }

        var ctx = new UserScopeContext
        {
            UserId = user.MaNguoiDung,
            Username = user.TenDangNhap,
            FullName = user.HoTen,
            Role = normRole,
            ManagedBuildingId = resolvedManagedBuildingId
        };

        var cuDan = await _db.CuDans.AsNoTracking().FirstOrDefaultAsync(c => c.MaNguoiDung == userId, ct);
        if (cuDan != null)
        {
            ctx.ActiveCuDanId = cuDan.MaCuDan;
            var activeResidence = await (
                from cdhd in _db.CuDanHopDongs.AsNoTracking()
                join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                where cdhd.MaCuDan == cuDan.MaCuDan
                      && cdhd.NgayChuyenRa == null
                      && hd.TrangThai == "Đang hiệu lực"
                orderby hd.MaHopDong descending
                select new { p.MaPhong, p.MaToaNha, p.KyHieuPhong }
            ).FirstOrDefaultAsync(ct);

            if (activeResidence != null)
            {
                ctx.ActiveRoomId = activeResidence.MaPhong;
                ctx.ActiveBuildingId = activeResidence.MaToaNha;
                ctx.ActiveRoomCode = activeResidence.KyHieuPhong;
            }
        }

        return ctx;
    }

    public async Task RecordAuditAsync(
        int? userId,
        string action,
        string entityType,
        string? entityId,
        object? oldVal,
        object? newVal,
        string? ipAddress,
        CancellationToken ct = default)
    {
        try
        {
            var entry = new NhatKyKiemToan
            {
                MaNguoiDung = userId,
                HanhDong = Truncate(action, 50),
                TenDoiTuong = Truncate(entityType, 100),
                MaDoiTuong = entityId != null ? Truncate(entityId, 50) : null,
                GiaTriCu = oldVal != null ? JsonSerializer.Serialize(oldVal) : null,
                GiaTriMoi = newVal != null ? JsonSerializer.Serialize(newVal) : null,
                DiaChiIp = ipAddress != null ? Truncate(ipAddress, 45) : null,
                ThoiDiemTao = DateTime.UtcNow
            };
            _db.NhatKyKiemToans.Add(entry);
            await _db.SaveChangesAsync(ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không thể ghi NhatKyKiemToan cho hành động {Action}", action);
        }
    }

    private bool HasBuildingScopeAccess(UserScopeContext user, int buildingId)
    {
        if (user.IsAdmin) return true;
        if (user.Role is "QuanLy" or "KyThuat")
        {
            // A missing assignment is not a global staff grant. Only Admin is global.
            return user.ManagedBuildingId == buildingId;
        }
        return user.ActiveBuildingId.HasValue && user.ActiveBuildingId.Value == buildingId;
    }

    private async Task<bool> CanAccessIncidentAsync(UserScopeContext user, PhieuSuCo phieu, int buildingId)
    {
        if (user.IsAdmin) return true;
        if (user.Role is "QuanLy" or "KyThuat")
        {
            return user.ManagedBuildingId == buildingId;
        }

        // Cư dân chỉ được truy cập sự cố thuộc đúng phòng đang thuê hợp lệ (khóa chặt theo MaPhong từ JWT/DB,
        // tránh lộ phiếu bảo trì phòng khác như P.306/C.306 khi MaCuDan seed fallback)
        if (!user.ActiveRoomId.HasValue)
            return await Task.FromResult(false);

        return await Task.FromResult(phieu.MaPhong == user.ActiveRoomId.Value);
    }

    private async Task EnsureSecurityProfileExistsAsync(PhieuSuCo phieu, int buildingId, CancellationToken ct)
    {
        var exists = await _db.HoSoSuCoBaoMats.AnyAsync(h => h.MaPhieuSuCo == phieu.MaPhieuSuCo, ct);
        if (exists) return;

        _db.HoSoSuCoBaoMats.Add(new HoSoSuCoBaoMat
        {
            MaPhieuSuCo = phieu.MaPhieuSuCo,
            MaToaNha = buildingId,
            MucDoNghiemTrong = IncidentSeverity.Normalize(phieu.UuTien),
            TrangThaiChuan = IncidentStatus.Normalize(phieu.TrangThai),
            LaBaoGia = false,
            CapNhatLuc = DateTime.UtcNow
        });
        await _db.SaveChangesAsync(ct);
    }

    public async Task<ServiceOperationResult<IncidentSummaryDto>> CreateIncidentAsync(
        UserScopeContext user,
        CreateIncidentRequestDto req,
        string? ipAddress,
        CancellationToken ct = default)
    {
        if ((!string.IsNullOrWhiteSpace(req.ImageUrl) && !IsOwnedIncidentMediaUrl(req.ImageUrl, user.UserId))
            || (!string.IsNullOrWhiteSpace(req.VideoUrl) && !IsOwnedIncidentMediaUrl(req.VideoUrl, user.UserId)))
        {
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied,
                "PhieuSuCo", null, null, new { reason = "IncidentMediaUrlRejected" }, ipAddress, ct);
            return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "INVALID_INCIDENT_MEDIA",
                "Tệp đính kèm phải được tải lên kho lưu trữ sự cố bằng chính tài khoản đang đăng nhập.");
        }

        var userLock = GetLock($"incident-create:{user.UserId}");
        await userLock.WaitAsync(ct);
        try
        {
            var now = DateTime.UtcNow;
            var severity = IncidentSeverity.Normalize(req.Severity);

            // 1. Xác định & kiểm tra phạm vi phòng/tòa nhà (Anti-IDOR)
            Phong? targetRoom = null;
            int targetResidentId;

            if (!user.IsStaff)
            {
                if (!user.ActiveCuDanId.HasValue || !user.ActiveRoomId.HasValue || !user.ActiveBuildingId.HasValue)
                {
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied, "PhieuSuCo", null,
                        null, new { reason = "NoActiveContract", req.RoomId, req.BuildingId }, ipAddress, ct);
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(
                        403,
                        "NO_ACTIVE_CONTRACT",
                        "Tài khoản cư dân chưa có hợp đồng lưu trú đang hiệu lực để báo cáo sự cố.");
                }

                if ((req.RoomId.HasValue && req.RoomId.Value != user.ActiveRoomId.Value) ||
                    (req.BuildingId.HasValue && req.BuildingId.Value != user.ActiveBuildingId.Value))
                {
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied, "PhieuSuCo", null,
                        null, new { reason = "ScopeMismatch", req.RoomId, req.BuildingId, expectedRoom = user.ActiveRoomId, expectedBuilding = user.ActiveBuildingId }, ipAddress, ct);
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(
                        403,
                        "SCOPE_FORBIDDEN",
                        "Bạn không có quyền báo cáo sự cố cho phòng hoặc tòa nhà khác phạm vi cư trú.");
                }

                targetRoom = await _db.Phongs.Include(p => p.MaToaNhaNavigation)
                    .FirstOrDefaultAsync(p => p.MaPhong == user.ActiveRoomId.Value, ct);
                targetResidentId = user.ActiveCuDanId.Value;
            }
            else
            {
                if (req.RoomId.HasValue)
                {
                    targetRoom = await _db.Phongs.Include(p => p.MaToaNhaNavigation)
                        .FirstOrDefaultAsync(p => p.MaPhong == req.RoomId.Value, ct);
                }
                else if (req.BuildingId.HasValue)
                {
                    targetRoom = await _db.Phongs.Include(p => p.MaToaNhaNavigation)
                        .Where(p => p.MaToaNha == req.BuildingId.Value)
                        .OrderBy(p => p.MaPhong)
                        .FirstOrDefaultAsync(ct);
                }
                else
                {
                    targetRoom = await _db.Phongs.Include(p => p.MaToaNhaNavigation)
                        .OrderBy(p => p.MaPhong)
                        .FirstOrDefaultAsync(ct);
                }

                if (targetRoom == null)
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "INVALID_ROOM", "Không tìm thấy phòng hợp lệ trong phạm vi yêu cầu.");

                if (!HasBuildingScopeAccess(user, targetRoom.MaToaNha))
                {
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied, "PhieuSuCo", null,
                        null, new { reason = "StaffBuildingMismatch", targetBuilding = targetRoom.MaToaNha, managedBuilding = user.ManagedBuildingId }, ipAddress, ct);
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(403, "SCOPE_FORBIDDEN", "Bạn không thuộc phạm vi quản lý tòa nhà này.");
                }

                var roomResident = await (
                    from cdhd in _db.CuDanHopDongs.AsNoTracking()
                    join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                    where hd.MaPhong == targetRoom.MaPhong && hd.TrangThai == "Đang hiệu lực" && cdhd.NgayChuyenRa == null
                    select cdhd.MaCuDan
                ).FirstOrDefaultAsync(ct);

                if (roomResident == 0)
                {
                    roomResident = await _db.CuDans.Select(c => c.MaCuDan).FirstOrDefaultAsync(ct);
                }
                if (roomResident == 0)
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "NO_RESIDENT_REF", "Chưa có dữ liệu cư dân để gắn phiếu sự cố.");

                targetResidentId = roomResident;
            }

            if (targetRoom == null)
                return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "INVALID_ROOM", "Không xác định được phòng thuộc sự cố.");

            // 2. Kiểm tra Rate Limit & Cooldown tạo sự cố (cho cư dân)
            if (!user.IsStaff)
            {
                var windowStart = now.AddMinutes(-Math.Max(1, _options.IncidentCreateWindowMinutes));
                var recentAudits = await _db.NhatKyKiemToans
                    .AsNoTracking()
                    .Where(a => a.MaNguoiDung == user.UserId
                                && a.HanhDong == IncidentCallAuditActions.IncidentCreated
                                && a.ThoiDiemTao >= windowStart)
                    .OrderByDescending(a => a.ThoiDiemTao)
                    .Select(a => a.ThoiDiemTao)
                    .ToListAsync(ct);

                if (recentAudits.Count > 0)
                {
                    var secondsSinceLast = (now - recentAudits[0]).TotalSeconds;
                    if (secondsSinceLast < _options.IncidentCreateCooldownSeconds)
                    {
                        var retryAfter = Math.Max(1, (int)Math.Ceiling(_options.IncidentCreateCooldownSeconds - secondsSinceLast));
                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentCreateRateLimited, "PhieuSuCo", null,
                            null, new { reason = "Cooldown", retryAfter }, ipAddress, ct);
                        return ServiceOperationResult<IncidentSummaryDto>.Fail(
                            429,
                            "INCIDENT_COOLDOWN",
                            $"Vui lòng chờ {retryAfter} giây trước khi gửi báo cáo sự cố mới.",
                            retryAfterSeconds: retryAfter);
                    }
                }

                if (recentAudits.Count >= _options.MaxIncidentsPerWindow)
                {
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentCreateRateLimited, "PhieuSuCo", null,
                        null, new { reason = "WindowRateLimit", count = recentAudits.Count }, ipAddress, ct);
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(
                        429,
                        "INCIDENT_RATE_LIMIT",
                        $"Bạn đã gửi tối đa {_options.MaxIncidentsPerWindow} báo cáo sự cố trong {_options.IncidentCreateWindowMinutes} phút. Vui lòng thử lại sau.",
                        retryAfterSeconds: _options.IncidentCreateWindowMinutes * 60);
                }
            }

            // 3. Danh mục sự cố
            int categoryId;
            string categoryName;
            if (req.CategoryId.HasValue && req.CategoryId.Value > 0)
            {
                var cat = await _db.DanhMucSuCos.FirstOrDefaultAsync(c => c.MaDanhMuc == req.CategoryId.Value, ct);
                if (cat == null)
                    return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "INVALID_CATEGORY", "Danh mục sự cố không tồn tại.");
                categoryId = cat.MaDanhMuc;
                categoryName = cat.TenDanhMuc;
            }
            else
            {
                var cat = await _db.DanhMucSuCos.OrderBy(c => c.MaDanhMuc).FirstOrDefaultAsync(ct);
                if (cat == null)
                {
                    cat = new DanhMucSuCo { TenDanhMuc = "Bảo trì chung" };
                    _db.DanhMucSuCos.Add(cat);
                    await _db.SaveChangesAsync(ct);
                }
                categoryId = cat.MaDanhMuc;
                categoryName = cat.TenDanhMuc;
            }

            // 4. Tạo PhieuSuCo + HoSoSuCoBaoMat + LichSuSuCo
            var codeSuffix = Convert.ToHexString(RandomNumberGenerator.GetBytes(3));
            var ticketCode = Truncate($"SC-{now:yyMMdd}-{codeSuffix}", 20);
            var phieu = new PhieuSuCo
            {
                SoPhieuSuCo = ticketCode,
                MaPhong = targetRoom.MaPhong,
                MaCuDan = targetResidentId,
                MaDanhMuc = categoryId,
                TieuDe = Truncate(req.Title.Trim(), 150),
                MoTa = Truncate(req.Description.Trim(), 1000),
                UuTien = IncidentSeverity.ToLegacyPriority(severity),
                TrangThai = IncidentStatus.ToLegacyStatus(IncidentStatus.Open),
                ThoiDiemTao = now
            };

            _db.PhieuSuCos.Add(phieu);
            await _db.SaveChangesAsync(ct);

            var profile = new HoSoSuCoBaoMat
            {
                MaPhieuSuCo = phieu.MaPhieuSuCo,
                MaToaNha = targetRoom.MaToaNha,
                MucDoNghiemTrong = severity,
                TrangThaiChuan = IncidentStatus.Open,
                LaBaoGia = false,
                CapNhatLuc = now
            };
            _db.HoSoSuCoBaoMats.Add(profile);

            _db.LichSuSuCos.Add(new LichSuSuCo
            {
                MaPhieuSuCo = phieu.MaPhieuSuCo,
                TrangThaiCu = null,
                TrangThaiMoi = phieu.TrangThai,
                NguoiThayDoi = user.UserId,
                ThoiDiemThayDoi = now,
                GhiChu = $"Tạo sự cố [{severity}] tại {targetRoom.KyHieuPhong}"
            });

            if (!string.IsNullOrWhiteSpace(req.ImageUrl))
            {
                _db.HinhAnhSuCos.Add(new HinhAnhSuCo
                {
                    MaPhieuSuCo = phieu.MaPhieuSuCo,
                    DuongDanTep = req.ImageUrl.Trim(),
                    LoaiTep = "Image",
                    LoaiHinhAnh = "TruocSuaChua",
                    NguoiTaiLen = user.UserId,
                    ThoiDiemTaiLen = now
                });
            }
            if (!string.IsNullOrWhiteSpace(req.VideoUrl))
            {
                _db.HinhAnhSuCos.Add(new HinhAnhSuCo
                {
                    MaPhieuSuCo = phieu.MaPhieuSuCo,
                    DuongDanTep = req.VideoUrl.Trim(),
                    LoaiTep = "Video",
                    LoaiHinhAnh = "TruocSuaChua",
                    NguoiTaiLen = user.UserId,
                    ThoiDiemTaiLen = now
                });
            }

            await _db.SaveChangesAsync(ct);

            var summary = new IncidentSummaryDto
            {
                IncidentId = phieu.MaPhieuSuCo,
                TicketCode = phieu.SoPhieuSuCo,
                BuildingId = targetRoom.MaToaNha,
                BuildingName = targetRoom.MaToaNhaNavigation?.TenToaNha ?? $"Tòa nhà #{targetRoom.MaToaNha}",
                RoomId = targetRoom.MaPhong,
                RoomCode = targetRoom.KyHieuPhong,
                ResidentId = phieu.MaCuDan,
                ReporterUserId = user.UserId,
                ReporterName = user.FullName,
                CategoryName = categoryName,
                Title = phieu.TieuDe,
                Description = phieu.MoTa ?? string.Empty,
                Severity = severity,
                Status = IncidentStatus.Open,
                LegacyStatus = phieu.TrangThai,
                CreatedAtUtc = phieu.ThoiDiemTao
            };

            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentCreated, "PhieuSuCo",
                phieu.MaPhieuSuCo.ToString(), null,
                new { phieu.SoPhieuSuCo, BuildingId = targetRoom.MaToaNha, RoomId = targetRoom.MaPhong, Severity = severity },
                ipAddress, ct);

            // Chỉ gửi thông báo sự cố mới đến nhân sự có quyền trong phạm vi tòa nhà + Admin tổng
            await NotifyBuildingDutyAsync(targetRoom.MaToaNha, "IncidentCreated", summary, ct);

            return ServiceOperationResult<IncidentSummaryDto>.Ok(summary, "Đã tạo báo cáo sự cố thành công.", 201);
        }
        finally
        {
            userLock.Release();
        }
    }

    public async Task<ServiceOperationResult<List<IncidentSummaryDto>>> GetIncidentsAsync(
        UserScopeContext user,
        string? statusFilter,
        string? severityFilter,
        CancellationToken ct = default)
    {
        var query = from ps in _db.PhieuSuCos.AsNoTracking()
                    join p in _db.Phongs.AsNoTracking() on ps.MaPhong equals p.MaPhong
                    join tn in _db.ToaNhas.AsNoTracking() on p.MaToaNha equals tn.MaToaNha
                    join dm in _db.DanhMucSuCos.AsNoTracking() on ps.MaDanhMuc equals dm.MaDanhMuc
                    join cd in _db.CuDans.AsNoTracking() on ps.MaCuDan equals cd.MaCuDan
                    join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                    join hs in _db.HoSoSuCoBaoMats.AsNoTracking() on ps.MaPhieuSuCo equals hs.MaPhieuSuCo into hsGrp
                    from hs in hsGrp.DefaultIfEmpty()
                    select new
                    {
                        ps,
                        p,
                        tn,
                        dm,
                        cd,
                        nd,
                        hs
                    };

        if (!user.IsStaff)
        {
            if (!user.ActiveRoomId.HasValue || string.IsNullOrWhiteSpace(user.ActiveRoomCode))
            {
                return ServiceOperationResult<List<IncidentSummaryDto>>.Fail(
                    403,
                    "NO_ACTIVE_ROOM",
                    "Tính năng Báo hỏng hóc & Sự cố chỉ dành cho cư dân đã có phòng lưu trú hợp lệ.");
            }
            var roomId = user.ActiveRoomId.Value;
            query = query.Where(x => x.ps.MaPhong == roomId);
        }
        else if (!user.IsAdmin)
        {
            var bId = user.ManagedBuildingId;
            query = bId.HasValue
                ? query.Where(x => x.p.MaToaNha == bId.Value)
                : query.Where(_ => false);
        }

        var rows = await query.OrderByDescending(x => x.ps.ThoiDiemTao).Take(100).ToListAsync(ct);

        var incidentIds = rows.Select(x => x.ps.MaPhieuSuCo).ToList();
        var mediaRows = await _db.HinhAnhSuCos.AsNoTracking()
            .Where(m => incidentIds.Contains(m.MaPhieuSuCo))
            .OrderBy(m => m.ThoiDiemTaiLen)
            .Select(m => new
            {
                IncidentId = m.MaPhieuSuCo,
                Media = new IncidentMediaDto
                {
                    MediaId = m.MaHinhAnh,
                    Url = m.DuongDanTep,
                    MediaType = m.LoaiTep,
                    Category = m.LoaiHinhAnh,
                    UploadedAtUtc = m.ThoiDiemTaiLen
                }
            })
            .ToListAsync(ct);
        var mediaByIncident = mediaRows
            .GroupBy(x => x.IncidentId)
            .ToDictionary(g => g.Key, g => g.Select(x => x.Media).ToList());
        var assignedTechnicianIds = rows
            .Where(x => x.ps.NguoiDuocGiao.HasValue)
            .Select(x => x.ps.NguoiDuocGiao!.Value)
            .Distinct()
            .ToList();
        var assignedTechnicianNames = await _db.NguoiDungs.AsNoTracking()
            .Where(x => assignedTechnicianIds.Contains(x.MaNguoiDung))
            .ToDictionaryAsync(x => x.MaNguoiDung, x => x.HoTen, ct);

        var activeCalls = await _db.PhienGoiSuCos
            .AsNoTracking()
            .Where(c => c.MaPhieuSuCo.HasValue && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected))
            .Select(c => new { IncidentId = c.MaPhieuSuCo!.Value, c.MaPhienGoi })
            .ToListAsync(ct);
        var activeByIncident = activeCalls
            .GroupBy(c => c.IncidentId)
            .ToDictionary(g => g.Key, g => g.First().MaPhienGoi);

        var list = rows.Select(x =>
        {
            var status = x.hs?.TrangThaiChuan ?? IncidentStatus.Normalize(x.ps.TrangThai);
            var severity = x.hs?.MucDoNghiemTrong ?? IncidentSeverity.Normalize(x.ps.UuTien);
            activeByIncident.TryGetValue(x.ps.MaPhieuSuCo, out var activeCallId);

            return new IncidentSummaryDto
            {
                IncidentId = x.ps.MaPhieuSuCo,
                TicketCode = x.ps.SoPhieuSuCo,
                BuildingId = x.p.MaToaNha,
                BuildingName = x.tn.TenToaNha,
                RoomId = x.p.MaPhong,
                RoomCode = x.p.KyHieuPhong,
                ResidentId = x.ps.MaCuDan,
                ReporterUserId = x.nd.MaNguoiDung,
                ReporterName = x.nd.HoTen,
                CategoryName = x.dm.TenDanhMuc,
                Title = x.ps.TieuDe,
                Description = x.ps.MoTa ?? string.Empty,
                Severity = severity,
                Status = status,
                LegacyStatus = x.ps.TrangThai,
                IsFalseAlarm = x.hs?.LaBaoGia ?? false,
                Reason = x.hs?.LyDoDanhDau ?? x.ps.LyDoTuChoi,
                CreatedAtUtc = x.ps.ThoiDiemTao,
                HasActiveCall = !string.IsNullOrEmpty(activeCallId),
                ActiveCallSessionId = activeCallId,
                AssignedTechnicianId = x.ps.NguoiDuocGiao,
                AssignedTechnicianName = x.ps.NguoiDuocGiao.HasValue
                    ? assignedTechnicianNames.GetValueOrDefault(x.ps.NguoiDuocGiao.Value)
                    : null,
                MaterialCost = x.ps.ChiPhiVatTu,
                MediaItems = mediaByIncident.GetValueOrDefault(x.ps.MaPhieuSuCo, new List<IncidentMediaDto>())
            };
        }).ToList();

        if (!string.IsNullOrWhiteSpace(statusFilter))
        {
            var normFilter = IncidentStatus.Normalize(statusFilter);
            list = list.Where(i => string.Equals(i.Status, normFilter, StringComparison.OrdinalIgnoreCase)).ToList();
        }
        if (!string.IsNullOrWhiteSpace(severityFilter))
        {
            var normSev = IncidentSeverity.Normalize(severityFilter);
            list = list.Where(i => string.Equals(i.Severity, normSev, StringComparison.OrdinalIgnoreCase)).ToList();
        }

        return ServiceOperationResult<List<IncidentSummaryDto>>.Ok(list);
    }

    public async Task<ServiceOperationResult<object>> GetIncidentDetailAsync(
        UserScopeContext user,
        int incidentId,
        string? ipAddress,
        CancellationToken ct = default)
    {
        if (!user.IsStaff && (!user.ActiveRoomId.HasValue || string.IsNullOrWhiteSpace(user.ActiveRoomCode)))
        {
            return ServiceOperationResult<object>.Fail(
                403,
                "NO_ACTIVE_ROOM",
                "Tính năng Báo hỏng hóc & Sự cố chỉ dành cho cư dân đã có phòng lưu trú hợp lệ.");
        }

        var row = await (
            from ps in _db.PhieuSuCos.AsNoTracking()
            join p in _db.Phongs.AsNoTracking() on ps.MaPhong equals p.MaPhong
            join tn in _db.ToaNhas.AsNoTracking() on p.MaToaNha equals tn.MaToaNha
            join dm in _db.DanhMucSuCos.AsNoTracking() on ps.MaDanhMuc equals dm.MaDanhMuc
            join cd in _db.CuDans.AsNoTracking() on ps.MaCuDan equals cd.MaCuDan
            join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
            where ps.MaPhieuSuCo == incidentId
            select new { ps, p, tn, dm, cd, nd }
        ).FirstOrDefaultAsync(ct);

        if (row == null)
            return ServiceOperationResult<object>.Fail(404, "INCIDENT_NOT_FOUND", "Không tìm thấy phiếu sự cố.");

        if (!await CanAccessIncidentAsync(user, row.ps, row.p.MaToaNha))
        {
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied, "PhieuSuCo",
                incidentId.ToString(), null, new { reason = "ViewDetailDenied", targetRoom = row.p.MaPhong, targetBuilding = row.p.MaToaNha }, ipAddress, ct);
            return ServiceOperationResult<object>.Fail(403, "FORBIDDEN", "Bạn không có quyền xem sự cố thuộc phạm vi khác.");
        }

        var mediaItems = await _db.HinhAnhSuCos.AsNoTracking()
            .Where(m => m.MaPhieuSuCo == incidentId)
            .OrderBy(m => m.ThoiDiemTaiLen)
            .Select(m => new IncidentMediaDto
            {
                MediaId = m.MaHinhAnh,
                Url = m.DuongDanTep,
                MediaType = m.LoaiTep,
                Category = m.LoaiHinhAnh,
                UploadedAtUtc = m.ThoiDiemTaiLen
            })
            .ToListAsync(ct);

        var hs = await _db.HoSoSuCoBaoMats.AsNoTracking().FirstOrDefaultAsync(h => h.MaPhieuSuCo == incidentId, ct);
        var calls = await _db.PhienGoiSuCos.AsNoTracking()
            .Include(c => c.MaNguoiKhoiTaoNavigation)
            .Include(c => c.MaNguoiTiepNhanNavigation)
            .Where(c => c.MaPhieuSuCo == incidentId)
            .OrderByDescending(c => c.KhoiTaoLuc)
            .Select(c => new CallSessionDto
            {
                SessionId = c.MaPhienGoi,
                IncidentId = c.MaPhieuSuCo,
                TicketCode = row.ps.SoPhieuSuCo,
                BuildingId = c.MaToaNha,
                RoomId = c.MaPhong,
                RoomCode = row.p.KyHieuPhong,
                InitiatorUserId = c.MaNguoiKhoiTao,
                InitiatorName = c.MaNguoiKhoiTaoNavigation.HoTen,
                ReceiverUserId = c.MaNguoiTiepNhan,
                ReceiverName = c.MaNguoiTiepNhanNavigation != null ? c.MaNguoiTiepNhanNavigation.HoTen : null,
                TargetRole = c.VaiTroMucTieu,
                CallMode = c.LoaiCuocGoi,
                Status = c.TrangThai,
                InitiatedAtUtc = c.KhoiTaoLuc,
                ConnectedAtUtc = c.KetNoiLuc,
                EndedAtUtc = c.KetThucLuc,
                DurationSeconds = c.ThoiLuongGiay,
                EndReason = c.LyDoKetThuc
            })
            .ToListAsync(ct);

        var detail = new
        {
            incident = new IncidentSummaryDto
            {
                IncidentId = row.ps.MaPhieuSuCo,
                TicketCode = row.ps.SoPhieuSuCo,
                BuildingId = row.p.MaToaNha,
                BuildingName = row.tn.TenToaNha,
                RoomId = row.p.MaPhong,
                RoomCode = row.p.KyHieuPhong,
                ResidentId = row.ps.MaCuDan,
                ReporterUserId = row.nd.MaNguoiDung,
                ReporterName = row.nd.HoTen,
                CategoryName = row.dm.TenDanhMuc,
                Title = row.ps.TieuDe,
                Description = row.ps.MoTa ?? string.Empty,
                Severity = hs?.MucDoNghiemTrong ?? IncidentSeverity.Normalize(row.ps.UuTien),
                Status = hs?.TrangThaiChuan ?? IncidentStatus.Normalize(row.ps.TrangThai),
                LegacyStatus = row.ps.TrangThai,
                IsFalseAlarm = hs?.LaBaoGia ?? false,
                Reason = hs?.LyDoDanhDau ?? row.ps.LyDoTuChoi,
                CreatedAtUtc = row.ps.ThoiDiemTao,
                HasActiveCall = calls.Any(c => CallSessionStatus.IsActive(c.Status)),
                ActiveCallSessionId = calls.FirstOrDefault(c => CallSessionStatus.IsActive(c.Status))?.SessionId,
                MediaItems = mediaItems
            },
            mediaItems,
            callSessions = calls
        };

        return ServiceOperationResult<object>.Ok(detail);
    }

    public async Task<ServiceOperationResult<IncidentSummaryDto>> UpdateIncidentStatusAsync(
        UserScopeContext user,
        int incidentId,
        UpdateIncidentStatusRequestDto req,
        string? ipAddress,
        CancellationToken ct = default)
    {
        if (!user.IsStaff)
            return ServiceOperationResult<IncidentSummaryDto>.Fail(403, "FORBIDDEN", "Chỉ Quản lý, Kỹ thuật hoặc Admin mới được cập nhật trạng thái sự cố.");

        var phieu = await _db.PhieuSuCos
            .Include(p => p.MaPhongNavigation).ThenInclude(r => r.MaToaNhaNavigation)
            .Include(p => p.MaCuDanNavigation).ThenInclude(c => c.MaNguoiDungNavigation)
            .Include(p => p.MaDanhMucNavigation)
            .FirstOrDefaultAsync(p => p.MaPhieuSuCo == incidentId, ct);

        if (phieu == null)
            return ServiceOperationResult<IncidentSummaryDto>.Fail(404, "INCIDENT_NOT_FOUND", "Không tìm thấy phiếu sự cố.");

        var buildingId = phieu.MaPhongNavigation.MaToaNha;
        if (!HasBuildingScopeAccess(user, buildingId))
        {
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.IncidentIdorDenied, "PhieuSuCo",
                incidentId.ToString(), null, new { reason = "StaffScopeMismatch", buildingId }, ipAddress, ct);
            return ServiceOperationResult<IncidentSummaryDto>.Fail(403, "SCOPE_FORBIDDEN", "Bạn không có quyền xử lý sự cố thuộc tòa nhà này.");
        }

        if (!IncidentStatus.All.Any(s => string.Equals(s, req.Status.Trim(), StringComparison.OrdinalIgnoreCase)) && !req.IsFalseAlarm)
        {
            return ServiceOperationResult<IncidentSummaryDto>.Fail(400, "INVALID_STATUS", "Trạng thái không hợp lệ (Open, InProgress, Resolved, Rejected, Spam).");
        }

        var nextStatus = req.IsFalseAlarm && string.IsNullOrWhiteSpace(req.Status)
            ? IncidentStatus.Spam
            : IncidentStatus.Normalize(req.Status);
        var now = DateTime.UtcNow;

        await EnsureSecurityProfileExistsAsync(phieu, buildingId, ct);
        var profile = await _db.HoSoSuCoBaoMats.FirstAsync(h => h.MaPhieuSuCo == incidentId, ct);
        var oldStatus = profile.TrangThaiChuan;
        var closedCallsToNotify = new List<PhienGoiSuCo>();

        var updateStrategy = _db.Database.CreateExecutionStrategy();
        await updateStrategy.ExecuteAsync(async () =>
        {
            closedCallsToNotify.Clear();
            await using var incidentUpdateTransaction = await _db.Database.BeginTransactionAsync(ct);

            phieu.TrangThai = IncidentStatus.ToLegacyStatus(nextStatus);
            if (req.AssignedTechnicianId.HasValue)
                phieu.NguoiDuocGiao = req.AssignedTechnicianId.Value;
            else if (user.Role == "KyThuat" && !phieu.NguoiDuocGiao.HasValue)
                phieu.NguoiDuocGiao = user.UserId;

            if (req.MaterialCost.HasValue && req.MaterialCost.Value >= 0)
                phieu.ChiPhiVatTu = req.MaterialCost.Value;

            if (nextStatus == IncidentStatus.Resolved)
                phieu.ThoiDiemHoanThanh = now;
            else if (nextStatus is IncidentStatus.Rejected or IncidentStatus.Spam)
                phieu.LyDoTuChoi = Truncate(req.Reason ?? (req.IsFalseAlarm ? "Báo động giả / Spam" : "Từ chối xử lý"), 300);

            profile.TrangThaiChuan = nextStatus;
            profile.LaBaoGia = req.IsFalseAlarm || nextStatus == IncidentStatus.Spam;
            profile.CapNhatLuc = now;
            if (nextStatus == IncidentStatus.Spam || req.IsFalseAlarm)
            {
                profile.DanhDauSpamBoi = user.UserId;
                profile.LyDoDanhDau = Truncate(req.Reason ?? "Đánh dấu Spam / Báo giả bởi quản lý", 300);
                profile.ThoiDiemDanhDau = now;
            }

            _db.LichSuSuCos.Add(new LichSuSuCo
            {
                MaPhieuSuCo = phieu.MaPhieuSuCo,
                TrangThaiCu = IncidentStatus.ToLegacyStatus(oldStatus),
                TrangThaiMoi = phieu.TrangThai,
                NguoiThayDoi = user.UserId,
                ThoiDiemThayDoi = now,
                GhiChu = Truncate(req.Reason ?? $"Cập nhật trạng thái: {oldStatus} -> {nextStatus}", 300)
            });

            // Nếu sự cố bị đánh dấu Spam / Báo giả -> đóng mọi phiên gọi đang mở của sự cố & xử lý tài khoản báo cáo
            if (nextStatus is IncidentStatus.Spam or IncidentStatus.Rejected or IncidentStatus.Resolved)
            {
                var activeCalls = await _db.PhienGoiSuCos
                    .AsNoTracking()
                    .Include(c => c.MaPhongNavigation)
                    .Include(c => c.MaNguoiKhoiTaoNavigation)
                    .Include(c => c.MaNguoiTiepNhanNavigation)
                    .Where(c => c.MaPhieuSuCo == incidentId && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected))
                    .ToListAsync(ct);
                foreach (var call in activeCalls)
                {
                    var closedAt = now;
                    var closedReason = Truncate(req.Reason ?? $"Sự cố chuyển sang trạng thái {nextStatus}", 250);
                    var closedDuration = call.KetNoiLuc.HasValue ? Math.Max(0, (int)(closedAt - call.KetNoiLuc.Value).TotalSeconds) : 0;
                    var changed = await _db.PhienGoiSuCos
                        .Where(c => c.MaPhienGoi == call.MaPhienGoi
                            && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected))
                        .ExecuteUpdateAsync(setters => setters
                            .SetProperty(c => c.TrangThai, CallSessionStatus.TerminatedByMod)
                            .SetProperty(c => c.KetThucLuc, closedAt)
                            .SetProperty(c => c.ThoiLuongGiay, closedDuration)
                            .SetProperty(c => c.LyDoKetThuc, closedReason), ct);
                    if (changed == 0) continue;
                    call.TrangThai = CallSessionStatus.TerminatedByMod;
                    call.KetThucLuc = closedAt;
                    call.ThoiLuongGiay = closedDuration;
                    call.LyDoKetThuc = closedReason;
                    await _db.NguoiDungTrongPhienGoiHoatDongs
                        .Where(x => x.MaPhienGoi == call.MaPhienGoi).ExecuteDeleteAsync(ct);
                    closedCallsToNotify.Add(call);
                }
            }

            await _db.SaveChangesAsync(ct);
            await incidentUpdateTransaction.CommitAsync(ct);
        });

        foreach (var closedCall in closedCallsToNotify)
        {
            await PersistCallHistorySummaryAsync(closedCall, closedCall.MaNguoiTiepNhanNavigation?.HoTen ?? user.FullName, ct);
            var closedDto = ToCallDto(closedCall, closedCall.MaNguoiTiepNhanNavigation?.HoTen, includeSecret: false);
            await _hubContext.Clients.Group($"user_{closedCall.MaNguoiKhoiTao}").SendAsync("CallSessionEnded", closedDto, ct);
            if (closedCall.MaNguoiTiepNhan.HasValue)
                await _hubContext.Clients.Group($"user_{closedCall.MaNguoiTiepNhan.Value}").SendAsync("CallSessionEnded", closedDto, ct);
            await _hubContext.Clients.Group($"call_ch_{closedCall.ChannelGroupHash}").SendAsync("CallSessionEnded", closedDto, ct);
            await NotifyBuildingDutyAsync(buildingId, "CallSessionEnded", closedDto, ct);
        }

        var reporterUserId = phieu.MaCuDanNavigation.MaNguoiDung;
        if ((nextStatus == IncidentStatus.Spam || req.IsFalseAlarm) && req.PenalizeReporter)
        {
            await ApplyViolationPenaltyAsync(
                reporterUserId,
                incrementBy: 1,
                explicitBlockMinutes: req.BlockReporterMinutes,
                reason: req.Reason ?? $"Báo cáo sự cố {phieu.SoPhieuSuCo} bị đánh dấu Spam/Báo giả",
                actorUserId: user.UserId,
                ipAddress: ipAddress,
                ct: ct);
        }

        var actionName = (nextStatus == IncidentStatus.Spam || req.IsFalseAlarm)
            ? IncidentCallAuditActions.IncidentMarkedSpam
            : IncidentCallAuditActions.IncidentStatusUpdated;

        await RecordAuditAsync(user.UserId, actionName, "PhieuSuCo", incidentId.ToString(),
            new { Status = oldStatus },
            new { Status = nextStatus, req.IsFalseAlarm, req.Reason },
            ipAddress, ct);

        var summary = new IncidentSummaryDto
        {
            IncidentId = phieu.MaPhieuSuCo,
            TicketCode = phieu.SoPhieuSuCo,
            BuildingId = buildingId,
            BuildingName = phieu.MaPhongNavigation.MaToaNhaNavigation?.TenToaNha ?? $"Tòa nhà #{buildingId}",
            RoomId = phieu.MaPhong,
            RoomCode = phieu.MaPhongNavigation.KyHieuPhong,
            ResidentId = phieu.MaCuDan,
            ReporterUserId = reporterUserId,
            ReporterName = phieu.MaCuDanNavigation.MaNguoiDungNavigation.HoTen,
            CategoryName = phieu.MaDanhMucNavigation?.TenDanhMuc ?? "Bảo trì",
            Title = phieu.TieuDe,
            Description = phieu.MoTa ?? string.Empty,
            Severity = profile.MucDoNghiemTrong,
            Status = profile.TrangThaiChuan,
            LegacyStatus = phieu.TrangThai,
            IsFalseAlarm = profile.LaBaoGia,
            Reason = profile.LyDoDanhDau ?? phieu.LyDoTuChoi,
            CreatedAtUtc = phieu.ThoiDiemTao
        };

        await NotifyBuildingDutyAsync(buildingId, "IncidentStatusChanged", summary, ct);
        await _hubContext.Clients.Group($"user_{reporterUserId}").SendAsync("IncidentStatusChanged", summary, ct);

        return ServiceOperationResult<IncidentSummaryDto>.Ok(summary, $"Đã cập nhật sự cố {phieu.SoPhieuSuCo} sang {nextStatus}.");
    }

    public async Task<ServiceOperationResult<CallSessionDto>> InitiateCallAsync(
        UserScopeContext user,
        InitiateCallRequestDto req,
        string? ipAddress,
        CancellationToken ct = default)
    {
        // Per-user in-process lock smooths duplicate taps; DB slots/indexes are the cross-worker authority.
        var userLock = GetLock($"call-user:{user.UserId}");
        await userLock.WaitAsync(ct);
        try
        {
                var now = DateTime.UtcNow;
                var contextType = CallContextType.Normalize(req.ContextType, req.CallPurpose, req.IncidentId, req.SocialRoomId);
                var callPurpose = CallContextType.ToCallPurpose(contextType);
                var isRentalInquiry = contextType == CallContextType.Booking;
                var isSocialChat = contextType == CallContextType.SocialChat;

                PhieuSuCo? phieu = null;
                Phong? targetRoom = null;
                int buildingId;
                int roomId;
                string roomCode;
                string ticketCode = string.Empty;
                string callPriority;
                string resolvedContextId = (req.ContextId ?? string.Empty).Trim();
                var participantIdSet = new HashSet<int> { user.UserId };
                int? explicitTargetUserId = req.TargetUserId.HasValue && req.TargetUserId.Value > 0
                    ? req.TargetUserId.Value
                    : null;
                long? socialRoomId = req.SocialRoomId.HasValue && req.SocialRoomId.Value > 0
                    ? req.SocialRoomId.Value
                    : (isSocialChat && long.TryParse(resolvedContextId, out var parsedSocialId) && parsedSocialId > 0
                        ? parsedSocialId
                        : null);
                List<int> socialRingMemberIds = new();

                if (isSocialChat)
                {
                    if (!socialRoomId.HasValue && !explicitTargetUserId.HasValue)
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(400, "INVALID_SOCIAL_CALL_TARGET",
                            "Cần chọn phòng chat hoặc người nhận để thực hiện cuộc gọi.");
                    }

                    if (socialRoomId.HasValue)
                    {
                        var chatRoom = await _db.ChatRooms.AsNoTracking()
                            .Include(r => r.Members)
                            .FirstOrDefaultAsync(r => r.Id == socialRoomId.Value, ct);
                        if (chatRoom == null || !chatRoom.Members.Any(m => m.UserId == user.UserId))
                        {
                            return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN",
                                "Bạn không thuộc phòng chat này.");
                        }

                        socialRingMemberIds = chatRoom.Members
                            .Where(m => m.UserId != user.UserId)
                            .Select(m => m.UserId)
                            .Distinct()
                            .ToList();

                        if (chatRoom.RoomType == "direct" && socialRingMemberIds.Count > 0)
                        {
                            explicitTargetUserId ??= socialRingMemberIds[0];
                            var blocked = await _db.Friendships.AsNoTracking().AnyAsync(f =>
                                ((f.RequesterId == user.UserId && f.AddresseeId == explicitTargetUserId.Value)
                                || (f.RequesterId == explicitTargetUserId.Value && f.AddresseeId == user.UserId))
                                && f.Status == "blocked", ct);
                            if (blocked)
                            {
                                return ServiceOperationResult<CallSessionDto>.Fail(403, "USER_BLOCKED",
                                    "Không thể gọi vì đang có trạng thái chặn giữa hai tài khoản.");
                            }
                        }
                    }
                    else if (explicitTargetUserId.HasValue)
                    {
                        if (explicitTargetUserId.Value == user.UserId)
                        {
                            return ServiceOperationResult<CallSessionDto>.Fail(400, "INVALID_TARGET",
                                "Không thể tự gọi cho chính mình.");
                        }
                        socialRingMemberIds.Add(explicitTargetUserId.Value);
                    }

                    if (user.ActiveRoomId.HasValue)
                    {
                        targetRoom = await _db.Phongs.AsNoTracking()
                            .FirstOrDefaultAsync(p => p.MaPhong == user.ActiveRoomId.Value, ct);
                    }
                    targetRoom ??= await _db.Phongs.AsNoTracking().OrderBy(p => p.MaPhong).FirstOrDefaultAsync(ct);
                    if (targetRoom == null)
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(400, "INVALID_ROOM",
                            "Chưa có dữ liệu phòng để khởi tạo phiên gọi.");
                    }

                    buildingId = targetRoom.MaToaNha;
                    roomId = targetRoom.MaPhong;
                    roomCode = targetRoom.KyHieuPhong;
                    ticketCode = socialRoomId.HasValue ? $"CHAT-{socialRoomId.Value}" : $"DIRECT-{explicitTargetUserId}";
                    resolvedContextId = socialRoomId.HasValue
                        ? socialRoomId.Value.ToString()
                        : (explicitTargetUserId?.ToString() ?? string.Empty);
                    foreach (var mUid in socialRingMemberIds) participantIdSet.Add(mUid);
                    if (explicitTargetUserId.HasValue) participantIdSet.Add(explicitTargetUserId.Value);
                    callPriority = CallPriority.PriorityResident;
                }
                else if (!isRentalInquiry)
                {
                    if (!req.IncidentId.HasValue || req.IncidentId.Value <= 0)
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(400, "INVALID_INCIDENT",
                            "Vui lòng chọn sự cố hợp lệ để gọi hỗ trợ bảo trì, hoặc chọn chế độ Tư vấn thuê phòng.");
                    }

                    // 1. Kiểm tra sự cố tồn tại
                    phieu = await _db.PhieuSuCos
                        .Include(p => p.MaPhongNavigation)
                        .Include(p => p.MaCuDanNavigation).ThenInclude(c => c.MaNguoiDungNavigation)
                        .FirstOrDefaultAsync(p => p.MaPhieuSuCo == req.IncidentId.Value, ct);

                    if (phieu == null)
                    {
                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedInvalidIncident, "PhienGoiSuCo",
                            req.IncidentId.Value.ToString(), null, new { reason = "IncidentNotFound" }, ipAddress, ct);
                        return ServiceOperationResult<CallSessionDto>.Fail(404, "INCIDENT_NOT_FOUND", "Không tìm thấy sự cố để kết nối cuộc gọi.");
                    }

                    buildingId = phieu.MaPhongNavigation.MaToaNha;
                    roomId = phieu.MaPhong;
                    roomCode = phieu.MaPhongNavigation.KyHieuPhong;
                    ticketCode = phieu.SoPhieuSuCo;
                    await EnsureSecurityProfileExistsAsync(phieu, buildingId, ct);
                    var profile = await _db.HoSoSuCoBaoMats.AsNoTracking().FirstAsync(h => h.MaPhieuSuCo == phieu.MaPhieuSuCo, ct);

                    // 2. Kiểm tra quyền sở hữu / phạm vi (Chống IDOR & Người ngoài)
                    if (!await CanAccessIncidentAsync(user, phieu, buildingId))
                    {
                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedForbidden, "PhienGoiSuCo",
                            req.IncidentId.Value.ToString(), null,
                            new { reason = "ScopeOrOwnershipDenied", incidentRoom = phieu.MaPhong, incidentBuilding = buildingId, userRoom = user.ActiveRoomId },
                            ipAddress, ct);
                        return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN", "Bạn không có quyền khởi tạo cuộc gọi cho sự cố thuộc phòng hoặc tòa nhà khác.");
                    }

                    // 2b. Nếu phiếu đã phân công KTV cụ thể, KTV khác không được gọi vào phiếu này
                    if (user.Role == "KyThuat" && phieu.NguoiDuocGiao.HasValue && phieu.NguoiDuocGiao.Value != user.UserId)
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN",
                            "Phiếu sự cố này đã được giao cho kỹ thuật viên khác.");
                    }

                    // 3. Kiểm tra trạng thái sự cố (chỉ gọi được khi Open hoặc InProgress)
                    if (!IncidentStatus.CanInitiateCall(profile.TrangThaiChuan))
                    {
                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedInvalidIncident, "PhienGoiSuCo",
                            req.IncidentId.Value.ToString(), null, new { status = profile.TrangThaiChuan }, ipAddress, ct);
                        return ServiceOperationResult<CallSessionDto>.Fail(
                            409,
                            "INCIDENT_CLOSED_OR_SPAM",
                            $"Sự cố đang ở trạng thái {profile.TrangThaiChuan}, không thể khởi tạo cuộc gọi.");
                    }

                    resolvedContextId = phieu.MaPhieuSuCo.ToString();
                    if (phieu.MaCuDanNavigation != null) participantIdSet.Add(phieu.MaCuDanNavigation.MaNguoiDung);
                    if (phieu.NguoiDuocGiao.HasValue && phieu.NguoiDuocGiao.Value > 0) participantIdSet.Add(phieu.NguoiDuocGiao.Value);
                    callPriority = CallPriority.PriorityResident;
                }
                else
                {
                    if (user.Role == "KyThuat")
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN",
                            "Kỹ thuật viên không thuộc phạm vi tư vấn/duyệt thuê phòng.");
                    }
                    // Luồng Tư vấn thuê phòng (booking) cho tài khoản mới / khách tiềm năng hoặc Admin/BQL gọi xác nhận phiếu DKP-...
                    if (req.RoomId.HasValue && req.RoomId.Value > 0)
                    {
                        targetRoom = await _db.Phongs.AsNoTracking()
                            .FirstOrDefaultAsync(p => p.MaPhong == req.RoomId.Value, ct);
                        if (targetRoom == null)
                        {
                            return ServiceOperationResult<CallSessionDto>.Fail(404, "ROOM_NOT_FOUND",
                                "Không tìm thấy phòng bạn muốn tư vấn thuê.");
                        }
                    }
                    else if (req.BuildingId.HasValue && req.BuildingId.Value > 0)
                    {
                        targetRoom = await _db.Phongs.AsNoTracking()
                            .Where(p => p.MaToaNha == req.BuildingId.Value)
                            .OrderByDescending(p => p.TrangThai == "Trống")
                            .ThenBy(p => p.MaPhong)
                            .FirstOrDefaultAsync(ct);
                    }
                    else
                    {
                        targetRoom = await _db.Phongs.AsNoTracking()
                            .OrderByDescending(p => p.TrangThai == "Trống")
                            .ThenBy(p => p.MaPhong)
                            .FirstOrDefaultAsync(ct);
                    }

                    if (targetRoom == null)
                    {
                        return ServiceOperationResult<CallSessionDto>.Fail(400, "INVALID_ROOM",
                            "Hiện chưa có phòng khả dụng để kết nối tư vấn thuê phòng.");
                    }

                    buildingId = targetRoom.MaToaNha;
                    roomId = targetRoom.MaPhong;
                    roomCode = targetRoom.KyHieuPhong;
                    if (string.IsNullOrWhiteSpace(resolvedContextId))
                    {
                        resolvedContextId = $"ROOM-{roomId}";
                    }
                    ticketCode = resolvedContextId.StartsWith("DKP-", StringComparison.OrdinalIgnoreCase)
                        ? resolvedContextId
                        : $"TV-{roomCode}";
                    if (explicitTargetUserId.HasValue) participantIdSet.Add(explicitTargetUserId.Value);
                    callPriority = user.ActiveRoomId.HasValue || user.IsStaff
                        ? CallPriority.PriorityResident
                        : CallPriority.StandardInquiry;
                }

                var auditTargetEntityId = phieu != null ? phieu.MaPhieuSuCo.ToString() : $"INQUIRY-{roomId}";

                // 4. Kiểm tra lệnh xử phạt Spam linh hoạt từ bảng user_spam_penalties (phạm vi call / all)
                var activeCallPenalty = await _spamPenalties.GetActivePenaltyAsync(user.UserId, "call", ct);
                if (activeCallPenalty != null)
                {
                    var remaining = activeCallPenalty.LockedUntilUtc.HasValue
                        ? Math.Max(1, (int)Math.Ceiling((activeCallPenalty.LockedUntilUtc.Value - now).TotalSeconds))
                        : (int?)null;

                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedRestricted, "user_spam_penalties",
                        activeCallPenalty.Id.ToString(), null,
                        new { activeCallPenalty.Scope, activeCallPenalty.IsPermanent, activeCallPenalty.LockedUntilUtc, activeCallPenalty.Reason, callPurpose }, ipAddress, ct);

                    return ServiceOperationResult<CallSessionDto>.Fail(
                        403,
                        "USER_PENALIZED",
                        _spamPenalties.FormatBlockedMessage(activeCallPenalty, "call"),
                        retryAfterSeconds: remaining,
                        blockedUntilUtc: activeCallPenalty.LockedUntilUtc);
                }

                // Kiểm tra tương thích ngược với bảng TrangThaiHanCheCuocGoi cũ (nếu Admin đã khóa thủ công trước đó)
                var restriction = await _db.TrangThaiHanCheCuocGois.FirstOrDefaultAsync(r => r.MaNguoiDung == user.UserId, ct);
                if (restriction != null)
                {
                    if (restriction.BiHanCheGoi)
                    {
                        if (restriction.ChanGoiDen == null || restriction.ChanGoiDen > now)
                        {
                            var remaining = restriction.ChanGoiDen.HasValue
                                ? Math.Max(1, (int)Math.Ceiling((restriction.ChanGoiDen.Value - now).TotalSeconds))
                                : (int?)null;

                            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedRestricted, "PhienGoiSuCo",
                                auditTargetEntityId, null,
                                new { restriction.ChanGoiDen, restriction.LyDoHanChe, restriction.SoLanViPham, callPurpose }, ipAddress, ct);

                            return ServiceOperationResult<CallSessionDto>.Fail(
                                403,
                                "CALL_RESTRICTED",
                                restriction.ChanGoiDen.HasValue
                                    ? $"Quyền gọi của bạn đang bị tạm khóa đến {restriction.ChanGoiDen.Value:dd/MM/yyyy HH:mm} UTC. Lý do: {restriction.LyDoHanChe ?? "Vi phạm quy định gọi"}."
                                    : $"Quyền gọi của bạn đã bị quản trị viên hạn chế. Lý do: {restriction.LyDoHanChe ?? "Vi phạm quy định gọi"}.",
                                retryAfterSeconds: remaining,
                                blockedUntilUtc: restriction.ChanGoiDen);
                        }

                        // Hết thời gian tạm khóa tự động -> tự mở khóa nhưng vẫn giữ lịch sử SoLanViPham & CanRaSoat
                        restriction.BiHanCheGoi = false;
                        restriction.ChanGoiDen = null;
                        restriction.SoLanCanhBao = 0;
                        restriction.CapNhatLuc = now;
                        await _db.SaveChangesAsync(ct);
                    }
                }

                // 5. Dọn các phiên Ringing quá hạn để tránh kẹt khóa
                var ringingExpiry = now.AddSeconds(-Math.Max(15, _options.RingingTimeoutSeconds));
                var staleSessionIds = await _db.PhienGoiSuCos.AsNoTracking()
                    .Where(c => ((phieu != null && c.MaPhieuSuCo == phieu.MaPhieuSuCo) || c.MaNguoiKhoiTao == user.UserId)
                                && c.TrangThai == CallSessionStatus.Ringing
                                && c.KhoiTaoLuc <= ringingExpiry)
                    .Select(c => c.MaPhienGoi)
                    .ToListAsync(ct);
                foreach (var staleId in staleSessionIds)
                {
                    var expired = await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
                    {
                        await using var staleTransaction = await _db.Database.BeginTransactionAsync(ct);
                        var changed = await _db.PhienGoiSuCos
                            .Where(c => c.MaPhienGoi == staleId
                                && c.TrangThai == CallSessionStatus.Ringing
                                && c.KhoiTaoLuc <= ringingExpiry)
                            .ExecuteUpdateAsync(setters => setters
                                .SetProperty(c => c.TrangThai, CallSessionStatus.Missed)
                                .SetProperty(c => c.KetThucLuc, now)
                                .SetProperty(c => c.LyDoKetThuc, "Hết thời gian chờ đổ chuông"), ct);
                        if (changed > 0)
                        {
                            await _db.NguoiDungTrongPhienGoiHoatDongs
                                .Where(x => x.MaPhienGoi == staleId).ExecuteDeleteAsync(ct);
                            await staleTransaction.CommitAsync(ct);
                            return true;
                        }
                        return false;
                    });
                    if (expired)
                    {
                        await RecordAuditAsync(null, IncidentCallAuditActions.CallEnded, "PhienGoiSuCo", staleId,
                            new { Status = CallSessionStatus.Ringing },
                            new { Status = CallSessionStatus.Missed, Reason = "RingingTimeout" }, ipAddress, ct);
                    }
                }

                // 6. Chống bấm đúp / trùng phiên đang hoạt động trên cùng sự cố hoặc của cùng người dùng
                if (phieu != null)
                {
                    var activeIncidentCall = await _db.PhienGoiSuCos
                        .AsNoTracking()
                        .FirstOrDefaultAsync(c =>
                            c.MaPhieuSuCo == phieu.MaPhieuSuCo
                            && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected), ct);

                    if (activeIncidentCall != null)
                    {
                        var penalty = user.IsAdmin
                            ? (AutoBlocked: false, WarningCount: 0, BlockedUntilUtc: (DateTime?)null)
                            : await ApplyViolationPenaltyAsync(user.UserId, 1, 0,
                                "Yêu cầu tạo thêm cuộc gọi khi sự cố đã có phiên đang hoạt động",
                                null, ipAddress, ct);
                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedDuplicateSession, "PhienGoiSuCo",
                            activeIncidentCall.MaPhienGoi, null,
                            new { req.IncidentId, activeSessionId = activeIncidentCall.MaPhienGoi, activeIncidentCall.TrangThai, penalty.WarningCount, penalty.AutoBlocked, penalty.BlockedUntilUtc },
                            ipAddress, ct);

                        if (penalty.AutoBlocked)
                            return ServiceOperationResult<CallSessionDto>.Fail(403, "CALL_AUTO_BLOCKED",
                                $"Bạn đã vượt ngưỡng yêu cầu gọi trùng và bị khóa đến {penalty.BlockedUntilUtc:HH:mm dd/MM/yyyy} UTC.",
                                blockedUntilUtc: penalty.BlockedUntilUtc, warningCount: penalty.WarningCount,
                                violationThreshold: _options.ViolationThresholdToAutoBlock);

                        return ServiceOperationResult<CallSessionDto>.Fail(
                            409,
                            "DUPLICATE_ACTIVE_CALL",
                            "Sự cố này đang có một phiên gọi hoạt động. Vui lòng kết thúc hoặc chờ phiên hiện tại hoàn tất.",
                            activeSessionId: activeIncidentCall.MaPhienGoi);
                    }
                }

                var activeUserCall = await _db.PhienGoiSuCos
                    .AsNoTracking()
                    .FirstOrDefaultAsync(c =>
                        (c.MaNguoiKhoiTao == user.UserId || c.MaNguoiTiepNhan == user.UserId)
                        && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected), ct);

                if (activeUserCall != null)
                {
                    var penalty = user.IsAdmin
                        ? (AutoBlocked: false, WarningCount: 0, BlockedUntilUtc: (DateTime?)null)
                        : await ApplyViolationPenaltyAsync(user.UserId, 1, 0,
                            "Yêu cầu tạo cuộc gọi khi tài khoản đã có phiên hoạt động",
                            null, ipAddress, ct);
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedDuplicateSession, "PhienGoiSuCo",
                        activeUserCall.MaPhienGoi, null,
                        new { reason = "UserAlreadyInCall", activeSessionId = activeUserCall.MaPhienGoi, penalty.WarningCount, penalty.AutoBlocked, penalty.BlockedUntilUtc },
                        ipAddress, ct);

                    if (penalty.AutoBlocked)
                        return ServiceOperationResult<CallSessionDto>.Fail(403, "CALL_AUTO_BLOCKED",
                            $"Bạn đã vượt ngưỡng yêu cầu gọi trùng và bị khóa đến {penalty.BlockedUntilUtc:HH:mm dd/MM/yyyy} UTC.",
                            blockedUntilUtc: penalty.BlockedUntilUtc, warningCount: penalty.WarningCount,
                            violationThreshold: _options.ViolationThresholdToAutoBlock);

                    return ServiceOperationResult<CallSessionDto>.Fail(
                        409,
                        "USER_ALREADY_IN_CALL",
                        "Bạn đang có một cuộc gọi khác đang diễn ra.",
                        activeSessionId: activeUserCall.MaPhienGoi);
                }

                // 7. Kiểm tra Cooldown & Rate Limit (bỏ qua nếu Admin)
                if (!user.IsAdmin)
                {
                    var windowStart = now.AddMinutes(-Math.Max(1, _options.CallWindowMinutes));
                    var recentCalls = await _db.PhienGoiSuCos
                        .AsNoTracking()
                        .Where(c => c.MaNguoiKhoiTao == user.UserId && c.KhoiTaoLuc >= windowStart)
                        .OrderByDescending(c => c.KhoiTaoLuc)
                        .Select(c => c.KhoiTaoLuc)
                        .ToListAsync(ct);

                    if (recentCalls.Count > 0)
                    {
                        var secSinceLast = (now - recentCalls[0]).TotalSeconds;
                        if (secSinceLast < _options.CallCooldownSeconds)
                        {
                            var retryAfter = Math.Max(1, (int)Math.Ceiling(_options.CallCooldownSeconds - secSinceLast));
                            var penalty = await ApplyViolationPenaltyAsync(
                                user.UserId,
                                incrementBy: 1,
                                explicitBlockMinutes: 0,
                                reason: $"Gọi lại quá nhanh (Cooldown {_options.CallCooldownSeconds}s)",
                                actorUserId: null,
                                ipAddress: ipAddress,
                                ct: ct);

                            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedCooldown, "PhienGoiSuCo",
                                auditTargetEntityId, null,
                                new { retryAfter, penalty.WarningCount, penalty.AutoBlocked, penalty.BlockedUntilUtc, callPurpose },
                                ipAddress, ct);

                            if (penalty.AutoBlocked)
                            {
                                return ServiceOperationResult<CallSessionDto>.Fail(
                                    403,
                                    "CALL_AUTO_BLOCKED",
                                    $"Bạn đã gọi liên tục vượt ngưỡng cho phép và bị tạm khóa quyền gọi đến {penalty.BlockedUntilUtc:HH:mm dd/MM/yyyy} UTC.",
                                    retryAfterSeconds: penalty.BlockedUntilUtc.HasValue ? (int)Math.Max(1, (penalty.BlockedUntilUtc.Value - now).TotalSeconds) : null,
                                    blockedUntilUtc: penalty.BlockedUntilUtc,
                                    warningCount: penalty.WarningCount,
                                    violationThreshold: _options.ViolationThresholdToAutoBlock);
                            }

                            return ServiceOperationResult<CallSessionDto>.Fail(
                                429,
                                "CALL_COOLDOWN_ACTIVE",
                                $"Vui lòng chờ {retryAfter} giây trước khi gọi lại (Cảnh báo {penalty.WarningCount}/{_options.ViolationThresholdToAutoBlock}).",
                                retryAfterSeconds: retryAfter,
                                warningCount: penalty.WarningCount,
                                violationThreshold: _options.ViolationThresholdToAutoBlock);
                        }
                    }

                    if (recentCalls.Count >= _options.MaxCallsPerWindow)
                    {
                        var retryAfter = Math.Max(1, (int)Math.Ceiling((recentCalls[^1].AddMinutes(_options.CallWindowMinutes) - now).TotalSeconds));
                        var penalty = await ApplyViolationPenaltyAsync(
                            user.UserId,
                            incrementBy: 1,
                            explicitBlockMinutes: 0,
                            reason: $"Vượt giới hạn {_options.MaxCallsPerWindow} cuộc gọi / {_options.CallWindowMinutes} phút",
                            actorUserId: null,
                            ipAddress: ipAddress,
                            ct: ct);

                        await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedRateLimit, "PhienGoiSuCo",
                            auditTargetEntityId, null,
                            new { recentCalls = recentCalls.Count, retryAfter, penalty.WarningCount, penalty.AutoBlocked, penalty.BlockedUntilUtc, callPurpose },
                            ipAddress, ct);

                        if (penalty.AutoBlocked)
                        {
                            return ServiceOperationResult<CallSessionDto>.Fail(
                                403,
                                "CALL_AUTO_BLOCKED",
                                $"Tài khoản đã bị tạm khóa quyền gọi đến {penalty.BlockedUntilUtc:HH:mm dd/MM/yyyy} UTC do spam vượt ngưỡng.",
                                retryAfterSeconds: penalty.BlockedUntilUtc.HasValue ? (int)Math.Max(1, (penalty.BlockedUntilUtc.Value - now).TotalSeconds) : null,
                                blockedUntilUtc: penalty.BlockedUntilUtc,
                                warningCount: penalty.WarningCount,
                                violationThreshold: _options.ViolationThresholdToAutoBlock);
                        }

                        return ServiceOperationResult<CallSessionDto>.Fail(
                            429,
                            "CALL_RATE_LIMITED",
                            $"Bạn đã đạt giới hạn {_options.MaxCallsPerWindow} cuộc gọi trong {_options.CallWindowMinutes} phút. Vui lòng thử lại sau {retryAfter} giây.",
                            retryAfterSeconds: retryAfter,
                            warningCount: penalty.WarningCount,
                            violationThreshold: _options.ViolationThresholdToAutoBlock);
                    }
                }

                // 8. Cấp Session ID & ChannelToken bí mật phía Server
                var sessionId = $"CS-{Guid.NewGuid():N}"[..24];
                var (channelToken, groupHash) = GenerateSecureChannelTokens(sessionId, user.UserId, buildingId);
                var normalizedMode = string.Equals(req.CallMode?.Trim(), "Audio", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(req.CallMode?.Trim(), "Thoại", StringComparison.OrdinalIgnoreCase)
                    ? "Audio"
                    : "Video";
                var targetRole = CallSignalingEngine.NormalizeRole(req.TargetRole);
                // Chống định tuyến sai vai trò:
                // - SocialChat: luôn định tuyến thẳng tới cư dân/thành viên trong phòng chat
                // - RentalInquiry từ khách/cư dân: chỉ gọi tới Quản lý/Admin
                // - RentalInquiry từ Staff (Admin/Quản lý gọi người đăng ký phiếu DKP-...): giữ targetRole = CuDan và MaNguoiNhan = explicitTargetUserId
                if (isSocialChat)
                {
                    targetRole = "CuDan";
                }
                else if (isRentalInquiry && !user.IsStaff)
                {
                    targetRole = targetRole == "Admin" ? "Admin" : "QuanLy";
                    explicitTargetUserId = null;
                }
                else if (isRentalInquiry && user.IsStaff && explicitTargetUserId.HasValue)
                {
                    targetRole = "CuDan";
                }
                else if (targetRole == "CuDan" && !user.IsStaff)
                {
                    targetRole = "QuanLy";
                }

                var serializedParticipants = SerializeParticipantIds(participantIdSet);
                var session = new PhienGoiSuCo
                {
                    MaPhienGoi = sessionId,
                    MaPhieuSuCo = phieu?.MaPhieuSuCo,
                    MaToaNha = buildingId,
                    MaPhong = roomId,
                    MaNguoiKhoiTao = user.UserId,
                    MaNguoiNhan = explicitTargetUserId,
                    MaPhongChat = socialRoomId,
                    ContextType = contextType,
                    ContextId = resolvedContextId,
                    CallerId = user.UserId,
                    ParticipantIds = serializedParticipants,
                    VaiTroMucTieu = targetRole,
                    LoaiCuocGoi = normalizedMode,
                    LoaiYeuCau = callPurpose,
                    MucDoUuTienGoi = callPriority,
                    ChannelToken = channelToken,
                    ChannelGroupHash = groupHash,
                    TrangThai = CallSessionStatus.Ringing,
                    KhoiTaoLuc = now,
                    DiaChiIpKhoiTao = ipAddress != null ? Truncate(ipAddress, 45) : null
                };

                try
                {
                    _db.PhienGoiSuCos.Add(session);
                    _db.NguoiDungTrongPhienGoiHoatDongs.Add(new NguoiDungTrongPhienGoiHoatDong
                    {
                        MaNguoiDung = user.UserId,
                        MaPhienGoi = sessionId,
                        TaoLuc = now
                    });
                    await _db.SaveChangesAsync(ct);
                }
                catch (DbUpdateException)
                {
                    var activeSlot = _db.NguoiDungTrongPhienGoiHoatDongs.Local
                        .FirstOrDefault(x => x.MaNguoiDung == user.UserId && x.MaPhienGoi == sessionId);
                    if (activeSlot != null) _db.Entry(activeSlot).State = EntityState.Detached;
                    _db.Entry(session).State = EntityState.Detached;
                    var penalty = user.IsAdmin
                        ? (AutoBlocked: false, WarningCount: 0, BlockedUntilUtc: (DateTime?)null)
                        : await ApplyViolationPenaltyAsync(user.UserId, 1, 0,
                            "Yêu cầu gọi đồng thời bị từ chối bởi khóa cơ sở dữ liệu",
                            null, ipAddress, ct);
                    await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedDuplicateSession,
                        "PhienGoiSuCo", sessionId, null,
                        new { reason = "DatabaseActiveCallSlotAlreadyClaimed", penalty.WarningCount, penalty.AutoBlocked, penalty.BlockedUntilUtc }, ipAddress, ct);
                    if (penalty.AutoBlocked)
                        return ServiceOperationResult<CallSessionDto>.Fail(403, "CALL_AUTO_BLOCKED",
                            "Bạn đã vượt ngưỡng gọi đồng thời và bị tạm khóa quyền gọi.",
                            blockedUntilUtc: penalty.BlockedUntilUtc, warningCount: penalty.WarningCount,
                            violationThreshold: _options.ViolationThresholdToAutoBlock);
                    return ServiceOperationResult<CallSessionDto>.Fail(
                        409,
                        "USER_ALREADY_IN_CALL",
                        "Bạn hoặc sự cố này đã có một phiên gọi đang hoạt động.");
                }

                await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallAllowed, "PhienGoiSuCo",
                    session.MaPhienGoi, null,
                    new { IncidentId = phieu?.MaPhieuSuCo, TicketCode = ticketCode, BuildingId = buildingId, RoomId = roomId, CallPurpose = callPurpose, CallPriority = callPriority, Mode = normalizedMode, TargetRole = targetRole },
                    ipAddress, ct);

                var secureGroupName = $"call_ch_{groupHash}";
                var dto = new CallSessionDto
                {
                    SessionId = session.MaPhienGoi,
                    IncidentId = phieu?.MaPhieuSuCo,
                    TicketCode = ticketCode,
                    CallPurpose = callPurpose,
                    ContextType = contextType,
                    ContextId = resolvedContextId,
                    CallerId = user.UserId,
                    ParticipantIds = participantIdSet.OrderBy(x => x).ToList(),
                    CallPriority = callPriority,
                    BuildingId = buildingId,
                    RoomId = roomId,
                    RoomCode = roomCode,
                    InitiatorUserId = user.UserId,
                    InitiatorName = user.FullName,
                    InitiatorRole = user.Role,
                    TargetUserId = explicitTargetUserId,
                    SocialRoomId = socialRoomId,
                    TargetRole = targetRole,
                    CallMode = normalizedMode,
                    Status = session.TrangThai,
                    ChannelToken = channelToken,
                    SecureChannelGroup = secureGroupName,
                    InitiatedAtUtc = session.KhoiTaoLuc
                };

                // Chỉ gửi thông báo cuộc gọi đến nhân sự có quyền trong phạm vi tòa nhà (hoặc cư dân mục tiêu nếu staff gọi)
                // Không phát ChannelToken qua broadcast thông báo; nhân sự chỉ nhận ChannelToken khi gọi API AcceptCallAsync
                var ringNotification = new CallSessionDto
                {
                    SessionId = dto.SessionId,
                    IncidentId = dto.IncidentId,
                    TicketCode = dto.TicketCode,
                    CallPurpose = dto.CallPurpose,
                    ContextType = dto.ContextType,
                    ContextId = dto.ContextId,
                    CallerId = dto.CallerId,
                    ParticipantIds = dto.ParticipantIds,
                    CallPriority = dto.CallPriority,
                    BuildingId = dto.BuildingId,
                    RoomId = dto.RoomId,
                    RoomCode = dto.RoomCode,
                    InitiatorUserId = dto.InitiatorUserId,
                    InitiatorName = dto.InitiatorName,
                    InitiatorRole = dto.InitiatorRole,
                    TargetUserId = dto.TargetUserId,
                    SocialRoomId = dto.SocialRoomId,
                    TargetRole = dto.TargetRole,
                    CallMode = dto.CallMode,
                    Status = dto.Status,
                    ChannelToken = null,
                    SecureChannelGroup = null,
                    InitiatedAtUtc = dto.InitiatedAtUtc
                };

                if (isSocialChat && socialRingMemberIds.Count > 0)
                {
                    foreach (var memberUid in socialRingMemberIds)
                    {
                        await _hubContext.Clients.Group($"user_{memberUid}").SendAsync("IncomingIncidentCall", ringNotification, ct);
                    }
                }
                else if (explicitTargetUserId.HasValue)
                {
                    await _hubContext.Clients.Group($"user_{explicitTargetUserId.Value}").SendAsync("IncomingIncidentCall", ringNotification, ct);
                }
                else if (user.IsStaff && targetRole == "CuDan" && phieu?.MaCuDanNavigation != null)
                {
                    var residentUserId = phieu.MaCuDanNavigation.MaNguoiDung;
                    await _hubContext.Clients.Group($"user_{residentUserId}").SendAsync("IncomingIncidentCall", ringNotification, ct);
                }
                else
                {
                    await NotifyCallTargetAsync(buildingId, targetRole, "IncomingIncidentCall", ringNotification, ct);
                }

                return ServiceOperationResult<CallSessionDto>.Ok(dto,
                    isSocialChat
                        ? "Đang đổ chuông tới người nhận..."
                        : (isRentalInquiry ? "Đã kết nối tới bộ phận tư vấn thuê phòng." : "Đã khởi tạo phiên gọi an toàn."), 201);
        }
        finally
        {
            userLock.Release();
        }
    }

    public async Task<ServiceOperationResult<CallSessionDto>> AcceptCallAsync(
        UserScopeContext user,
        string sessionId,
        string? ipAddress,
        CancellationToken ct = default)
    {
            var session = await _db.PhienGoiSuCos
                .Include(c => c.MaPhieuSuCoNavigation).ThenInclude(p => p!.MaCuDanNavigation)
                .Include(c => c.MaPhongNavigation)
                .Include(c => c.MaNguoiKhoiTaoNavigation)
                .FirstOrDefaultAsync(c => c.MaPhienGoi == sessionId, ct);

            if (session == null)
                return ServiceOperationResult<CallSessionDto>.Fail(404, "SESSION_NOT_FOUND", "Không tìm thấy phiên gọi.");

            var isSocialCall = string.Equals(session.LoaiYeuCau, CallPurpose.SocialChat, StringComparison.OrdinalIgnoreCase);
            var residentUserId = session.MaPhieuSuCoNavigation?.MaCuDanNavigation?.MaNguoiDung;
            var isDirectTarget = session.MaNguoiNhan.HasValue && session.MaNguoiNhan.Value == user.UserId && session.MaNguoiKhoiTao != user.UserId;
            var isSocialMember = session.MaPhongChat.HasValue && session.MaNguoiKhoiTao != user.UserId
                && await _db.ChatRoomMembers.AsNoTracking().AnyAsync(m => m.RoomId == session.MaPhongChat.Value && m.UserId == user.UserId, ct);
            var isTargetResident = isDirectTarget || isSocialMember
                || (!isSocialCall && !user.IsStaff && session.VaiTroMucTieu == "CuDan" && residentUserId.HasValue && residentUserId.Value == user.UserId);
            var roleMatchesTarget = user.Role == "Admin"
                || string.Equals(user.Role, session.VaiTroMucTieu, StringComparison.OrdinalIgnoreCase)
                || (user.Role == "QuanLy" && string.Equals(session.VaiTroMucTieu, "KyThuat", StringComparison.OrdinalIgnoreCase));
            var isAuthorizedStaff = !isSocialCall && user.IsStaff && roleMatchesTarget
                && HasBuildingScopeAccess(user, session.MaToaNha) && session.MaNguoiKhoiTao != user.UserId;

            if (!isTargetResident && !isAuthorizedStaff)
            {
                await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedForbidden, "PhienGoiSuCo",
                    sessionId, null, new { reason = "AcceptNotAllowed", session.MaToaNha }, ipAddress, ct);
                return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN", "Bạn không có quyền nhận cuộc gọi thuộc phạm vi này.");
            }

            if (session.TrangThai != CallSessionStatus.Ringing)
            {
                return ServiceOperationResult<CallSessionDto>.Fail(409, "INVALID_SESSION_STATE", $"Phiên gọi đang ở trạng thái {session.TrangThai}, không thể chấp nhận.");
            }

            var anotherActiveCall = await _db.PhienGoiSuCos.AsNoTracking().AnyAsync(c =>
                c.MaPhienGoi != sessionId
                && (c.MaNguoiKhoiTao == user.UserId || c.MaNguoiTiepNhan == user.UserId)
                && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected), ct);
            var existingActiveSlot = await _db.NguoiDungTrongPhienGoiHoatDongs.AsNoTracking()
                .AnyAsync(x => x.MaNguoiDung == user.UserId && x.MaPhienGoi != sessionId, ct);
            if (anotherActiveCall || existingActiveSlot)
            {
                await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedDuplicateSession,
                    "PhienGoiSuCo", sessionId, null, new { reason = "UserAlreadyInAnotherCall" }, ipAddress, ct);
                return ServiceOperationResult<CallSessionDto>.Fail(409, "USER_ALREADY_IN_CALL", "Bạn đang tham gia một cuộc gọi khác.");
            }

            var now = DateTime.UtcNow;
            var claimOutcome = await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
            {
                await using var claimTransaction = await _db.Database.BeginTransactionAsync(ct);
                var claimed = await _db.PhienGoiSuCos
                    .Where(c => c.MaPhienGoi == sessionId
                        && c.TrangThai == CallSessionStatus.Ringing
                        && c.MaNguoiTiepNhan == null)
                    .ExecuteUpdateAsync(setters => setters
                        .SetProperty(c => c.TrangThai, CallSessionStatus.Connected)
                        .SetProperty(c => c.MaNguoiTiepNhan, user.UserId)
                        .SetProperty(c => c.KetNoiLuc, now), ct);
                if (claimed == 0)
                    return "ALREADY_CLAIMED";

                var participantSlot = new NguoiDungTrongPhienGoiHoatDong
                {
                    MaNguoiDung = user.UserId,
                    MaPhienGoi = sessionId,
                    TaoLuc = now
                };
                _db.NguoiDungTrongPhienGoiHoatDongs.Add(participantSlot);
                try
                {
                    await _db.SaveChangesAsync(ct);
                    await claimTransaction.CommitAsync(ct);
                    return "OK";
                }
                catch (DbUpdateException)
                {
                    await claimTransaction.RollbackAsync(ct);
                    _db.Entry(participantSlot).State = EntityState.Detached;
                    return "SLOT_CONFLICT";
                }
            });

            if (claimOutcome == "ALREADY_CLAIMED")
                return ServiceOperationResult<CallSessionDto>.Fail(409, "CALL_ALREADY_CLAIMED", "Cuộc gọi vừa được một người khác nhận hoặc đã kết thúc.");
            if (claimOutcome == "SLOT_CONFLICT")
            {
                await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedDuplicateSession,
                    "PhienGoiSuCo", sessionId, null,
                    new { reason = "DatabaseActiveCallSlotAlreadyClaimed" }, ipAddress, ct);
                return ServiceOperationResult<CallSessionDto>.Fail(409, "USER_ALREADY_IN_CALL", "Bạn vừa tham gia một cuộc gọi khác.");
            }

            session.TrangThai = CallSessionStatus.Connected;
            session.MaNguoiTiepNhan = user.UserId;
            session.KetNoiLuc = now;
            var acceptedParticipants = ParseParticipantIds(session.ParticipantIds);
            acceptedParticipants.Add(session.MaNguoiKhoiTao);
            acceptedParticipants.Add(user.UserId);
            var updatedParticipantsJson = SerializeParticipantIds(acceptedParticipants);
            session.ParticipantIds = updatedParticipantsJson;
            await _db.PhienGoiSuCos
                .Where(c => c.MaPhienGoi == sessionId)
                .ExecuteUpdateAsync(s => s.SetProperty(c => c.ParticipantIds, updatedParticipantsJson), ct);

            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallAccepted, "PhienGoiSuCo",
                sessionId, new { Status = CallSessionStatus.Ringing },
                new { Status = CallSessionStatus.Connected, ReceiverUserId = user.UserId, ConnectedAtUtc = now },
                ipAddress, ct);

            var dto = ToCallDto(session, user.FullName, includeSecret: true);
            await _hubContext.Clients.Group($"user_{session.MaNguoiKhoiTao}").SendAsync("CallSessionAccepted", dto, ct);
            await _hubContext.Clients.Group($"call_ch_{session.ChannelGroupHash}").SendAsync("CallSessionAccepted", dto, ct);
            if (!isSocialCall)
            {
                await NotifyBuildingDutyAsync(session.MaToaNha, "CallSessionClaimed", new
                {
                    sessionId = session.MaPhienGoi,
                    incidentId = session.MaPhieuSuCo,
                    acceptedByUserId = user.UserId,
                    acceptedByName = user.FullName
                }, ct);
            }

            return ServiceOperationResult<CallSessionDto>.Ok(dto, "Đã tiếp nhận cuộc gọi.");
    }

    public async Task<ServiceOperationResult<CallSessionDto>> RejectCallAsync(
        UserScopeContext user,
        string sessionId,
        CallDecisionRequestDto? req,
        string? ipAddress,
        CancellationToken ct = default)
    {
            var session = await _db.PhienGoiSuCos
                .Include(c => c.MaPhieuSuCoNavigation).ThenInclude(p => p!.MaCuDanNavigation)
                .Include(c => c.MaPhongNavigation)
                .Include(c => c.MaNguoiKhoiTaoNavigation)
                .FirstOrDefaultAsync(c => c.MaPhienGoi == sessionId, ct);

            if (session == null)
                return ServiceOperationResult<CallSessionDto>.Fail(404, "SESSION_NOT_FOUND", "Không tìm thấy phiên gọi.");

            var isSocialCall = string.Equals(session.LoaiYeuCau, CallPurpose.SocialChat, StringComparison.OrdinalIgnoreCase);
            var residentUserId = session.MaPhieuSuCoNavigation?.MaCuDanNavigation?.MaNguoiDung;
            var isDirectTarget = session.MaNguoiNhan.HasValue && session.MaNguoiNhan.Value == user.UserId && session.MaNguoiKhoiTao != user.UserId;
            var isSocialMember = session.MaPhongChat.HasValue && session.MaNguoiKhoiTao != user.UserId
                && await _db.ChatRoomMembers.AsNoTracking().AnyAsync(m => m.RoomId == session.MaPhongChat.Value && m.UserId == user.UserId, ct);
            var isTargetResident = isDirectTarget || isSocialMember
                || (!isSocialCall && !user.IsStaff && session.VaiTroMucTieu == "CuDan" && residentUserId.HasValue && residentUserId.Value == user.UserId);
            var isAuthorizedStaff = !isSocialCall && user.IsStaff
                && (user.IsAdmin
                    || user.Role == session.VaiTroMucTieu
                    || (user.Role == "QuanLy" && session.VaiTroMucTieu == "KyThuat"))
                && HasBuildingScopeAccess(user, session.MaToaNha);

            if (!isTargetResident && !isAuthorizedStaff)
            {
                await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallDeniedForbidden, "PhienGoiSuCo",
                    sessionId, null, new { reason = "RejectNotAllowed" }, ipAddress, ct);
                return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN", "Bạn không có quyền từ chối cuộc gọi này.");
            }

            if (session.TrangThai != CallSessionStatus.Ringing)
                return ServiceOperationResult<CallSessionDto>.Fail(409, "INVALID_SESSION_STATE", $"Phiên gọi đang ở trạng thái {session.TrangThai}.");

            var now = DateTime.UtcNow;
            var reason = Truncate(req?.Reason ?? "Từ chối cuộc gọi", 250);
            var rejected = await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
            {
                await using var rejectTransaction = await _db.Database.BeginTransactionAsync(ct);
                var changed = await _db.PhienGoiSuCos
                    .Where(c => c.MaPhienGoi == sessionId
                        && c.TrangThai == CallSessionStatus.Ringing
                        && c.MaNguoiTiepNhan == null)
                    .ExecuteUpdateAsync(setters => setters
                        .SetProperty(c => c.TrangThai, CallSessionStatus.Rejected)
                        .SetProperty(c => c.MaNguoiTiepNhan, user.UserId)
                        .SetProperty(c => c.KetThucLuc, now)
                        .SetProperty(c => c.LyDoKetThuc, reason), ct);
                if (changed == 0) return false;
                await _db.NguoiDungTrongPhienGoiHoatDongs
                    .Where(x => x.MaPhienGoi == sessionId).ExecuteDeleteAsync(ct);
                await rejectTransaction.CommitAsync(ct);
                return true;
            });
            if (!rejected)
                return ServiceOperationResult<CallSessionDto>.Fail(409, "CALL_ALREADY_CLAIMED", "Cuộc gọi vừa được nhận hoặc đã kết thúc.");

            session.TrangThai = CallSessionStatus.Rejected;
            session.MaNguoiTiepNhan = user.UserId;
            session.KetThucLuc = now;
            session.LyDoKetThuc = reason;

            await PersistCallHistorySummaryAsync(session, user.FullName, ct);
            await AppendSocialCallChatLogAsync(session, user.UserId, "Cuộc gọi đã bị từ chối", ct);
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallRejected, "PhienGoiSuCo",
                sessionId, new { Status = CallSessionStatus.Ringing },
                new { Status = CallSessionStatus.Rejected, Reason = session.LyDoKetThuc },
                ipAddress, ct);

            var dto = ToCallDto(session, user.FullName, includeSecret: false);
            await _hubContext.Clients.Group($"user_{session.MaNguoiKhoiTao}").SendAsync("CallSessionRejected", dto, ct);
            if (session.MaNguoiNhan.HasValue)
                await _hubContext.Clients.Group($"user_{session.MaNguoiNhan.Value}").SendAsync("CallSessionRejected", dto, ct);
            await _hubContext.Clients.Group($"call_ch_{session.ChannelGroupHash}").SendAsync("CallSessionRejected", dto, ct);
            if (!isSocialCall)
            {
                await NotifyBuildingDutyAsync(session.MaToaNha, "CallSessionEnded", dto, ct);
            }

            return ServiceOperationResult<CallSessionDto>.Ok(dto, "Đã từ chối cuộc gọi.");
    }

    public async Task<ServiceOperationResult<CallSessionDto>> EndCallAsync(
        UserScopeContext user,
        string sessionId,
        CallDecisionRequestDto? req,
        string? ipAddress,
        CancellationToken ct = default)
    {
            var session = await _db.PhienGoiSuCos
                .Include(c => c.MaPhieuSuCoNavigation).ThenInclude(p => p!.MaCuDanNavigation)
                .Include(c => c.MaPhongNavigation)
                .Include(c => c.MaNguoiKhoiTaoNavigation)
                .Include(c => c.MaNguoiTiepNhanNavigation)
                .FirstOrDefaultAsync(c => c.MaPhienGoi == sessionId, ct);

            if (session == null)
                return ServiceOperationResult<CallSessionDto>.Fail(404, "SESSION_NOT_FOUND", "Không tìm thấy phiên gọi.");

            var isParticipant = session.MaNguoiKhoiTao == user.UserId
                || session.MaNguoiTiepNhan == user.UserId
                || session.MaNguoiNhan == user.UserId;
            var isModInScope = user.IsStaff && HasBuildingScopeAccess(user, session.MaToaNha);

            if (!isParticipant && !isModInScope)
                return ServiceOperationResult<CallSessionDto>.Fail(403, "FORBIDDEN", "Bạn không có quyền kết thúc phiên gọi này.");

            if (!CallSessionStatus.IsActive(session.TrangThai))
                return ServiceOperationResult<CallSessionDto>.Ok(ToCallDto(session, session.MaNguoiTiepNhanNavigation?.HoTen, includeSecret: false), "Phiên gọi đã kết thúc trước đó.");

            var now = DateTime.UtcNow;
            var previousStatus = session.TrangThai;
            var nextStatus = !isParticipant && isModInScope
                ? CallSessionStatus.TerminatedByMod
                : (previousStatus == CallSessionStatus.Ringing && session.MaNguoiKhoiTao == user.UserId
                    ? CallSessionStatus.Cancelled
                    : CallSessionStatus.Ended);

            var duration = session.KetNoiLuc.HasValue
                ? Math.Max(0, (int)(now - session.KetNoiLuc.Value).TotalSeconds)
                : 0;
            var reason = Truncate(req?.Reason ?? $"Kết thúc bởi {user.FullName}", 250);
            var ended = await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
            {
                await using var endTransaction = await _db.Database.BeginTransactionAsync(ct);
                var changed = await _db.PhienGoiSuCos
                    .Where(c => c.MaPhienGoi == sessionId
                        && c.TrangThai == previousStatus
                        && (c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected))
                    .ExecuteUpdateAsync(setters => setters
                        .SetProperty(c => c.TrangThai, nextStatus)
                        .SetProperty(c => c.KetThucLuc, now)
                        .SetProperty(c => c.ThoiLuongGiay, duration)
                        .SetProperty(c => c.LyDoKetThuc, reason), ct);
                if (changed == 0) return false;
                await _db.NguoiDungTrongPhienGoiHoatDongs
                    .Where(x => x.MaPhienGoi == sessionId).ExecuteDeleteAsync(ct);
                await endTransaction.CommitAsync(ct);
                return true;
            });
            if (!ended)
                return ServiceOperationResult<CallSessionDto>.Fail(409, "CALL_ALREADY_ENDED", "Phiên gọi vừa được kết thúc ở nơi khác.");

            session.TrangThai = nextStatus;
            session.KetThucLuc = now;
            session.ThoiLuongGiay = duration;
            session.LyDoKetThuc = reason;

            await PersistCallHistorySummaryAsync(session, session.MaNguoiTiepNhanNavigation?.HoTen ?? user.FullName, ct);
            var endChatSummary = duration > 0
                ? $"Cuộc gọi kết thúc - {duration / 60:00}:{duration % 60:00}"
                : (nextStatus == CallSessionStatus.Cancelled ? "Cuộc gọi đã bị hủy" : "Cuộc gọi kết thúc");
            await AppendSocialCallChatLogAsync(session, user.UserId, endChatSummary, ct);
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallEnded, "PhienGoiSuCo",
                sessionId, new { Status = previousStatus },
                new { Status = session.TrangThai, session.ThoiLuongGiay, session.LyDoKetThuc, EndedAtUtc = now },
                ipAddress, ct);

            var isSocialCall = string.Equals(session.ContextType, CallContextType.SocialChat, StringComparison.OrdinalIgnoreCase)
                || string.Equals(session.LoaiYeuCau, CallPurpose.SocialChat, StringComparison.OrdinalIgnoreCase);
            var dto = ToCallDto(session, session.MaNguoiTiepNhanNavigation?.HoTen, includeSecret: false);
            await _hubContext.Clients.Group($"user_{session.MaNguoiKhoiTao}").SendAsync("CallSessionEnded", dto, ct);
            if (session.MaNguoiTiepNhan.HasValue)
                await _hubContext.Clients.Group($"user_{session.MaNguoiTiepNhan.Value}").SendAsync("CallSessionEnded", dto, ct);
            if (session.MaNguoiNhan.HasValue)
                await _hubContext.Clients.Group($"user_{session.MaNguoiNhan.Value}").SendAsync("CallSessionEnded", dto, ct);
            await _hubContext.Clients.Group($"call_ch_{session.ChannelGroupHash}").SendAsync("CallSessionEnded", dto, ct);
            if (!isSocialCall)
            {
                await NotifyBuildingDutyAsync(session.MaToaNha, "CallSessionEnded", dto, ct);
            }

            return ServiceOperationResult<CallSessionDto>.Ok(dto, "Đã kết thúc phiên gọi.");
    }

    public async Task<ServiceOperationResult<List<CallSessionDto>>> GetActiveCallsAsync(UserScopeContext user, CancellationToken ct = default)
    {
        // Cập nhật trạng thái trực tuyến từ cả Flutter (poll REST) và Web để danh sách thiết bị đang mở hiển thị chính xác 2 chiều.
        CallSignalingEngine.UpsertPresence($"usr-{user.UserId}", user.Role, user.FullName, user.ActiveRoomCode, userId: user.UserId);
        try
        {
            await _hubContext.Clients.Group("duty_global_admin").SendAsync(
                "OnlinePeersUpdated",
                CallSignalingEngine.GetOnlinePeers(requesterRole: "Admin"),
                ct);
        }
        catch { }

        var ringExpiredBefore = DateTime.UtcNow.AddSeconds(-Math.Max(15, _options.RingingTimeoutSeconds));
        var expiredIds = await _db.PhienGoiSuCos.AsNoTracking()
            .Where(c => c.TrangThai == CallSessionStatus.Ringing && c.KhoiTaoLuc <= ringExpiredBefore)
            .Select(c => c.MaPhienGoi).Take(100).ToListAsync(ct);
        if (expiredIds.Count > 0)
        {
            foreach (var expiredId in expiredIds)
            {
                var expired = await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
                {
                    await using var timeoutTransaction = await _db.Database.BeginTransactionAsync(ct);
                    var expiredAt = DateTime.UtcNow;
                    var changed = await _db.PhienGoiSuCos
                        .Where(c => c.MaPhienGoi == expiredId
                            && c.TrangThai == CallSessionStatus.Ringing
                            && c.KhoiTaoLuc <= ringExpiredBefore)
                        .ExecuteUpdateAsync(setters => setters
                            .SetProperty(c => c.TrangThai, CallSessionStatus.Missed)
                            .SetProperty(c => c.KetThucLuc, expiredAt)
                            .SetProperty(c => c.LyDoKetThuc, "Hết thời gian chờ đổ chuông"), ct);
                    if (changed > 0)
                    {
                        await _db.NguoiDungTrongPhienGoiHoatDongs
                            .Where(x => x.MaPhienGoi == expiredId).ExecuteDeleteAsync(ct);
                        await timeoutTransaction.CommitAsync(ct);
                        return true;
                    }
                    return false;
                });
                if (expired)
                {
                    await RecordAuditAsync(null, IncidentCallAuditActions.CallEnded, "PhienGoiSuCo", expiredId,
                        new { Status = CallSessionStatus.Ringing },
                        new { Status = CallSessionStatus.Missed, Reason = "RingingTimeout" }, null, ct);
                }
            }
        }

        var query = _db.PhienGoiSuCos
            .AsNoTracking()
            .Include(c => c.MaPhieuSuCoNavigation)
            .Include(c => c.MaPhongNavigation)
            .Include(c => c.MaNguoiKhoiTaoNavigation)
            .ThenInclude(u => u.MaVaiTroNavigation)
            .Include(c => c.MaNguoiTiepNhanNavigation)
            .Where(c => c.TrangThai == CallSessionStatus.Ringing || c.TrangThai == CallSessionStatus.Connected);

        if (!user.IsStaff)
        {
            var mySocialRoomIds = await _db.ChatRoomMembers.AsNoTracking()
                .Where(m => m.UserId == user.UserId)
                .Select(m => m.RoomId)
                .ToListAsync(ct);

            query = query.Where(c => c.MaNguoiKhoiTao == user.UserId
                || c.MaNguoiNhan == user.UserId
                || (c.MaPhongChat.HasValue && mySocialRoomIds.Contains(c.MaPhongChat.Value))
                || (c.VaiTroMucTieu == "CuDan"
                    && c.MaPhieuSuCoNavigation != null
                    && c.MaPhieuSuCoNavigation.MaCuDanNavigation.MaNguoiDung == user.UserId));
        }
        else
        {
            // Cuộc gọi Chat cư dân (SocialChat) chỉ đổ chuông tới đúng thành viên trong phòng chat, tuyệt đối không đổ sang Admin/Ban Quản lý.
            query = query.Where(c => c.LoaiYeuCau != CallPurpose.SocialChat
                || c.MaNguoiKhoiTao == user.UserId
                || c.MaNguoiNhan == user.UserId);

            if (!user.IsAdmin)
            {
                if (!user.ManagedBuildingId.HasValue)
                    return ServiceOperationResult<List<CallSessionDto>>.Ok(new List<CallSessionDto>());
                var bId = user.ManagedBuildingId.Value;
                query = query.Where(c => c.MaToaNha == bId);
            }
        }

        if (user.IsStaff && !user.IsAdmin)
            query = query.Where(c => c.MaNguoiKhoiTao == user.UserId
                || c.MaNguoiTiepNhan == user.UserId
                || (c.TrangThai == CallSessionStatus.Ringing
                    && (c.VaiTroMucTieu == user.Role
                        || (user.Role == "QuanLy" && c.VaiTroMucTieu == "KyThuat"))));

        // Ưu tiên cuộc gọi bảo trì của cư dân đang lưu trú trước cuộc gọi tư vấn thuê phòng
        var list = await query
            .OrderByDescending(c => c.MucDoUuTienGoi == CallPriority.PriorityResident)
            .ThenByDescending(c => c.KhoiTaoLuc)
            .Take(50)
            .ToListAsync(ct);
        var result = list.Select(c => ToCallDto(c, c.MaNguoiTiepNhanNavigation?.HoTen, includeSecret: c.MaNguoiKhoiTao == user.UserId || c.MaNguoiTiepNhan == user.UserId)).ToList();
        return ServiceOperationResult<List<CallSessionDto>>.Ok(result);
    }

    public async Task<ServiceOperationResult<List<CallHistoryItemDto>>> GetCallHistoryAsync(
        UserScopeContext user,
        string? contextType,
        string? contextId,
        CancellationToken ct = default)
    {
        var normalizedType = string.IsNullOrWhiteSpace(contextType)
            ? string.Empty
            : CallContextType.Normalize(contextType);
        var trimmedId = (contextId ?? string.Empty).Trim();

        if (normalizedType == CallContextType.SocialChat)
        {
            List<PhienGoiSuCo> socialSessions;
            if (!string.IsNullOrEmpty(trimmedId))
            {
                if (!long.TryParse(trimmedId, out var chatRoomId) || chatRoomId <= 0)
                {
                    return ServiceOperationResult<List<CallHistoryItemDto>>.Fail(400, "INVALID_CONTEXT_ID",
                        "Thiếu mã phòng chat hợp lệ.");
                }

                // Chặn tuyệt đối Admin / Quản lý / người ngoài xem lịch sử cuộc gọi social_chat nếu không phải thành viên phòng chat
                var isMember = await _db.ChatRoomMembers.AsNoTracking()
                    .AnyAsync(m => m.RoomId == chatRoomId && m.UserId == user.UserId, ct);
                if (!isMember)
                {
                    return ServiceOperationResult<List<CallHistoryItemDto>>.Fail(403, "FORBIDDEN",
                        "Bạn không có quyền xem lịch sử cuộc gọi của phòng chat riêng tư này.");
                }

                socialSessions = await _db.PhienGoiSuCos.AsNoTracking()
                    .Include(c => c.MaNguoiKhoiTaoNavigation).ThenInclude(u => u.MaVaiTroNavigation)
                    .Include(c => c.MaNguoiTiepNhanNavigation)
                    .Where(c => c.ContextType == CallContextType.SocialChat && c.ContextId == trimmedId)
                    .OrderByDescending(c => c.KhoiTaoLuc)
                    .Take(30)
                    .ToListAsync(ct);
            }
            else
            {
                // Khi không truyền contextId: trả toàn bộ lịch sử cuộc gọi social_chat thuộc về chính currentUserId từ JWT
                // (vẫn cô lập chặt chẽ theo JWT — tuyệt đối không lộ cuộc gọi của người khác hay cấp quyền xem rộng cho Admin)
                var myRoomIds = await _db.ChatRoomMembers.AsNoTracking()
                    .Where(m => m.UserId == user.UserId)
                    .Select(m => m.RoomId.ToString())
                    .Distinct()
                    .ToListAsync(ct);

                socialSessions = await _db.PhienGoiSuCos.AsNoTracking()
                    .Include(c => c.MaNguoiKhoiTaoNavigation).ThenInclude(u => u.MaVaiTroNavigation)
                    .Include(c => c.MaNguoiTiepNhanNavigation)
                    .Where(c => c.ContextType == CallContextType.SocialChat
                        && (c.CallerId == user.UserId
                            || c.MaNguoiKhoiTao == user.UserId
                            || c.MaNguoiTiepNhan == user.UserId
                            || c.MaNguoiNhan == user.UserId
                            || (c.ContextId != null && myRoomIds.Contains(c.ContextId))))
                    .OrderByDescending(c => c.KhoiTaoLuc)
                    .Take(60)
                    .ToListAsync(ct);
            }

            var socialItems = socialSessions
                .Where(c => (c.CallerId ?? c.MaNguoiKhoiTao) == user.UserId
                    || c.MaNguoiTiepNhan == user.UserId
                    || c.MaNguoiNhan == user.UserId
                    || ParseParticipantIds(c.ParticipantIds).Contains(user.UserId))
                .Take(30)
                .Select(c => new CallHistoryItemDto
                {
                    MaCuocGoi = c.MaPhienGoi,
                    ContextType = CallContextType.SocialChat,
                    ContextId = c.ContextId,
                    CallerId = c.CallerId ?? c.MaNguoiKhoiTao,
                    ParticipantIds = ParseParticipantIds(c.ParticipantIds).OrderBy(x => x).ToList(),
                    NguoiGoi = c.MaNguoiKhoiTaoNavigation?.HoTen ?? $"User #{c.MaNguoiKhoiTao}",
                    VaiTroNguoiGoi = CallSignalingEngine.NormalizeRole(c.MaNguoiKhoiTaoNavigation?.MaVaiTroNavigation?.TenVaiTro),
                    NguoiNhan = c.MaNguoiTiepNhanNavigation?.HoTen ?? "Thành viên nhóm",
                    VaiTroNguoiNhan = "CuDan",
                    LoaiCuocGoi = c.LoaiCuocGoi,
                    NoiDungTraoDoi = c.LyDoKetThuc ?? c.TrangThai,
                    ThoiLuongGiay = c.ThoiLuongGiay,
                    TrangThai = c.TrangThai,
                    ThoiDiem = c.KhoiTaoLuc
                })
                .ToList();

            return ServiceOperationResult<List<CallHistoryItemDto>>.Ok(socialItems);
        }

        if (normalizedType == CallContextType.Booking && user.Role == "KyThuat")
        {
            return ServiceOperationResult<List<CallHistoryItemDto>>.Fail(403, "FORBIDDEN",
                "Kỹ thuật viên không có quyền xem lịch sử cuộc gọi tư vấn thuê phòng.");
        }

        if (normalizedType == CallContextType.Incident && int.TryParse(trimmedId, out var incId) && incId > 0)
        {
            var phieu = await _db.PhieuSuCos.AsNoTracking()
                .Include(p => p.MaPhongNavigation)
                .Include(p => p.MaCuDanNavigation)
                .FirstOrDefaultAsync(p => p.MaPhieuSuCo == incId, ct);
            if (phieu == null)
                return ServiceOperationResult<List<CallHistoryItemDto>>.Fail(404, "INCIDENT_NOT_FOUND", "Không tìm thấy phiếu sự cố.");

            var canAccess = await CanAccessIncidentAsync(user, phieu, phieu.MaPhongNavigation.MaToaNha);
            if (!canAccess || (user.Role == "KyThuat" && phieu.NguoiDuocGiao.HasValue && phieu.NguoiDuocGiao.Value != user.UserId))
            {
                return ServiceOperationResult<List<CallHistoryItemDto>>.Fail(403, "FORBIDDEN",
                    "Bạn không có quyền xem lịch sử cuộc gọi của phiếu sự cố này.");
            }
        }

        var query = _db.NhatKyCuocGois.AsNoTracking()
            .Where(n => n.ContextType != CallContextType.SocialChat);

        if (!string.IsNullOrEmpty(normalizedType))
        {
            query = query.Where(n => n.ContextType == normalizedType);
        }
        if (!string.IsNullOrEmpty(trimmedId))
        {
            query = query.Where(n => n.ContextId == trimmedId);
        }

        var candidates = await query
            .OrderByDescending(n => n.ThoiDiem)
            .Take(80)
            .ToListAsync(ct);

        var allowStaffScope = (normalizedType == CallContextType.Incident || normalizedType == CallContextType.Booking)
            && !string.IsNullOrEmpty(trimmedId)
            && (user.IsAdmin || user.Role == "QuanLy");

        var filtered = candidates
            .Where(n =>
            {
                var pIds = ParseParticipantIds(n.ParticipantIds);
                var isDirectParticipant = (n.CallerId ?? n.MaNguoiGoi) == user.UserId
                    || n.MaNguoiNhan == user.UserId
                    || pIds.Contains(user.UserId);
                return isDirectParticipant || allowStaffScope;
            })
            .Take(20)
            .Select(n => new CallHistoryItemDto
            {
                MaCuocGoi = n.MaCuocGoi,
                ContextType = string.IsNullOrWhiteSpace(n.ContextType) ? CallContextType.Incident : n.ContextType,
                ContextId = n.ContextId ?? string.Empty,
                CallerId = n.CallerId ?? n.MaNguoiGoi,
                ParticipantIds = ParseParticipantIds(n.ParticipantIds).OrderBy(x => x).ToList(),
                NguoiGoi = n.NguoiGoi,
                VaiTroNguoiGoi = n.VaiTroNguoiGoi,
                NguoiNhan = n.NguoiNhan,
                VaiTroNguoiNhan = n.VaiTroNguoiNhan,
                LoaiCuocGoi = n.LoaiCuocGoi,
                NoiDungTraoDoi = n.NoiDungTraoDoi,
                ThoiLuongGiay = n.ThoiLuongGiay,
                TrangThai = n.TrangThai,
                ThoiDiem = n.ThoiDiem
            })
            .ToList();

        return ServiceOperationResult<List<CallHistoryItemDto>>.Ok(filtered);
    }

    public async Task<ServiceOperationResult<object>> GetMyCallStatusAsync(UserScopeContext user, CancellationToken ct = default)
    {
        var now = DateTime.UtcNow;
        var restriction = await _db.TrangThaiHanCheCuocGois.AsNoTracking().FirstOrDefaultAsync(r => r.MaNguoiDung == user.UserId, ct);
        var windowStart = now.AddMinutes(-Math.Max(1, _options.CallWindowMinutes));
        var recentCalls = await _db.PhienGoiSuCos.AsNoTracking()
            .Where(c => c.MaNguoiKhoiTao == user.UserId && c.KhoiTaoLuc >= windowStart)
            .OrderByDescending(c => c.KhoiTaoLuc)
            .Select(c => c.KhoiTaoLuc)
            .ToListAsync(ct);

        int cooldownRemaining = 0;
        if (recentCalls.Count > 0)
        {
            var diff = _options.CallCooldownSeconds - (now - recentCalls[0]).TotalSeconds;
            if (diff > 0) cooldownRemaining = (int)Math.Ceiling(diff);
        }

        var isRestricted = restriction != null && restriction.BiHanCheGoi && (restriction.ChanGoiDen == null || restriction.ChanGoiDen > now);
        return ServiceOperationResult<object>.Ok(new
        {
            userId = user.UserId,
            role = user.Role,
            isCallRestricted = isRestricted,
            blockedUntilUtc = isRestricted ? restriction?.ChanGoiDen : null,
            restrictionReason = isRestricted ? restriction?.LyDoHanChe : null,
            warningCount = restriction?.SoLanCanhBao ?? 0,
            violationCount = restriction?.SoLanViPham ?? 0,
            flaggedForReview = restriction?.CanRaSoat ?? false,
            callsInWindow = recentCalls.Count,
            maxCallsPerWindow = _options.MaxCallsPerWindow,
            windowMinutes = _options.CallWindowMinutes,
            cooldownSeconds = _options.CallCooldownSeconds,
            cooldownRemainingSeconds = cooldownRemaining
        });
    }

    public async Task<ServiceOperationResult<object>> ManageUserCallRestrictionAsync(
        UserScopeContext actor,
        int targetUserId,
        ManageCallRestrictionRequestDto req,
        string? ipAddress,
        CancellationToken ct = default)
    {
        if (actor.Role is not ("Admin" or "QuanLy"))
            return ServiceOperationResult<object>.Fail(403, "FORBIDDEN", "Chỉ Admin hoặc Quản lý mới được quản lý hạn chế quyền gọi.");

        if (!actor.IsAdmin && !actor.ManagedBuildingId.HasValue)
            return ServiceOperationResult<object>.Fail(403, "SCOPE_FORBIDDEN", "Tài khoản quản lý chưa được gán phạm vi tòa nhà.");

        var targetUser = await _db.NguoiDungs
            .Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == targetUserId, ct);

        if (targetUser == null)
            return ServiceOperationResult<object>.Fail(404, "USER_NOT_FOUND", "Không tìm thấy người dùng mục tiêu.");

        if (!actor.IsAdmin && CallSignalingEngine.NormalizeRole(targetUser.MaVaiTroNavigation?.TenVaiTro) != "CuDan")
            return ServiceOperationResult<object>.Fail(403, "SCOPE_FORBIDDEN", "Quản lý chỉ được thay đổi quyền gọi của cư dân trong phạm vi mình phụ trách.");

        // Quản lý theo tòa nhà chỉ được quản lý cư dân thuộc tòa nhà của mình
        if (!actor.IsAdmin)
        {
            var actorBuildingId = actor.ManagedBuildingId.GetValueOrDefault();
            var targetBuilding = await (
                from cd in _db.CuDans.AsNoTracking()
                join cdhd in _db.CuDanHopDongs.AsNoTracking() on cd.MaCuDan equals cdhd.MaCuDan
                join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                where cd.MaNguoiDung == targetUserId && hd.TrangThai == "Đang hiệu lực" && cdhd.NgayChuyenRa == null
                select (int?)p.MaToaNha
            ).FirstOrDefaultAsync(ct);

            if (!targetBuilding.HasValue || targetBuilding.Value != actorBuildingId)
                return ServiceOperationResult<object>.Fail(403, "SCOPE_FORBIDDEN", "Người dùng này không thuộc phạm vi tòa nhà bạn quản lý.");
        }

        var now = DateTime.UtcNow;
        var restriction = await _db.TrangThaiHanCheCuocGois.FirstOrDefaultAsync(r => r.MaNguoiDung == targetUserId, ct);
        var oldState = restriction == null
            ? null
            : new { restriction.BiHanCheGoi, restriction.ChanGoiDen, restriction.SoLanViPham, restriction.CanRaSoat, restriction.MaToaNhaQuanLy };

        if (restriction == null)
        {
            restriction = new TrangThaiHanCheCuocGoi { MaNguoiDung = targetUserId };
            _db.TrangThaiHanCheCuocGois.Add(restriction);
        }

        restriction.BiHanCheGoi = req.IsCallRestricted;
        if (req.IsCallRestricted)
        {
            if (req.BlockedUntilUtc.HasValue)
                restriction.ChanGoiDen = req.BlockedUntilUtc.Value.ToUniversalTime();
            else if (req.BlockMinutes.HasValue && req.BlockMinutes.Value > 0)
                restriction.ChanGoiDen = now.AddMinutes(req.BlockMinutes.Value);
            else
                restriction.ChanGoiDen = null; // Khóa vô thời hạn đến khi mở

            restriction.LyDoHanChe = Truncate(req.Reason ?? $"Bị khóa bởi {actor.FullName}", 300);
            restriction.CanRaSoat = true;
        }
        else
        {
            restriction.ChanGoiDen = null;
            restriction.LyDoHanChe = Truncate(req.Reason ?? $"Đã mở khóa bởi {actor.FullName}", 300);
            if (req.ClearFlag) restriction.CanRaSoat = false;
            if (req.ResetViolations)
            {
                restriction.SoLanViPham = 0;
                restriction.SoLanCanhBao = 0;
            }
        }

        if (req.UpdateManagedBuilding && actor.IsAdmin)
        {
            restriction.MaToaNhaQuanLy = req.ManagedBuildingId;
        }

        restriction.CapNhatBoi = actor.UserId;
        restriction.CapNhatLuc = now;
        await _db.SaveChangesAsync(ct);

        var action = req.IsCallRestricted ? IncidentCallAuditActions.UserCallRestricted : IncidentCallAuditActions.UserCallUnrestricted;
        await RecordAuditAsync(actor.UserId, action, "TrangThaiHanCheCuocGoi", targetUserId.ToString(),
            oldState,
            new { restriction.BiHanCheGoi, restriction.ChanGoiDen, restriction.LyDoHanChe, restriction.SoLanViPham, restriction.CanRaSoat, restriction.MaToaNhaQuanLy },
            ipAddress, ct);

        await _hubContext.Clients.Group($"user_{targetUserId}").SendAsync("CallRestrictionUpdated", new
        {
            isCallRestricted = restriction.BiHanCheGoi,
            blockedUntilUtc = restriction.ChanGoiDen,
            reason = restriction.LyDoHanChe
        }, ct);

        return ServiceOperationResult<object>.Ok(new
        {
            userId = targetUserId,
            fullName = targetUser.HoTen,
            isCallRestricted = restriction.BiHanCheGoi,
            blockedUntilUtc = restriction.ChanGoiDen,
            violationCount = restriction.SoLanViPham,
            warningCount = restriction.SoLanCanhBao,
            flaggedForReview = restriction.CanRaSoat,
            reason = restriction.LyDoHanChe,
            managedBuildingId = restriction.MaToaNhaQuanLy
        }, req.IsCallRestricted ? "Đã áp dụng hạn chế quyền gọi." : "Đã mở khóa quyền gọi cho tài khoản.");
    }

    public async Task<ServiceOperationResult<object>> GetRestrictionsAsync(UserScopeContext actor, bool onlyFlagged, CancellationToken ct = default)
    {
        if (!actor.IsStaff)
            return ServiceOperationResult<object>.Fail(403, "FORBIDDEN", "Không có quyền truy cập.");

        if (!actor.IsAdmin && (!actor.ManagedBuildingId.HasValue || actor.Role != "QuanLy"))
            return ServiceOperationResult<object>.Fail(403, "SCOPE_FORBIDDEN", "Chỉ Admin hoặc Quản lý đã được gán tòa nhà mới được xem danh sách hạn chế.");

        var query = from r in _db.TrangThaiHanCheCuocGois.AsNoTracking()
                    join u in _db.NguoiDungs.AsNoTracking() on r.MaNguoiDung equals u.MaNguoiDung
                    join vt in _db.VaiTros.AsNoTracking() on u.MaVaiTro equals vt.MaVaiTro
                    select new { r, u, vt };

        if (onlyFlagged)
            query = query.Where(x => x.r.CanRaSoat || x.r.BiHanCheGoi || x.r.SoLanViPham > 0);

        if (!actor.IsAdmin)
        {
            var buildingId = actor.ManagedBuildingId!.Value;
            query = query.Where(x =>
                (x.vt.TenVaiTro == "CuDan" || x.vt.TenVaiTro.Contains("Cư dân"))
                && (from cd in _db.CuDans.AsNoTracking()
                 join cdhd in _db.CuDanHopDongs.AsNoTracking() on cd.MaCuDan equals cdhd.MaCuDan
                 join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                 join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                 where cd.MaNguoiDung == x.u.MaNguoiDung
                       && hd.TrangThai == "Đang hiệu lực"
                       && cdhd.NgayChuyenRa == null
                       && p.MaToaNha == buildingId
                 select cd.MaCuDan).Any());
        }

        var items = await query.OrderByDescending(x => x.r.CapNhatLuc).Take(100).Select(x => new
        {
            userId = x.u.MaNguoiDung,
            username = x.u.TenDangNhap,
            fullName = x.u.HoTen,
            role = x.vt.TenVaiTro,
            isCallRestricted = x.r.BiHanCheGoi,
            blockedUntilUtc = x.r.ChanGoiDen,
            violationCount = x.r.SoLanViPham,
            warningCount = x.r.SoLanCanhBao,
            flaggedForReview = x.r.CanRaSoat,
            reason = x.r.LyDoHanChe,
            managedBuildingId = x.r.MaToaNhaQuanLy,
            updatedAtUtc = x.r.CapNhatLuc
        }).ToListAsync(ct);

        return ServiceOperationResult<object>.Ok(items);
    }

    public async Task<ServiceOperationResult<object>> GetAuditLogsAsync(UserScopeContext actor, int take, string? actionFilter, CancellationToken ct = default)
    {
        if (!actor.IsAdmin)
            return ServiceOperationResult<object>.Fail(403, "FORBIDDEN", "Chỉ Admin mới được xem nhật ký truy vết toàn hệ thống.");

        var limit = Math.Clamp(take, 1, 200);
        var query = from log in _db.NhatKyKiemToans.AsNoTracking()
                    join u in _db.NguoiDungs.AsNoTracking() on log.MaNguoiDung equals u.MaNguoiDung into uGrp
                    from u in uGrp.DefaultIfEmpty()
                    where log.TenDoiTuong == "PhieuSuCo" || log.TenDoiTuong == "PhienGoiSuCo" || log.TenDoiTuong == "TrangThaiHanCheCuocGoi"
                    select new { log, ActorName = u != null ? u.HoTen : "System" };

        if (!string.IsNullOrWhiteSpace(actionFilter))
        {
            var f = actionFilter.Trim();
            query = query.Where(x => x.log.HanhDong.Contains(f));
        }

        var logs = await query.OrderByDescending(x => x.log.ThoiDiemTao).Take(limit).Select(x => new
        {
            auditId = x.log.MaNhatKy,
            userId = x.log.MaNguoiDung,
            actorName = x.ActorName,
            action = x.log.HanhDong,
            entityType = x.log.TenDoiTuong,
            entityId = x.log.MaDoiTuong,
            oldValue = x.log.GiaTriCu,
            newValue = x.log.GiaTriMoi,
            ipAddress = x.log.DiaChiIp,
            createdAtUtc = x.log.ThoiDiemTao
        }).ToListAsync(ct);

        return ServiceOperationResult<object>.Ok(logs);
    }

    public async Task<bool> ValidateHubSessionAccessAsync(int userId, string sessionId, string channelToken, CancellationToken ct = default)
    {
        if (userId <= 0 || string.IsNullOrWhiteSpace(sessionId) || string.IsNullOrWhiteSpace(channelToken))
            return false;

        var user = await _db.NguoiDungs.AsNoTracking().Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == userId && u.DangHoatDong, ct);
        if (user == null) return false;

        var session = await _db.PhienGoiSuCos.AsNoTracking().FirstOrDefaultAsync(c => c.MaPhienGoi == sessionId, ct);
        if (session == null || !CallSessionStatus.IsActive(session.TrangThai))
            return false;

        var expectedBytes = Encoding.UTF8.GetBytes(session.ChannelToken);
        var providedBytes = Encoding.UTF8.GetBytes(channelToken.Trim());
        if (expectedBytes.Length != providedBytes.Length || !CryptographicOperations.FixedTimeEquals(expectedBytes, providedBytes))
            return false;

        if (session.MaNguoiKhoiTao == userId || session.MaNguoiTiepNhan == userId)
            return true;

        // Token/session chỉ được dùng bởi hai người tham gia đã xác lập trong DB.
        // Nhân sự cùng tòa nhà phải nhận cuộc gọi qua API Accept trước khi được vào media channel.
        return false;
    }

    public async Task<bool> TryAcquireSignalPermitAsync(int userId, CancellationToken ct = default)
    {
        if (userId <= 0) return false;
        var now = DateTime.UtcNow;
        var windowSeconds = Math.Max(1, _options.SignalRateWindowSeconds);
        var limit = Math.Max(1, _options.MaxSignalsPerWindow);
        var cutoff = now.AddSeconds(-windowSeconds);

        var incremented = await _db.GioiHanTinHieuCuocGois
            .Where(x => x.MaNguoiDung == userId && x.BatDauCuaSoUtc >= cutoff && x.SoLuong < limit)
            .ExecuteUpdateAsync(setters => setters.SetProperty(x => x.SoLuong, x => x.SoLuong + 1), ct);
        if (incremented > 0) return true;

        var activeWindow = await _db.GioiHanTinHieuCuocGois.AsNoTracking()
            .AnyAsync(x => x.MaNguoiDung == userId && x.BatDauCuaSoUtc >= cutoff, ct);
        if (activeWindow) return false;

        var reset = await _db.GioiHanTinHieuCuocGois
            .Where(x => x.MaNguoiDung == userId && x.BatDauCuaSoUtc < cutoff)
            .ExecuteUpdateAsync(setters => setters
                .SetProperty(x => x.BatDauCuaSoUtc, now)
                .SetProperty(x => x.SoLuong, 1), ct);
        if (reset > 0) return true;

        var fresh = new GioiHanTinHieuCuocGoi { MaNguoiDung = userId, BatDauCuaSoUtc = now, SoLuong = 1 };
        _db.GioiHanTinHieuCuocGois.Add(fresh);
        try
        {
            await _db.SaveChangesAsync(ct);
            return true;
        }
        catch (DbUpdateException)
        {
            _db.Entry(fresh).State = EntityState.Detached;
            // Another worker inserted the first row. Retry the conditional atomic increment once.
            var retryNow = DateTime.UtcNow;
            var retryCutoff = retryNow.AddSeconds(-windowSeconds);
            var retry = await _db.GioiHanTinHieuCuocGois
                .Where(x => x.MaNguoiDung == userId && x.BatDauCuaSoUtc >= retryCutoff && x.SoLuong < limit)
                .ExecuteUpdateAsync(setters => setters.SetProperty(x => x.SoLuong, x => x.SoLuong + 1), ct);
            return retry > 0;
        }
    }

    public async Task<ServiceOperationResult<object>> RelaySecureCallSignalAsync(
        UserScopeContext user,
        string sessionId,
        string channelToken,
        string signalType,
        object? payload,
        string? excludeConnectionId,
        string? ipAddress,
        CancellationToken ct = default)
    {
        var kind = (signalType ?? string.Empty).Trim().ToLowerInvariant();
        if (string.IsNullOrWhiteSpace(sessionId)
            || kind is not ("webrtc_offer" or "webrtc_answer" or "webrtc_ice"))
        {
            return ServiceOperationResult<object>.Fail(400, "INVALID_SIGNAL", "Loại tín hiệu cuộc gọi không hợp lệ.");
        }

        var payloadJson = JsonSerializer.Serialize(payload ?? new { });
        if (Encoding.UTF8.GetByteCount(payloadJson) > 24 * 1024)
        {
            return ServiceOperationResult<object>.Fail(413, "SIGNAL_TOO_LARGE", "Tín hiệu cuộc gọi vượt quá giới hạn kích thước.");
        }

        if (!await ValidateHubSessionAccessAsync(user.UserId, sessionId, channelToken, ct))
        {
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo", sessionId, null, new { reason = "SignalAccessDenied", kind }, ipAddress, ct);
            return ServiceOperationResult<object>.Fail(403, "CALL_SESSION_FORBIDDEN", "Không được phép gửi tín hiệu trên phiên gọi này.");
        }

        if (!await TryAcquireSignalPermitAsync(user.UserId, ct))
        {
            await RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo", sessionId, null, new { reason = "SignalRateLimited", kind }, ipAddress, ct);
            return ServiceOperationResult<object>.Fail(429, "SIGNAL_RATE_LIMITED", "Bạn đang gửi tín hiệu quá nhanh. Vui lòng thử lại sau.", retryAfterSeconds: 10);
        }

        var now = DateTime.UtcNow;
        var entity = new PhienGoiTinHieu
        {
            MaPhienGoi = sessionId,
            MaNguoiGui = user.UserId,
            LoaiTinHieu = kind,
            PayloadJson = payloadJson,
            TaoLuc = now
        };
        _db.PhienGoiTinHieus.Add(entity);
        await _db.SaveChangesAsync(ct);

        // Đồng thời đẩy sang SignalR group của phiên gọi để Web Admin <-> Flutter trao đổi WebRTC tức thì (không lệch kênh)
        try
        {
            var digest = SHA256.HashData(Encoding.UTF8.GetBytes($"{sessionId.Trim()}:{channelToken.Trim()}"));
            var groupHash = Convert.ToHexString(digest).ToLowerInvariant()[..24];
            var groupName = $"call_ch_{groupHash}";
            var packet = new
            {
                seq = entity.MaTinHieu,
                sessionId,
                signalType = kind,
                fromUserId = user.UserId,
                fromName = user.FullName,
                fromRole = user.Role,
                payload = JsonSerializer.Deserialize<JsonElement>(payloadJson),
                sentAtUtc = now
            };
            if (!string.IsNullOrWhiteSpace(excludeConnectionId))
            {
                await _hubContext.Clients.GroupExcept(groupName, excludeConnectionId).SendAsync("ReceiveSecureCallSignal", packet, ct);
            }
            else
            {
                await _hubContext.Clients.Group(groupName).SendAsync("ReceiveSecureCallSignal", packet, ct);
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không thể phát ReceiveSecureCallSignal cho phiên {SessionId}", sessionId);
        }

        return ServiceOperationResult<object>.Ok(new { signalId = entity.MaTinHieu });
    }

    private async Task<(bool AutoBlocked, int WarningCount, DateTime? BlockedUntilUtc)> ApplyViolationPenaltyAsync(
        int userId,
        int incrementBy,
        int explicitBlockMinutes,
        string reason,
        int? actorUserId,
        string? ipAddress,
        CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        var exists = await _db.TrangThaiHanCheCuocGois.AsNoTracking()
            .AnyAsync(r => r.MaNguoiDung == userId, ct);
        if (!exists)
        {
            var initial = new TrangThaiHanCheCuocGoi { MaNguoiDung = userId };
            _db.TrangThaiHanCheCuocGois.Add(initial);
            try
            {
                await _db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                _db.Entry(initial).State = EntityState.Detached;
                // Another worker created the user's row concurrently.
            }
        }

        var increment = Math.Max(0, incrementBy);
        var changed = await _db.TrangThaiHanCheCuocGois
            .Where(r => r.MaNguoiDung == userId)
            .ExecuteUpdateAsync(setters => setters
                .SetProperty(r => r.SoLanViPham, r => r.SoLanViPham + increment)
                .SetProperty(r => r.SoLanCanhBao, r => r.SoLanCanhBao + increment)
                .SetProperty(r => r.LanViPhamCuoi, now)
                .SetProperty(r => r.CapNhatLuc, now)
                .SetProperty(r => r.CapNhatBoi, actorUserId), ct);
        if (changed == 0)
            return (false, 0, null);

        var restriction = await _db.TrangThaiHanCheCuocGois.AsNoTracking()
            .FirstAsync(r => r.MaNguoiDung == userId, ct);

        // Đã gỡ bỏ hoàn toàn cơ chế tự động khóa spam / khóa cứng 30 phút.
        // Chỉ ghi nhận cảnh báo vào lịch sử để Admin chủ động xử phạt linh hoạt qua user_spam_penalties.
        await RecordAuditAsync(userId, "CallViolationLogged", "TrangThaiHanCheCuocGoi",
            userId.ToString(), null,
            new { restriction.SoLanViPham, restriction.SoLanCanhBao, Reason = Truncate(reason, 300) },
            ipAddress, ct);

        return (false, restriction.SoLanCanhBao, null);
    }

    private static HashSet<int> ParseParticipantIds(string? rawJson)
    {
        var set = new HashSet<int>();
        if (string.IsNullOrWhiteSpace(rawJson)) return set;
        try
        {
            var list = JsonSerializer.Deserialize<List<int>>(rawJson);
            if (list != null)
            {
                foreach (var id in list)
                    if (id > 0) set.Add(id);
            }
        }
        catch { }
        return set;
    }

    private static string SerializeParticipantIds(IEnumerable<int> ids)
    {
        var sorted = ids.Where(id => id > 0).Distinct().OrderBy(id => id).ToList();
        return JsonSerializer.Serialize(sorted);
    }

    private async Task PersistCallHistorySummaryAsync(PhienGoiSuCo session, string? receiverName, CancellationToken ct)
    {
        // Cuộc gọi riêng tư social_chat tuyệt đối KHÔNG ghi vào bảng NhatKyCuocGoi nghiệp vụ (chỉ ghi trong chat_messages của phòng đó)
        var resolvedContextType = CallContextType.Normalize(session.ContextType, session.LoaiYeuCau, session.MaPhieuSuCo, session.MaPhongChat);
        if (resolvedContextType == CallContextType.SocialChat)
        {
            return;
        }

        try
        {
            var resolvedContextId = !string.IsNullOrWhiteSpace(session.ContextId)
                ? session.ContextId
                : (session.MaPhieuSuCo.HasValue ? session.MaPhieuSuCo.Value.ToString() : $"ROOM-{session.MaPhong}");
            var participants = ParseParticipantIds(session.ParticipantIds);
            participants.Add(session.MaNguoiKhoiTao);
            if (session.MaNguoiTiepNhan.HasValue) participants.Add(session.MaNguoiTiepNhan.Value);
            if (session.MaNguoiNhan.HasValue) participants.Add(session.MaNguoiNhan.Value);
            var participantsJson = SerializeParticipantIds(participants);

            var summaryPrefix = session.MaPhieuSuCo.HasValue
                ? $"Sự cố #{session.MaPhieuSuCo}"
                : $"Tư vấn thuê phòng {(session.MaPhongNavigation?.KyHieuPhong ?? resolvedContextId)}";
            var existing = await _db.NhatKyCuocGois.FirstOrDefaultAsync(n => n.MaCuocGoi == session.MaPhienGoi, ct);
            if (existing == null)
            {
                _db.NhatKyCuocGois.Add(new NhatKyCuocGoi
                {
                    MaCuocGoi = session.MaPhienGoi,
                    MaNguoiGoi = session.MaNguoiKhoiTao,
                    MaNguoiNhan = session.MaNguoiTiepNhan ?? session.MaNguoiNhan,
                    MaPhong = session.MaPhong,
                    ContextType = resolvedContextType,
                    ContextId = resolvedContextId,
                    CallerId = session.CallerId ?? session.MaNguoiKhoiTao,
                    ParticipantIds = participantsJson,
                    NguoiGoi = session.MaNguoiKhoiTaoNavigation?.HoTen ?? $"User #{session.MaNguoiKhoiTao}",
                    VaiTroNguoiGoi = CallSignalingEngine.NormalizeRole(session.MaNguoiKhoiTaoNavigation?.MaVaiTroNavigation?.TenVaiTro),
                    NguoiNhan = receiverName ?? session.VaiTroMucTieu,
                    VaiTroNguoiNhan = session.VaiTroMucTieu,
                    LoaiCuocGoi = session.LoaiCuocGoi,
                    NoiDungTraoDoi = $"{summaryPrefix} ({session.LyDoKetThuc ?? session.TrangThai})",
                    ThoiLuongGiay = session.ThoiLuongGiay,
                    TrangThai = session.TrangThai,
                    ThoiDiem = session.KhoiTaoLuc
                });
            }
            else
            {
                existing.MaNguoiNhan = session.MaNguoiTiepNhan ?? session.MaNguoiNhan ?? existing.MaNguoiNhan;
                existing.ContextType = resolvedContextType;
                existing.ContextId = resolvedContextId;
                existing.CallerId = session.CallerId ?? session.MaNguoiKhoiTao;
                existing.ParticipantIds = participantsJson;
                if (!string.IsNullOrWhiteSpace(receiverName)) existing.NguoiNhan = receiverName;
                existing.ThoiLuongGiay = Math.Max(existing.ThoiLuongGiay, session.ThoiLuongGiay);
                existing.TrangThai = session.TrangThai;
                existing.NoiDungTraoDoi = $"{summaryPrefix} ({session.LyDoKetThuc ?? session.TrangThai})";
            }
            await _db.SaveChangesAsync(ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không thể đồng bộ NhatKyCuocGoi cho phiên {SessionId}", session.MaPhienGoi);
        }
    }

    private async Task NotifyBuildingDutyAsync(int buildingId, string eventName, object payload, CancellationToken ct)
    {
        try
        {
            await _hubContext.Clients.Group($"duty_building_{buildingId}").SendAsync(eventName, payload, ct);
            await _hubContext.Clients.Group("duty_global_admin").SendAsync(eventName, payload, ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không thể phát sự kiện SignalR {EventName} tới phạm vi tòa nhà {BuildingId}", eventName, buildingId);
        }
    }

    private async Task NotifyCallTargetAsync(int buildingId, string targetRole, string eventName, object payload, CancellationToken ct)
    {
        try
        {
            await _hubContext.Clients.Group($"duty_building_{buildingId}_{targetRole}").SendAsync(eventName, payload, ct);
            if (string.Equals(targetRole, "KyThuat", StringComparison.OrdinalIgnoreCase))
            {
                await _hubContext.Clients.Group($"duty_building_{buildingId}_QuanLy").SendAsync(eventName, payload, ct);
            }
            await _hubContext.Clients.Group("duty_global_admin").SendAsync(eventName, payload, ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không thể định tuyến cuộc gọi tới vai trò {Role} tại tòa nhà {BuildingId}", targetRole, buildingId);
        }
    }

    private async Task AppendSocialCallChatLogAsync(PhienGoiSuCo session, int actorUserId, string summaryText, CancellationToken ct)
    {
        if (!session.MaPhongChat.HasValue || session.MaPhongChat.Value <= 0) return;
        try
        {
            var now = DateTime.UtcNow;
            var msg = new ChatMessage
            {
                RoomId = session.MaPhongChat.Value,
                SenderId = actorUserId,
                MessageType = "call",
                Content = summaryText,
                CreatedAt = now
            };
            _db.ChatMessages.Add(msg);
            var room = await _db.ChatRooms.FirstOrDefaultAsync(r => r.Id == session.MaPhongChat.Value, ct);
            if (room != null) room.UpdatedAt = now;
            await _db.SaveChangesAsync(ct);

            await _hubContext.Clients.All.SendAsync("ChatMessageCreated", new
            {
                roomId = session.MaPhongChat.Value,
                messageId = msg.Id,
                senderId = actorUserId
            }, ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Could not append call status log to chat room {RoomId}", session.MaPhongChat);
        }
    }

    private static CallSessionDto ToCallDto(PhienGoiSuCo session, string? receiverName, bool includeSecret)
    {
        var roomCode = session.MaPhongNavigation?.KyHieuPhong ?? string.Empty;
        var ticketCode = session.MaPhieuSuCoNavigation?.SoPhieuSuCo
            ?? (session.LoaiYeuCau == CallPurpose.SocialChat
                ? (session.MaPhongChat.HasValue ? $"CHAT-{session.MaPhongChat.Value}" : "CHAT")
                : (session.LoaiYeuCau == CallPurpose.RentalInquiry ? $"TV-{roomCode}" : string.Empty));
        return new CallSessionDto
        {
            SessionId = session.MaPhienGoi,
            IncidentId = session.MaPhieuSuCo,
            TicketCode = ticketCode,
            CallPurpose = string.IsNullOrWhiteSpace(session.LoaiYeuCau) ? CallPurpose.Maintenance : session.LoaiYeuCau,
            ContextType = CallContextType.Normalize(session.ContextType, session.LoaiYeuCau, session.MaPhieuSuCo, session.MaPhongChat),
            ContextId = session.ContextId ?? string.Empty,
            CallerId = session.CallerId ?? session.MaNguoiKhoiTao,
            ParticipantIds = ParseParticipantIds(session.ParticipantIds).OrderBy(x => x).ToList(),
            CallPriority = string.IsNullOrWhiteSpace(session.MucDoUuTienGoi) ? CallPriority.PriorityResident : session.MucDoUuTienGoi,
            BuildingId = session.MaToaNha,
            RoomId = session.MaPhong,
            RoomCode = roomCode,
            InitiatorUserId = session.MaNguoiKhoiTao,
            InitiatorName = session.MaNguoiKhoiTaoNavigation?.HoTen ?? $"User #{session.MaNguoiKhoiTao}",
            InitiatorRole = CallSignalingEngine.NormalizeRole(session.MaNguoiKhoiTaoNavigation?.MaVaiTroNavigation?.TenVaiTro),
            ReceiverUserId = session.MaNguoiTiepNhan,
            ReceiverName = receiverName ?? session.MaNguoiTiepNhanNavigation?.HoTen,
            TargetUserId = session.MaNguoiNhan,
            SocialRoomId = session.MaPhongChat,
            TargetRole = session.VaiTroMucTieu,
            CallMode = session.LoaiCuocGoi,
            Status = session.TrangThai,
            ChannelToken = includeSecret ? session.ChannelToken : null,
            SecureChannelGroup = includeSecret ? $"call_ch_{session.ChannelGroupHash}" : null,
            InitiatedAtUtc = session.KhoiTaoLuc,
            ConnectedAtUtc = session.KetNoiLuc,
            EndedAtUtc = session.KetThucLuc,
            DurationSeconds = session.ThoiLuongGiay,
            EndReason = session.LyDoKetThuc
        };
    }
}
