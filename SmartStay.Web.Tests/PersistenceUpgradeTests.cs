using System.Security.Claims;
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

[Collection("GeminiEnvSensitive")]
public class PersistenceUpgradeTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static ClaimsPrincipal PrincipalWithRole(int userId, string role, string fullName = "Test User", string roomCode = "A.101") =>
        new(new ClaimsIdentity(new[]
        {
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, role),
            new Claim("FullName", fullName),
            new Claim("RoomCode", roomCode)
        }, "test"));

    private static T AttachUser<T>(T ctrl, ClaimsPrincipal user) where T : ControllerBase
    {
        ctrl.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext { User = user } };
        return ctrl;
    }

    [Fact]
    public async Task PersonalMeterLogs_PersistsPrivatelyPerUser_AndBlocksAdminAndOtherResidents()
    {
        using var db1 = _env.NewDb();
        var sec1 = _env.NewService(db1);
        var ctrlA = AttachUser(new PersonalMeterLogsApiController(db1, sec1), PrincipalWithRole(_env.ResidentA, "CuDan", "Res A", "A.101"));

        var createRes = await ctrlA.CreateMine(new SavePersonalMeterLogRequestDto
        {
            RoomCode = "A.101",
            Mode = "both",
            ElectricOld = 1420,
            ElectricNew = 1555,
            WaterOld = 84,
            WaterNew = 95,
            EstimatedCost = 412000,
            ConsumptionSummary = "135 kWh điện • 11 m³ nước",
            SaveToLog = true
        }, default);

        Assert.IsType<OkObjectResult>(createRes);

        // Mô phỏng F5 / tái tạo DbContext mới: cư dân A vẫn đọc được đúng bản ghi đã lưu
        using var db2 = _env.NewDb();
        var savedRowsA = await db2.PersonalMeterLogs.Where(x => x.UserId == _env.ResidentA && x.IsLogEntry).ToListAsync();
        Assert.Single(savedRowsA);
        Assert.Equal(1555, savedRowsA[0].ElectricNew);
        Assert.Equal(412000, savedRowsA[0].EstimatedCost);

        // Cư dân B và Admin KHÔNG đọc được & KHÔNG xóa được bản ghi của Cư dân A
        var sec2 = _env.NewService(db2);
        var ctrlB = AttachUser(new PersonalMeterLogsApiController(db2, sec2), PrincipalWithRole(_env.ResidentB, "CuDan", "Res B", "B.101"));
        var delByB = await ctrlB.DeleteMine(savedRowsA[0].Id, default);
        Assert.IsType<NotFoundObjectResult>(delByB);

        var ctrlAdmin = AttachUser(new PersonalMeterLogsApiController(db2, sec2), PrincipalWithRole(_env.AdminId, "Admin", "Admin", "All"));
        var delByAdmin = await ctrlAdmin.DeleteMine(savedRowsA[0].Id, default);
        Assert.IsType<NotFoundObjectResult>(delByAdmin);

        // Chính chủ A xóa thành công
        var ctrlA2 = AttachUser(new PersonalMeterLogsApiController(db2, sec2), PrincipalWithRole(_env.ResidentA, "CuDan", "Res A", "A.101"));
        var delByA = await ctrlA2.DeleteMine(savedRowsA[0].Id, default);
        Assert.IsType<OkObjectResult>(delByA);
        Assert.Empty(await db2.PersonalMeterLogs.Where(x => x.UserId == _env.ResidentA).ToListAsync());
    }

    [Fact]
    public async Task AiCopilotHistory_PersistsInDatabaseAcrossServiceRestarts()
    {
        var principal = TestEnv.Principal(_env.ResidentA);

        // Phiên 1: tạo service instance 1 và chat
        using (var db1 = _env.NewDb())
        {
            var ai1 = new AiCopilotService(db1, _env.NewService(db1), new DashboardSummaryService(db1, NullLogger<DashboardSummaryService>.Instance), new ConfigurationBuilder().Build(), NullLogger<AiCopilotService>.Instance);
            await ai1.ChatAsync(principal, new AiCopilotChatRequestDto { TinNhan = "Thông tin hợp đồng phòng tôi" });
        }

        // Phiên 2 (mô phỏng server restart — tạo instance AiCopilotService hoàn toàn mới)
        using (var db2 = _env.NewDb())
        {
            var ai2 = new AiCopilotService(db2, _env.NewService(db2), new DashboardSummaryService(db2, NullLogger<DashboardSummaryService>.Instance), new ConfigurationBuilder().Build(), NullLogger<AiCopilotService>.Instance);
            var boot = await ai2.GetBootstrapAsync(principal);
            Assert.NotNull(boot);
            Assert.True(boot!.History.Count >= 2);
            Assert.Contains(boot.History, h => h.Content.Contains("hợp đồng"));

            // Xóa lịch sử cũng xóa thật trong DB
            Assert.True(await ai2.ClearHistoryAsync(principal));
            var bootAfter = await ai2.GetBootstrapAsync(principal);
            Assert.Empty(bootAfter!.History);
        }
    }

    [Fact]
    public async Task SplitBill_EventsRsvp_GuestPass_And_IotUnlock_AllPersistInDatabase()
    {
        using var db = _env.NewDb();
        var sec = _env.NewService(db);
        var adminCtrl = AttachUser(new PersistenceFeatureApiController(db, sec), PrincipalWithRole(_env.AdminId, "Admin", "Admin", "A.101"));
        var resCtrl = AttachUser(new PersistenceFeatureApiController(db, sec), PrincipalWithRole(_env.ResidentA, "CuDan", "Res A", "A.101"));

        // 1. Split Bill
        var saveSplit = await resCtrl.SaveCurrentSplitBill(new SaveSplitBillRequestDto
        {
            BillingPeriod = "2026-10",
            SplitMethod = "days",
            TotalAmount = 4159000,
            FixedCost = 3800000,
            UtilityCost = 359000,
            Members = new()
            {
                new SplitBillMemberDto { Name = "Bảo 1", Code = "BAO1", IsPaid = true, StayDays = 30 },
                new SplitBillMemberDto { Name = "Bảo 3", Code = "BAO3", IsPaid = true, StayDays = 20 }
            }
        }, default);
        Assert.IsType<OkObjectResult>(saveSplit);
        var savedBill = await db.RoomSplitBills.FirstOrDefaultAsync(b => b.RoomCode == "A.101");
        Assert.NotNull(savedBill);
        Assert.Equal("days", savedBill!.SplitMethod);
        Assert.Contains("BAO3", savedBill.MembersJson);

        // 2. Announcement create & delete
        var createAnn = await adminCtrl.CreateAnnouncement(new CreateAnnouncementDto
        {
            Title = "Thông báo bảo trì điện",
            Content = "Ngắt điện 15 phút lúc 9h sáng.",
            Scope = "Tòa A",
            IsImportant = true
        }, default);
        Assert.IsType<OkObjectResult>(createAnn);
        var annRow = await db.ThongBaos.FirstAsync(t => t.TieuDe.Contains("bảo trì điện"));
        var delAnn = await adminCtrl.DeleteAnnouncement(annRow.MaThongBao, default);
        Assert.IsType<OkObjectResult>(delAnn);
        Assert.False(await db.ThongBaos.AnyAsync(t => t.MaThongBao == annRow.MaThongBao));

        // 3. Community Event & RSVP toggle
        var createEv = await adminCtrl.CreateEvent(new CreateCommunityEventDto
        {
            Title = "BBQ Tầng Thượng",
            Location = "Sân thượng Tòa A",
            Description = "Giao lưu cuối tuần",
            MaxParticipants = 30
        }, default);
        Assert.IsType<OkObjectResult>(createEv);
        var ev = await db.CommunityEvents.FirstAsync(e => e.Title == "BBQ Tầng Thượng");
        Assert.IsType<OkObjectResult>(await resCtrl.ToggleEventRsvp(ev.Id, default));
        Assert.Equal(1, await db.CommunityEventRsvps.CountAsync(r => r.EventId == ev.Id));
        Assert.IsType<OkObjectResult>(await resCtrl.ToggleEventRsvp(ev.Id, default));
        Assert.Equal(0, await db.CommunityEventRsvps.CountAsync(r => r.EventId == ev.Id));

        // 4. Guest Pass create -> use single-use -> logs IoT
        Assert.IsType<OkObjectResult>(await resCtrl.CreateGuestPass(new CreateGuestPassDto
        {
            GuestName = "Shipper A",
            DurationLabel = "1 lần duy nhất",
            SingleUse = true
        }, default));
        var pass = await db.GuestPasses.FirstAsync(g => g.GuestName == "Shipper A");
        Assert.IsType<OkObjectResult>(await resCtrl.UseGuestPass(pass.PassCode, default));
        Assert.Equal("Used", (await db.GuestPasses.FirstAsync(g => g.Id == pass.Id)).Status);

        // 5. IoT Unlock log
        Assert.IsType<OkObjectResult>(await adminCtrl.UnlockDoor(new IotUnlockRequestDto { RoomCode = "A.101" }, default));
        Assert.True(await db.IotAccessLogs.CountAsync(l => l.RoomCode == "A.101") >= 2);
    }

    [Fact]
    public async Task IncidentRating_RoomMeterRecord_And_CheckoutSettlement_AllPersistInDatabase()
    {
        using var db = _env.NewDb();
        var sec = _env.NewService(db);

        // 1. Tạo sự cố và chấm 5 sao
        var resCtx = await sec.ResolveUserContextAsync(TestEnv.Principal(_env.ResidentA));
        var created = await sec.CreateIncidentAsync(resCtx!, new CreateIncidentRequestDto { Title = "Hỏng khóa", Description = "Kẹt tay nắm", Severity = "Normal" }, null);
        Assert.True(created.Success);

        var incCtrl = AttachUser(new IncidentCallApiController(sec), TestEnv.Principal(_env.ResidentA));
        var rateRes = await incCtrl.RateIncident(created.Data!.IncidentId, new IncidentCallApiController.RateIncidentRequestDto { Rating = 5, Comment = "KTV xử lý rất nhanh!" }, db, default);
        Assert.IsType<OkObjectResult>(rateRes);
        var ticket = await db.PhieuSuCos.FirstAsync(p => p.MaPhieuSuCo == created.Data.IncidentId);
        Assert.Equal((byte)5, ticket.DanhGia);
        Assert.Equal("KTV xử lý rất nhanh!", ticket.NhanXetDanhGia);

        // 2. Ghi chỉ số điện/nước phòng từ Admin
        var phongCtrl = AttachUser(new PhongApiController(db), PrincipalWithRole(_env.AdminId, "Admin", "Admin", "A.101"));
        var meterRes = await phongCtrl.GhiChiSoPhong("A.101", new PhongApiController.RecordRoomMeterRequestDto { ElectricReading = 1600, WaterReading = 98 }, default);
        Assert.IsType<OkObjectResult>(meterRes);
        Assert.Equal(2, await db.ChiSoSuDungs.CountAsync(c => c.MaPhong == _env.RoomA));

        // 3. Checkout & thanh lý hợp đồng bền vững
        var hdCtrl = AttachUser(new HopDongApiController(db, NullLogger<HopDongApiController>.Instance), PrincipalWithRole(_env.AdminId, "Admin", "Admin", "A.101"));
        var checkoutRes = await hdCtrl.CheckoutRoom(new CheckoutRoomRequestDto
        {
            RoomCode = "A.101",
            ResidentName = "resA",
            UnpaidDebt = 200000,
            PropertyDamageDeduction = 100000,
            Note = "Bàn giao nguyên trạng"
        }, default);
        Assert.IsType<OkObjectResult>(checkoutRes);
        Assert.Equal("Trống", (await db.Phongs.FirstAsync(p => p.MaPhong == _env.RoomA)).TrangThai);
        Assert.Equal("Đã thanh lý", (await db.HopDongs.FirstAsync(h => h.MaPhong == _env.RoomA)).TrangThai);
        Assert.Single(await db.CheckoutSettlements.Where(s => s.RoomCode == "A.101").ToListAsync());
    }
}
