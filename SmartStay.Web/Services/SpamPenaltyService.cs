using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Services;

public sealed class SpamPenaltyViewDto
{
    public long Id { get; set; }
    public int UserId { get; set; }
    public string UserName { get; set; } = string.Empty;
    public string UserPhone { get; set; } = string.Empty;
    public string? RoomCode { get; set; }
    public string Scope { get; set; } = "all"; // chat | call | all
    public string DurationPreset { get; set; } = "1h";
    public int? CustomHours { get; set; }
    public bool IsPermanent { get; set; }
    public DateTime? LockedUntilUtc { get; set; }
    public string Reason { get; set; } = string.Empty;
    public int IssuedBy { get; set; }
    public string IssuedByName { get; set; } = string.Empty;
    public DateTime IssuedAtUtc { get; set; }
    public DateTime? RevokedAtUtc { get; set; }
    public string? RevokedByName { get; set; }
    public string? RevokeNote { get; set; }
    public int? IncidentId { get; set; }
    public bool IsActive { get; set; }
}

public sealed class IssueSpamPenaltyRequest
{
    public int UserId { get; set; }
    public string Scope { get; set; } = "all"; // chat | call | all
    public string DurationPreset { get; set; } = "1h"; // 1h | 6h | 24h | 3d | 7d | custom | permanent
    public int? CustomHours { get; set; }
    public string Reason { get; set; } = string.Empty;
    public int? IncidentId { get; set; }
}

public interface ISpamPenaltyService
{
    Task<SpamPenaltyViewDto?> GetActivePenaltyAsync(int userId, string requiredScope, CancellationToken ct = default);
    Task<List<SpamPenaltyViewDto>> GetActivePenaltiesForUserAsync(int userId, CancellationToken ct = default);
    Task<List<SpamPenaltyViewDto>> GetPenaltiesAsync(bool activeOnly, string? search, CancellationToken ct = default);
    Task<(bool Success, string? ErrorMessage, SpamPenaltyViewDto? Penalty)> IssuePenaltyAsync(int actorUserId, IssueSpamPenaltyRequest req, string? ipAddress, CancellationToken ct = default);
    Task<(bool Success, string? ErrorMessage, SpamPenaltyViewDto? Penalty)> RevokePenaltyAsync(int actorUserId, long penaltyId, string? note, string? ipAddress, CancellationToken ct = default);
    string FormatBlockedMessage(SpamPenaltyViewDto penalty, string requiredScope);
}

public sealed class SpamPenaltyService : ISpamPenaltyService
{
    private readonly SmartStayDbContext _db;

    public SpamPenaltyService(SmartStayDbContext db)
    {
        _db = db;
    }

    public static string NormalizeScope(string? raw)
    {
        var v = (raw ?? string.Empty).Trim().ToLowerInvariant();
        return v switch
        {
            "chat" => "chat",
            "call" => "call",
            "all" => "all",
            _ => string.Empty
        };
    }

    public static (bool Valid, string Preset, int? CustomHours, bool IsPermanent, DateTime? LockedUntilUtc, string? Error) ParseDuration(
        string? rawPreset,
        int? customHours,
        DateTime nowUtc)
    {
        var preset = (rawPreset ?? string.Empty).Trim().ToLowerInvariant();
        return preset switch
        {
            "1h" => (true, "1h", null, false, nowUtc.AddHours(1), null),
            "6h" => (true, "6h", null, false, nowUtc.AddHours(6), null),
            "24h" => (true, "24h", null, false, nowUtc.AddHours(24), null),
            "3d" => (true, "3d", null, false, nowUtc.AddDays(3), null),
            "7d" => (true, "7d", null, false, nowUtc.AddDays(7), null),
            "permanent" => (true, "permanent", null, true, null, null),
            "custom" => customHours is >= 1 and <= 8760
                ? (true, "custom", customHours.Value, false, nowUtc.AddHours(customHours.Value), null)
                : (false, "custom", customHours, false, null, "Số giờ tùy chỉnh phải từ 1 đến 8760 giờ."),
            _ => (false, preset, customHours, false, null, "Thời hạn khóa không hợp lệ (chọn 1h, 6h, 24h, 3d, 7d, custom hoặc permanent).")
        };
    }

    private static DateTime AsUtc(DateTime dt) =>
        dt.Kind == DateTimeKind.Utc ? dt : DateTime.SpecifyKind(dt, DateTimeKind.Utc);

