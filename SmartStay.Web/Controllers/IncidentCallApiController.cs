using System.Threading;
using System.Threading.Tasks;
using System.Linq;
using System.Text.Json;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize]
public class IncidentCallApiController : ControllerBase
{
    private readonly IIncidentCallSecurityService _service;

    public IncidentCallApiController(IIncidentCallSecurityService service)
    {
        _service = service;
    }

    private string? GetClientIp()
        => HttpContext.Connection.RemoteIpAddress?.ToString();

    private async Task<bool> HasValidBrowserAntiforgeryTokenAsync()
    {
        if (Request.Headers.Authorization.ToString().StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
            return true; // The authentication middleware validates bearer tokens before reaching this action.
        return await HttpContext.RequestServices.GetRequiredService<IAntiforgery>().IsRequestValidAsync(HttpContext);
    }

    private IActionResult ToActionResult<T>(ServiceOperationResult<T> result)
    {
        if (result.RetryAfterSeconds.HasValue && result.HttpStatus == 429)
        {
            Response.Headers["Retry-After"] = result.RetryAfterSeconds.Value.ToString();
        }

        if (result.Success)
        {
            return StatusCode(result.HttpStatus, new
            {
                success = true,
                message = result.Message,
                data = result.Data
            });
        }

        return StatusCode(result.HttpStatus, new
        {
            success = false,
            errorCode = result.ErrorCode,
            message = result.Message,
            retryAfterSeconds = result.RetryAfterSeconds,
            blockedUntilUtc = result.BlockedUntilUtc,
            warningCount = result.WarningCount,
            violationThreshold = result.ViolationThreshold,
            activeSessionId = result.ActiveSessionId
        });
    }

    // =========================================================================
    // 1. LUỒNG BÁO CÁO SỰ VIỆC (INCIDENT)
    // =========================================================================

    [HttpPost("api/incidents")]
    public async Task<IActionResult> CreateIncident([FromBody] CreateIncidentRequestDto req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ hoặc đã bị vô hiệu hóa." });

        var result = await _service.CreateIncidentAsync(user, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [HttpGet("api/incidents")]
    public async Task<IActionResult> GetIncidents([FromQuery] string? status = null, [FromQuery] string? severity = null, CancellationToken ct = default)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetIncidentsAsync(user, status, severity, ct);
        return ToActionResult(result);
    }

    [HttpGet("api/incidents/{id:int}")]
    public async Task<IActionResult> GetIncidentDetail(int id, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetIncidentDetailAsync(user, id, GetClientIp(), ct);
        return ToActionResult(result);
    }

    /// <summary>Danh sách Kỹ thuật viên thật đang hoạt động từ bảng NguoiDung (bỏ danh sách hardcode trên Kanban).</summary>
    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    [HttpGet("api/incidents/technicians")]
    public async Task<IActionResult> GetTechnicians(
        [FromServices] SmartStay.Web.Data.SmartStayDbContext db,
        CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null)
            return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var activeCounts = await db.PhieuSuCos.AsNoTracking()
            .Where(p => p.NguoiDuocGiao.HasValue
                && p.TrangThai != "Hoàn thành"
                && p.TrangThai != "Đã hủy"
                && p.TrangThai != "Từ chối")
            .GroupBy(p => p.NguoiDuocGiao!.Value)
            .Select(g => new { UserId = g.Key, Count = g.Count() })
            .ToDictionaryAsync(x => x.UserId, x => x.Count, ct);

        var technicians = await db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .Where(u => u.DangHoatDong && u.MaVaiTroNavigation.TenVaiTro == "KyThuat")
            .OrderBy(u => u.HoTen)
            .ThenBy(u => u.MaNguoiDung)
            .Select(u => new
            {
                userId = u.MaNguoiDung,
                username = u.TenDangNhap,
                fullName = u.HoTen,
                phone = u.SoDienThoai ?? string.Empty
            })
            .ToListAsync(ct);

        var data = technicians.Select(t => new
        {
            t.userId,
            t.username,
            t.fullName,
            t.phone,
            activeTickets = activeCounts.TryGetValue(t.userId, out var c) ? c : 0
        }).ToList();

        return Ok(new { success = true, data });
    }

    /// <summary>Xóa vĩnh viễn phiếu sự cố khỏi CSDL (chỉ dành cho Admin hệ thống).</summary>
    [Authorize(Roles = "Admin")]
    [HttpDelete("api/incidents/{id:int}")]
    public async Task<IActionResult> DeleteIncident(
        int id,
        [FromServices] SmartStay.Web.Data.SmartStayDbContext db,
        CancellationToken ct)
    {
        if (!await HasValidBrowserAntiforgeryTokenAsync())
        {
            return BadRequest(new { success = false, errorCode = "ANTIFORGERY_VALIDATION_FAILED", message = "Yêu cầu không hợp lệ. Hãy tải lại trang rồi thử lại." });
        }

        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null)
            return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var phieu = await db.PhieuSuCos.FirstOrDefaultAsync(p => p.MaPhieuSuCo == id, ct);
        if (phieu == null)
            return NotFound(new { success = false, errorCode = "INCIDENT_NOT_FOUND", message = "Không tìm thấy phiếu sự cố cần xóa." });

        var ticketCode = phieu.SoPhieuSuCo;
        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);

