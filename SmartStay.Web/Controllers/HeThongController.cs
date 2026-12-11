using System.Globalization;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

public class SystemConfigViewModel
{
    // Tab 1: Thông tin chung
    public string BuildingName { get; set; } = "SmartStay Co-Living Residence";
    public string BuildingAddress { get; set; } = "475A Điện Biên Phủ, Phường 25, Quận Bình Thạnh, TP.HCM";
    public string Hotline { get; set; } = "1900 8899 24";
    public int MeterClosingDay { get; set; } = 28;
    public int DueDays { get; set; } = 10;

    // Tab 2: Tài chính & VietQR
    public string BankCode { get; set; } = "970422";
    public string AccountNumber { get; set; } = "VA-SMARTSTAY-••••8899";
    public string AccountHolder { get; set; } = "QUY NOI KHU SMARTSTAY (SANDBOX)";
    public List<decimal> ElectricPrices { get; set; } = new() { 1800m, 2200m, 2700m, 3200m };
    public List<decimal> WaterPrices { get; set; } = new() { 12000m, 15000m, 18000m };
    public decimal FixedServiceFee { get; set; } = 200000m;

    // Tab 3: Vận hành & SLA
    public int SlaUrgentHours { get; set; } = 2;
    public int SlaHighHours { get; set; } = 8;
    public int SlaMediumHours { get; set; } = 24;
    public int SlaLowHours { get; set; } = 72;
    public bool AllowSelfRegister { get; set; } = true;
    public int ChatMaxImageMb { get; set; } = 10;
}

[Authorize(Roles = "Admin,QuanLy")]
public class HeThongController : Controller
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<HeThongController> _logger;

    public HeThongController(SmartStayDbContext db, ILogger<HeThongController> logger)
    {
        _db = db;
        _logger = logger;
    }

    [HttpGet("/HeThong/CauHinh")]
    [HttpGet("/CauHinh")]
    [HttpGet("/CauHinh/Index")]
    public async Task<IActionResult> CauHinh()
    {
        ViewData["Title"] = "Cài đặt hệ thống & Ngân hàng";
        var vm = new SystemConfigViewModel();
        try
        {
            var org = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            if (org != null)
            {
                if (!string.IsNullOrWhiteSpace(org.TenToChuc)) vm.BuildingName = org.TenToChuc;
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

            var kv = await _db.SystemSettings.AsNoTracking()
                .ToDictionaryAsync(s => s.SettingKey, s => s.SettingValue, StringComparer.OrdinalIgnoreCase);

            if (kv.TryGetValue("building_name", out var bn) && !string.IsNullOrWhiteSpace(bn)) vm.BuildingName = bn;
            if (kv.TryGetValue("building_address", out var ba) && !string.IsNullOrWhiteSpace(ba)) vm.BuildingAddress = ba;
            if (kv.TryGetValue("hotline", out var hl) && !string.IsNullOrWhiteSpace(hl)) vm.Hotline = hl;
            if (kv.TryGetValue("meter_closing_day", out var mcd) && int.TryParse(mcd, out var mcdVal) && mcdVal is >= 1 and <= 31) vm.MeterClosingDay = mcdVal;
            if (kv.TryGetValue("fixed_service_fee", out var fsf) && decimal.TryParse(fsf, NumberStyles.Any, CultureInfo.InvariantCulture, out var fsfVal) && fsfVal >= 0) vm.FixedServiceFee = fsfVal;
            if (kv.TryGetValue("sla_urgent_hours", out var su) && int.TryParse(su, out var suVal) && suVal > 0) vm.SlaUrgentHours = suVal;
            if (kv.TryGetValue("sla_high_hours", out var sh) && int.TryParse(sh, out var shVal) && shVal > 0) vm.SlaHighHours = shVal;
            if (kv.TryGetValue("sla_medium_hours", out var sm) && int.TryParse(sm, out var smVal) && smVal > 0) vm.SlaMediumHours = smVal;
            if (kv.TryGetValue("sla_low_hours", out var sl) && int.TryParse(sl, out var slVal) && slVal > 0) vm.SlaLowHours = slVal;
            if (kv.TryGetValue("allow_self_register", out var asr) && bool.TryParse(asr, out var asrVal)) vm.AllowSelfRegister = asrVal;
            if (kv.TryGetValue("chat_max_image_mb", out var cmi) && int.TryParse(cmi, out var cmiVal) && cmiVal is >= 1 and <= 25) vm.ChatMaxImageMb = cmiVal;
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Không tải được CauHinhToChuc / BacGia / SystemSettings từ CSDL.");
            TempData["ErrorMessage"] = "Cảnh báo: Không thể đọc đầy đủ cấu hình từ cơ sở dữ liệu Supabase.";
        }
        return View("~/Views/HeThong/CauHinh.cshtml", vm);
    }
}
