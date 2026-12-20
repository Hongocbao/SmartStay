using System;
using System.Linq;
using System.Security.Claims;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

public sealed class SavePersonalMeterLogRequestDto
{
    public string? RoomCode { get; set; }
    public string? Mode { get; set; } // electric | water | both
    public double ElectricOld { get; set; }
    public double ElectricNew { get; set; }
    public double WaterOld { get; set; }
    public double WaterNew { get; set; }
    public double EstimatedCost { get; set; }
    public string? ConsumptionSummary { get; set; }
    public string? Note { get; set; }
    public string? Source { get; set; }
    public bool SaveToLog { get; set; } = true;
}

/// <summary>
/// Sổ theo dõi chỉ số điện nước cá nhân của cư dân.
/// Đảm bảo cam kết RIÊNG TƯ TUYỆT ĐỐI: gắn cứng với UserId từ Claims/JWT,
/// chỉ chính chủ được đọc/ghi/xóa — KHÔNG gửi về Admin / Ban Quản Lý.
/// </summary>
[Authorize]
[ApiController]
[Route("api/personal-meter-logs")]
public sealed class PersonalMeterLogsApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;

    public PersonalMeterLogsApiController(
        SmartStayDbContext db,
        IIncidentCallSecurityService security)
    {
        _db = db;
        _security = security;
    }

    private async Task<(int UserId, string RoomCode, bool IsStaff)?> ResolveOwnerAsync(CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope != null)
        {
            var cleanRoom = string.IsNullOrWhiteSpace(scope.ActiveRoomCode)
                || scope.ActiveRoomCode.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase)
                ? string.Empty
                : scope.ActiveRoomCode.Trim();
            return (scope.UserId, cleanRoom, scope.IsStaff);
        }

        var rawId = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (int.TryParse(rawId, out var uid) && uid > 0)
        {
            var role = User.FindFirst(ClaimTypes.Role)?.Value ?? "CuDan";
            var isStaff = role is "Admin" or "QuanLy" or "KyThuat";
            var roomClaim = User.FindFirst("RoomCode")?.Value?.Trim();
            var cleanClaim = string.IsNullOrWhiteSpace(roomClaim)
                || roomClaim.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase)
                ? string.Empty
                : roomClaim;
            return (uid, cleanClaim, isStaff);
        }
        return null;
    }

    private IActionResult NoActiveRoomForbidden() => StatusCode(403, new
    {
        success = false,
        errorCode = "NO_ACTIVE_ROOM",
        message = "Tính năng AI Quét & Sổ Công Tơ Điện Nước chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
    });

    [HttpGet]
    public async Task<IActionResult> GetMine(CancellationToken ct)
    {
        var owner = await ResolveOwnerAsync(ct);
        if (owner == null)
            return Unauthorized(new { success = false, message = "Vui lòng đăng nhập để xem sổ chỉ số cá nhân." });

        var (userId, defaultRoom, isStaff) = owner.Value;
        if (!isStaff && string.IsNullOrWhiteSpace(defaultRoom))
            return NoActiveRoomForbidden();

        var rows = await _db.PersonalMeterLogs.AsNoTracking()
            .Where(x => x.UserId == userId)
            .OrderByDescending(x => x.CreatedAt)
            .ThenByDescending(x => x.Id)
            .Take(60)
            .ToListAsync(ct);

        var latest = rows.FirstOrDefault();
        var logEntries = rows.Where(x => x.IsLogEntry).Take(50).Select(MapDto).ToList();
        var effectiveRoom = !string.IsNullOrWhiteSpace(defaultRoom)
            ? defaultRoom
            : (latest?.RoomCode ?? string.Empty);

        // Lấy chỉ số chốt chính thức từ bảng ChiSoSuDung / HoaDon của phòng
        // để Flutter AI Quét Công Tơ KHÔNG bao giờ dùng nhầm bản ghi nháp cũ (VD electricOld = 1).
        object? officialBaseline = null;
        if (!string.IsNullOrWhiteSpace(effectiveRoom))
        {
            var roomEntity = await _db.Phongs.AsNoTracking()
                .FirstOrDefaultAsync(p => p.KyHieuPhong == effectiveRoom, ct);
            if (roomEntity != null)
            {
                var latestElec = await _db.ChiSoSuDungs.AsNoTracking()
                    .Where(c => c.MaPhong == roomEntity.MaPhong && c.MaDichVu == 1)
                    .OrderByDescending(c => c.KyTinhTien)
                    .ThenByDescending(c => c.NgayGhiChiSo)
                    .ThenByDescending(c => c.MaChiSo)
                    .FirstOrDefaultAsync(ct);

                var latestWater = await _db.ChiSoSuDungs.AsNoTracking()
                    .Where(c => c.MaPhong == roomEntity.MaPhong && c.MaDichVu == 2)
                    .OrderByDescending(c => c.KyTinhTien)
                    .ThenByDescending(c => c.NgayGhiChiSo)
                    .ThenByDescending(c => c.MaChiSo)
                    .FirstOrDefaultAsync(ct);

                var latestInvoice = await _db.HoaDons.AsNoTracking()
                    .Include(h => h.MaHopDongNavigation)
                    .Where(h => h.MaHopDongNavigation.MaPhong == roomEntity.MaPhong)
                    .OrderByDescending(h => h.KyTinhTien)
                    .ThenByDescending(h => h.MaHoaDon)
                    .FirstOrDefaultAsync(ct);

                var refDate = latestElec?.NgayGhiChiSo
                    ?? latestWater?.NgayGhiChiSo
                    ?? latestInvoice?.NgayPhatHanh
                    ?? latestInvoice?.KyTinhTien;
                var periodDate = latestInvoice?.KyTinhTien
                    ?? latestElec?.KyTinhTien
                    ?? latestWater?.KyTinhTien;

                if (latestElec != null || latestWater != null || latestInvoice != null)
                {
                    officialBaseline = new
                    {
                        roomCode = effectiveRoom,
                        electricReading = latestElec != null ? (double?)Convert.ToDouble(latestElec.ChiSoHienTai) : null,
                        waterReading = latestWater != null ? (double?)Convert.ToDouble(latestWater.ChiSoHienTai) : null,
                        electricDate = latestElec?.NgayGhiChiSo.ToString("yyyy-MM-dd"),
                        waterDate = latestWater?.NgayGhiChiSo.ToString("yyyy-MM-dd"),
                        lastInvoiceDate = refDate?.ToString("yyyy-MM-dd"),
                        billingPeriodLabel = periodDate != null ? $"{periodDate.Value.Month:D2}/{periodDate.Value.Year}" : null
                    };
                }
            }
        }

        return Ok(new
        {
            success = true,
            userId,
            roomCode = effectiveRoom,
            officialBaseline,
            latestState = latest == null ? null : MapDto(latest),
            logs = logEntries
        });
    }

    [HttpPost]
    public async Task<IActionResult> CreateMine([FromBody] SavePersonalMeterLogRequestDto req, CancellationToken ct)
    {
        var owner = await ResolveOwnerAsync(ct);
        if (owner == null)
            return Unauthorized(new { success = false, message = "Vui lòng đăng nhập để lưu sổ chỉ số cá nhân." });

        var (userId, defaultRoom, isStaff) = owner.Value;
        if (!isStaff && string.IsNullOrWhiteSpace(defaultRoom))
            return NoActiveRoomForbidden();
        var mode = (req.Mode ?? "both").Trim().ToLowerInvariant();
        if (mode is not ("electric" or "water" or "both")) mode = "both";

        var incElec = mode is "electric" or "both";
        var incWater = mode is "water" or "both";
        var elecUsed = incElec && req.ElectricNew >= req.ElectricOld ? (req.ElectricNew - req.ElectricOld) : 0;
        var waterUsed = incWater && req.WaterNew >= req.WaterOld ? (req.WaterNew - req.WaterOld) : 0;

        var summary = string.IsNullOrWhiteSpace(req.ConsumptionSummary)
            ? (mode == "electric"
                ? $"{Math.Round(elecUsed)} kWh điện"
                : mode == "water"
                    ? $"{Math.Round(waterUsed)} m³ nước"
                    : $"{Math.Round(elecUsed)} kWh điện • {Math.Round(waterUsed)} m³ nước")
            : req.ConsumptionSummary.Trim();

        var roomCode = string.IsNullOrWhiteSpace(req.RoomCode) ? defaultRoom : req.RoomCode.Trim();
        var source = string.IsNullOrWhiteSpace(req.Source) ? "Web/App Cá Nhân" : req.Source.Trim();

        // Nếu chỉ lưu nháp trạng thái ô nhập (SaveToLog=false), cập nhật bản ghi nháp gần nhất thay vì tạo rác
        PersonalMeterLog saved;
        if (!req.SaveToLog)
        {
            var draft = await _db.PersonalMeterLogs
                .Where(x => x.UserId == userId && !x.IsLogEntry)
                .OrderByDescending(x => x.Id)
                .FirstOrDefaultAsync(ct);

            if (draft != null)
            {
                draft.RoomCode = roomCode.Length > 32 ? roomCode[..32] : roomCode;
                draft.Mode = mode;
                draft.ElectricOld = req.ElectricOld;
                draft.ElectricNew = req.ElectricNew;
                draft.WaterOld = req.WaterOld;
                draft.WaterNew = req.WaterNew;
                draft.ElectricUsed = elecUsed;
                draft.WaterUsed = waterUsed;
                draft.EstimatedCost = Math.Max(0, req.EstimatedCost);
                draft.ConsumptionSummary = summary.Length > 300 ? summary[..300] : summary;
                draft.Source = source.Length > 80 ? source[..80] : source;
                draft.CreatedAt = DateTime.UtcNow;
                saved = draft;
            }
            else
            {
                saved = BuildEntity(userId, roomCode, mode, req, elecUsed, waterUsed, summary, source, isLogEntry: false);
                _db.PersonalMeterLogs.Add(saved);
            }
        }
        else
        {
            saved = BuildEntity(userId, roomCode, mode, req, elecUsed, waterUsed, summary, source, isLogEntry: true);
            _db.PersonalMeterLogs.Add(saved);
        }

        await _db.SaveChangesAsync(ct);

        var logs = await _db.PersonalMeterLogs.AsNoTracking()
            .Where(x => x.UserId == userId && x.IsLogEntry)
            .OrderByDescending(x => x.CreatedAt)
            .ThenByDescending(x => x.Id)
            .Take(50)
            .ToListAsync(ct);

        return Ok(new
        {
            success = true,
            message = req.SaveToLog
                ? "Đã lưu vào Sổ theo dõi cá nhân trên Supabase (Riêng tư 100%, không gửi Admin)."
                : "Đã lưu tạm chỉ số cá nhân.",
            item = MapDto(saved),
            logs = logs.Select(MapDto).ToList()
        });
    }

    [HttpDelete("{id:long}")]
    public async Task<IActionResult> DeleteMine(long id, CancellationToken ct)
    {
        var owner = await ResolveOwnerAsync(ct);
        if (owner == null)
            return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });

        var (userId, defaultRoom, isStaff) = owner.Value;
        if (!isStaff && string.IsNullOrWhiteSpace(defaultRoom))
            return NoActiveRoomForbidden();
        var row = await _db.PersonalMeterLogs
            .FirstOrDefaultAsync(x => x.Id == id && x.UserId == userId, ct);

        if (row == null)
            return NotFound(new { success = false, message = "Không tìm thấy bản ghi sổ cá nhân thuộc tài khoản của bạn." });

        _db.PersonalMeterLogs.Remove(row);
        await _db.SaveChangesAsync(ct);

        return Ok(new { success = true, deletedId = id });
    }

    private static PersonalMeterLog BuildEntity(
        int userId,
        string roomCode,
        string mode,
        SavePersonalMeterLogRequestDto req,
        double elecUsed,
        double waterUsed,
        string summary,
        string source,
        bool isLogEntry) => new()
        {
            UserId = userId,
            RoomCode = roomCode.Length > 32 ? roomCode[..32] : roomCode,
            Mode = mode,
            ElectricOld = req.ElectricOld,
            ElectricNew = req.ElectricNew,
            WaterOld = req.WaterOld,
            WaterNew = req.WaterNew,
            ElectricUsed = elecUsed,
            WaterUsed = waterUsed,
            EstimatedCost = Math.Max(0, req.EstimatedCost),
            ConsumptionSummary = summary.Length > 300 ? summary[..300] : summary,
            Note = string.IsNullOrWhiteSpace(req.Note) ? null : (req.Note.Trim().Length > 300 ? req.Note.Trim()[..300] : req.Note.Trim()),
            Source = source.Length > 80 ? source[..80] : source,
            IsLogEntry = isLogEntry,
            CreatedAt = DateTime.UtcNow
        };

    private static object MapDto(PersonalMeterLog x) => new
    {
        id = x.Id,
        roomCode = x.RoomCode,
        mode = x.Mode,
        modeLabel = x.Mode == "electric" ? "Chỉ tính Điện" : (x.Mode == "water" ? "Chỉ tính Nước" : "Điện + Nước"),
        electricOld = x.ElectricOld,
        electricNew = x.ElectricNew,
        waterOld = x.WaterOld,
        waterNew = x.WaterNew,
        electricUsed = x.ElectricUsed,
        waterUsed = x.WaterUsed,
        estimatedCost = x.EstimatedCost,
        consumptionSummary = x.ConsumptionSummary,
        note = x.Note,
        source = x.Source,
        isLogEntry = x.IsLogEntry,
        createdAt = x.CreatedAt,
        dateLabel = x.CreatedAt.ToLocalTime().ToString("dd/MM/yyyy HH:mm")
    };
}
