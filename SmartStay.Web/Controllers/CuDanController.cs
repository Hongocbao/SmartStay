using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

[Authorize(Roles = "CuDan")]
public class CuDanController : Controller
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<CuDanController> _logger;

    public CuDanController(SmartStayDbContext db, ILogger<CuDanController> logger)
    {
        _db = db;
        _logger = logger;
    }

    private static string? NormalizeRoom(string? raw)
    {
        var trimmed = raw?.Trim();
        if (string.IsNullOrWhiteSpace(trimmed)
            || trimmed.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase)
            || trimmed == "P.---")
        {
            return null;
        }
        return trimmed;
    }

    private async Task<(int UserId, CuDan? Resident, string? RoomCode, int? RoomId, HopDong? Contract)> ResolveResidentContextAsync()
    {
        int.TryParse(User.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var userId);
        var username = User.Identity?.Name?.Trim();
        var claimRoom = NormalizeRoom(User.FindFirst("RoomCode")?.Value);

        CuDan? cuDan = null;
        if (userId > 0)
        {
            cuDan = await _db.CuDans.FirstOrDefaultAsync(c => c.MaNguoiDung == userId);
        }
        if (cuDan == null && !string.IsNullOrWhiteSpace(username))
        {
            cuDan = await _db.CuDans
                .Include(c => c.MaNguoiDungNavigation)
                .FirstOrDefaultAsync(c => c.MaNguoiDungNavigation.TenDangNhap == username);
            if (cuDan != null && userId <= 0)
            {
                userId = cuDan.MaNguoiDung;
            }
        }

        HopDong? activeContract = null;
        if (cuDan != null)
        {
            var activeContractId = await _db.CuDanHopDongs.AsNoTracking()
                .Where(ch => ch.MaCuDan == cuDan.MaCuDan
                             && ch.NgayChuyenRa == null
                             && ch.MaHopDongNavigation.TrangThai == "Đang hiệu lực")
                .OrderByDescending(ch => ch.MaHopDong)
                .Select(ch => (int?)ch.MaHopDong)
                .FirstOrDefaultAsync();
            if (activeContractId.HasValue)
            {
                activeContract = await _db.HopDongs.AsNoTracking()
                    .Include(h => h.MaPhongNavigation)
                    .FirstOrDefaultAsync(h => h.MaHopDong == activeContractId.Value);
            }
        }

        string? roomCode = activeContract?.MaPhongNavigation?.KyHieuPhong;
        int? roomId = activeContract?.MaPhong;

        // Chỉ fallback claimRoom nếu chưa có hồ sơ DB (tài khoản demo offline), TUYỆT ĐỐI không fallback "P.305"
        if (cuDan == null && string.IsNullOrWhiteSpace(roomCode) && !string.IsNullOrWhiteSpace(claimRoom))
        {
            roomCode = claimRoom;
            var fallbackRoom = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == roomCode);
            roomId = fallbackRoom?.MaPhong;
        }

        return (userId, cuDan, roomCode, roomId, activeContract);
    }

    private void PopulateRoomViewBag(string? roomCode, HopDong? contract = null)
    {
        var hasRoom = !string.IsNullOrWhiteSpace(roomCode);
        ViewBag.HasRoom = hasRoom;
        ViewBag.RoomCode = roomCode;
        ViewBag.ContractCode = contract?.SoHopDong ?? "Chưa có HĐ";
        ViewBag.ContractEnd = contract?.NgayKetThuc.ToString("dd/MM/yyyy") ?? "--";
        ViewBag.DepositAmount = contract != null ? $"{contract.TienDatCoc:N0} đ" : "0 đ";
    }

    [AllowAnonymous]
    [HttpGet("CuDan/Login")]
    public IActionResult LoginRedirect()
    {
        return RedirectToAction("CuDanLogin", "Account");
    }

    [AllowAnonymous]
    [HttpGet("CuDan/Register")]
    public IActionResult RegisterRedirect()
    {
        return RedirectToAction("Register", "Account");
    }

    public async Task<IActionResult> Index()
    {
        try
        {
            var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
            ViewBag.FullName = User.FindFirst("FullName")?.Value ?? User.Identity?.Name ?? "Cư dân SmartStay";
            PopulateRoomViewBag(roomCode, contract);
            ViewData["Title"] = string.IsNullOrWhiteSpace(roomCode)
                ? "Cổng Cư Dân - Chưa Có Phòng Lưu Trú"
                : $"Cổng Cư Dân - Tổng Quan Phòng {roomCode}";
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Lỗi tải thông tin tổng quan cư dân.");
            PopulateRoomViewBag(null, null);
            ViewData["Title"] = "Cổng Cư Dân - Tổng Quan";
        }
        return View();
    }

    public async Task<IActionResult> HoaDon()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = string.IsNullOrWhiteSpace(roomCode)
            ? "Hóa Đơn & Thanh Toán VietQR"
            : $"Hóa Đơn Tiền Phòng {roomCode} & Quét Mã VietQR";
        return View();
    }

    public async Task<IActionResult> SuCo()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Báo Cáo Sự Cố & Lịch Sử Bảo Trì";
        return View();
    }

    public async Task<IActionResult> ChiaTien()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Chia Tiền Phòng Ở Ghép & Đa Mã VietQR Động";
        return View();
    }

    public async Task<IActionResult> AiOcr()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "AI Camera Quét Công Tơ Điện Nước Tự Động";
        return View();
    }

    public async Task<IActionResult> AiConcierge()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Trợ Lý Ảo AI Tự Hành (AI Agentic Concierge)";
        return View();
    }

    public async Task<IActionResult> GuestPass()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Cấp Mã Khách Vãng Lai & Khóa Thông Minh IoT";
        return View();
    }

    public async Task<IActionResult> ChoDoCu()
    {
        var (_, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Chợ Trao Đổi Đồ Cũ Sinh Viên Co-Living";
        return View();
    }

    public async Task<IActionResult> ThongBao(CancellationToken ct = default)
    {
        var (userId, _, roomCode, _, contract) = await ResolveResidentContextAsync();
        PopulateRoomViewBag(roomCode, contract);
        ViewData["Title"] = "Thông báo & Nội quy Cư dân";

        var rawNotices = await _db.ThongBaos.AsNoTracking()
            .OrderByDescending(t => t.ThoiDiemCongBo ?? t.ThoiDiemTao)
            .ThenByDescending(t => t.MaThongBao)
            .Take(80)
            .ToListAsync(ct);

        // Lọc cứng bảo mật P0: chỉ hiển thị thông báo công khai hoặc bản tin CaNhan đúng MaNguoiNhan == userId (JWT)
        var notices = rawNotices
            .Where(n => (!n.MaNguoiNhan.HasValue || (userId > 0 && n.MaNguoiNhan.Value == userId))
                        && (!ThongBaoController.IsPersonalScope(n.PhamViNhan)
                            || (userId > 0 && n.MaNguoiNhan.HasValue && n.MaNguoiNhan.Value == userId)))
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
            CanManage = false
        });
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> NopBienLai(int hoaDonId, string maHoaDon, string maGiaoDich, decimal? soTien, string? ghiChu)
    {
        if (string.IsNullOrWhiteSpace(maGiaoDich))
        {
            TempData["ErrorMessage"] = "Vui lòng nhập mã giao dịch ngân hàng / FT code.";
            return RedirectToAction("HoaDon");
        }

        try
        {
            var (userId, cuDan, _, _, _) = await ResolveResidentContextAsync();
            if (cuDan == null || userId <= 0)
            {
                TempData["ErrorMessage"] = "Không xác định được hồ sơ cư dân đang đăng nhập.";
                return RedirectToAction("HoaDon");
            }

            HoaDon? hoaDon = null;
            if (hoaDonId > 0)
            {
                hoaDon = await _db.HoaDons
                    .FirstOrDefaultAsync(h => h.MaHoaDon == hoaDonId);
            }
            if (hoaDon == null && !string.IsNullOrWhiteSpace(maHoaDon))
            {
                hoaDon = await _db.HoaDons
                    .FirstOrDefaultAsync(h => h.SoHoaDon == maHoaDon.Trim());
            }

            if (hoaDon == null)
            {
                TempData["ErrorMessage"] = "Không tìm thấy hóa đơn trong cơ sở dữ liệu.";
                return RedirectToAction("HoaDon");
            }

            var ownsInvoice = await _db.CuDanHopDongs.AsNoTracking().AnyAsync(ch =>
                ch.MaHopDong == hoaDon.MaHopDong
                && ch.MaCuDan == cuDan.MaCuDan
                && ch.NgayChuyenRa == null);
            if (!ownsInvoice)
            {
                TempData["ErrorMessage"] = "Bạn không có quyền nộp biên lai cho hóa đơn của phòng khác.";
                return RedirectToAction("HoaDon");
            }

            var payAmount = soTien.HasValue && soTien.Value > 0 ? soTien.Value : hoaDon.TongTien;
            var payment = new ThanhToan
            {
                MaHoaDon = hoaDon.MaHoaDon,
                SoTien = payAmount,
                PhuongThucThanhToan = "VietQR",
                ThoiDiemThanhToan = DateTime.UtcNow,
                MaGiaoDich = maGiaoDich.Trim(),
                DuongDanBienLai = hoaDon.DuongDanQr ?? "VietQR",
                TrangThai = "Chờ xác nhận",
                NguoiGuiThanhToan = userId,
                GhiChu = string.IsNullOrWhiteSpace(ghiChu) ? $"Cư dân nộp biên lai FT: {maGiaoDich.Trim()}" : ghiChu.Trim()
            };

            _db.ThanhToans.Add(payment);
            hoaDon.TrangThai = "Chờ đối soát";
            await _db.SaveChangesAsync();

            TempData["SuccessMessage"] = $"Đã lưu biên lai hóa đơn {hoaDon.SoHoaDon} (Mã GD: {maGiaoDich.Trim()}) xuống Supabase PostgreSQL! Trạng thái đã chuyển sang [Chờ đối soát].";
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi lưu biên lai thanh toán cho hóa đơn {Code} xuống CSDL.", maHoaDon);
            TempData["ErrorMessage"] = $"Không thể lưu biên lai xuống CSDL: {ex.GetBaseException().Message}";
        }

        return RedirectToAction("HoaDon");
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> GuiYeuCauSuCo(string danhMuc, string moTa, string mucDoUuTien)
    {
        var ticketCode = $"SC-2026-{Random.Shared.Next(100, 999)}";
        var title = $"[{danhMuc}] {(string.IsNullOrWhiteSpace(moTa) ? danhMuc : (moTa.Length > 60 ? moTa[..60] + "..." : moTa))}";

        try
        {
            var (_, cuDan, roomCode, roomId, _) = await ResolveResidentContextAsync();
            if (!roomId.HasValue || string.IsNullOrWhiteSpace(roomCode) || cuDan == null)
            {
                TempData["ErrorMessage"] = "Bạn chưa có phòng lưu trú hợp lệ để gửi phiếu báo sự cố. Vui lòng đăng ký thuê phòng trước.";
                return RedirectToAction("SuCo");
            }
            var phong = await _db.Phongs.FirstOrDefaultAsync(p => p.MaPhong == roomId.Value);
            if (phong == null)
            {
                TempData["ErrorMessage"] = "Không tìm thấy phòng lưu trú hợp lệ trong CSDL.";
                return RedirectToAction("SuCo");
            }

            var allCategories = await _db.DanhMucSuCos.AsNoTracking().OrderBy(d => d.MaDanhMuc).ToListAsync();
            var matchedCategory = SyncApiController.MatchIncidentCategory(allCategories, danhMuc, moTa, title);
            var categoryId = matchedCategory?.MaDanhMuc ?? 1;

            _db.PhieuSuCos.Add(new PhieuSuCo
            {
                SoPhieuSuCo = ticketCode,
                MaPhong = phong.MaPhong,
                MaCuDan = cuDan.MaCuDan,
                MaDanhMuc = categoryId,
                TieuDe = title,
                MoTa = moTa ?? danhMuc,
                UuTien = string.IsNullOrWhiteSpace(mucDoUuTien) ? "Trung bình" : mucDoUuTien,
                TrangThai = "Chờ xử lý",
                ThoiDiemTao = DateTime.UtcNow
            });
            await _db.SaveChangesAsync();

            SyncApiController.UpsertLiveTicket(
                ticketCode,
                phong.KyHieuPhong,
                title,
                moTa ?? danhMuc,
                mucDoUuTien ?? "Trung bình",
                "Chờ xử lý");

            TempData["SuccessMessage"] = $"Đã lưu phiếu báo hỏng {ticketCode} [{danhMuc}] phòng {phong.KyHieuPhong} xuống CSDL & Bảng Kanban Kỹ thuật!";
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi lưu phiếu sự cố {Code} xuống CSDL.", ticketCode);
            TempData["ErrorMessage"] = $"Không thể lưu phiếu sự cố xuống CSDL: {ex.GetBaseException().Message}";
        }

        return RedirectToAction("SuCo");
    }
}