    public string FormatBlockedMessage(SpamPenaltyViewDto penalty, string requiredScope)
    {
        var scopeLabel = penalty.Scope switch
        {
            "chat" => "nhắn tin",
            "call" => "gọi điện / video",
            _ => requiredScope == "call" ? "gọi điện / video và nhắn tin" : "nhắn tin và gọi điện"
        };

        var reasonText = string.IsNullOrWhiteSpace(penalty.Reason) ? "Vi phạm quy định cộng đồng" : penalty.Reason.Trim();
        if (penalty.IsPermanent)
        {
            return $"Tài khoản của bạn đang bị khóa vĩnh viễn tính năng {scopeLabel}. Lý do: {reasonText}. Vui lòng liên hệ Ban Quản Lý nếu cần hỗ trợ.";
        }

        var vnTime = penalty.LockedUntilUtc.HasValue
            ? AsUtc(penalty.LockedUntilUtc.Value).AddHours(7)
            : DateTime.UtcNow.AddHours(7);
        return $"Tài khoản của bạn đang bị khóa tính năng {scopeLabel} đến {vnTime:HH:mm dd/MM/yyyy}. Lý do: {reasonText}.";
    }

    public async Task<SpamPenaltyViewDto?> GetActivePenaltyAsync(int userId, string requiredScope, CancellationToken ct = default)
    {
        var normScope = NormalizeScope(requiredScope);
        if (string.IsNullOrEmpty(normScope)) normScope = "all";
        var now = DateTime.UtcNow;

        var rows = await _db.UserSpamPenalties.AsNoTracking()
            .Where(p => p.UserId == userId
                && p.RevokedAt == null
                && (p.IsPermanent || (p.LockedUntil != null && p.LockedUntil > now))
                && (p.Scope == "all" || p.Scope == normScope))
            .OrderByDescending(p => p.IsPermanent)
            .ThenByDescending(p => p.LockedUntil)
            .ThenByDescending(p => p.IssuedAt)
            .Take(1)
            .ToListAsync(ct);

        var entity = rows.FirstOrDefault();
        if (entity == null) return null;

        return new SpamPenaltyViewDto
        {
            Id = entity.Id,
            UserId = entity.UserId,
            Scope = entity.Scope,
            DurationPreset = entity.DurationPreset,
            CustomHours = entity.CustomHours,
            IsPermanent = entity.IsPermanent,
            LockedUntilUtc = entity.LockedUntil.HasValue ? AsUtc(entity.LockedUntil.Value) : null,
            Reason = entity.Reason,
            IssuedBy = entity.IssuedBy,
            IssuedAtUtc = AsUtc(entity.IssuedAt),
            IncidentId = entity.IncidentId,
            IsActive = true
        };
    }

    public async Task<List<SpamPenaltyViewDto>> GetActivePenaltiesForUserAsync(int userId, CancellationToken ct = default)
    {
        var now = DateTime.UtcNow;
        var list = await _db.UserSpamPenalties.AsNoTracking()
            .Where(p => p.UserId == userId
                && p.RevokedAt == null
                && (p.IsPermanent || (p.LockedUntil != null && p.LockedUntil > now)))
            .OrderByDescending(p => p.IsPermanent)
            .ThenByDescending(p => p.LockedUntil)
            .ToListAsync(ct);

        return list.Select(entity => new SpamPenaltyViewDto
        {
            Id = entity.Id,
            UserId = entity.UserId,
            Scope = entity.Scope,
            DurationPreset = entity.DurationPreset,
            CustomHours = entity.CustomHours,
            IsPermanent = entity.IsPermanent,
            LockedUntilUtc = entity.LockedUntil.HasValue ? AsUtc(entity.LockedUntil.Value) : null,
            Reason = entity.Reason,
            IssuedBy = entity.IssuedBy,
            IssuedAtUtc = AsUtc(entity.IssuedAt),
            IncidentId = entity.IncidentId,
            IsActive = true
        }).ToList();
    }

