using System.Reflection;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Data;
using SmartStay.Web.Models;
using Xunit;

namespace SmartStay.Web.Tests;

public sealed class AdminQaRemediationTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static readonly JsonSerializerOptions CamelJson = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    private static JsonElement ToJson(object? value) => JsonSerializer.SerializeToElement(value, CamelJson);

    private static T WithUser<T>(T ctrl, int userId, string role, bool bearer = true) where T : ControllerBase
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString()),
            new(ClaimTypes.Role, role),
            new("FullName", $"{role} User")
        };
        var http = new DefaultHttpContext
        {
            User = new ClaimsPrincipal(new ClaimsIdentity(claims, "test"))
        };
        if (bearer)
        {
            http.Request.Headers["Authorization"] = "Bearer unit-test-token";
        }
        ctrl.ControllerContext = new ControllerContext { HttpContext = http };
        return ctrl;
    }

    [Fact]
    public async Task GetTechnicians_ReturnsActiveKyThuatFromNguoiDung_WithActiveTicketCounts()
    {
        using var db = _env.NewDb();
        var ktvRole = new VaiTro { TenVaiTro = "KyThuat" };
        db.VaiTros.Add(ktvRole);
        await db.SaveChangesAsync();

        var ktvHung = new NguoiDung
        {
            TenDangNhap = "ktv_hung",
            HoTen = "Nguyễn Minh Hùng",
            SoDienThoai = "0909111222",
            MaBamMatKhau = "x",
            MaVaiTro = ktvRole.MaVaiTro,
            DangHoatDong = true,
            ThoiDiemTao = DateTime.UtcNow
        };
        var ktvInactive = new NguoiDung
        {
            TenDangNhap = "ktv_off",
            HoTen = "KTV Nghỉ Việc",
            MaBamMatKhau = "x",
            MaVaiTro = ktvRole.MaVaiTro,
            DangHoatDong = false,
            ThoiDiemTao = DateTime.UtcNow
        };
        db.NguoiDungs.AddRange(ktvHung, ktvInactive);
        await db.SaveChangesAsync();

        var catId = await db.DanhMucSuCos.Select(d => d.MaDanhMuc).FirstAsync();
        db.PhieuSuCos.Add(new PhieuSuCo
        {
            SoPhieuSuCo = "SC-2026-801",
            MaPhong = _env.RoomA,
            MaCuDan = _env.CuDanAId,
            MaDanhMuc = catId,
            TieuDe = "Rò nước ống xả",
            MoTa = "Kiểm tra",
            UuTien = "Cao",
            TrangThai = "Đang sửa",
            NguoiDuocGiao = ktvHung.MaNguoiDung,
            ThoiDiemTao = DateTime.UtcNow
        });
        await db.SaveChangesAsync();

        var ctrl = WithUser(new IncidentCallApiController(_env.NewService(db)), _env.AdminId, "Admin");
        var res = await ctrl.GetTechnicians(db, CancellationToken.None);
        var ok = Assert.IsType<OkObjectResult>(res);
        var json = ToJson(ok.Value);
        Assert.True(json.GetProperty("success").GetBoolean());

        var data = json.GetProperty("data").EnumerateArray().ToList();
        Assert.Single(data);
        Assert.Equal("ktv_hung", data[0].GetProperty("username").GetString());
        Assert.Equal("Nguyễn Minh Hùng", data[0].GetProperty("fullName").GetString());
        Assert.Equal(1, data[0].GetProperty("activeTickets").GetInt32());
    }

    [Fact]
    public async Task DeleteIncident_IsAdminOnly_AndDeletesTicketAndChildRecordsCleanly()
    {
        var method = typeof(IncidentCallApiController).GetMethod(nameof(IncidentCallApiController.DeleteIncident));
        var authAttr = method!.GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(authAttr);
        Assert.Equal("Admin", authAttr!.Roles);

        using var db = _env.NewDb();
        var catId = await db.DanhMucSuCos.Select(d => d.MaDanhMuc).FirstAsync();
        var ticket = new PhieuSuCo
        {
            SoPhieuSuCo = "SC-2026-999",
            MaPhong = _env.RoomA,
            MaCuDan = _env.CuDanAId,
            MaDanhMuc = catId,
            TieuDe = "[TEST_BB] Xóa thử nghiệm",
            MoTa = "Test delete",
            UuTien = "Trung bình",
            TrangThai = "Chờ xử lý",
            ThoiDiemTao = DateTime.UtcNow
        };
        db.PhieuSuCos.Add(ticket);
        await db.SaveChangesAsync();

        db.TraoDoiSuCos.Add(new TraoDoiSuCo
        {
            MaPhieuSuCo = ticket.MaPhieuSuCo,
            MaNguoiDung = _env.AdminId,
            NoiDung = "Bình luận test",
            LaNoiBo = false,
            ThoiDiemTao = DateTime.UtcNow
        });
        db.LichSuSuCos.Add(new LichSuSuCo
        {
            MaPhieuSuCo = ticket.MaPhieuSuCo,
            TrangThaiCu = "Chờ xử lý",
            TrangThaiMoi = "Đang sửa",
            NguoiThayDoi = _env.AdminId,
            ThoiDiemThayDoi = DateTime.UtcNow
        });
        await db.SaveChangesAsync();

        var ctrl = WithUser(new IncidentCallApiController(_env.NewService(db)), _env.AdminId, "Admin");
        var res = await ctrl.DeleteIncident(ticket.MaPhieuSuCo, db, CancellationToken.None);
        var ok = Assert.IsType<OkObjectResult>(res);
        var json = ToJson(ok.Value);
        Assert.True(json.GetProperty("success").GetBoolean());
        Assert.Equal("SC-2026-999", json.GetProperty("ticketCode").GetString());

        Assert.False(await db.PhieuSuCos.AnyAsync(p => p.MaPhieuSuCo == ticket.MaPhieuSuCo));
        Assert.False(await db.TraoDoiSuCos.AnyAsync(t => t.MaPhieuSuCo == ticket.MaPhieuSuCo));
        Assert.False(await db.LichSuSuCos.AnyAsync(l => l.MaPhieuSuCo == ticket.MaPhieuSuCo));
    }

    [Fact]
    public async Task PreviewCheckoutSettlement_ComputesRefundReadOnly_WithoutMutatingContractOrRoom()
    {
        using var db = _env.NewDb();
        var contract = await db.HopDongs.FirstAsync(h => h.MaPhong == _env.RoomA);
        var inv = new HoaDon
        {
            SoHoaDon = "HD-202612-A101",
            MaHopDong = contract.MaHopDong,
            KyTinhTien = new DateOnly(2026, 12, 1),
            NgayPhatHanh = new DateOnly(2026, 12, 1),
            NgayDenHan = new DateOnly(2026, 12, 10),
            TongTien = 1200000m,
            TrangThai = "Chưa thanh toán",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = DateTime.UtcNow
        };
        db.HoaDons.Add(inv);
        await db.SaveChangesAsync();
        db.ThanhToans.Add(new ThanhToan
        {
            MaHoaDon = inv.MaHoaDon,
            SoTien = 200000m,
            PhuongThucThanhToan = "VietQR",
            ThoiDiemThanhToan = DateTime.UtcNow,
            TrangThai = "Đã xác nhận",
            NguoiGuiThanhToan = _env.ResidentA
        });
        db.TaiSanPhongs.Add(new TaiSanPhong
        {
            MaPhong = _env.RoomA,
            TenTaiSan = "Máy lạnh Inverter 1HP",
            SoLuong = 1,
            TinhTrang = "Tốt"
        });
        await db.SaveChangesAsync();

        var ctrl = WithUser(new HopDongApiController(db, NullLogger<HopDongApiController>.Instance), _env.AdminId, "Admin");
        var res = await ctrl.PreviewCheckoutSettlement(contract.MaHopDong, CancellationToken.None);
        var ok = Assert.IsType<OkObjectResult>(res);
        var json = ToJson(ok.Value);

        Assert.True(json.GetProperty("success").GetBoolean());
        Assert.True(json.GetProperty("isReadOnlyPreview").GetBoolean());
        var prev = json.GetProperty("preview");
        Assert.Equal(3000000m, prev.GetProperty("initialDeposit").GetDecimal());
        Assert.Equal(1000000m, prev.GetProperty("unpaidDebt").GetDecimal());
        Assert.Equal(2000000m, prev.GetProperty("estimatedRefund").GetDecimal());
        Assert.Single(prev.GetProperty("assets").EnumerateArray());

        // Đảm bảo chế độ xem trước KHÔNG làm thay đổi trạng thái hợp đồng hay phòng
        var contractAfter = await db.HopDongs.AsNoTracking().FirstAsync(h => h.MaHopDong == contract.MaHopDong);
        var roomAfter = await db.Phongs.AsNoTracking().FirstAsync(p => p.MaPhong == _env.RoomA);
        Assert.Equal("Đang hiệu lực", contractAfter.TrangThai);
        Assert.Equal("Đang ở", roomAfter.TrangThai);
    }

    [Fact]
    public async Task UpdateSystemConfig_BlocksQuanLyFromChangingVietQrBankAccount_AllowsAdminAndNonBankUpdates()
    {
        using var db = _env.NewDb();
        db.CauHinhToChucs.Add(new CauHinhToChuc
        {
            MaToChuc = 1,
            TenToChuc = "SmartStay",
            MaNganHang = "970422",
            SoTaiKhoanNganHang = "0389999888",
            TenChuTaiKhoan = "SMARTSTAY",
            SoNgayHanThanhToan = 10
        });
        await db.SaveChangesAsync();

        var config = new ConfigurationBuilder().Build();
        var mgrCtrl = WithUser(
            new HeThongApiController(db, config, NullLogger<HeThongApiController>.Instance, _env.Hub),
            _env.ManagerAId,
            "QuanLy");

        // 1. QuanLy cố đổi STK VietQR -> HTTP 403
        var deniedRes = await mgrCtrl.UpdateSystemConfig(new UpdateSystemConfigDto
        {
            BankBin = "970436",
            AccountNumber = "9999999999",
            AccountHolder = "HACKER"
        });
        var obj403 = Assert.IsType<ObjectResult>(deniedRes);
        Assert.Equal(403, obj403.StatusCode);

        // 2. QuanLy chỉ đổi Hotline (không sửa STK) -> HTTP 200 & STK gốc vẫn nguyên vẹn
        var okMgrRes = await mgrCtrl.UpdateSystemConfig(new UpdateSystemConfigDto
        {
            Hotline = "1900 8899 99"
        });
        Assert.IsType<OkObjectResult>(okMgrRes);
        var orgAfterMgr = await db.CauHinhToChucs.AsNoTracking().FirstAsync();
        Assert.Equal("0389999888", orgAfterMgr.SoTaiKhoanNganHang);

        // 3. Admin đổi STK VietQR -> HTTP 200 và lưu thành công
        var adminCtrl = WithUser(
            new HeThongApiController(db, config, NullLogger<HeThongApiController>.Instance, _env.Hub),
            _env.AdminId,
            "Admin");
        var okAdminRes = await adminCtrl.UpdateSystemConfig(new UpdateSystemConfigDto
        {
            BankBin = "970436",
            AccountNumber = "1122334455",
            AccountHolder = "SMARTSTAY ADMIN"
        });
        Assert.IsType<OkObjectResult>(okAdminRes);
        var orgAfterAdmin = await db.CauHinhToChucs.AsNoTracking().FirstAsync();
        Assert.Equal("970436", orgAfterAdmin.MaNganHang);
        Assert.Equal("1122334455", orgAfterAdmin.SoTaiKhoanNganHang);
    }
}
