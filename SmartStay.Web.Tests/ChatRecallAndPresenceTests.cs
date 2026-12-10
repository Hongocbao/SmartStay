using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public sealed class ChatRecallAndPresenceTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose()
    {
        SocialPresenceTracker.Reset();
        _env.Dispose();
    }

    private SocialChatApiController NewCtrl(SmartStay.Web.Data.SmartStayDbContext db, int userId)
    {
        var ctrl = new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance);
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext
            {
                User = new ClaimsPrincipal(new ClaimsIdentity(new[]
                {
                    new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
                    new Claim(ClaimTypes.Role, "CuDan")
                }, "Test"))
            }
        };
        return ctrl;
    }

    [Fact]
    public async Task RecallMessage_OnlySenderCanRecall_ContentIsWiped_AndPresenceIsReported()
    {
        SocialPresenceTracker.Reset();
        using var db = _env.NewDb();
        var ctrlA = NewCtrl(db, _env.ResidentA);
        var ctrlB = NewCtrl(db, _env.ResidentB);

        // Kết bạn + mở phòng chat 1-1
        var send = Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(send.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await ctrlB.AcceptFriendRequest(fid, default));
        var roomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        // A gửi tin nhắn
        var sent = Assert.IsType<OkObjectResult>(await ctrlA.SendMessage(roomId, new SendChatMessageRequest { MessageType = "text", Content = "Chào hàng xóm!" }, default));
        var messageId = JsonSerializer.SerializeToElement(sent.Value).GetProperty("data").GetProperty("messageId").GetInt64();

        // B (vừa gọi API) đang online -> A thấy B online trong danh sách phòng + bạn bè
        var roomsA = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetMyChatRooms(default)).Value).GetProperty("data");
        Assert.True(roomsA[0].GetProperty("isOnline").GetBoolean());
        var friendsA = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetFriendships(default)).Value).GetProperty("data").GetProperty("friends");
        Assert.True(friendsA[0].GetProperty("isOnline").GetBoolean());

        // B không được thu hồi tin của A
        var forbidden = Assert.IsType<ObjectResult>(await ctrlB.RecallMessage(messageId, default));
        Assert.Equal(403, forbidden.StatusCode);

        // A thu hồi thành công
        Assert.IsType<OkObjectResult>(await ctrlA.RecallMessage(messageId, default));

        var msgsB = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetRoomMessages(roomId, 60, null, default)).Value).GetProperty("data");
        var recalled = msgsB.EnumerateArray().First(m => m.GetProperty("messageId").GetInt64() == messageId);
        Assert.Equal("recalled", recalled.GetProperty("messageType").GetString());
        Assert.Equal(string.Empty, recalled.GetProperty("content").GetString());
        Assert.DoesNotContain("Chào hàng xóm!", msgsB.ToString());

        var roomsB = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetMyChatRooms(default)).Value).GetProperty("data");
        Assert.Equal("Tin nhắn đã được thu hồi", roomsB[0].GetProperty("lastMessage").GetProperty("content").GetString());
    }
}
