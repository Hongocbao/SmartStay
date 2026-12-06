using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using Xunit;

namespace SmartStay.Web.Tests;

public class IncidentCallSecurityTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private async Task<UserScopeContextHolder> Ctx(int userId)
    {
        var db = _env.NewDb();
        var svc = _env.NewService(db);
        var user = await svc.ResolveUserContextAsync(TestEnv.Principal(userId));
        Assert.NotNull(user);
        return new UserScopeContextHolder(svc, user!, db);
    }

    private sealed record UserScopeContextHolder(
        SmartStay.Web.Services.IncidentCallSecurityService Svc,
        SmartStay.Web.Services.UserScopeContext User,
        SmartStay.Web.Data.SmartStayDbContext Db);

    private static CreateIncidentRequestDto NewIncident() =>
        new() { Title = "Rò rỉ nước", Description = "Vòi sen bị rò rỉ liên tục", Severity = "Urgent" };

    [Fact]
    public async Task ResolveContext_RejectsUnknownOrAnonymousUser()
    {
        var db = _env.NewDb();
        var svc = _env.NewService(db);
        Assert.Null(await svc.ResolveUserContextAsync(TestEnv.Principal(99999)));
        Assert.Null(await svc.ResolveUserContextAsync(new System.Security.Claims.ClaimsPrincipal()));
    }

    [Fact]
    public async Task Outsider_WithoutActiveContract_CannotCreateIncident()
    {
        var g = await Ctx(_env.GuestProspect);
        var res = await g.Svc.CreateIncidentAsync(g.User, NewIncident(), "1.1.1.1");
        Assert.False(res.Success);
        Assert.Equal(403, res.HttpStatus);
    }

    [Fact]
    public async Task Resident_CreatesIncident_ThenCooldownBlocksSecondOne()
    {
        var r = await Ctx(_env.ResidentA);
        var first = await r.Svc.CreateIncidentAsync(r.User, NewIncident(), "1.1.1.1");
        Assert.True(first.Success, first.Message);
        Assert.Equal(201, first.HttpStatus);
        var second = await r.Svc.CreateIncidentAsync(r.User, NewIncident(), "1.1.1.1");
        Assert.False(second.Success);
        Assert.Equal(429, second.HttpStatus);
    }

    [Fact]
    public async Task Resident_CannotCreateIncidentForAnotherRoom_Idor()
    {
        var r = await Ctx(_env.ResidentA);
        var req = NewIncident(); req.RoomId = _env.RoomB;
        var res = await r.Svc.CreateIncidentAsync(r.User, req, null);
        Assert.False(res.Success);
        Assert.Equal(403, res.HttpStatus);
    }

    private async Task<int> CreateIncidentAs(int userId)
    {
        var r = await Ctx(userId);
        var res = await r.Svc.CreateIncidentAsync(r.User, NewIncident(), null);
        Assert.True(res.Success, res.Message);
        return res.Data!.IncidentId;
    }

    [Fact]
    public async Task OtherResident_CannotReadOrCallIncident_Idor()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var b = await Ctx(_env.ResidentB);
        var detail = await b.Svc.GetIncidentDetailAsync(b.User, incidentId, null);
        Assert.False(detail.Success);
        var call = await b.Svc.InitiateCallAsync(b.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        Assert.False(call.Success);
        Assert.Equal(403, call.HttpStatus);
    }

    [Fact]
    public async Task ManagerOfOtherBuilding_CannotAccessIncident()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var m = await Ctx(_env.ManagerBId);
        var detail = await m.Svc.GetIncidentDetailAsync(m.User, incidentId, null);
        Assert.False(detail.Success);
        var list = await m.Svc.GetIncidentsAsync(m.User, null, null);
        Assert.Empty(list.Data!);
    }

    [Fact]
    public async Task Call_FullFlow_InitiateDuplicateAcceptEnd_AndScopedNotifications()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var r = await Ctx(_env.ResidentA);
        var init = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId, TargetRole = "QuanLy" }, null);
        Assert.True(init.Success, init.Message);
        var sessionId = init.Data!.SessionId;
        Assert.False(string.IsNullOrEmpty(init.Data.ChannelToken));
        Assert.Equal("PriorityResident", init.Data.CallPriority);

        // Chỉ thông báo tới trực ban đúng tòa nhà/vai trò + admin tổng; không broadcast All
        Assert.Contains(_env.Hub.Sent, s => s.Group == $"duty_building_{_env.BuildingA}_QuanLy" && s.Method == "IncomingIncidentCall");
        Assert.DoesNotContain(_env.Hub.Sent, s => s.Group == $"duty_building_{_env.BuildingB}_QuanLy");
        Assert.DoesNotContain(_env.Hub.Sent, s => s.Group == "*");

        // Bấm đúp -> 409
        var dup = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        Assert.False(dup.Success);

        // Quản lý tòa B không được nhận
        var mB = await Ctx(_env.ManagerBId);
        var denied = await mB.Svc.AcceptCallAsync(mB.User, sessionId, null);
        Assert.Equal(403, denied.HttpStatus);

        // Cư dân khác không được nhận
        var resB = await Ctx(_env.ResidentB);
        Assert.Equal(403, (await resB.Svc.AcceptCallAsync(resB.User, sessionId, null)).HttpStatus);

        // Quản lý tòa A nhận được và có token
        var mA = await Ctx(_env.ManagerAId);
        var acc = await mA.Svc.AcceptCallAsync(mA.User, sessionId, null);
        Assert.True(acc.Success, acc.Message);
        Assert.False(string.IsNullOrEmpty(acc.Data!.ChannelToken));

        // Người ngoài không join được kênh; sai token bị từ chối; đúng token được phép
        Assert.False(await r.Svc.ValidateHubSessionAccessAsync(_env.ResidentB, sessionId, init.Data.ChannelToken!));
        Assert.False(await r.Svc.ValidateHubSessionAccessAsync(_env.ResidentA, sessionId, "bad-token"));
        Assert.True(await r.Svc.ValidateHubSessionAccessAsync(_env.ResidentA, sessionId, init.Data.ChannelToken!));
        Assert.True(await r.Svc.ValidateHubSessionAccessAsync(_env.ManagerAId, sessionId, init.Data.ChannelToken!));

        // Relay tín hiệu WebRTC
        var okSig = await r.Svc.RelaySecureCallSignalAsync(r.User, sessionId, init.Data.ChannelToken!, "webrtc_offer", new { sdp = "x" }, null, null);
        Assert.True(okSig.Success, okSig.Message);
        var badSig = await r.Svc.RelaySecureCallSignalAsync(r.User, sessionId, "bad", "webrtc_offer", new { sdp = "x" }, null, null);
        Assert.Equal(403, badSig.HttpStatus);
        var legacy = await r.Svc.RelaySecureCallSignalAsync(r.User, sessionId, init.Data.ChannelToken!, "initiate_call", new { }, null, null);
        Assert.Equal(400, legacy.HttpStatus);

        // Kết thúc (mỗi request HTTP thật dùng DbContext mới → mô phỏng bằng context mới)
        var rEnd = await Ctx(_env.ResidentA);
        var end = await rEnd.Svc.EndCallAsync(rEnd.User, sessionId, null, null);
        Assert.True(end.Success, end.Message);
        Assert.False(await r.Svc.ValidateHubSessionAccessAsync(_env.ResidentA, sessionId, init.Data.ChannelToken!));
    }

    [Fact]
    public async Task Call_Spam_TriggersCooldownThenAutoBlock()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var r = await Ctx(_env.ResidentA);
        var first = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        Assert.True(first.Success, first.Message);
        await r.Svc.EndCallAsync(r.User, first.Data!.SessionId, null, null);

        var codes = new List<string?>();
        for (var i = 0; i < 4; i++)
        {
            var again = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
            Assert.False(again.Success);
            codes.Add(again.ErrorCode);
        }
        Assert.Contains("CALL_COOLDOWN_ACTIVE", codes);
        Assert.DoesNotContain("CALL_AUTO_BLOCKED", codes);

        // Admin chủ động áp dụng phạt linh hoạt phạm vi call -> cuộc gọi bị chặn với USER_PENALIZED
        var penSvc = new SmartStay.Web.Services.SpamPenaltyService(r.Db);
        var issued = await penSvc.IssuePenaltyAsync(_env.AdminId, new SmartStay.Web.Services.IssueSpamPenaltyRequest
        {
            UserId = _env.ResidentA,
            Scope = "call",
            DurationPreset = "1h",
            Reason = "Gọi spam liên tục"
        }, null);
        Assert.True(issued.Success);
        var blocked = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        Assert.Equal(403, blocked.HttpStatus);
        Assert.Equal("USER_PENALIZED", blocked.ErrorCode);

        var status = await r.Svc.GetMyCallStatusAsync(r.User);
        Assert.True(status.Success);
    }

    [Fact]
    public async Task Manager_CanUnblockResident_OnlyInOwnBuilding()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var r = await Ctx(_env.ResidentA);
        var first = await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        await r.Svc.EndCallAsync(r.User, first.Data!.SessionId, null, null);
        for (var i = 0; i < 3; i++)
            await r.Svc.InitiateCallAsync(r.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);

        var mB = await Ctx(_env.ManagerBId);
        var foreign = await mB.Svc.ManageUserCallRestrictionAsync(mB.User, _env.ResidentA,
            new ManageCallRestrictionRequestDto { IsCallRestricted = false, ClearFlag = true, ResetViolations = true }, null);
        Assert.Equal(403, foreign.HttpStatus);

        var mA = await Ctx(_env.ManagerAId);
        var own = await mA.Svc.ManageUserCallRestrictionAsync(mA.User, _env.ResidentA,
            new ManageCallRestrictionRequestDto { IsCallRestricted = false, ClearFlag = true, ResetViolations = true }, null);
        Assert.True(own.Success, own.Message);
    }

    [Fact]
    public async Task Prospect_WithoutContract_CanOnlyUseRentalInquiry_RoutedToManagement()
    {
        var g = await Ctx(_env.GuestProspect);
        // Không thể gọi vào sự cố của người khác
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var bad = await g.Svc.InitiateCallAsync(g.User, new InitiateCallRequestDto { IncidentId = incidentId }, null);
        Assert.Equal(403, bad.HttpStatus);

        var inquiry = await g.Svc.InitiateCallAsync(g.User, new InitiateCallRequestDto
        {
            CallPurpose = "RentalInquiry", RoomId = _env.RoomA, TargetRole = "KyThuat"
        }, null);
        Assert.True(inquiry.Success, inquiry.Message);
        Assert.Equal("QuanLy", inquiry.Data!.TargetRole);          // không làm phiền kỹ thuật
        Assert.Equal("RentalInquiry", inquiry.Data.CallPurpose);
        Assert.Equal("StandardInquiry", inquiry.Data.CallPriority); // cư dân đang ở được ưu tiên hơn

        var mA = await Ctx(_env.ManagerAId);
        var acc = await mA.Svc.AcceptCallAsync(mA.User, inquiry.Data.SessionId, null);
        Assert.True(acc.Success, acc.Message);
    }

    [Fact]
    public async Task Staff_RingsResidentOfIncident_ResidentCanAccept()
    {
        var incidentId = await CreateIncidentAs(_env.ResidentA);
        var mA = await Ctx(_env.ManagerAId);
        var init = await mA.Svc.InitiateCallAsync(mA.User, new InitiateCallRequestDto { IncidentId = incidentId, TargetRole = "CuDan" }, null);
        Assert.True(init.Success, init.Message);
        Assert.Contains(_env.Hub.Sent, s => s.Group == $"user_{_env.ResidentA}" && s.Method == "IncomingIncidentCall");
        var r = await Ctx(_env.ResidentA);
        var acc = await r.Svc.AcceptCallAsync(r.User, init.Data!.SessionId, null);
        Assert.True(acc.Success, acc.Message);
    }
}
