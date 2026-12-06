using System;
using System.Linq;
using System.Security.Claims;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize]
public sealed class SpamPenaltyApiController : ControllerBase
{
    private readonly ISpamPenaltyService _penalties;
    private readonly SmartStayDbContext _db;

    public SpamPenaltyApiController(ISpamPenaltyService penalties, SmartStayDbContext db)
    {
        _penalties = penalties;
        _db = db;
    }

    private int? GetCurrentUserId()
    {
        var raw = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        return int.TryParse(raw, out var id) && id > 0 ? id : null;
    }

    [HttpGet("api/spam-penalties/me")]
    public async Task<IActionResult> GetMyActivePenalties(CancellationToken ct)
    {
        var uid = GetCurrentUserId();
        if (!uid.HasValue) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var active = await _penalties.GetActivePenaltiesForUserAsync(uid.Value, ct);
        return Ok(new
        {
            success = true,
            data = active.Select(p => new
            {
                p.Id,
                p.Scope,
                p.DurationPreset,
                p.CustomHours,
                p.IsPermanent,
                p.LockedUntilUtc,
                p.Reason,
                p.IssuedAtUtc,
                formattedMessage = _penalties.FormatBlockedMessage(p, p.Scope)
            }).ToList()
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpGet("api/admin/spam-penalties")]
    public async Task<IActionResult> ListPenalties([FromQuery] string? status = "active", [FromQuery] string? q = null, CancellationToken ct = default)
    {
        var activeOnly = !string.Equals(status, "all", StringComparison.OrdinalIgnoreCase);
        var items = await _penalties.GetPenaltiesAsync(activeOnly, q, ct);
        return Ok(new
        {
            success = true,
            activeCount = items.Count(x => x.IsActive),
            data = items
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpGet("api/admin/spam-penalties/residents")]
    public async Task<IActionResult> ListPenaltyTargetUsers([FromQuery] string? q = null, CancellationToken ct = default)
    {
        var query = from u in _db.NguoiDungs.AsNoTracking()
                    join vt in _db.VaiTros.AsNoTracking() on u.MaVaiTro equals vt.MaVaiTro
                    where u.DangHoatDong && vt.TenVaiTro != "Admin"
                    select new
                    {
                        userId = u.MaNguoiDung,
                        fullName = u.HoTen,
                        phone = u.SoDienThoai ?? string.Empty,
                        role = vt.TenVaiTro
                    };

        var rows = await query.OrderBy(x => x.fullName).Take(200).ToListAsync(ct);
        if (!string.IsNullOrWhiteSpace(q))
        {
            var term = q.Trim().ToLowerInvariant();
            rows = rows.Where(x =>
                x.fullName.ToLowerInvariant().Contains(term)
                || x.phone.ToLowerInvariant().Contains(term)).ToList();
        }
        return Ok(new { success = true, data = rows });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("api/admin/spam-penalties")]
    public async Task<IActionResult> IssuePenalty([FromBody] IssueSpamPenaltyRequest req, CancellationToken ct)
    {
        var actorId = GetCurrentUserId();
        if (!actorId.HasValue) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });

        var ip = HttpContext.Connection.RemoteIpAddress?.ToString();
        var (ok, err, penalty) = await _penalties.IssuePenaltyAsync(actorId.Value, req, ip, ct);
        if (!ok || penalty == null)
        {
            return BadRequest(new { success = false, message = err ?? "Không thể áp dụng lệnh khóa spam." });
        }

        return Ok(new
        {
            success = true,
            message = "Đã áp dụng lệnh khóa spam thành công.",
            data = penalty
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("api/admin/spam-penalties/{penaltyId:long}/revoke")]
    public async Task<IActionResult> RevokePenalty(long penaltyId, [FromBody] RevokeSpamPenaltyRequest? req, CancellationToken ct)
    {
        var actorId = GetCurrentUserId();
        if (!actorId.HasValue) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });

        var ip = HttpContext.Connection.RemoteIpAddress?.ToString();
        var (ok, err, penalty) = await _penalties.RevokePenaltyAsync(actorId.Value, penaltyId, req?.Note, ip, ct);
        if (!ok || penalty == null)
        {
            return BadRequest(new { success = false, message = err ?? "Không thể gỡ khóa sớm." });
        }

        return Ok(new
        {
            success = true,
            message = "Đã gỡ khóa sớm thành công.",
            data = penalty
        });
    }
}

public sealed class RevokeSpamPenaltyRequest
{
    public string? Note { get; set; }
}
