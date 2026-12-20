using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

public sealed class ThongBaoPageViewModel
{
    public List<ThongBao> Notices { get; set; } = new();
    public List<CommunityEvent> Events { get; set; } = new();
    public Dictionary<long, int> EventRsvpCounts { get; set; } = new();
    public bool CanManage { get; set; } = true;
}

[Authorize(Roles = "Admin,QuanLy,KyThuat")]
public class ThongBaoController : Controller
{
    private readonly SmartStayDbContext _db;

    public ThongBaoController(SmartStayDbContext db)
    {
        _db = db;
    }

    internal static bool IsPersonalScope(string? scope)
    {
        var s = (scope ?? string.Empty).Trim();
        return s.Equals("CaNhan", StringComparison.OrdinalIgnoreCase)
               || s.Equals("Cá nhân", StringComparison.OrdinalIgnoreCase)
               || s.Contains("CaNhan", StringComparison.OrdinalIgnoreCase)
               || s.Contains("Cá nhân", StringComparison.OrdinalIgnoreCase);
    }

    public async Task<IActionResult> Index(CancellationToken ct)
    {
        var canManage = User.IsInRole("Admin") || User.IsInRole("QuanLy");
        int.TryParse(User.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var currentUserId);

        ViewBag.CanManageNotices = canManage;
        ViewData["Title"] = canManage
            ? "Quản lý Truyền thông, Bảng tin & Sự kiện"
            : "Thông báo Tòa nhà & Lịch Sự kiện (Chỉ xem)";

        var rawNotices = await _db.ThongBaos.AsNoTracking()
            .OrderByDescending(t => t.ThoiDiemCongBo ?? t.ThoiDiemTao)
            .ThenByDescending(t => t.MaThongBao)
            .Take(80)
            .ToListAsync(ct);

        var notices = canManage
            ? rawNotices.Take(50).ToList()
            : rawNotices
                .Where(n => (!n.MaNguoiNhan.HasValue || n.MaNguoiNhan.Value == currentUserId)
                            && (!IsPersonalScope(n.PhamViNhan) || (n.MaNguoiNhan.HasValue && n.MaNguoiNhan.Value == currentUserId)))
                .Take(50)
                .ToList();

        var events = await _db.CommunityEvents.AsNoTracking()
            .OrderByDescending(e => e.StartTime)
            .Take(20)
            .ToListAsync(ct);

        var evIds = events.Select(e => e.Id).ToList();
        var rsvpCounts = evIds.Count == 0
            ? new Dictionary<long, int>()
            : await _db.CommunityEventRsvps.AsNoTracking()
                .Where(r => evIds.Contains(r.EventId))
                .GroupBy(r => r.EventId)
                .ToDictionaryAsync(g => g.Key, g => g.Count(), ct);

        return View(new ThongBaoPageViewModel
        {
            Notices = notices,
            Events = events,
            EventRsvpCounts = rsvpCounts,
            CanManage = canManage
        });
    }
}
