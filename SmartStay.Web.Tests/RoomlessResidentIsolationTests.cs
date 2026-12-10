using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public class RoomlessResidentIsolationTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static ClaimsPrincipal ResidentPrincipal(int userId, string fullName = "New Resident", string? roomClaim = null)
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString()),
            new(ClaimTypes.Role, "CuDan"),
            new("FullName", fullName)
        };
        if (!string.IsNullOrWhiteSpace(roomClaim))
        {
            claims.Add(new Claim("RoomCode", roomClaim));
        }
        return new ClaimsPrincipal(new ClaimsIdentity(claims, "test"));
    }

    private static T AttachUser<T>(T ctrl, ClaimsPrincipal user) where T : ControllerBase
    {
        ctrl.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext { User = user } };
        return ctrl;
    }

    [Fact]
    public async Task RoomlessResident_ProfileInvoicesSplitBillGuestPass_NeverLeakP305DemoData()
    {
        using var db = _env.NewDb();

        // Seed một bảng chia tiền phòng P.305 để chắc chắn user CHUA_CO_PHONG KHÔNG bị rò rỉ dữ liệu P.305
        db.RoomSplitBills.Add(new RoomSplitBill
        {
            RoomCode = "P.305",
            BillingPeriod = "2026-10",
            InvoiceCode = "HĐ-2026-10-305",
            SplitMethod = "equal",
            TotalAmount = 4159000m,
            FixedCost = 3800000m,
            UtilityCost = 359000m,
            MembersJson = "[{\"name\":\"Hồ Ngọc Bảo\",\"code\":\"BAO1\",\"isPaid\":true}]",
            UpdatedByUserId = _env.ResidentA
        });

        // Seed một hóa đơn thật cho phòng A.101 (ResidentA)
        var contractA = await db.HopDongs.FirstAsync(h => h.MaPhong == _env.RoomA);
        db.HoaDons.Add(new HoaDon
        {
            SoHoaDon = "HD-TEST-A101",
            MaHopDong = contractA.MaHopDong,
            KyTinhTien = new DateOnly(2026, 10, 1),
            TongTien = 4159000m,
            TrangThai = "Chờ thanh toán",
            NguoiTao = _env.AdminId
        });
        await db.SaveChangesAsync();

        var prospectPrincipal = ResidentPrincipal(_env.GuestProspect, "Cư Dân Mới", "CHUA_CO_PHONG");
        var sec = _env.NewService(db);

        // 1. GET /api/profile/me -> hasRoom = false, roomCode = null, activeContract = null, roommates = []
        var profileCtrl = AttachUser(
            new ProfileApiController(db, sec, new ConfigurationBuilder().Build(), NullLogger<ProfileApiController>.Instance),
            prospectPrincipal);
        var profileRes = Assert.IsType<OkObjectResult>(await profileCtrl.GetMine(default));
        var profileJson = JsonDocument.Parse(JsonSerializer.Serialize(profileRes.Value)).RootElement.GetProperty("data");

        Assert.False(profileJson.GetProperty("hasRoom").GetBoolean());
        Assert.Equal(JsonValueKind.Null, profileJson.GetProperty("roomCode").ValueKind);
        Assert.Equal(JsonValueKind.Null, profileJson.GetProperty("activeContract").ValueKind);
        Assert.Equal(0, profileJson.GetProperty("roommates").GetArrayLength());
        Assert.DoesNotContain("P.305", profileJson.ToString());
        Assert.DoesNotContain("Hồ Ngọc Bảo", profileJson.ToString());

        // 2. GET /api/hoadon -> 403 Forbidden (NO_ACTIVE_ROOM)
        var invoiceCtrl = AttachUser(
            new HoaDonApiController(db, new InvoiceCalculationService(), NullLogger<HoaDonApiController>.Instance),
            prospectPrincipal);
        var invRes = Assert.IsType<ObjectResult>(await invoiceCtrl.LayDanhSachHoaDon());
        Assert.Equal(403, invRes.StatusCode);
        Assert.Equal("NO_ACTIVE_ROOM", JsonDocument.Parse(JsonSerializer.Serialize(invRes.Value)).RootElement.GetProperty("errorCode").GetString());

        // 3. GET /api/incidents -> 403 Forbidden (NO_ACTIVE_ROOM)
        var incidentCtrl = AttachUser(new IncidentCallApiController(sec), prospectPrincipal);
        var incGet = Assert.IsType<ObjectResult>(await incidentCtrl.GetIncidents(null, null, default));
        Assert.Equal(403, incGet.StatusCode);
        Assert.Equal("NO_ACTIVE_ROOM", JsonDocument.Parse(JsonSerializer.Serialize(incGet.Value)).RootElement.GetProperty("errorCode").GetString());

        // 4. GET /api/split-bills/current -> 403 Forbidden (NO_ACTIVE_ROOM, KHÔNG trả về P.305!)
        var featureCtrl = AttachUser(new PersistenceFeatureApiController(db, sec), prospectPrincipal);
        var splitGet = Assert.IsType<ObjectResult>(await featureCtrl.GetCurrentSplitBill("P.305", "2026-10", default));
        Assert.Equal(403, splitGet.StatusCode);
        Assert.Equal("NO_ACTIVE_ROOM", JsonDocument.Parse(JsonSerializer.Serialize(splitGet.Value)).RootElement.GetProperty("errorCode").GetString());

        // 5. POST /api/split-bills/current, /api/guest-passes, /api/iot/unlock -> 403 Forbidden
        var saveSplitRes = Assert.IsType<ObjectResult>(await featureCtrl.SaveCurrentSplitBill(new SaveSplitBillRequestDto
        {
            RoomCode = "P.305",
            SplitMethod = "equal",
            TotalAmount = 1000000
        }, default));
        Assert.Equal(403, saveSplitRes.StatusCode);

        var passRes = Assert.IsType<ObjectResult>(await featureCtrl.CreateGuestPass(new CreateGuestPassDto
        {
            RoomCode = "P.305",
            GuestName = "Khách Thử"
        }, default));
        Assert.Equal(403, passRes.StatusCode);

        var unlockRes = Assert.IsType<ObjectResult>(await featureCtrl.UnlockDoor(new IotUnlockRequestDto
        {
            RoomCode = "P.305"
        }, default));
        Assert.Equal(403, unlockRes.StatusCode);

        // 6. POST /api/ocr/read-meter & GET /api/personal-meter-logs -> 403 Forbidden (NO_ACTIVE_ROOM)
        var ocrCtrl = AttachUser(new OcrApiController(new StubMeterOcrService(), sec), prospectPrincipal);
        var ocrRes = Assert.IsType<ObjectResult>(await ocrCtrl.ReadMeter(new OcrReadMeterRequestDto { MeterType = "electric" }, default));
        Assert.Equal(403, ocrRes.StatusCode);
        Assert.Equal("NO_ACTIVE_ROOM", JsonDocument.Parse(JsonSerializer.Serialize(ocrRes.Value)).RootElement.GetProperty("errorCode").GetString());

        var meterLogCtrl = AttachUser(new PersonalMeterLogsApiController(db, sec), prospectPrincipal);
        var meterGet = Assert.IsType<ObjectResult>(await meterLogCtrl.GetMine(default));
        Assert.Equal(403, meterGet.StatusCode);

        // 7. GET /api/social/residents/search -> 403 Forbidden (NO_ACTIVE_ROOM)
        var socialCtrl = AttachUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            prospectPrincipal);
        var socialSearch = Assert.IsType<ObjectResult>(await socialCtrl.SearchResidents("0901234567", default));
        Assert.Equal(403, socialSearch.StatusCode);
        Assert.Equal("NO_ACTIVE_ROOM", JsonDocument.Parse(JsonSerializer.Serialize(socialSearch.Value)).RootElement.GetProperty("errorCode").GetString());
    }

    private sealed class StubMeterOcrService : IMeterOcrService
    {
        public Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBase64Async(string? imageBase64, string? meterType, int? previousReading, CancellationToken ct = default)
            => Task.FromResult((200, new MeterOcrResultDto { IsReadable = true }));

        public Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBytesAsync(byte[] imageBytes, string mimeType, string? meterType, int? previousReading, CancellationToken ct = default)
            => Task.FromResult((200, new MeterOcrResultDto { IsReadable = true }));
    }

    [Fact]
    public async Task ResidentWithApprovedActiveContract_ReceivesOnlyOwnRoomContractAssetsAndRoommates()
    {
        using var db = _env.NewDb();

        // Tạo phòng mới C.201 + tài sản bàn giao thật của phòng đó
        var roomType = await db.LoaiPhongs.FirstAsync();
        var roomC = new Phong
        {
            MaToaNha = _env.BuildingB,
            MaLoaiPhong = roomType.MaLoaiPhong,
            KyHieuPhong = "C.201",
            SoTang = 2,
            SucChua = 2,
            GiaThue = 4200000m,
            TrangThai = "Đang ở"
        };
        db.Phongs.Add(roomC);
        await db.SaveChangesAsync();

        db.TaiSanPhongs.Add(new TaiSanPhong
        {
            MaPhong = roomC.MaPhong,
            TenTaiSan = "Điều hòa Panasonic Inverter C.201",
            SoLuong = 1,
            TinhTrang = "Mới 100%"
        });

        // Gán hợp đồng hiệu lực cho GuestProspect vào chính phòng C.201 (mô phỏng Admin duyệt phòng)
        var prospectCuDan = await db.CuDans.FirstOrDefaultAsync(c => c.MaNguoiDung == _env.GuestProspect);
        if (prospectCuDan == null)
        {
            prospectCuDan = new CuDan
            {
                MaNguoiDung = _env.GuestProspect,
                SoCanCuoc = "079204009999"
            };
            db.CuDans.Add(prospectCuDan);
            await db.SaveChangesAsync();
        }

        var contractC = new HopDong
        {
            SoHopDong = "HD-C201",
            MaPhong = roomC.MaPhong,
            NgayBatDau = new DateOnly(2026, 10, 1),
            NgayKetThuc = new DateOnly(2027, 10, 1),
            TienThueHangThang = 4200000m,
            TienDatCoc = 8400000m,
            TrangThai = "Đang hiệu lực",
            NguoiTao = _env.AdminId
        };
        db.HopDongs.Add(contractC);
        await db.SaveChangesAsync();

        db.CuDanHopDongs.Add(new CuDanHopDong
        {
            MaHopDong = contractC.MaHopDong,
            MaCuDan = prospectCuDan.MaCuDan,
            LaDaiDien = true,
            NgayChuyenVao = new DateOnly(2026, 10, 1)
        });
        await db.SaveChangesAsync();

        var sec = _env.NewService(db);
        var profileCtrl = AttachUser(
            new ProfileApiController(db, sec, new ConfigurationBuilder().Build(), NullLogger<ProfileApiController>.Instance),
            ResidentPrincipal(_env.GuestProspect, "Guest Approved"));

        var res = Assert.IsType<OkObjectResult>(await profileCtrl.GetMine(default));
        var data = JsonDocument.Parse(JsonSerializer.Serialize(res.Value)).RootElement.GetProperty("data");

        Assert.True(data.GetProperty("hasRoom").GetBoolean());
        Assert.Equal("C.201", data.GetProperty("roomCode").GetString());
        Assert.Equal("HD-C201", data.GetProperty("activeContract").GetProperty("contractCode").GetString());
        var assets = data.GetProperty("activeContract").GetProperty("assets");
        Assert.Equal(1, assets.GetArrayLength());
        Assert.Equal("Điều hòa Panasonic Inverter C.201", assets[0].GetProperty("assetName").GetString());
        Assert.Equal(1, data.GetProperty("roommates").GetArrayLength());
        Assert.DoesNotContain("P.305", data.ToString());
    }
}
