using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

public class SystemConfigViewModel
{
    public string BankCode { get; set; } = "970422";
    public string AccountNumber { get; set; } = "VA-SMARTSTAY-••••8899";
    public string AccountHolder { get; set; } = "QUY NOI KHU SMARTSTAY (SANDBOX)";
    public int DueDays { get; set; } = 10;
    public List<decimal> ElectricPrices { get; set; } = new() { 1800m, 2200m, 2700m, 3200m };
    public List<decimal> WaterPrices { get; set; } = new() { 12000m, 15000m, 18000m };
}

[Authorize(Roles = "Admin")]
public class HeThongController : Controller
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<HeThongController> _logger;

    public HeThongController(SmartStayDbContext db, ILogger<HeThongController> logger)
    {
        _db = db;
        _logger = logger;
    }

    public async Task<IActionResult> CauHinh()
    {
        ViewData["Title"] = "Cấu Hình Hệ Thống & Cổng Thanh Toán VietQR";
        var vm = new SystemConfigViewModel();
        try
        {
            var org = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            if (org != null)
            {
                vm.BankCode = string.IsNullOrWhiteSpace(org.MaNganHang) ? "970422" : org.MaNganHang;
                vm.AccountNumber = string.IsNullOrWhiteSpace(org.SoTaiKhoanNganHang) ? "VA-SMARTSTAY-••••8899" : org.SoTaiKhoanNganHang;
                vm.AccountHolder = string.IsNullOrWhiteSpace(org.TenChuTaiKhoan) ? "QUY NOI KHU SMARTSTAY (SANDBOX)" : org.TenChuTaiKhoan;
                vm.DueDays = org.SoNgayHanThanhToan > 0 ? org.SoNgayHanThanhToan : 10;
            }

            var elec = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 1).OrderBy(b => b.ThuTuBac).Select(b => b.DonGia).ToListAsync();
            if (elec.Count > 0) vm.ElectricPrices = elec;
            while (vm.ElectricPrices.Count < 4) vm.ElectricPrices.Add(3200m);

            var water = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 2).OrderBy(b => b.ThuTuBac).Select(b => b.DonGia).ToListAsync();
            if (water.Count > 0) vm.WaterPrices = water;
            while (vm.WaterPrices.Count < 3) vm.WaterPrices.Add(18000m);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Không tải được CauHinhToChuc / BacGia từ CSDL.");
            TempData["ErrorMessage"] = "Cảnh báo: Không thể đọc cấu hình từ cơ sở dữ liệu Supabase.";
        }
        return View(vm);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> LuuCauHinh(
        string bankCode,
        string accountNumber,
        string accountHolder,
        decimal giaDienBac1,
        decimal giaDienBac2,
        decimal giaDienBac3,
        decimal giaDienBac4,
        decimal giaNuocBac1,
        decimal giaNuocBac2,
        decimal giaNuocBac3)
    {
        try
        {
            var normalizedBank = bankCode?.Trim() switch
            {
                "MB" => "970422",
                "ICB" => "970415",
                "VCB" => "970436",
                "TCB" => "970407",
                var raw when !string.IsNullOrWhiteSpace(raw) => raw,
                _ => "970422"
            };

            var org = await _db.CauHinhToChucs.OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            if (org == null)
            {
                org = new CauHinhToChuc
                {
                    MaToChuc = 1,
                    TenToChuc = "Ban Quản Lý SmartStay Co-Living",
                    SoNgayHanThanhToan = 10
                };
                _db.CauHinhToChucs.Add(org);
            }

            org.MaNganHang = normalizedBank;
            org.SoTaiKhoanNganHang = string.IsNullOrWhiteSpace(accountNumber) ? org.SoTaiKhoanNganHang : accountNumber.Trim();
            org.TenChuTaiKhoan = string.IsNullOrWhiteSpace(accountHolder) ? org.TenChuTaiKhoan : accountHolder.Trim().ToUpperInvariant();

            if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0)
            {
                if (await _db.NguoiDungs.AnyAsync(u => u.MaNguoiDung == uid))
                    org.NguoiCapNhat = uid;
            }

            await UpsertTiersAsync(1, "Điện sinh hoạt", "kWh", new[] { giaDienBac1, giaDienBac2, giaDienBac3, giaDienBac4 },
                new[] { (0m, (decimal?)50m), (51m, 100m), (101m, 200m), (201m, null) });
            await UpsertTiersAsync(2, "Nước sinh hoạt", "m³", new[] { giaNuocBac1, giaNuocBac2, giaNuocBac3 },
                new[] { (0m, (decimal?)5m), (6m, 10m), (11m, null) });

            await _db.SaveChangesAsync();
            TempData["SuccessMessage"] = "Đã lưu thông số cấu hình hệ thống, tài khoản VietQR và biểu giá điện nước bậc thang xuống Supabase PostgreSQL!";
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi lưu cấu hình hệ thống xuống CSDL.");
            TempData["ErrorMessage"] = $"Không thể lưu cấu hình xuống cơ sở dữ liệu: {ex.GetBaseException().Message}";
        }
        return RedirectToAction("CauHinh");
    }

    private async Task UpsertTiersAsync(
        int serviceId,
        string name,
        string unit,
        decimal[] prices,
        (decimal From, decimal? To)[] defaults)
    {
        if (!await _db.DichVus.AnyAsync(d => d.MaDichVu == serviceId))
        {
            _db.DichVus.Add(new DichVu
            {
                MaDichVu = serviceId,
                TenDichVu = name,
                DonVi = unit,
                LoaiDichVu = "BacThang",
                DangHoatDong = true
            });
            await _db.SaveChangesAsync();
        }

        var rows = await _db.BacGia.Where(b => b.MaDichVu == serviceId).OrderBy(b => b.ThuTuBac).ToListAsync();
        for (int i = 0; i < prices.Length; i++)
        {
            var tierNum = i + 1;
            var p = Math.Max(0m, prices[i]);
            var existing = rows.FirstOrDefault(r => r.ThuTuBac == tierNum);
            if (existing != null)
            {
                if (p > 0) existing.DonGia = p;
            }
            else if (p > 0)
            {
                _db.BacGia.Add(new BacGium
                {
                    MaDichVu = serviceId,
                    ThuTuBac = tierNum,
                    SoLuongTu = defaults[i].From,
                    SoLuongDen = defaults[i].To,
                    DonGia = p,
                    HieuLucTu = new DateOnly(2026, 1, 1)
                });
            }
        }
    }
}
