using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

[ApiController]
[Route("api/hethong")]
public class HeThongApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<HeThongApiController> _logger;

    public HeThongApiController(SmartStayDbContext db, ILogger<HeThongApiController> logger)
    {
        _db = db;
        _logger = logger;
    }

    [Authorize]
    [HttpGet("cauhinh")]
    public async Task<IActionResult> GetSystemConfig()
    {
        try
        {
            var org = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            var electricTiers = await _db.BacGia
                .AsNoTracking()
                .Where(b => b.MaDichVu == 1)
                .OrderBy(b => b.ThuTuBac)
                .ToListAsync();
            var waterTiers = await _db.BacGia
                .AsNoTracking()
                .Where(b => b.MaDichVu == 2)
                .OrderBy(b => b.ThuTuBac)
                .ToListAsync();

            return Ok(new
            {
                maToChuc = org?.MaToChuc ?? 1,
                tenToChuc = org?.TenToChuc ?? "Ban Quản Lý SmartStay Co-Living",
                maNganHang = org?.MaNganHang ?? "970422",
                soTaiKhoanNganHang = org?.SoTaiKhoanNganHang ?? "VA-SMARTSTAY-••••8899",
                tenChuTaiKhoan = org?.TenChuTaiKhoan ?? "QUY NOI KHU SMARTSTAY (SANDBOX)",
                soNgayHanThanhToan = org?.SoNgayHanThanhToan ?? 10,
                isSandboxMode = (org?.SoTaiKhoanNganHang ?? "").StartsWith("VA-", StringComparison.OrdinalIgnoreCase)
                    || (org?.TenChuTaiKhoan ?? "").Contains("SANDBOX", StringComparison.OrdinalIgnoreCase),
                electricTiers = electricTiers.Select(b => new
                {
                    maBacGia = b.MaBacGia,
                    thuTuBac = b.ThuTuBac,
                    soLuongTu = b.SoLuongTu,
                    soLuongDen = b.SoLuongDen,
                    donGia = b.DonGia
                }),
                waterTiers = waterTiers.Select(b => new
                {
                    maBacGia = b.MaBacGia,
                    thuTuBac = b.ThuTuBac,
                    soLuongTu = b.SoLuongTu,
                    soLuongDen = b.SoLuongDen,
                    donGia = b.DonGia
                })
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi đọc cấu hình hệ thống từ CSDL.");
            return StatusCode(503, new { success = false, message = "Không thể đọc cấu hình hệ thống từ cơ sở dữ liệu." });
        }
    }

    [Authorize(Roles = "Admin")]
    [HttpPut("cauhinh")]
    public async Task<IActionResult> UpdateSystemConfig([FromBody] UpdateSystemConfigDto req)
    {
        try
        {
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

            if (!string.IsNullOrWhiteSpace(req.BankBin))
                org.MaNganHang = req.BankBin.Trim();
            if (!string.IsNullOrWhiteSpace(req.AccountNumber))
                org.SoTaiKhoanNganHang = req.AccountNumber.Trim();
            if (!string.IsNullOrWhiteSpace(req.AccountHolder))
                org.TenChuTaiKhoan = req.AccountHolder.Trim().ToUpperInvariant();
            if (req.DueDays > 0)
                org.SoNgayHanThanhToan = req.DueDays;

            if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0)
            {
                if (await _db.NguoiDungs.AnyAsync(u => u.MaNguoiDung == uid))
                    org.NguoiCapNhat = uid;
            }

            if (req.ElectricPrices is { Count: > 0 })
            {
                await UpsertServiceTiersAsync(1, "Điện sinh hoạt", "kWh", req.ElectricPrices, new[] { (0m, (decimal?)50m), (51m, 100m), (101m, 200m), (201m, null) });
            }

            if (req.WaterPrices is { Count: > 0 })
            {
                await UpsertServiceTiersAsync(2, "Nước sinh hoạt", "m³", req.WaterPrices, new[] { (0m, (decimal?)5m), (6m, 10m), (11m, null) });
            }

            await _db.SaveChangesAsync();
            return Ok(new { success = true, message = "Đã lưu cấu hình tổ chức, VietQR và biểu giá bậc thang xuống Supabase PostgreSQL." });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi lưu cấu hình hệ thống xuống CSDL.");
            return StatusCode(500, new { success = false, message = $"Không thể lưu cấu hình xuống CSDL: {ex.GetBaseException().Message}" });
        }
    }

    private async Task UpsertServiceTiersAsync(
        int serviceId,
        string serviceName,
        string unit,
        List<decimal> prices,
        (decimal From, decimal? To)[] defaultRanges)
    {
        if (!await _db.DichVus.AnyAsync(d => d.MaDichVu == serviceId))
        {
            _db.DichVus.Add(new DichVu
            {
                MaDichVu = serviceId,
                TenDichVu = serviceName,
                DonVi = unit,
                LoaiDichVu = "BacThang",
                DangHoatDong = true
            });
            await _db.SaveChangesAsync();
        }

        var existing = await _db.BacGia
            .Where(b => b.MaDichVu == serviceId)
            .OrderBy(b => b.ThuTuBac)
            .ToListAsync();

        for (int i = 0; i < prices.Count; i++)
        {
            var tierNum = i + 1;
            var price = Math.Max(0m, prices[i]);
            var row = existing.FirstOrDefault(b => b.ThuTuBac == tierNum);
            if (row != null)
            {
                row.DonGia = price;
            }
            else
            {
                var range = i < defaultRanges.Length
                    ? defaultRanges[i]
                    : (From: i * 50m + 1m, To: (decimal?)null);
                _db.BacGia.Add(new BacGium
                {
                    MaDichVu = serviceId,
                    ThuTuBac = tierNum,
                    SoLuongTu = range.From,
                    SoLuongDen = range.To,
                    DonGia = price,
                    HieuLucTu = new DateOnly(2026, 1, 1)
                });
            }
        }
    }
}

public class UpdateSystemConfigDto
{
    public string? BankBin { get; set; }
    public string? AccountNumber { get; set; }
    public string? AccountHolder { get; set; }
    public int DueDays { get; set; } = 10;
    public List<decimal>? ElectricPrices { get; set; }
    public List<decimal>? WaterPrices { get; set; }
}
