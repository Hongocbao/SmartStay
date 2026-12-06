using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public sealed class SocialChatAndPenaltyTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static T WithUser<T>(T ctrl, int userId, string role) where T : ControllerBase
    {
        var claims = new[]
        {
            new System.Security.Claims.Claim(System.Security.Claims.ClaimTypes.NameIdentifier, userId.ToString()),
            new System.Security.Claims.Claim(System.Security.Claims.ClaimTypes.Role, role)
        };
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext
            {
                User = new System.Security.Claims.ClaimsPrincipal(new System.Security.Claims.ClaimsIdentity(claims, "Test"))
            }
        };
        return ctrl;
    }

    [Fact]
    public async Task SocialChat_FriendshipDirectGroupAndBlock_WorksEndToEnd()
    {
        using var db = _env.NewDb();
        var penaltySvc = new SpamPenaltyService(db);
        var cfg = new ConfigurationBuilder().Build();

        var resACtrl = WithUser(new SocialChatApiController(db, penaltySvc, cfg, NullLogger<SocialChatApiController>.Instance, _env.Hub), _env.ResidentA, "CuDan");
        var resBCtrl = WithUser(new SocialChatApiController(db, penaltySvc, cfg, NullLogger<SocialChatApiController>.Instance, _env.Hub), _env.ResidentB, "CuDan");

        // 1. Gửi lời mời kết bạn A -> B và B chấp nhận
        var reqRes = Assert.IsType<OkObjectResult>(await resACtrl.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, CancellationToken.None));
        var friendshipId = JsonSerializer.SerializeToElement(reqRes.Value).GetProperty("friendshipId").GetInt64();

        var acceptRes = Assert.IsType<OkObjectResult>(await resBCtrl.AcceptFriendRequest(friendshipId, CancellationToken.None));
        var directRoomId = JsonSerializer.SerializeToElement(acceptRes.Value).GetProperty("roomId").GetInt64();
        Assert.True(directRoomId > 0);

        // 2. Nhắn tin 1-1 & kiểm tra đọc lại
        Assert.IsType<OkObjectResult>(await resACtrl.SendMessage(directRoomId, new SendChatMessageRequest
        {
            MessageType = "text",
            Content = "Chào hàng xóm B!"
        }, CancellationToken.None));

        var msgsRes = Assert.IsType<OkObjectResult>(await resBCtrl.GetRoomMessages(directRoomId, 20, null, CancellationToken.None));
        var msgsArr = JsonSerializer.SerializeToElement(msgsRes.Value).GetProperty("data");
        Assert.Equal(1, msgsArr.GetArrayLength());

        // 3. Lập nhóm chat nhiều cư dân (A + B + ManagerA)
        var groupRes = Assert.IsType<OkObjectResult>(await resACtrl.CreateGroupRoom(new CreateGroupRoomRequest
        {
            Name = "Nhóm cư dân Tòa A",
            MemberIds = new List<int> { _env.ResidentB, _env.ManagerAId }
        }, CancellationToken.None));
        var groupRoomId = JsonSerializer.SerializeToElement(groupRes.Value).GetProperty("data").GetProperty("roomId").GetInt64();
        Assert.True(groupRoomId > 0);

        Assert.IsType<OkObjectResult>(await resBCtrl.SendMessage(groupRoomId, new SendChatMessageRequest
        {
            MessageType = "text",
            Content = "Xin chào cả nhóm!"
        }, CancellationToken.None));

        // 4. B chặn A -> A không thể gửi tin nhắn 1-1 cho B nữa (403)
        Assert.IsType<OkObjectResult>(await resBCtrl.BlockUser(_env.ResidentA, CancellationToken.None));
        var blockedSend = Assert.IsType<ObjectResult>(await resACtrl.SendMessage(directRoomId, new SendChatMessageRequest
        {
            MessageType = "text",
            Content = "Tin nhắn sau khi bị chặn"
        }, CancellationToken.None));
        Assert.Equal(403, blockedSend.StatusCode);
    }

    [Fact]
    public async Task SpamPenalty_FlexibleScopesDurationsAndEarlyRevoke_EnforcesProperly()
    {
        using var db = _env.NewDb();
        var penaltySvc = new SpamPenaltyService(db);
        var cfg = new ConfigurationBuilder().Build();

        var resACtrl = WithUser(new SocialChatApiController(db, penaltySvc, cfg, NullLogger<SocialChatApiController>.Instance, _env.Hub), _env.ResidentA, "CuDan");
        var adminPenCtrl = WithUser(new SpamPenaltyApiController(penaltySvc, db), _env.AdminId, "Admin");

        // Tạo phòng 1-1 giữa A và B
        var openRes = Assert.IsType<OkObjectResult>(await resACtrl.OpenOrCreateDirectRoom(new FriendTargetRequest { TargetUserId = _env.ResidentB }, CancellationToken.None));
        var roomId = JsonSerializer.SerializeToElement(openRes.Value).GetProperty("data").GetProperty("roomId").GetInt64();

        // 1. Admin khóa phạm vi CHAT trong 1h
        var issueChat = Assert.IsType<OkObjectResult>(await adminPenCtrl.IssuePenalty(new IssueSpamPenaltyRequest
        {
            UserId = _env.ResidentA,
            Scope = "chat",
            DurationPreset = "1h",
            Reason = "Spam tin nhắn nhiều lần"
        }, CancellationToken.None));
        var chatPenId = JsonSerializer.SerializeToElement(issueChat.Value).GetProperty("data").GetProperty("Id").GetInt64();

        // Chat bị chặn 403 với USER_PENALIZED
        var sendBlocked = Assert.IsType<ObjectResult>(await resACtrl.SendMessage(roomId, new SendChatMessageRequest
        {
            MessageType = "text",
            Content = "Thử gửi khi bị khóa chat"
        }, CancellationToken.None));
        Assert.Equal(403, sendBlocked.StatusCode);
        Assert.Equal("USER_PENALIZED", JsonSerializer.SerializeToElement(sendBlocked.Value).GetProperty("errorCode").GetString());

        // Nhưng phạm vi CALL chưa bị khóa -> gọi phòng chat vẫn được
        Assert.IsType<OkObjectResult>(await resACtrl.StartRoomCall(roomId, new StartRoomCallRequest { IsVideo = true }, CancellationToken.None));

        // 2. Admin gỡ khóa sớm lệnh chat -> A gửi tin lại được ngay
        Assert.IsType<OkObjectResult>(await adminPenCtrl.RevokePenalty(chatPenId, new RevokeSpamPenaltyRequest { Note = "Đã nhắc nhở" }, CancellationToken.None));
        Assert.IsType<OkObjectResult>(await resACtrl.SendMessage(roomId, new SendChatMessageRequest
        {
            MessageType = "text",
            Content = "Gửi lại sau khi được gỡ khóa sớm"
        }, CancellationToken.None));

        // 3. Admin khóa VĨNH VIỄN phạm vi ALL -> chặn cả chat và call
        var issuePerm = Assert.IsType<OkObjectResult>(await adminPenCtrl.IssuePenalty(new IssueSpamPenaltyRequest
        {
            UserId = _env.ResidentA,
            Scope = "all",
            DurationPreset = "permanent",
            Reason = "Vi phạm nghiêm trọng nội quy"
        }, CancellationToken.None));
        var permPenId = JsonSerializer.SerializeToElement(issuePerm.Value).GetProperty("data").GetProperty("Id").GetInt64();

        var callBlocked = Assert.IsType<ObjectResult>(await resACtrl.StartRoomCall(roomId, new StartRoomCallRequest { IsVideo = true }, CancellationToken.None));
        Assert.Equal(403, callBlocked.StatusCode);

        // Kiểm tra danh sách đang bị phạt trả về lệnh vĩnh viễn
        var listRes = Assert.IsType<OkObjectResult>(await adminPenCtrl.ListPenalties("active", null, CancellationToken.None));
        Assert.True(JsonSerializer.SerializeToElement(listRes.Value).GetProperty("activeCount").GetInt32() >= 1);

        // Gỡ khóa vĩnh viễn -> hoạt động lại bình thường
        Assert.IsType<OkObjectResult>(await adminPenCtrl.RevokePenalty(permPenId, new RevokeSpamPenaltyRequest { Note = "Mở lại" }, CancellationToken.None));
        Assert.IsType<OkObjectResult>(await resACtrl.StartRoomCall(roomId, new StartRoomCallRequest { IsVideo = false }, CancellationToken.None));
    }
}
