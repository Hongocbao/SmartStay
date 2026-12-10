using System.Collections.Generic;
using System.Linq;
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
}

[Authorize(Roles = "Admin,QuanLy")]
public class ThongBaoController : Controller
{
    private readonly SmartStayDbContext _db;

    public ThongBaoController(SmartStayDbContext db)
    {
        _db = db;
    }

    public async Task<IActionResult> Index(CancellationToken ct)
    {
        ViewData["Title"] = "Quản lý Truyền thông, Bảng tin & Sự kiện";
        var notices = await _db.ThongBaos.AsNoTracking()
            .OrderByDescending(t => t.ThoiDiemCongBo ?? t.ThoiDiemTao)
            .ThenByDescending(t => t.MaThongBao)
            .Take(50)
            .ToListAsync(ct);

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
            EventRsvpCounts = rsvpCounts
        });
    }
}
