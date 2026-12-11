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

public sealed class SocialAndBookingCallTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static ClaimsPrincipal MakePrincipal(int userId, string role) =>
        new(new ClaimsIdentity(new[]
        {
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, role)
        }, "Test"));

    private SocialChatApiController NewSocialCtrl(SmartStay.Web.Data.SmartStayDbContext db, int userId)
    {
        var ctrl = new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance);
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext { User = MakePrincipal(userId, "CuDan") }
        };
        return ctrl;
    }

    [Fact]
    public async Task SocialChatCall_RingsTarget_LogsRejectedAndEndedMessagesToChat()
    {
        using var db = _env.NewDb();
        var socialA = NewSocialCtrl(db, _env.ResidentA);
        var socialB = NewSocialCtrl(db, _env.ResidentB);

        var send = Assert.IsType<OkObjectResult>(await socialA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(send.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await socialB.AcceptFriendRequest(fid, default));
        var chatRoomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        var callSvc = _env.NewService(db);
        var ctxA = (await callSvc.ResolveUserContextAsync(MakePrincipal(_env.ResidentA, "CuDan"), default))!;
        var ctxB = (await callSvc.ResolveUserContextAsync(MakePrincipal(_env.ResidentB, "CuDan"), default))!;

        // 1. A gọi Video trong phòng chat -> B thấy cuộc gọi đổ chuông -> B từ chối -> ghi "Cuộc gọi đã bị từ chối"
        var init1 = await callSvc.InitiateCallAsync(ctxA, new InitiateCallRequestDto
        {
            CallPurpose = CallPurpose.SocialChat,
            SocialRoomId = chatRoomId,
            TargetUserId = _env.ResidentB,
            TargetRole = "CuDan",
            CallMode = "Video"
        }, "127.0.0.1", default);
        Assert.True(init1.Success, init1.Message);
        Assert.Equal(_env.ResidentB, init1.Data!.TargetUserId);
        Assert.Equal(chatRoomId, init1.Data.SocialRoomId);

        var activeB = await callSvc.GetActiveCallsAsync(ctxB, default);
        Assert.Contains(activeB.Data!, c => c.SessionId == init1.Data.SessionId && c.Status == CallSessionStatus.Ringing);

        // Admin tuyệt đối KHÔNG nhận tín hiệu đổ chuông của cuộc gọi Chat cư dân (SocialChat)
        var adminCtx = (await callSvc.ResolveUserContextAsync(MakePrincipal(_env.AdminId, "Admin"), default))!;
        var activeAdmin = await callSvc.GetActiveCallsAsync(adminCtx, default);
        Assert.DoesNotContain(activeAdmin.Data!, c => c.SessionId == init1.Data.SessionId);

        var rej = await callSvc.RejectCallAsync(ctxB, init1.Data.SessionId, new CallDecisionRequestDto { Reason = "Bận" }, "127.0.0.1", default);
        Assert.True(rej.Success, rej.Message);

        var msgsAfterReject = await db.ChatMessages.AsNoTracking().Where(m => m.RoomId == chatRoomId).ToListAsync();
        Assert.Contains(msgsAfterReject, m => m.MessageType == "call" && m.Content == "Cuộc gọi đã bị từ chối");
    }

    [Fact]
    public async Task AdminBookingVideoCall_RingsSpecificApplicantWithoutIncidentId()
    {
        using var db = _env.NewDb();
        var callSvc = _env.NewService(db);
        var adminCtx = (await callSvc.ResolveUserContextAsync(MakePrincipal(_env.AdminId, "Admin"), default))!;
        var applicantCtx = (await callSvc.ResolveUserContextAsync(MakePrincipal(_env.GuestProspect, "CuDan"), default))!;

        var roomId = await db.Phongs.Select(p => p.MaPhong).FirstAsync();

        // Admin bấm "Gọi Video" trên phiếu đăng ký DKP-... tới đúng userId người đăng ký (không cần incidentId)
        var init = await callSvc.InitiateCallAsync(adminCtx, new InitiateCallRequestDto
        {
            CallPurpose = CallPurpose.RentalInquiry,
            TargetUserId = _env.GuestProspect,
            RoomId = roomId,
            TargetRole = "CuDan",
            CallMode = "Video",
            Note = "Xác nhận phiếu đăng ký DKP-2026-001"
        }, "127.0.0.1", default);

        Assert.True(init.Success, init.Message);
        Assert.Null(init.Data!.IncidentId);
        Assert.Equal(_env.GuestProspect, init.Data.TargetUserId);

        // Người đăng ký thấy cuộc gọi đến ngay lập tức và có thể Nghe máy / Kết thúc
        var activeApplicant = await callSvc.GetActiveCallsAsync(applicantCtx, default);
        Assert.Contains(activeApplicant.Data!, c => c.SessionId == init.Data.SessionId && c.Status == CallSessionStatus.Ringing);

        var acc = await callSvc.AcceptCallAsync(applicantCtx, init.Data.SessionId, "127.0.0.1", default);
        Assert.True(acc.Success, acc.Message);

        var end = await callSvc.EndCallAsync(adminCtx, init.Data.SessionId, new CallDecisionRequestDto { Reason = "Hoàn tất xác nhận" }, "127.0.0.1", default);
        Assert.True(end.Success, end.Message);
    }
}
