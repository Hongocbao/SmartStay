using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize(Roles = "Admin,QuanLy")]
[Route("api/hopdong")]
public class HopDongApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<HopDongApiController> _logger;

    public HopDongApiController(SmartStayDbContext db, ILogger<HopDongApiController> logger)
    {
        _db = db;
        _logger = logger;
    }

    [HttpGet]
    public async Task<IActionResult> GetContracts([FromQuery] string? status = null, [FromQuery] string? search = null)
    {
        try
        {
            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var contracts = (await _db.HopDongs
                .AsNoTracking()
                .Include(h => h.MaPhongNavigation)
                .OrderByDescending(h => h.ThoiDiemTao)
                .ThenByDescending(h => h.MaHopDong)
                .ToListAsync())
                .GroupBy(h => h.MaHopDong)
                .Select(g => g.First())
                .ToList();

            var contractIds = contracts.Select(h => h.MaHopDong).Distinct().ToList();
            var residentsByContract = contractIds.Count == 0
                ? new Dictionary<int, (int UserId, string HoTen, string SoDienThoai, string SoCanCuoc)>()
                : (await (
                    from ch in _db.CuDanHopDongs.AsNoTracking()
                    join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                    join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                    where contractIds.Contains(ch.MaHopDong) && ch.NgayChuyenRa == null
                    orderby ch.LaDaiDien descending, cd.MaCuDan ascending
                    select new
                    {
                        ch.MaHopDong,
                        nd.MaNguoiDung,
                        nd.HoTen,
                        SoDienThoai = nd.SoDienThoai ?? "",
                        SoCanCuoc = cd.SoCanCuoc ?? ""
                    }
                ).ToListAsync())
                .GroupBy(x => x.MaHopDong)
                .ToDictionary(g => g.Key, g => (UserId: g.First().MaNguoiDung, g.First().HoTen, g.First().SoDienThoai, g.First().SoCanCuoc));

            var draftLinks = await _db.PhieuDangKyPhongs
                .AsNoTracking()
                .Where(p => p.MaHopDongTao.HasValue)
                .ToListAsync();
            var draftByContractId = draftLinks
                .GroupBy(p => p.MaHopDongTao!.Value)
                .ToDictionary(g => g.Key, g => g.First());

            var mapped = contracts.Select(h =>
            {
                var hasRes = residentsByContract.TryGetValue(h.MaHopDong, out var resInfo);
                var linkedBooking = draftByContractId.TryGetValue(h.MaHopDong, out var bk) ? bk : null;
                var residentName = hasRes && !string.IsNullOrWhiteSpace(resInfo.HoTen)
                    ? resInfo.HoTen
                    : (linkedBooking?.HoTen ?? "Chờ bổ sung cư dân");
                var phone = hasRes ? resInfo.SoDienThoai : (linkedBooking?.SoDienThoai ?? "");
                var cccd = hasRes ? resInfo.SoCanCuoc : "";
                int? residentUserId = hasRes ? resInfo.UserId : null;
                var daysRemaining = h.NgayKetThuc.DayNumber - today.DayNumber;
                var displayStatus = h.TrangThai;
                if (string.Equals(h.TrangThai, "Đang hiệu lực", StringComparison.OrdinalIgnoreCase) && daysRemaining <= 30)
                {
                    displayStatus = daysRemaining < 0 ? "Quá hạn" : "Sắp hết hạn";
                }

                return new
                {
                    maHopDong = h.MaHopDong,
                    soHopDong = h.SoHopDong,
                    maPhong = h.MaPhong,
                    kyHieuPhong = h.MaPhongNavigation?.KyHieuPhong ?? "P.---",
                    residentUserId,
                    residentName,
                    residentPhone = phone,
                    nationalId = cccd,
                    ngayBatDau = h.NgayBatDau.ToString("yyyy-MM-dd"),
                    ngayKetThuc = h.NgayKetThuc.ToString("yyyy-MM-dd"),
                    tienThueHangThang = h.TienThueHangThang,
                    tienDatCoc = h.TienDatCoc,
                    trangThai = h.TrangThai,
                    displayStatus,
                    daysRemaining,
                    durationMonths = Math.Max(1, (h.NgayKetThuc.Year - h.NgayBatDau.Year) * 12 + (h.NgayKetThuc.Month - h.NgayBatDau.Month)),
                    dieuKhoan = h.DieuKhoan,
                    thoiDiemTao = h.ThoiDiemTao
                };
            }).ToList();

            if (!string.IsNullOrWhiteSpace(status) && !status.Equals("all", StringComparison.OrdinalIgnoreCase))
            {
                mapped = mapped.Where(c =>
                    string.Equals(c.trangThai, status, StringComparison.OrdinalIgnoreCase)
                    || string.Equals(c.displayStatus, status, StringComparison.OrdinalIgnoreCase)).ToList();
            }

            if (!string.IsNullOrWhiteSpace(search))
            {
                var q = search.Trim().ToLowerInvariant();
                mapped = mapped.Where(c =>
                    c.soHopDong.ToLowerInvariant().Contains(q)
                    || c.kyHieuPhong.ToLowerInvariant().Contains(q)
                    || c.residentName.ToLowerInvariant().Contains(q)
                    || c.residentPhone.ToLowerInvariant().Contains(q)).ToList();
            }

            var rooms = await _db.Phongs
                .AsNoTracking()
                .OrderBy(p => p.SoTang)
                .ThenBy(p => p.KyHieuPhong)
                .Select(p => new
                {
                    maPhong = p.MaPhong,
                    kyHieuPhong = p.KyHieuPhong,
                    soTang = p.SoTang,
                    giaThue = p.GiaThue,
                    trangThai = p.TrangThai
                })
                .ToListAsync();

            return Ok(new
            {
                contracts = mapped,
                rooms,
                activeCount = mapped.Count(c => c.trangThai == "Đang hiệu lực"),
                expiringCount = mapped.Count(c => c.displayStatus == "Sắp hết hạn"),
                draftCount = mapped.Count(c => c.trangThai == "Bản nháp")
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi tải danh sách hợp đồng từ CSDL.");
            return StatusCode(503, new { success = false, message = "Không thể tải danh sách hợp đồng từ cơ sở dữ liệu." });
        }
    }

    [HttpPost]
    public async Task<IActionResult> CreateContract([FromBody] CreateContractDto req)
    {
        if (string.IsNullOrWhiteSpace(req.ResidentName) || string.IsNullOrWhiteSpace(req.ResidentPhone))
            return BadRequest(new { success = false, message = "Họ tên và số điện thoại cư dân là bắt buộc." });

        try
        {
            Phong? room = null;
            if (req.MaPhong.HasValue && req.MaPhong.Value > 0)
            {
                room = await _db.Phongs.FirstOrDefaultAsync(p => p.MaPhong == req.MaPhong.Value);
            }
            if (room == null && !string.IsNullOrWhiteSpace(req.KyHieuPhong))
            {
                var cleanRoom = req.KyHieuPhong.Trim();
                room = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong.ToLower() == cleanRoom.ToLower());
            }
            if (room == null)
                return NotFound(new { success = false, message = "Không tìm thấy phòng được chọn trong hệ thống." });

            var creatorId = ResolveCurrentUserId();
            var (hopDong, cuDan) = await UpsertContractEntityAsync(
                room,
                req.ResidentName.Trim(),
                req.ResidentPhone.Trim(),
                req.NationalId,
                req.StartDate,
                req.DurationMonths <= 0 ? 12 : req.DurationMonths,
                req.MonthlyRent > 0 ? req.MonthlyRent : room.GiaThue,
                req.DepositAmount > 0 ? req.DepositAmount : room.GiaThue * 2,
                req.Terms,
                creatorId);

            await _db.SaveChangesAsync();

            return Ok(new
            {
                success = true,
                message = $"Đã tạo & lưu hợp đồng {hopDong.SoHopDong} cho phòng {room.KyHieuPhong} xuống Supabase PostgreSQL.",
                contract = new
                {
                    maHopDong = hopDong.MaHopDong,
                    soHopDong = hopDong.SoHopDong,
                    maPhong = room.MaPhong,
                    kyHieuPhong = room.KyHieuPhong,
                    residentName = req.ResidentName.Trim(),
                    residentPhone = req.ResidentPhone.Trim(),
                    nationalId = cuDan.SoCanCuoc,
                    ngayBatDau = hopDong.NgayBatDau.ToString("yyyy-MM-dd"),
                    ngayKetThuc = hopDong.NgayKetThuc.ToString("yyyy-MM-dd"),
                    tienThueHangThang = hopDong.TienThueHangThang,
                    tienDatCoc = hopDong.TienDatCoc,
                    trangThai = hopDong.TrangThai
                }
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi tạo hợp đồng mới cho phòng {Room}.", req.KyHieuPhong);
            return StatusCode(500, new { success = false, message = $"Không thể lưu hợp đồng xuống CSDL: {ex.GetBaseException().Message}" });
        }
    }

    [HttpPost("{id}/gia-han")]
    public async Task<IActionResult> RenewContract(int id, [FromBody] RenewContractDto? req)
    {
        var months = req?.AdditionalMonths > 0 ? req.AdditionalMonths : 12;
        try
        {
            var contract = await _db.HopDongs
                .Include(h => h.MaPhongNavigation)
                .FirstOrDefaultAsync(h => h.MaHopDong == id);
            if (contract == null)
                return NotFound(new { success = false, message = "Không tìm thấy hợp đồng cần gia hạn." });

            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var anchorDate = contract.NgayKetThuc > today ? contract.NgayKetThuc : today;
            contract.NgayKetThuc = anchorDate.AddMonths(months);
            contract.TrangThai = "Đang hiệu lực";

            if (contract.MaPhongNavigation != null && contract.MaPhongNavigation.TrangThai != "Đang ở")
            {
                contract.MaPhongNavigation.TrangThai = "Đang ở";
            }

            await _db.SaveChangesAsync();
            return Ok(new
            {
                success = true,
                message = $"Đã gia hạn hợp đồng {contract.SoHopDong} thêm {months} tháng (đến {contract.NgayKetThuc:dd/MM/yyyy}).",
                ngayKetThuc = contract.NgayKetThuc.ToString("yyyy-MM-dd"),
                trangThai = contract.TrangThai
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi gia hạn hợp đồng ID={ContractId}.", id);
            return StatusCode(500, new { success = false, message = "Không thể cập nhật gia hạn hợp đồng xuống CSDL." });
        }
    }

    [HttpPost("{id}/kich-hoat")]
    public async Task<IActionResult> ActivateDraftContract(int id)
    {
        try
        {
            var contract = await _db.HopDongs
                .Include(h => h.MaPhongNavigation)
                .FirstOrDefaultAsync(h => h.MaHopDong == id);
            if (contract == null)
                return NotFound(new { success = false, message = "Không tìm thấy bản nháp hợp đồng." });

            contract.TrangThai = "Đang hiệu lực";
            if (contract.MaPhongNavigation != null)
            {
                contract.MaPhongNavigation.TrangThai = "Đang ở";
            }

            await _db.SaveChangesAsync();
            return Ok(new
            {
                success = true,
                message = $"Đã kích hoạt hợp đồng {contract.SoHopDong} sang Đang hiệu lực."
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi kích hoạt hợp đồng ID={ContractId}.", id);
            return StatusCode(500, new { success = false, message = "Không thể kích hoạt hợp đồng trong CSDL." });
        }
    }

    [HttpPost("nhap-hang-loat")]
    public async Task<IActionResult> ImportBatch([FromBody] List<CreateContractDto> items)
    {
        if (items == null || items.Count == 0)
            return BadRequest(new { success = false, message = "Danh sách nhập trống." });

        try
        {
            var creatorId = ResolveCurrentUserId();
            var rooms = await _db.Phongs.ToListAsync();
            int imported = 0;

            foreach (var item in items)
            {
                if (string.IsNullOrWhiteSpace(item.ResidentName) || string.IsNullOrWhiteSpace(item.KyHieuPhong))
                    continue;

                var codeClean = item.KyHieuPhong.Trim();
                var room = rooms.FirstOrDefault(r => r.KyHieuPhong.Equals(codeClean, StringComparison.OrdinalIgnoreCase));
                if (room == null) continue;

                await UpsertContractEntityAsync(
                    room,
                    item.ResidentName.Trim(),
                    string.IsNullOrWhiteSpace(item.ResidentPhone) ? $"09{Random.Shared.Next(10000000, 99999999)}" : item.ResidentPhone.Trim(),
                    item.NationalId,
                    item.StartDate,
                    item.DurationMonths <= 0 ? 12 : item.DurationMonths,
                    item.MonthlyRent > 0 ? item.MonthlyRent : room.GiaThue,
                    item.DepositAmount > 0 ? item.DepositAmount : room.GiaThue * 2,
                    item.Terms,
                    creatorId);
                imported++;
            }

            await _db.SaveChangesAsync();
            return Ok(new { success = true, importedCount = imported, message = $"Đã nhập và lưu thành công {imported} hợp đồng xuống PostgreSQL." });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi nhập hợp đồng hàng loạt.");
            return StatusCode(500, new { success = false, message = $"Lỗi lưu danh sách hợp đồng: {ex.GetBaseException().Message}" });
        }
    }

    private int ResolveCurrentUserId()
    {
        if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0)
            return uid;
        return _db.NguoiDungs.AsNoTracking().OrderBy(u => u.MaNguoiDung).Select(u => u.MaNguoiDung).FirstOrDefault(1);
    }

    private async Task<(HopDong Contract, CuDan Resident)> UpsertContractEntityAsync(
        Phong room,
        string fullName,
        string phone,
        string? nationalId,
        DateTime? startDateTime,
        int durationMonths,
        decimal monthlyRent,
        decimal depositAmount,
        string? terms,
        int creatorId)
    {
        var cleanPhone = phone.Length > 15 ? phone[..15] : phone;
        var cleanCccd = string.IsNullOrWhiteSpace(nationalId)
            ? $"079{Random.Shared.Next(100000000, 999999999)}"
            : nationalId.Trim();
        if (cleanCccd.Length > 20) cleanCccd = cleanCccd[..20];

        var cuDan = await _db.CuDans
            .Include(c => c.MaNguoiDungNavigation)
            .FirstOrDefaultAsync(c => c.SoCanCuoc == cleanCccd || c.MaNguoiDungNavigation.SoDienThoai == cleanPhone);

        if (cuDan == null)
        {
            var user = await _db.NguoiDungs.FirstOrDefaultAsync(u => u.SoDienThoai == cleanPhone || u.TenDangNhap == cleanPhone);
            if (user == null)
            {
                var residentRoleId = await _db.VaiTros
                    .Where(v => v.TenVaiTro == "CuDan")
                    .Select(v => v.MaVaiTro)
                    .FirstOrDefaultAsync();
                if (residentRoleId <= 0) residentRoleId = 4;

                var uniqueUsername = cleanPhone;
                if (await _db.NguoiDungs.AnyAsync(u => u.TenDangNhap == uniqueUsername))
                {
                    uniqueUsername = $"{cleanPhone}_{Random.Shared.Next(10, 99)}";
                }

                user = new NguoiDung
                {
                    TenDangNhap = uniqueUsername,
                    HoTen = fullName.Length > 100 ? fullName[..100] : fullName,
                    SoDienThoai = cleanPhone,
                    ThuDienTu = $"{uniqueUsername}@smartstay.vn",
                    MaBamMatKhau = BCrypt.Net.BCrypt.HashPassword("123456"),
                    MaVaiTro = residentRoleId,
                    DangHoatDong = true,
                    CanDoiMatKhau = true,
                    ThoiDiemTao = DateTime.UtcNow
                };
                _db.NguoiDungs.Add(user);
                await _db.SaveChangesAsync();
            }

            cuDan = await _db.CuDans.FirstOrDefaultAsync(c => c.MaNguoiDung == user.MaNguoiDung);
            if (cuDan == null)
            {
                while (await _db.CuDans.AnyAsync(c => c.SoCanCuoc == cleanCccd))
                {
                    cleanCccd = $"079{Random.Shared.Next(100000000, 999999999)}";
                }
                cuDan = new CuDan
                {
                    MaNguoiDung = user.MaNguoiDung,
                    SoCanCuoc = cleanCccd,
                    GioiTinh = "Nam"
                };
                _db.CuDans.Add(cuDan);
                await _db.SaveChangesAsync();
            }
        }
        else if (cuDan.MaNguoiDungNavigation != null)
        {
            cuDan.MaNguoiDungNavigation.HoTen = fullName.Length > 100 ? fullName[..100] : fullName;
        }

        // Terminate any prior active/draft contracts on this room cleanly
        var existingContracts = await _db.HopDongs
            .Where(h => h.MaPhong == room.MaPhong && (h.TrangThai == "Đang hiệu lực" || h.TrangThai == "Bản nháp"))
            .ToListAsync();
        var startDate = startDateTime.HasValue
            ? DateOnly.FromDateTime(startDateTime.Value)
            : DateOnly.FromDateTime(DateTime.UtcNow);
        foreach (var old in existingContracts)
        {
            old.TrangThai = "Đã thanh lý";
            old.NgayChamDut = startDate;
            old.LyDoChamDut = "Thay thế bởi hợp đồng mới";
        }

        var roomSuffix = room.KyHieuPhong.Replace(".", "").Replace(" ", "");
        var contractCode = $"HD-{startDate.Year}-{roomSuffix}-{Random.Shared.Next(100, 999)}";
        var hopDong = new HopDong
        {
            SoHopDong = contractCode.Length > 30 ? contractCode[..30] : contractCode,
            MaPhong = room.MaPhong,
            NgayBatDau = startDate,
            NgayKetThuc = startDate.AddMonths(durationMonths),
            TienThueHangThang = monthlyRent,
            TienDatCoc = depositAmount,
            DieuKhoan = terms ?? "Thanh toán tiền phòng từ ngày 01 đến ngày 05 hàng tháng.",
            TrangThai = "Đang hiệu lực",
            NguoiTao = creatorId,
            ThoiDiemTao = DateTime.UtcNow
        };
        _db.HopDongs.Add(hopDong);
        await _db.SaveChangesAsync();

        _db.CuDanHopDongs.Add(new CuDanHopDong
        {
            MaHopDong = hopDong.MaHopDong,
            MaCuDan = cuDan.MaCuDan,
            LaDaiDien = true,
            NgayChuyenVao = startDate
        });

        room.TrangThai = "Đang ở";
        room.GiaThue = monthlyRent;

        return (hopDong, cuDan);
    }

    /// <summary>Xem trước Quyết toán trả phòng (Chỉ đọc — không thay đổi hợp đồng hay trạng thái phòng).</summary>
    [Authorize(Roles = "Admin,QuanLy")]
    [HttpGet("{id:int}/quyet-toan-preview")]
    public async Task<IActionResult> PreviewCheckoutSettlement(int id, CancellationToken ct)
    {
        try
        {
            var contract = await _db.HopDongs
                .AsNoTracking()
                .Include(h => h.MaPhongNavigation)
                .FirstOrDefaultAsync(h => h.MaHopDong == id, ct);
            if (contract == null)
                return NotFound(new { success = false, message = "Không tìm thấy hợp đồng cần xem trước quyết toán." });

            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var residentInfo = await (
                from ch in _db.CuDanHopDongs.AsNoTracking()
                join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                where ch.MaHopDong == contract.MaHopDong
                orderby ch.NgayChuyenRa == null descending, ch.LaDaiDien descending, cd.MaCuDan ascending
                select new { nd.HoTen, SoDienThoai = nd.SoDienThoai ?? string.Empty }
            ).FirstOrDefaultAsync(ct);

            var roomInvoices = (await _db.HoaDons
                .AsNoTracking()
                .Include(hd => hd.MaHopDongNavigation)
                .Include(hd => hd.ThanhToans)
                .Where(hd => (hd.MaHopDong == contract.MaHopDong || hd.MaHopDongNavigation.MaPhong == contract.MaPhong)
                    && hd.TrangThai != "Đã thanh toán"
                    && hd.TrangThai != "Đã hủy")
                .OrderByDescending(hd => hd.KyTinhTien)
                .ThenByDescending(hd => hd.MaHoaDon)
                .ToListAsync(ct))
                .GroupBy(hd => (hd.KyTinhTien.Year, hd.KyTinhTien.Month))
                .Select(g => g.First())
                .Select(hd =>
                {
                    var confirmedPaid = hd.ThanhToans
                        .Where(t => string.Equals(t.TrangThai, "Đã xác nhận", StringComparison.OrdinalIgnoreCase)
                            || string.Equals(t.TrangThai, "Thành công", StringComparison.OrdinalIgnoreCase))
                        .Sum(t => t.SoTien);
                    var remaining = Math.Max(0m, hd.TongTien - confirmedPaid);
                    return new
                    {
                        invoiceId = hd.MaHoaDon,
                        invoiceCode = hd.SoHoaDon,
                        billingMonth = hd.KyTinhTien.ToString("MM/yyyy"),
                        totalAmount = hd.TongTien,
                        paidAmount = confirmedPaid,
                        remainingAmount = remaining,
                        status = hd.TrangThai
                    };
                })
                .Where(x => x.remainingAmount > 0m)
                .ToList();

            var unpaidDebt = roomInvoices.Sum(x => x.remainingAmount);

            var openIncidentCount = await _db.PhieuSuCos
                .AsNoTracking()
                .CountAsync(p => p.MaPhong == contract.MaPhong
                    && p.TrangThai != "Hoàn thành"
                    && p.TrangThai != "Đã hủy"
                    && p.TrangThai != "Từ chối", ct);

            var assets = await _db.TaiSanPhongs
                .AsNoTracking()
                .Where(a => a.MaPhong == contract.MaPhong)
                .OrderBy(a => a.TenTaiSan)
                .Select(a => new
                {
                    assetId = a.MaTaiSan,
                    name = a.TenTaiSan,
                    quantity = a.SoLuong,
                    condition = a.TinhTrang,
                    note = a.GhiChu ?? string.Empty
                })
                .ToListAsync(ct);

            var initialDeposit = contract.TienDatCoc;
            var estimatedRefund = Math.Max(0m, initialDeposit - unpaidDebt);
            var shortfall = Math.Max(0m, unpaidDebt - initialDeposit);

            return Ok(new
            {
                success = true,
                isReadOnlyPreview = true,
                preview = new
                {
                    contractId = contract.MaHopDong,
                    contractCode = contract.SoHopDong,
                    roomCode = contract.MaPhongNavigation?.KyHieuPhong ?? "P.---",
                    residentName = residentInfo?.HoTen ?? "Cư dân",
                    residentPhone = residentInfo?.SoDienThoai ?? string.Empty,
                    startDate = contract.NgayBatDau.ToString("yyyy-MM-dd"),
                    endDate = contract.NgayKetThuc.ToString("yyyy-MM-dd"),
                    status = contract.TrangThai,
                    daysRemaining = contract.NgayKetThuc.DayNumber - today.DayNumber,
                    monthlyRent = contract.TienThueHangThang,
                    initialDeposit,
                    unpaidDebt,
                    damageDeductionEstimate = 0m,
                    estimatedRefund,
                    shortfall,
                    openIncidentCount,
                    unpaidInvoices = roomInvoices,
                    assets
                }
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi tạo bản xem trước quyết toán trả phòng cho hợp đồng {ContractId}.", id);
            return StatusCode(500, new { success = false, message = "Không thể tính bảng xem trước quyết toán lúc này." });
        }
    }

    /// <summary>Check-out trả phòng & thanh lý hợp đồng bền vững (lưu checkout_settlements + cập nhật HopDong/Phong).</summary>
    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("checkout")]
    public async Task<IActionResult> CheckoutRoom([FromBody] CheckoutRoomRequestDto req, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(req.RoomCode) && !req.RoomId.HasValue)
            return BadRequest(new { success = false, message = "Vui lòng cung cấp mã phòng để làm thủ tục Check-out." });

        var strategy = _db.Database.CreateExecutionStrategy();
        return await strategy.ExecuteAsync<IActionResult>(async () =>
        {
            await using var tx = await _db.Database.BeginTransactionAsync(ct);

            Phong? room = req.RoomId.HasValue
                ? await _db.Phongs.FirstOrDefaultAsync(p => p.MaPhong == req.RoomId.Value, ct)
                : null;
            if (room == null && !string.IsNullOrWhiteSpace(req.RoomCode))
            {
                var rc = req.RoomCode.Trim();
                room = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == rc, ct);
            }

            if (room == null)
                return NotFound(new { success = false, message = "Không tìm thấy phòng cần Check-out." });

            var activeContracts = await _db.HopDongs
                .Where(h => h.MaPhong == room.MaPhong && (h.TrangThai == "Đang hiệu lực" || h.TrangThai == "Bản nháp"))
                .ToListAsync(ct);

            var activeIds = activeContracts.Select(h => h.MaHopDong).ToList();
            var activeLinks = activeIds.Count == 0
                ? new List<CuDanHopDong>()
                : await _db.CuDanHopDongs
                    .Where(c => activeIds.Contains(c.MaHopDong) && c.NgayChuyenRa == null)
                    .ToListAsync(ct);

            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            HopDong? primaryContract = activeContracts.FirstOrDefault();
            foreach (var hd in activeContracts)
            {
                hd.TrangThai = "Đã thanh lý";
                hd.NgayChamDut = today;
                hd.LyDoChamDut = string.IsNullOrWhiteSpace(req.Note) ? "Thanh lý Check-out trả phòng" : req.Note.Trim();
            }
            foreach (var link in activeLinks)
            {
                link.NgayChuyenRa = today;
            }

            room.TrangThai = "Trống";

            var initialDeposit = req.InitialDeposit > 0
                ? req.InitialDeposit
                : (primaryContract?.TienDatCoc ?? 0m);
            var finalRefund = Math.Max(0m, initialDeposit - req.PropertyDamageDeduction - req.UnpaidDebt);
            var code = $"BB-TLHD-{room.KyHieuPhong.Replace(".", "")}-{DateTime.UtcNow:yyMMddHHmm}";

            var settlement = new CheckoutSettlement
            {
                SettlementCode = code,
                ContractId = primaryContract?.MaHopDong,
                RoomId = room.MaPhong,
                RoomCode = room.KyHieuPhong,
                ResidentName = string.IsNullOrWhiteSpace(req.ResidentName) ? "Cư dân" : req.ResidentName.Trim(),
                ContractCode = primaryContract?.SoHopDong ?? (req.ContractCode ?? string.Empty),
                InitialDeposit = initialDeposit,
                UnpaidDebt = Math.Max(0m, req.UnpaidDebt),
                DamageDeduction = Math.Max(0m, req.PropertyDamageDeduction),
                FinalRefund = finalRefund,
                InspectorName = string.IsNullOrWhiteSpace(req.InspectorName)
                    ? (User.FindFirst("FullName")?.Value ?? "Ban Quản Lý")
                    : req.InspectorName.Trim(),
                Note = string.IsNullOrWhiteSpace(req.Note) ? "Đã nghiệm thu phòng và bàn giao khóa." : req.Note.Trim(),
                CreatedAt = DateTime.UtcNow
            };
            _db.CheckoutSettlements.Add(settlement);

            await _db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);

            return Ok(new
            {
                success = true,
                message = $"Đã thanh lý Check-out phòng {room.KyHieuPhong} và lưu biên bản {settlement.SettlementCode} xuống Supabase.",
                settlement = new
                {
                    id = settlement.Id,
                    settlementCode = settlement.SettlementCode,
                    roomCode = settlement.RoomCode,
                    residentName = settlement.ResidentName,
                    contractCode = settlement.ContractCode,
                    initialDeposit = settlement.InitialDeposit,
                    unpaidDebt = settlement.UnpaidDebt,
                    damageDeduction = settlement.DamageDeduction,
                    finalRefund = settlement.FinalRefund,
                    inspectorName = settlement.InspectorName,
                    note = settlement.Note,
                    createdAt = settlement.CreatedAt
                }
            });
        });
    }
}

public sealed class CheckoutRoomRequestDto
{
    public int? RoomId { get; set; }
    public string? RoomCode { get; set; }
    public string? ResidentName { get; set; }
    public string? ContractCode { get; set; }
    public decimal InitialDeposit { get; set; }
    public decimal UnpaidDebt { get; set; }
    public decimal PropertyDamageDeduction { get; set; }
    public string? InspectorName { get; set; }
    public string? Note { get; set; }
}

public class CreateContractDto
{
    public int? MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string ResidentName { get; set; } = string.Empty;
    public string ResidentPhone { get; set; } = string.Empty;
    public string? NationalId { get; set; }
    public DateTime? StartDate { get; set; }
    public int DurationMonths { get; set; } = 12;
    public decimal MonthlyRent { get; set; }
    public decimal DepositAmount { get; set; }
    public string? Terms { get; set; }
}

public class RenewContractDto
{
    public int AdditionalMonths { get; set; } = 12;
}