    public async Task<List<SpamPenaltyViewDto>> GetPenaltiesAsync(bool activeOnly, string? search, CancellationToken ct = default)
    {
        var now = DateTime.UtcNow;
        var query = _db.UserSpamPenalties.AsNoTracking()
            .Include(p => p.User)
            .Include(p => p.IssuedByUser)
            .Include(p => p.RevokedByUser)
            .AsQueryable();

        if (activeOnly)
        {
            query = query.Where(p => p.RevokedAt == null && (p.IsPermanent || (p.LockedUntil != null && p.LockedUntil > now)));
        }

        var rows = await query
            .OrderByDescending(p => p.IssuedAt)
            .Take(200)
            .ToListAsync(ct);

        var userIds = rows.Select(r => r.UserId).Distinct().ToList();
        var roomLookup = await (
            from c in _db.CuDans.AsNoTracking()
            join ch in _db.CuDanHopDongs.AsNoTracking() on c.MaCuDan equals ch.MaCuDan
            join h in _db.HopDongs.AsNoTracking() on ch.MaHopDong equals h.MaHopDong
            join p in _db.Phongs.AsNoTracking() on h.MaPhong equals p.MaPhong
            where userIds.Contains(c.MaNguoiDung) && ch.NgayChuyenRa == null && h.TrangThai == "Đang hiệu lực"
            select new { c.MaNguoiDung, p.KyHieuPhong }
        ).ToListAsync(ct);

        var roomByUser = roomLookup
            .GroupBy(x => x.MaNguoiDung)
            .ToDictionary(g => g.Key, g => g.First().KyHieuPhong);

        var result = rows.Select(entity =>
        {
            var isActive = entity.RevokedAt == null && (entity.IsPermanent || (entity.LockedUntil.HasValue && AsUtc(entity.LockedUntil.Value) > now));
            return new SpamPenaltyViewDto
            {
                Id = entity.Id,
                UserId = entity.UserId,
                UserName = entity.User?.HoTen ?? $"User #{entity.UserId}",
                UserPhone = entity.User?.SoDienThoai ?? string.Empty,
                RoomCode = roomByUser.TryGetValue(entity.UserId, out var rc) ? rc : null,
                Scope = entity.Scope,
                DurationPreset = entity.DurationPreset,
                CustomHours = entity.CustomHours,
                IsPermanent = entity.IsPermanent,
                LockedUntilUtc = entity.LockedUntil.HasValue ? AsUtc(entity.LockedUntil.Value) : null,
                Reason = entity.Reason,
                IssuedBy = entity.IssuedBy,
                IssuedByName = entity.IssuedByUser?.HoTen ?? "Quản trị viên",
                IssuedAtUtc = AsUtc(entity.IssuedAt),
                RevokedAtUtc = entity.RevokedAt.HasValue ? AsUtc(entity.RevokedAt.Value) : null,
                RevokedByName = entity.RevokedByUser?.HoTen,
                RevokeNote = entity.RevokeNote,
                IncidentId = entity.IncidentId,
                IsActive = isActive
            };
        }).ToList();

        if (!string.IsNullOrWhiteSpace(search))
        {
            var q = search.Trim().ToLowerInvariant();
            result = result.Where(x =>
                x.UserName.ToLowerInvariant().Contains(q)
                || x.UserPhone.ToLowerInvariant().Contains(q)
                || (x.RoomCode?.ToLowerInvariant().Contains(q) ?? false)
                || x.Reason.ToLowerInvariant().Contains(q)).ToList();
        }

        return result;
    }

    public async Task<(bool Success, string? ErrorMessage, SpamPenaltyViewDto? Penalty)> IssuePenaltyAsync(
        int actorUserId,
        IssueSpamPenaltyRequest req,
        string? ipAddress,
        CancellationToken ct = default)
    {
        if (req.UserId <= 0)
            return (false, "Thiếu mã tài khoản cần xử phạt.", null);

        var scope = NormalizeScope(req.Scope);
        if (string.IsNullOrEmpty(scope))
            return (false, "Phạm vi phạt không hợp lệ (chọn chat, call hoặc all).", null);

        var reason = (req.Reason ?? string.Empty).Trim();
        if (string.IsNullOrWhiteSpace(reason) || reason.Length > 500)
            return (false, "Vui lòng nhập lý do xử phạt (từ 1 đến 500 ký tự).", null);

        var now = DateTime.UtcNow;
        var parsed = ParseDuration(req.DurationPreset, req.CustomHours, now);
        if (!parsed.Valid)
            return (false, parsed.Error, null);

        var targetUser = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .FirstOrDefaultAsync(u => u.MaNguoiDung == req.UserId, ct);
        if (targetUser == null)
            return (false, "Không tìm thấy tài khoản cư dân.", null);

        var targetRole = SmartStay.Web.Hubs.CallSignalingEngine.NormalizeRole(targetUser.MaVaiTroNavigation?.TenVaiTro);
        if (targetRole == "Admin")
            return (false, "Không thể áp dụng khóa spam lên tài khoản Quản trị viên.", null);

        var entity = new UserSpamPenalty
        {
            UserId = req.UserId,
            Scope = scope,
            DurationPreset = parsed.Preset,
            CustomHours = parsed.CustomHours,
            IsPermanent = parsed.IsPermanent,
            LockedUntil = parsed.LockedUntilUtc,
            Reason = reason,
            IssuedBy = actorUserId,
            IssuedAt = now,
            IncidentId = req.IncidentId
        };
        _db.UserSpamPenalties.Add(entity);
        await _db.SaveChangesAsync(ct);

        var dto = new SpamPenaltyViewDto
        {
            Id = entity.Id,
            UserId = entity.UserId,
            UserName = targetUser.HoTen,
            UserPhone = targetUser.SoDienThoai ?? string.Empty,
            Scope = entity.Scope,
            DurationPreset = entity.DurationPreset,
            CustomHours = entity.CustomHours,
            IsPermanent = entity.IsPermanent,
            LockedUntilUtc = entity.LockedUntil,
            Reason = entity.Reason,
            IssuedBy = entity.IssuedBy,
            IssuedAtUtc = entity.IssuedAt,
            IncidentId = entity.IncidentId,
            IsActive = true
        };

        try
        {
            _db.ThongBaos.Add(new ThongBao
            {
                TieuDe = "Thông báo hạn chế tài khoản do vi phạm / Spam",
                NoiDung = FormatBlockedMessage(dto, scope),
                PhamViNhan = "CaNhan",
                MaNguoiNhan = entity.UserId,
                TrangThai = "DaCongBo",
                ThoiDiemCongBo = now,
                NguoiTao = actorUserId,
                ThoiDiemTao = now
            });
            _db.NhatKyKiemToans.Add(new NhatKyKiemToan
            {
                MaNguoiDung = actorUserId,
                HanhDong = "SpamPenaltyIssued",
                TenDoiTuong = "user_spam_penalties",
                MaDoiTuong = entity.Id.ToString(),
                GiaTriMoi = JsonSerializer.Serialize(new { entity.UserId, entity.Scope, entity.DurationPreset, entity.CustomHours, entity.IsPermanent, entity.LockedUntil, entity.Reason, entity.IncidentId }),
                DiaChiIp = ipAddress,
                ThoiDiemTao = now
            });
            await _db.SaveChangesAsync(ct);
        }
        catch
        {
            // Không làm hỏng thao tác phạt nếu ghi log/thông báo phụ gặp lỗi
        }

        return (true, null, dto);
    }

