using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize]
[Route("api/incidents/{incidentId:int}/comments")]
public sealed class IncidentConversationApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;

    public IncidentConversationApiController(SmartStayDbContext db, IIncidentCallSecurityService security)
    {
        _db = db;
        _security = security;
    }

    private async Task<(UserScopeContext? User, PhieuSuCo? Incident)> ResolveAccess(int incidentId, CancellationToken ct)
    {
        var user = await _security.ResolveUserContextAsync(User, ct);
        if (user == null) return (null, null);

        var incident = await _db.PhieuSuCos.AsNoTracking()
            .Include(x => x.MaPhongNavigation)
            .FirstOrDefaultAsync(x => x.MaPhieuSuCo == incidentId, ct);
        if (incident == null) return (user, null);

        var sameScope = user.IsAdmin
            || (user.IsStaff && (user.ManagedBuildingId == null || user.ManagedBuildingId == incident.MaPhongNavigation.MaToaNha))
            || (!user.IsStaff && user.ActiveCuDanId == incident.MaCuDan
                && user.ActiveRoomId == incident.MaPhong);
        return sameScope ? (user, incident) : (user, null);
    }

    [HttpGet]
    public async Task<IActionResult> GetComments(int incidentId, CancellationToken ct)
    {
        var (user, incident) = await ResolveAccess(incidentId, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy sự cố hoặc bạn không có quyền truy cập." });

        var query = _db.TraoDoiSuCos.AsNoTracking()
            .Where(x => x.MaPhieuSuCo == incidentId);
        if (!user.IsStaff) query = query.Where(x => !x.LaNoiBo);

        var rows = await query.OrderBy(x => x.ThoiDiemTao).ThenBy(x => x.MaTraoDoi)
            .Take(300)
            .Select(x => new {
                commentId = x.MaTraoDoi,
                authorName = x.MaNguoiDungNavigation.HoTen,
                content = x.NoiDung,
                createdAt = x.ThoiDiemTao,
                isFromResident = x.MaNguoiDungNavigation.MaVaiTroNavigation.TenVaiTro == "CuDan",
                isInternal = x.LaNoiBo
            }).ToListAsync(ct);
        return Ok(new { success = true, data = rows });
    }

    [HttpPost]
    public async Task<IActionResult> AddComment(int incidentId, [FromBody] AddIncidentCommentRequest request, CancellationToken ct)
    {
        var (user, incident) = await ResolveAccess(incidentId, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy sự cố hoặc bạn không có quyền truy cập." });

        var content = request.Content?.Trim();
        if (string.IsNullOrWhiteSpace(content) || content.Length > 1000)
            return BadRequest(new { success = false, message = "Nội dung phải có từ 1 đến 1000 ký tự." });

        var exists = await _db.NguoiDungs.AnyAsync(x => x.MaNguoiDung == user.UserId && x.DangHoatDong, ct);
        if (!exists) return Unauthorized();

        var entity = new TraoDoiSuCo
        {
            MaPhieuSuCo = incidentId,
            MaNguoiDung = user.UserId,
            NoiDung = content,
            LaNoiBo = user.IsStaff && request.IsInternal,
            ThoiDiemTao = DateTime.UtcNow
        };
        _db.TraoDoiSuCos.Add(entity);
        await _db.SaveChangesAsync(ct);

        var authorName = await _db.NguoiDungs.AsNoTracking()
            .Where(x => x.MaNguoiDung == user.UserId).Select(x => x.HoTen).FirstAsync(ct);
        return Ok(new { success = true, data = new {
            commentId = entity.MaTraoDoi,
            authorName,
            content = entity.NoiDung,
            createdAt = entity.ThoiDiemTao,
            isFromResident = !user.IsStaff,
            isInternal = entity.LaNoiBo
        }});
    }
}

public sealed class AddIncidentCommentRequest
{
    public string? Content { get; set; }
    public bool IsInternal { get; set; }
}
