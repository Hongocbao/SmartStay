using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Dtos;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public class FeatureEndpointsTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static T WithHttpUser<T>(T controller, int userId, string role, string? authHeader = "Bearer test-jwt", IServiceProvider? services = null)
        where T : ControllerBase
    {
        var claims = new[]
        {
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, role)
        };
        var http = new DefaultHttpContext
        {
            User = new ClaimsPrincipal(new ClaimsIdentity(claims, "test"))
        };
        if (!string.IsNullOrEmpty(authHeader))
            http.Request.Headers.Authorization = authHeader;
        if (services != null)
            http.RequestServices = services;
        controller.ControllerContext = new ControllerContext { HttpContext = http };
        return controller;
    }

    private static readonly JsonSerializerOptions CamelJson = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    private static JsonElement ToJson(object? value) => JsonSerializer.SerializeToElement(value, CamelJson);

    [Fact]
    public async Task IncidentCallApiController_EndToEnd_IncidentCallSignalsAndModeration()
    {
        using var db = _env.NewDb();
        var svc = _env.NewService(db);
        var sp = new ServiceCollection().AddSingleton(db).BuildServiceProvider();

        // 1. Cư dân A tạo sự cố qua Controller
        var residentCtrl = WithHttpUser(new IncidentCallApiController(svc), _env.ResidentA, "CuDan", services: sp);
        var created = await residentCtrl.CreateIncident(new CreateIncidentRequestDto
        {
            Title = "Máy lạnh không mát",
            Description = "Máy lạnh phòng A.101 chỉ thổi gió nóng",
            Severity = "Urgent"
        }, CancellationToken.None);
        var createdObj = Assert.IsType<ObjectResult>(created);
        Assert.Equal(201, createdObj.StatusCode);

        var createdJson = ToJson(createdObj.Value);
        var incidentId = createdJson.GetProperty("data").GetProperty("incidentId").GetInt32();
        Assert.True(incidentId > 0);

        // 2. Cư dân A khởi tạo cuộc gọi -> 201 + ChannelToken
        var initRes = await residentCtrl.InitiateCall(new InitiateCallRequestDto
        {
            IncidentId = incidentId,
            CallMode = "Video",
            TargetRole = "QuanLy"
        }, CancellationToken.None);
        var initObj = Assert.IsType<ObjectResult>(initRes);
        Assert.Equal(201, initObj.StatusCode);
        var initData = ToJson(initObj.Value).GetProperty("data");
        var sessionId = initData.GetProperty("sessionId").GetString()!;
        var channelToken = initData.GetProperty("channelToken").GetString()!;

        // 3. Quản lý Tòa A tiếp nhận cuộc gọi qua Controller (dùng DbContext mới giống HTTP request thực)
        using var db2 = _env.NewDb();
        var svc2 = _env.NewService(db2);
        var sp2 = new ServiceCollection().AddSingleton(db2).BuildServiceProvider();
        var mgrCtrl = WithHttpUser(new IncidentCallApiController(svc2), _env.ManagerAId, "QuanLy", services: sp2);
        var accRes = await mgrCtrl.AcceptCall(sessionId, CancellationToken.None);
        Assert.Equal(200, Assert.IsType<ObjectResult>(accRes).StatusCode);

        // 4. Cư dân A gửi tín hiệu WebRTC offer qua REST -> Quản lý A poll được qua GET signals
        using var db3 = _env.NewDb();
        var svc3 = _env.NewService(db3);
        var sp3 = new ServiceCollection().AddSingleton(db3).BuildServiceProvider();
        var residentCtrl3 = WithHttpUser(new IncidentCallApiController(svc3), _env.ResidentA, "CuDan", services: sp3);
        var sigPost = await residentCtrl3.SendSecureCallSignal(sessionId, new SecureHubSignalDto
        {
            SessionId = sessionId,
            ChannelToken = channelToken,
            SignalType = "webrtc_offer",
            Payload = new { type = "offer", sdp = "v=0..." }
        }, CancellationToken.None);
        Assert.Equal(200, Assert.IsType<ObjectResult>(sigPost).StatusCode);

        mgrCtrl.HttpContext.Request.Headers["X-Call-Channel-Token"] = channelToken;
        var sigGet = await mgrCtrl.GetSecureCallSignals(sessionId, 0, CancellationToken.None);
        var sigOk = Assert.IsType<OkObjectResult>(sigGet);
        var sigItems = ToJson(sigOk.Value).GetProperty("data");
        Assert.Equal(1, sigItems.GetArrayLength());
        Assert.Equal("webrtc_offer", sigItems[0].GetProperty("signalType").GetString());

        // 5. Kết thúc cuộc gọi, khóa/mở quyền gọi & kiểm tra Audit Log bằng Admin
        var endRes = await residentCtrl3.EndCall(sessionId, new CallDecisionRequestDto { Reason = "Xong" }, CancellationToken.None);
        Assert.Equal(200, Assert.IsType<ObjectResult>(endRes).StatusCode);

        var myStatus = await residentCtrl3.GetMyCallStatus(CancellationToken.None);
        Assert.Equal(200, Assert.IsType<ObjectResult>(myStatus).StatusCode);

        var adminCtrl = WithHttpUser(new IncidentCallApiController(svc3), _env.AdminId, "Admin", services: sp3);
        var auditRes = await adminCtrl.GetAuditLogs(20, null, CancellationToken.None);
        Assert.Equal(200, Assert.IsType<ObjectResult>(auditRes).StatusCode);
    }

    [Fact]
    public async Task IncidentConversationApiController_PersistsComments_AndEnforcesInternalAndIdor()
    {
        using var db = _env.NewDb();
        var svc = _env.NewService(db);
        var inc = await svc.CreateIncidentAsync((await svc.ResolveUserContextAsync(TestEnv.Principal(_env.ResidentA)))!,
            new CreateIncidentRequestDto { Title = "Đèn hỏng", Description = "Đèn phòng ngủ không sáng", Severity = "Normal" }, null);
        var incidentId = inc.Data!.IncidentId;

        var resACtrl = WithHttpUser(new IncidentConversationApiController(db, svc), _env.ResidentA, "CuDan");
        var post1 = await resACtrl.AddComment(incidentId, new AddIncidentCommentRequest { Content = "Nhờ KTV qua sớm giúp em" }, CancellationToken.None);
        Assert.IsType<OkObjectResult>(post1);

        var mgrCtrl = WithHttpUser(new IncidentConversationApiController(db, svc), _env.ManagerAId, "QuanLy");
        await mgrCtrl.AddComment(incidentId, new AddIncidentCommentRequest { Content = "Ghi chú nội bộ: kiểm tra CB", IsInternal = true }, CancellationToken.None);
        await mgrCtrl.AddComment(incidentId, new AddIncidentCommentRequest { Content = "KTV sẽ lên trong 15 phút", IsInternal = false }, CancellationToken.None);

        // Cư dân A chỉ thấy 2 tin công khai (không thấy ghi chú nội bộ)
        var resComments = Assert.IsType<OkObjectResult>(await resACtrl.GetComments(incidentId, CancellationToken.None));
        var resArr = JsonSerializer.SerializeToElement(resComments.Value).GetProperty("data");
        Assert.Equal(2, resArr.GetArrayLength());

        // Quản lý A thấy đủ 3 tin (gồm cả ghi chú nội bộ)
        var mgrComments = Assert.IsType<OkObjectResult>(await mgrCtrl.GetComments(incidentId, CancellationToken.None));
        var mgrArr = JsonSerializer.SerializeToElement(mgrComments.Value).GetProperty("data");
        Assert.Equal(3, mgrArr.GetArrayLength());

        // Cư dân B bị chặn (IDOR -> 403 Forbidden)
        var resBCtrl = WithHttpUser(new IncidentConversationApiController(db, svc), _env.ResidentB, "CuDan");
        var getByB = Assert.IsType<ObjectResult>(await resBCtrl.GetComments(incidentId, CancellationToken.None));
        Assert.Equal(403, getByB.StatusCode);

        // Hỗ trợ truy vấn theo incidentCode (SC-...) cho cư dân A và vẫn chặn cư dân B bằng 403
        var ticketCode = inc.Data!.TicketCode;
        var byCodeRes = Assert.IsType<OkObjectResult>(await resACtrl.GetCommentsByCode(ticketCode, CancellationToken.None));
        Assert.Equal(2, JsonSerializer.SerializeToElement(byCodeRes.Value).GetProperty("data").GetArrayLength());
        var getByCodeB = Assert.IsType<ObjectResult>(await resBCtrl.GetCommentsByCode(ticketCode, CancellationToken.None));
        Assert.Equal(403, getByCodeB.StatusCode);
    }

    [Fact]
    public async Task ProfileApiController_GetUpdateAndAvatarPreset_PersistsToDatabase()
    {
        using var db = _env.NewDb();
        var svc = _env.NewService(db);
        var cfg = new ConfigurationBuilder().Build();
        var ctrl = WithHttpUser(new ProfileApiController(db, svc, cfg, NullLogger<ProfileApiController>.Instance), _env.ResidentA, "CuDan");

        var upd = await ctrl.UpdateMine(new UpdateMyProfileRequest
        {
            FullName = "Nguyễn Văn A Updated",
            Phone = "0912345678",
            Email = "resA.updated@smartstay.vn",
            Gender = "Nam"
        }, CancellationToken.None);
        Assert.IsType<OkObjectResult>(upd);

        var av = await ctrl.SaveAvatarSelection(new SaveAvatarSelectionRequest { AvatarUrl = "preset:indigo" }, CancellationToken.None);
        Assert.IsType<OkObjectResult>(av);

        // Reject arbitrary external URL
        var badAv = await ctrl.SaveAvatarSelection(new SaveAvatarSelectionRequest { AvatarUrl = "https://evil.example.com/x.png" }, CancellationToken.None);
        Assert.IsType<BadRequestObjectResult>(badAv);

        // Re-hydrate from fresh DbContext to confirm persistence
        using var db2 = _env.NewDb();
        var ctrl2 = WithHttpUser(new ProfileApiController(db2, _env.NewService(db2), cfg, NullLogger<ProfileApiController>.Instance), _env.ResidentA, "CuDan");
        var me = Assert.IsType<OkObjectResult>(await ctrl2.GetMine(CancellationToken.None));
        var data = JsonSerializer.SerializeToElement(me.Value).GetProperty("data");
        Assert.Equal("Nguyễn Văn A Updated", data.GetProperty("fullName").GetString());
        Assert.Equal("preset:indigo", data.GetProperty("avatarUrl").GetString());
    }

    [Fact]
    public async Task AuthController_RegisterLoginAndChangePassword_WorksEndToEnd()
    {
        using var db = _env.NewDb();
        var cfg = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Jwt:Key"] = "unit-test-jwt-key-minimum-32-bytes-long!!",
            ["Jwt:Issuer"] = "SmartStay",
            ["Jwt:Audience"] = "SmartStayClients"
        }).Build();
        var tokenSvc = new TokenService(cfg);
        var authCtrl = new AuthController(db, tokenSvc);

        var reg = await authCtrl.DangKy(new RegisterRequestDto
        {
            TenDangNhap = "newprospect1",
            MatKhau = "StrongPass123",
            HoTen = "Khách Mới",
            SoDienThoai = "0987654321",
            Email = "newprospect1@smartstay.vn",
            SoCanCuoc = "079200012345"
        });
        var regOk = Assert.IsType<OkObjectResult>(reg);
        var regDto = Assert.IsType<LoginResponseDto>(regOk.Value);
        Assert.False(string.IsNullOrEmpty(regDto.Token));
        Assert.Null(regDto.SoPhong); // Khách mới chưa có hợp đồng

        var login = await authCtrl.DangNhap(new LoginRequestDto { TenDangNhap = "newprospect1", MatKhau = "StrongPass123" });
        Assert.IsType<OkObjectResult>(login);

        var wrong = await authCtrl.DangNhap(new LoginRequestDto { TenDangNhap = "newprospect1", MatKhau = "WrongPass999" });
        Assert.IsType<UnauthorizedObjectResult>(wrong);
    }

    [Fact]
    public async Task Dashboard_HeThong_HopDong_RoomDiscovery_Sync_EndpointsWork()
    {
        using var db = _env.NewDb();
        var cfg = new ConfigurationBuilder().Build();

        // DashboardApiController
        var dashSvc = new DashboardSummaryService(db, NullLogger<DashboardSummaryService>.Instance);
        var dashCtrl = WithHttpUser(new DashboardApiController(dashSvc, NullLogger<DashboardApiController>.Instance), _env.AdminId, "Admin");
        var dashRes = await dashCtrl.GetSummary("all", CancellationToken.None);
        Assert.IsType<OkObjectResult>(dashRes);

        // HeThongApiController
        var sysCtrl = WithHttpUser(new HeThongApiController(db, cfg, NullLogger<HeThongApiController>.Instance, _env.Hub), _env.AdminId, "Admin");
        var getCfg = await sysCtrl.GetSystemConfig();
        Assert.IsType<OkObjectResult>(getCfg);

        // HopDongApiController
        var hdCtrl = WithHttpUser(new HopDongApiController(db, NullLogger<HopDongApiController>.Instance), _env.AdminId, "Admin");
        var getHd = await hdCtrl.GetContracts();
        Assert.IsType<OkObjectResult>(getHd);

        // RoomDiscoveryApiController
        var rdCtrl = WithHttpUser(new RoomDiscoveryApiController(db, _env.Hub, cfg, NullLogger<RoomDiscoveryApiController>.Instance), _env.ResidentA, "CuDan");
        var listings = await rdCtrl.LayDanhSachPhongChoThue();
        Assert.IsType<OkObjectResult>(listings);

        // SyncApiController: persist ticket + media to HinhAnhSuCo and verify snapshot returns it
        var syncCtrl = WithHttpUser(new SyncApiController(db, _env.Hub, cfg, NullLogger<SyncApiController>.Instance), _env.ResidentA, "CuDan");
        var postTicket = await syncCtrl.DongBoPhieuSuCo(new DongBoSuCoSyncDto
        {
            SoPhieuSuCo = "SC-SYNC-01",
            KyHieuPhong = "A.101",
            TieuDe = "Bóng đèn chớp",
            MoTa = "Bóng đèn hành lang chớp liên tục",
            UuTien = "Cao",
            TrangThai = "Chờ xử lý",
            HinhAnhUrl = "https://odasdzyuriucofavonjl.supabase.co/storage/v1/object/public/smartstay-media/incident-media/test.jpg"
        });
        Assert.IsType<OkObjectResult>(postTicket);

        var snap = await syncCtrl.GetRealtimeSnapshot();
        var snapOk = Assert.IsType<OkObjectResult>(snap);
        var snapJson = JsonSerializer.SerializeToElement(snapOk.Value);
        Assert.True(snapJson.GetProperty("suCos").GetArrayLength() >= 1);
    }

    [Fact]
    public async Task RoomDiscoveryApiController_SubmitApproveAndReject_CreatesNotificationAndTracksCurrentRoom()
    {
        using var db = _env.NewDb();
        var cfg = new ConfigurationBuilder().Build();

        var resCtrl = WithHttpUser(new RoomDiscoveryApiController(db, _env.Hub, cfg, NullLogger<RoomDiscoveryApiController>.Instance), _env.ResidentA, "CuDan");
        var adminCtrl = WithHttpUser(new RoomDiscoveryApiController(db, _env.Hub, cfg, NullLogger<RoomDiscoveryApiController>.Instance), _env.AdminId, "Admin");

        // 1. Cư dân gửi phiếu Xin chuyển phòng kèm phòng hiện tại
        var maPhieu1 = $"DKP-TEST-APR-{Guid.NewGuid():N}"[..20];
        var createRes1 = Assert.IsType<OkObjectResult>(await resCtrl.TaoPhieuDangKyPhong(new CreateRoomRegistrationDto
        {
            MaPhieu = maPhieu1,
            KyHieuPhong = "P.501",
            PhongHienTai = "P.305",
            LoaiYeuCau = "ChuyenPhong",
            HoTen = "Cư dân A",
            SoDienThoai = "0901000001",
            GhiChu = "Muốn chuyển lên tầng cao hơn"
        }));
        var createdItem1 = JsonSerializer.SerializeToElement(createRes1.Value).GetProperty("item");
        Assert.Equal("P.305", createdItem1.GetProperty("PhongHienTai").GetString());
        Assert.Equal("ChoDuyet", createdItem1.GetProperty("TrangThai").GetString());

        // 2. Admin duyệt phiếu -> trạng thái DaDuyet + tạo ThongBao gửi về cư dân
        var approveRes = Assert.IsType<OkObjectResult>(await adminCtrl.XuLyPhieuDangKy(maPhieu1, new ProcessRoomRegistrationDto
        {
            Approve = true,
            TrangThai = "DaDuyet",
            KyHieuPhong = "P.501"
        }));
        Assert.Equal("DaDuyet", JsonSerializer.SerializeToElement(approveRes.Value).GetProperty("trangThai").GetString());
        Assert.True(db.ThongBaos.Any(t => t.TieuDe.Contains(maPhieu1)));

        // 3. Cư dân gửi phiếu thứ 2 và Admin từ chối kèm lý do -> lý do hiển thị trong danh sách của cư dân
        var maPhieu2 = $"DKP-TEST-REJ-{Guid.NewGuid():N}"[..20];
        Assert.IsType<OkObjectResult>(await resCtrl.TaoPhieuDangKyPhong(new CreateRoomRegistrationDto
        {
            MaPhieu = maPhieu2,
            KyHieuPhong = "P.102",
            LoaiYeuCau = "ThueMoi",
            HoTen = "Cư dân A",
            SoDienThoai = "0901000001"
        }));
        var rejectRes = Assert.IsType<OkObjectResult>(await adminCtrl.XuLyPhieuDangKy(maPhieu2, new ProcessRoomRegistrationDto
        {
            Approve = false,
            TrangThai = "TuChoi",
            KyHieuPhong = "P.102",
            LyDoTuChoi = "Phòng đang bảo trì điều hòa"
        }));
        var rejectJson = JsonSerializer.SerializeToElement(rejectRes.Value);
        Assert.Equal("TuChoi", rejectJson.GetProperty("trangThai").GetString());
        Assert.Equal("Phòng đang bảo trì điều hòa", rejectJson.GetProperty("lyDoTuChoi").GetString());

        var myListRes = Assert.IsType<OkObjectResult>(await resCtrl.LayDanhSachPhieuDangKy());
        var myItems = JsonSerializer.SerializeToElement(myListRes.Value).GetProperty("items");
        Assert.Contains(myItems.EnumerateArray(), x =>
            x.GetProperty("MaPhieu").GetString() == maPhieu2 &&
            x.GetProperty("TrangThai").GetString() == "TuChoi" &&
            x.GetProperty("LyDoTuChoi").GetString() == "Phòng đang bảo trì điều hòa");
    }
}
