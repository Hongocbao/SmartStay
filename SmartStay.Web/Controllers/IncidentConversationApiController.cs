using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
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
    private readonly IHubContext<SmartStayHub>? _hubContext;
    private readonly ISpamPenaltyService _spamPenalties;

    public IncidentConversationApiController(
        SmartStayDbContext db,
        IIncidentCallSecurityService security,
        IHubContext<SmartStayHub>? hubContext = null,
        ISpamPenaltyService? spamPenalties = null)
    {
        _db = db;
        _security = security;
        _hubContext = hubContext;
        _spamPenalties = spamPenalties ?? new SpamPenaltyService(db);
    }

    private async Task<(UserScopeContext? User, PhieuSuCo? Incident, bool Forbidden)> ResolveAccess(int incidentId, CancellationToken ct)
    {
        var user = await _security.ResolveUserContextAsync(User, ct);
        if (user == null) return (null, null, false);

        var incident = await _db.PhieuSuCos.AsNoTracking()
            .Include(x => x.MaPhongNavigation)
            .FirstOrDefaultAsync(x => x.MaPhieuSuCo == incidentId, ct);
        if (incident == null) return (user, null, false);

        return EvaluateScope(user, incident) ? (user, incident, false) : (user, incident, true);
    }

    private async Task<(UserScopeContext? User, PhieuSuCo? Incident, bool Forbidden)> ResolveAccessByCode(string incidentCode, CancellationToken ct)
    {
        var user = await _security.ResolveUserContextAsync(User, ct);
        if (user == null) return (null, null, false);

        var normalizedCode = (incidentCode ?? string.Empty).Trim();
        if (string.IsNullOrWhiteSpace(normalizedCode)) return (user, null, false);

        var incident = await _db.PhieuSuCos.AsNoTracking()
            .Include(x => x.MaPhongNavigation)
            .FirstOrDefaultAsync(x => x.SoPhieuSuCo == normalizedCode, ct);
        if (incident == null) return (user, null, false);

        return EvaluateScope(user, incident) ? (user, incident, false) : (user, incident, true);
    }

    private static bool EvaluateScope(UserScopeContext user, PhieuSuCo incident)
    {
        if (user.IsAdmin) return true;
        if (user.IsStaff)
        {
            return user.ManagedBuildingId == null
                || (incident.MaPhongNavigation != null && user.ManagedBuildingId == incident.MaPhongNavigation.MaToaNha);
        }

        // Lọc cứng theo đúng MaPhong đang lưu trú hợp lệ của cư dân trong JWT/DB
        return user.ActiveRoomId.HasValue && user.ActiveRoomId.Value == incident.MaPhong;
    }

    private async Task<IActionResult> BuildCommentsResponseAsync(UserScopeContext user, PhieuSuCo incident, CancellationToken ct)
    {
        var query = _db.TraoDoiSuCos.AsNoTracking()
            .Where(x => x.MaPhieuSuCo == incident.MaPhieuSuCo);
        if (!user.IsStaff) query = query.Where(x => !x.LaNoiBo);

        var rawRows = await query.OrderBy(x => x.ThoiDiemTao).ThenBy(x => x.MaTraoDoi)
            .Take(300)
            .Select(x => new
            {
                x.MaTraoDoi,
                AuthorName = x.MaNguoiDungNavigation != null ? x.MaNguoiDungNavigation.HoTen : "Người dùng",
                x.NoiDung,
                x.ThoiDiemTao,
                RoleName = x.MaNguoiDungNavigation != null && x.MaNguoiDungNavigation.MaVaiTroNavigation != null
                    ? x.MaNguoiDungNavigation.MaVaiTroNavigation.TenVaiTro
                    : null,
                x.LaNoiBo
            })
            .ToListAsync(ct);

        var rows = rawRows.Select(x => new
        {
            commentId = x.MaTraoDoi,
            authorName = string.IsNullOrWhiteSpace(x.AuthorName) ? "Người dùng" : x.AuthorName,
            content = x.NoiDung,
            createdAt = DateTime.SpecifyKind(x.ThoiDiemTao, DateTimeKind.Utc),
            isFromResident = CallSignalingEngine.NormalizeRole(x.RoleName) == "CuDan",
            isInternal = x.LaNoiBo
        }).ToList();

        return Ok(new { success = true, data = rows });
    }

    private async Task<IActionResult> CreateCommentResponseAsync(
        UserScopeContext user,
        PhieuSuCo incident,
        AddIncidentCommentRequest? request,
        CancellationToken ct)
    {
        var content = request?.Content?.Trim();
        if (string.IsNullOrWhiteSpace(content) || content.Length > 1000)
            return BadRequest(new { success = false, message = "Nội dung phải có từ 1 đến 1000 ký tự." });

        var exists = await _db.NguoiDungs.AnyAsync(x => x.MaNguoiDung == user.UserId && x.DangHoatDong, ct);
        if (!exists) return Unauthorized();

        if (!user.IsStaff)
        {
            var penalty = await _spamPenalties.GetActivePenaltyAsync(user.UserId, "chat", ct);
            if (penalty != null)
            {
                return StatusCode(StatusCodes.Status403Forbidden, new
                {
                    success = false,
                    errorCode = "USER_PENALIZED",
                    message = _spamPenalties.FormatBlockedMessage(penalty, "chat"),
                    penalty
                });
            }
        }

        var entity = new TraoDoiSuCo
        {
            MaPhieuSuCo = incident.MaPhieuSuCo,
            MaNguoiDung = user.UserId,
            NoiDung = content,
            LaNoiBo = user.IsStaff && (request?.IsInternal ?? false),
            ThoiDiemTao = DateTime.UtcNow
        };
        _db.TraoDoiSuCos.Add(entity);
        await _db.SaveChangesAsync(ct);

        var authorName = await _db.NguoiDungs.AsNoTracking()
            .Where(x => x.MaNguoiDung == user.UserId)
            .Select(x => x.HoTen)
            .FirstOrDefaultAsync(ct) ?? user.FullName;

        if (_hubContext != null)
        {
            try
            {
                await _hubContext.Clients.All.SendAsync("IncidentCommentUpdated", new
                {
                    incidentId = incident.MaPhieuSuCo,
                    ticketCode = incident.SoPhieuSuCo,
                    commentId = entity.MaTraoDoi,
                    isInternal = entity.LaNoiBo
                }, ct);
            }
            catch
            {
                // Không làm thất bại request lưu comment nếu SignalR broadcast tạm thời lỗi.
            }
        }

        return Ok(new
        {
            success = true,
            data = new
            {
                commentId = entity.MaTraoDoi,
                authorName,
                content = entity.NoiDung,
                createdAt = DateTime.SpecifyKind(entity.ThoiDiemTao, DateTimeKind.Utc),
                isFromResident = !user.IsStaff,
                isInternal = entity.LaNoiBo
            }
        });
    }

    private ObjectResult ForbiddenIncidentResult() =>
        StatusCode(StatusCodes.Status403Forbidden, new
        {
            success = false,
            errorCode = "FORBIDDEN",
            message = "Bạn không có quyền xem hoặc bình luận trên phiếu sự cố thuộc phòng khác."
        });

    [HttpGet]
    public async Task<IActionResult> GetComments(int incidentId, CancellationToken ct)
    {
        var (user, incident, forbidden) = await ResolveAccess(incidentId, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });
        if (forbidden) return ForbiddenIncidentResult();

        return await BuildCommentsResponseAsync(user, incident, ct);
    }

    [HttpPost]
    public async Task<IActionResult> AddComment(int incidentId, [FromBody] AddIncidentCommentRequest request, CancellationToken ct)
    {
        var (user, incident, forbidden) = await ResolveAccess(incidentId, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });
        if (forbidden) return ForbiddenIncidentResult();

        return await CreateCommentResponseAsync(user, incident, request, ct);
    }

    [HttpGet("/api/incidents/by-code/{incidentCode}/comments")]
    public async Task<IActionResult> GetCommentsByCode(string incidentCode, CancellationToken ct)
    {
        var (user, incident, forbidden) = await ResolveAccessByCode(incidentCode, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });
        if (forbidden) return ForbiddenIncidentResult();

        return await BuildCommentsResponseAsync(user, incident, ct);
    }

    [HttpPost("/api/incidents/by-code/{incidentCode}/comments")]
    public async Task<IActionResult> AddCommentByCode(string incidentCode, [FromBody] AddIncidentCommentRequest request, CancellationToken ct)
    {
        var (user, incident, forbidden) = await ResolveAccessByCode(incidentCode, ct);
        if (user == null) return Unauthorized();
        if (incident == null) return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });
        if (forbidden) return ForbiddenIncidentResult();

        return await CreateCommentResponseAsync(user, incident, request, ct);
    }
}

public sealed class AddIncidentCommentRequest
{
    public string? Content { get; set; }
    public bool IsInternal { get; set; }
}
