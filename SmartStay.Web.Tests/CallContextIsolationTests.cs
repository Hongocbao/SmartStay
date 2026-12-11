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

public sealed class CallContextIsolationTests : IDisposable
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
    public async Task SocialChat_CallHistory_BlockedForAdminAndNonMembers_AndNeverLeaksToOperationalLogs()
    {
        using var db = _env.NewDb();
        var socialA = NewSocialCtrl(db, _env.ResidentA);
        var socialB = NewSocialCtrl(db, _env.ResidentB);

        var send = Assert.IsType<OkObjectResult>(await socialA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(send.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await socialB.AcceptFriendRequest(fid, default));
        var chatRoomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        var svc = _env.NewService(db);
        var ctxA = (await svc.ResolveUserContextAsync(MakePrincipal(_env.ResidentA, "CuDan"), default))!;
        var ctxB = (await svc.ResolveUserContextAsync(MakePrincipal(_env.ResidentB, "CuDan"), default))!;
        var ctxAdmin = (await svc.ResolveUserContextAsync(MakePrincipal(_env.AdminId, "Admin"), default))!;
        var ctxGuest = (await svc.ResolveUserContextAsync(MakePrincipal(_env.GuestProspect, "CuDan"), default))!;

        var init = await svc.InitiateCallAsync(ctxA, new InitiateCallRequestDto
        {
            ContextType = CallContextType.SocialChat,
            ContextId = chatRoomId.ToString(),
            SocialRoomId = chatRoomId,
            TargetUserId = _env.ResidentB,
            CallMode = "Video"
        }, "127.0.0.1", default);
        Assert.True(init.Success, init.Message);
        Assert.Equal(CallContextType.SocialChat, init.Data!.ContextType);
        Assert.Equal(chatRoomId.ToString(), init.Data.ContextId);
        Assert.Equal(_env.ResidentA, init.Data.CallerId);
        Assert.Contains(_env.ResidentB, init.Data.ParticipantIds);

        // Admin KHÔNG được join kênh WebRTC của social_chat dù biết sessionId & token
        Assert.False(await svc.ValidateHubSessionAccessAsync(_env.AdminId, init.Data.SessionId, init.Data.ChannelToken!, default));
        Assert.True(await svc.ValidateHubSessionAccessAsync(_env.ResidentA, init.Data.SessionId, init.Data.ChannelToken!, default));

        await svc.RejectCallAsync(ctxB, init.Data.SessionId, new CallDecisionRequestDto { Reason = "Từ chối" }, "127.0.0.1", default);

        // Admin và người ngoài phòng bị 403 Forbidden khi xem lịch sử social_chat
        var adminHist = await svc.GetCallHistoryAsync(ctxAdmin, CallContextType.SocialChat, chatRoomId.ToString(), default);
        Assert.False(adminHist.Success);
        Assert.Equal(403, adminHist.HttpStatus);

        var guestHist = await svc.GetCallHistoryAsync(ctxGuest, CallContextType.SocialChat, chatRoomId.ToString(), default);
        Assert.False(guestHist.Success);
        Assert.Equal(403, guestHist.HttpStatus);

        // Thành viên phòng chat thấy đúng lịch sử của phòng mình
        var memberHist = await svc.GetCallHistoryAsync(ctxA, CallContextType.SocialChat, chatRoomId.ToString(), default);
        Assert.True(memberHist.Success);
        Assert.Single(memberHist.Data!);

        // Tuyệt đối không ghi social_chat vào bảng NhatKyCuocGoi nghiệp vụ
        Assert.Equal(0, await db.NhatKyCuocGois.CountAsync(n => n.ContextType == CallContextType.SocialChat));
    }

    [Fact]
    public async Task BookingCall_HistoryIsolatedToApplicantAndStaff_HiddenFromOtherResidentsAndTechnicians()
    {
        using var db = _env.NewDb();
        var svc = _env.NewService(db);
        var ctxAdmin = (await svc.ResolveUserContextAsync(MakePrincipal(_env.AdminId, "Admin"), default))!;
        var ctxApplicant = (await svc.ResolveUserContextAsync(MakePrincipal(_env.GuestProspect, "CuDan"), default))!;
        var ctxOtherResident = (await svc.ResolveUserContextAsync(MakePrincipal(_env.ResidentA, "CuDan"), default))!;
        var techRole = new VaiTro { TenVaiTro = "KyThuat" };
        db.VaiTros.Add(techRole);
        await db.SaveChangesAsync();
        var techUser = new NguoiDung
        {
            TenDangNhap = "tech_iso_test",
            MaBamMatKhau = "hash",
            HoTen = "KTV Kiểm Thử",
            SoDienThoai = "0909888777",
            MaVaiTro = techRole.MaVaiTro,
            DangHoatDong = true
        };
        db.NguoiDungs.Add(techUser);
        await db.SaveChangesAsync();
        var ctxTech = (await svc.ResolveUserContextAsync(MakePrincipal(techUser.MaNguoiDung, "KyThuat"), default))!;
        var roomId = await db.Phongs.Select(p => p.MaPhong).FirstAsync();

        // KTV bị chặn không được khởi tạo cuộc gọi booking
        var techInit = await svc.InitiateCallAsync(ctxTech, new InitiateCallRequestDto
        {
            ContextType = CallContextType.Booking,
            ContextId = "DKP-2026-0302",
            RoomId = roomId,
            CallMode = "Video"
        }, "127.0.0.1", default);
        Assert.False(techInit.Success);
        Assert.Equal(403, techInit.HttpStatus);

        // Admin gọi xác nhận phiếu DKP-2026-0302 tới GuestProspect
        var init = await svc.InitiateCallAsync(ctxAdmin, new InitiateCallRequestDto
        {
            ContextType = CallContextType.Booking,
            ContextId = "DKP-2026-0302",
            TargetUserId = _env.GuestProspect,
            RoomId = roomId,
            CallMode = "Video"
        }, "127.0.0.1", default);
        Assert.True(init.Success, init.Message);
        Assert.Equal(CallContextType.Booking, init.Data!.ContextType);
        Assert.Equal("DKP-2026-0302", init.Data.ContextId);

        await svc.AcceptCallAsync(ctxApplicant, init.Data.SessionId, "127.0.0.1", default);
        await svc.EndCallAsync(ctxAdmin, init.Data.SessionId, new CallDecisionRequestDto { Reason = "Xong" }, "127.0.0.1", default);

        // Chủ phiếu & Admin xem được lịch sử đúng phiếu DKP-2026-0302
        var applicantHist = await svc.GetCallHistoryAsync(ctxApplicant, CallContextType.Booking, "DKP-2026-0302", default);
        Assert.True(applicantHist.Success);
        Assert.Single(applicantHist.Data!);

        // Cư dân khác (ResidentA) KHÔNG thấy lịch sử tư vấn của GuestProspect!
        var otherHist = await svc.GetCallHistoryAsync(ctxOtherResident, CallContextType.Booking, "DKP-2026-0302", default);
        Assert.True(otherHist.Success);
        Assert.Empty(otherHist.Data!);

        // Kỹ thuật viên bị 403 khi cố đọc lịch sử booking
        var techHist = await svc.GetCallHistoryAsync(ctxTech, CallContextType.Booking, "DKP-2026-0302", default);
        Assert.False(techHist.Success);
        Assert.Equal(403, techHist.HttpStatus);
    }
}