            // Gỡ liên kết khóa ngoại nullable trước khi xóa
            var invoiceItems = await db.ChiTietHoaDons.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct);
            foreach (var item in invoiceItems) item.MaPhieuSuCo = null;

            var callSessions = await db.PhienGoiSuCos.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct);
            foreach (var call in callSessions) call.MaPhieuSuCo = null;

            var penalties = await db.UserSpamPenalties.Where(x => x.IncidentId == id).ToListAsync(ct);
            foreach (var p in penalties) p.IncidentId = null;

            // Xóa các bảng con phụ thuộc trực tiếp vào PhieuSuCo
            db.HinhAnhSuCos.RemoveRange(await db.HinhAnhSuCos.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct));
            db.HoSoSuCoBaoMats.RemoveRange(await db.HoSoSuCoBaoMats.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct));
            db.LichSuSuCos.RemoveRange(await db.LichSuSuCos.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct));
            db.PhieuXuatVatTuSuCos.RemoveRange(await db.PhieuXuatVatTuSuCos.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct));
            db.TraoDoiSuCos.RemoveRange(await db.TraoDoiSuCos.Where(x => x.MaPhieuSuCo == id).ToListAsync(ct));

            db.PhieuSuCos.Remove(phieu);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
        });

        await _service.RecordAuditAsync(
            user.UserId,
            "INCIDENT_DELETED",
            "PhieuSuCo",
            id.ToString(),
            new { ticketCode, phieu.TieuDe },
            null,
            GetClientIp(),
            ct);

        return Ok(new
        {
            success = true,
            incidentId = id,
            ticketCode,
            message = $"Đã xóa vĩnh viễn phiếu sự cố {ticketCode}."
        });
    }

    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    [HttpPatch("api/incidents/{id:int}/status")]
    public async Task<IActionResult> UpdateIncidentStatus(int id, [FromBody] UpdateIncidentStatusRequestDto req, CancellationToken ct)
    {
        // Mobile clients authenticate with validated bearer tokens; cookie-authenticated browser requests also need an antiforgery token.
        if (!await HasValidBrowserAntiforgeryTokenAsync())
        {
            return BadRequest(new { success = false, errorCode = "ANTIFORGERY_VALIDATION_FAILED", message = "Yêu cầu không hợp lệ. Hãy tải lại trang rồi thử lại." });
        }

        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.UpdateIncidentStatusAsync(user, id, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("api/incidents/{id:int}/mark-spam")]
    public async Task<IActionResult> MarkIncidentSpam(int id, [FromBody] UpdateIncidentStatusRequestDto? req, CancellationToken ct)
    {
        if (!await HasValidBrowserAntiforgeryTokenAsync())
        {
            return BadRequest(new { success = false, errorCode = "ANTIFORGERY_VALIDATION_FAILED", message = "Yêu cầu không hợp lệ. Hãy tải lại trang rồi thử lại." });
        }

        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var payload = req ?? new UpdateIncidentStatusRequestDto();
        payload.Status = "Spam";
        payload.IsFalseAlarm = true;
        var result = await _service.UpdateIncidentStatusAsync(user, id, payload, GetClientIp(), ct);
        return ToActionResult(result);
    }

    public sealed class RateIncidentRequestDto
    {
        public int Rating { get; set; }
        public string? Comment { get; set; }
    }

    /// <summary>Cư dân chấm điểm chất lượng xử lý sự cố (lưu thật vào PhieuSuCo.DanhGia).</summary>
    [HttpPost("api/incidents/{id:int}/rate")]
    public async Task<IActionResult> RateIncident(
        int id,
        [FromBody] RateIncidentRequestDto req,
        [FromServices] SmartStay.Web.Data.SmartStayDbContext db,
        CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null)
            return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        if (req.Rating < 1 || req.Rating > 5)
            return BadRequest(new { success = false, message = "Điểm đánh giá phải từ 1 đến 5 sao." });

        var detail = await _service.GetIncidentDetailAsync(user, id, GetClientIp(), ct);
        if (!detail.Success)
            return ToActionResult(detail);

        var ticket = await Microsoft.EntityFrameworkCore.EntityFrameworkQueryableExtensions
            .FirstOrDefaultAsync(db.PhieuSuCos, p => p.MaPhieuSuCo == id, ct);
        if (ticket == null)
            return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });

        ticket.DanhGia = (byte)req.Rating;
        ticket.NhanXetDanhGia = string.IsNullOrWhiteSpace(req.Comment) ? null : req.Comment.Trim();
        ticket.ThoiDiemDanhGia = DateTime.UtcNow;

        db.LichSuSuCos.Add(new SmartStay.Web.Models.LichSuSuCo
        {
            MaPhieuSuCo = ticket.MaPhieuSuCo,
            TrangThaiCu = ticket.TrangThai,
            TrangThaiMoi = ticket.TrangThai,
            NguoiThayDoi = user.UserId,
            GhiChu = $"Cư dân đánh giá {req.Rating}★: {ticket.NhanXetDanhGia ?? "Hài lòng"}",
            ThoiDiemThayDoi = DateTime.UtcNow
        });

        await db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            incidentId = ticket.MaPhieuSuCo,
            rating = (int)ticket.DanhGia,
            comment = ticket.NhanXetDanhGia,
            ratedAt = ticket.ThoiDiemDanhGia
        });
    }

    // =========================================================================
    // 2. LUỒNG KẾT NỐI GỌI (CALL SESSION) - CHỐNG SPAM / COOLDOWN / RACE CONDITION
    // =========================================================================

    [HttpPost("api/calls/initiate")]
    public async Task<IActionResult> InitiateCall([FromBody] InitiateCallRequestDto req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ hoặc đã bị vô hiệu hóa." });

        var result = await _service.InitiateCallAsync(user, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [HttpPost("api/calls/{sessionId}/accept")]
    public async Task<IActionResult> AcceptCall(string sessionId, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.AcceptCallAsync(user, sessionId, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [HttpPost("api/calls/{sessionId}/reject")]
    public async Task<IActionResult> RejectCall(string sessionId, [FromBody] CallDecisionRequestDto? req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.RejectCallAsync(user, sessionId, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [HttpPost("api/calls/{sessionId}/end")]
    public async Task<IActionResult> EndCall(string sessionId, [FromBody] CallDecisionRequestDto? req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.EndCallAsync(user, sessionId, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [HttpGet("api/calls/active")]
    public async Task<IActionResult> GetActiveCalls(CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetActiveCallsAsync(user, ct);
        return ToActionResult(result);
    }

    /// <summary>
    /// Lịch sử cuộc gọi đã cô lập nghiêm ngặt theo userId từ JWT + đúng context_type & context_id.
    /// </summary>
    [HttpGet("api/calls/history")]
    public async Task<IActionResult> GetCallHistory([FromQuery] string? contextType, [FromQuery] string? contextId, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetCallHistoryAsync(user, contextType, contextId, ct);
        return ToActionResult(result);
    }

    [HttpGet("api/calls/my-status")]
    public async Task<IActionResult> GetMyCallStatus(CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetMyCallStatusAsync(user, ct);
        return ToActionResult(result);
    }

    [HttpPost("api/calls/{sessionId}/signals")]
    public async Task<IActionResult> SendSecureCallSignal(string sessionId, [FromBody] SecureHubSignalDto req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED" });

        if (!string.Equals(sessionId, req.SessionId, StringComparison.Ordinal))
            return BadRequest(new { success = false, errorCode = "INVALID_SIGNAL" });

        var result = await _service.RelaySecureCallSignalAsync(
            user,
            sessionId,
            req.ChannelToken,
            req.SignalType,
            req.Payload,
            excludeConnectionId: null,
            ipAddress: GetClientIp(),
            ct: ct);
        return ToActionResult(result);
    }

    [HttpGet("api/calls/{sessionId}/signals")]
    public async Task<IActionResult> GetSecureCallSignals(string sessionId, [FromQuery] long afterId = 0, CancellationToken ct = default)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED" });
        var token = Request.Headers["X-Call-Channel-Token"].ToString();
        if (!await _service.ValidateHubSessionAccessAsync(user.UserId, sessionId, token, ct))
        {
            await _service.RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo", sessionId, null, new { reason = "RestPollDenied", afterId }, GetClientIp(), ct);
            return StatusCode(403, new { success = false, errorCode = "CALL_SESSION_FORBIDDEN" });
        }

        var db = HttpContext.RequestServices.GetRequiredService<SmartStay.Web.Data.SmartStayDbContext>();
        var rows = await db.PhienGoiTinHieus.AsNoTracking()
            .Where(x => x.MaPhienGoi == sessionId && x.MaTinHieu > afterId && x.MaNguoiGui != user.UserId)
            .OrderBy(x => x.MaTinHieu).Take(100)
            .Select(x => new { seq = x.MaTinHieu, callId = x.MaPhienGoi, signalType = x.LoaiTinHieu,
                fromUserId = x.MaNguoiGui, fromClientId = x.MaNguoiGui.ToString(), payload = x.PayloadJson })
            .ToListAsync(ct);
        var data = rows.Select(x => new { x.seq, x.callId, x.signalType, x.fromUserId, x.fromClientId,
            payload = JsonSerializer.Deserialize<JsonElement>(x.payload) });
        return Ok(new { success = true, data });
    }

    // =========================================================================
    // 3. QUẢN LÝ HẠN CHẾ QUYỀN GỌI & AUDIT LOG
    // =========================================================================

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpGet("api/calls/restrictions")]
    public async Task<IActionResult> GetRestrictions([FromQuery] bool onlyFlagged = false, CancellationToken ct = default)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetRestrictionsAsync(user, onlyFlagged, ct);
        return ToActionResult(result);
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPut("api/calls/restrictions/{userId:int}")]
    public async Task<IActionResult> ManageUserCallRestriction(int userId, [FromBody] ManageCallRestrictionRequestDto req, CancellationToken ct)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.ManageUserCallRestrictionAsync(user, userId, req, GetClientIp(), ct);
        return ToActionResult(result);
    }

    [Authorize(Roles = "Admin")]
    [HttpGet("api/audit-logs/incident-calls")]
    public async Task<IActionResult> GetAuditLogs([FromQuery] int take = 50, [FromQuery] string? action = null, CancellationToken ct = default)
    {
        var user = await _service.ResolveUserContextAsync(User, ct);
        if (user == null) return Unauthorized(new { success = false, errorCode = "UNAUTHORIZED", message = "Tài khoản không hợp lệ." });

        var result = await _service.GetAuditLogsAsync(user, take, action, ct);
        return ToActionResult(result);
    }
}