    public async Task<(bool Success, string? ErrorMessage, SpamPenaltyViewDto? Penalty)> RevokePenaltyAsync(
        int actorUserId,
        long penaltyId,
        string? note,
        string? ipAddress,
        CancellationToken ct = default)
    {
        var entity = await _db.UserSpamPenalties
            .Include(p => p.User)
            .FirstOrDefaultAsync(p => p.Id == penaltyId, ct);
        if (entity == null)
            return (false, "Không tìm thấy lệnh xử phạt.", null);

        if (entity.RevokedAt != null)
            return (false, "Lệnh xử phạt này đã được gỡ trước đó.", null);

        var now = DateTime.UtcNow;
        entity.RevokedAt = now;
        entity.RevokedBy = actorUserId;
        entity.RevokeNote = string.IsNullOrWhiteSpace(note) ? "Admin gỡ khóa sớm" : note.Trim();
        await _db.SaveChangesAsync(ct);

        try
        {
            _db.ThongBaos.Add(new ThongBao
            {
                TieuDe = "Tài khoản của bạn đã được mở khóa sớm",
                NoiDung = $"Ban Quản Lý đã gỡ lệnh hạn chế tính năng ({entity.Scope}) cho tài khoản của bạn. Ghi chú: {entity.RevokeNote}.",
                PhamViNhan = "CaNhan",
                MaNguoiNhan = entity.UserId,
                TrangThai = "DaCongBo",
                ThoiDiemCongBo = now,
                NguoiTao = actorUserId,
                ThoiDiemTao = now
            });
            _db.NhatKyKiemToans.Add(new NhatKyKiemToan
            {
                MaNguoiDung = actorUserId,
                HanhDong = "SpamPenaltyRevoked",
                TenDoiTuong = "user_spam_penalties",
                MaDoiTuong = entity.Id.ToString(),
                GiaTriMoi = JsonSerializer.Serialize(new { entity.UserId, entity.Scope, entity.RevokeNote }),
                DiaChiIp = ipAddress,
                ThoiDiemTao = now
            });
            await _db.SaveChangesAsync(ct);
        }
        catch
        {
            // Bỏ qua lỗi log phụ
        }

        return (true, null, new SpamPenaltyViewDto
        {
            Id = entity.Id,
            UserId = entity.UserId,
            UserName = entity.User?.HoTen ?? $"User #{entity.UserId}",
            Scope = entity.Scope,
            DurationPreset = entity.DurationPreset,
            CustomHours = entity.CustomHours,
            IsPermanent = entity.IsPermanent,
            LockedUntilUtc = entity.LockedUntil.HasValue ? AsUtc(entity.LockedUntil.Value) : null,
            Reason = entity.Reason,
            IssuedBy = entity.IssuedBy,
            IssuedAtUtc = AsUtc(entity.IssuedAt),
            RevokedAtUtc = now,
            RevokeNote = entity.RevokeNote,
            IsActive = false
        });
    }
}
