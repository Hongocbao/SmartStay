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

    [Fact]
    public async Task ImageAndVideoMessages_SupportReactions_AndRecallClearsReactionsAndMedia()
    {
        SocialPresenceTracker.Reset();
        using var db = _env.NewDb();
        var ctrlA = NewCtrl(db, _env.ResidentA);
        var ctrlB = NewCtrl(db, _env.ResidentB);

        var send = Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(send.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await ctrlB.AcceptFriendRequest(fid, default));
        var roomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        // 1. Gửi ảnh và video
        var imgSent = Assert.IsType<OkObjectResult>(await ctrlA.SendMessage(roomId, new SendChatMessageRequest
        {
            MessageType = "image",
            MediaUrl = "https://odasdzyuriucofavonjl.supabase.co/storage/v1/object/public/chat-media/u-1/sample.png"
        }, default));
        var imgId = JsonSerializer.SerializeToElement(imgSent.Value).GetProperty("data").GetProperty("messageId").GetInt64();

        var vidSent = Assert.IsType<OkObjectResult>(await ctrlA.SendMessage(roomId, new SendChatMessageRequest
        {
            MessageType = "video",
            MediaUrl = "https://odasdzyuriucofavonjl.supabase.co/storage/v1/object/public/chat-media/u-1/sample.mp4"
        }, default));
        var vidId = JsonSerializer.SerializeToElement(vidSent.Value).GetProperty("data").GetProperty("messageId").GetInt64();

        var roomsAfterVideo = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetMyChatRooms(default)).Value).GetProperty("data");
        Assert.Equal("[Video]", roomsAfterVideo[0].GetProperty("lastMessage").GetProperty("content").GetString());

        // 2. Thả cảm xúc vào cả ảnh lẫn video
        Assert.IsType<OkObjectResult>(await ctrlA.ToggleMessageReaction(imgId, new ToggleReactionRequest { Emoji = "❤️" }, default));
        Assert.IsType<OkObjectResult>(await ctrlB.ToggleMessageReaction(vidId, new ToggleReactionRequest { Emoji = "🔥" }, default));
        Assert.Equal(2, db.ChatMessageReactions.Count());

        // 3. Thu hồi cả ảnh và video -> dọn sạch mediaUrl và reactions mồ côi
        Assert.IsType<OkObjectResult>(await ctrlA.RecallMessage(imgId, default));
        Assert.IsType<OkObjectResult>(await ctrlA.RecallMessage(vidId, default));
        Assert.Empty(db.ChatMessageReactions.ToList());

        var msgs = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetRoomMessages(roomId, 60, null, default)).Value).GetProperty("data");
        var recalledImg = msgs.EnumerateArray().First(m => m.GetProperty("messageId").GetInt64() == imgId);
        var recalledVid = msgs.EnumerateArray().First(m => m.GetProperty("messageId").GetInt64() == vidId);
        Assert.Equal("recalled", recalledImg.GetProperty("messageType").GetString());
        Assert.Equal("recalled", recalledVid.GetProperty("messageType").GetString());
        Assert.Equal(JsonValueKind.Null, recalledImg.GetProperty("mediaUrl").ValueKind);
        Assert.Equal(JsonValueKind.Null, recalledVid.GetProperty("mediaUrl").ValueKind);

        // 4. Kiểm tra từ chối MIME không hợp lệ (application/pdf) trên /api/chat/media
        var badMime = await ctrlA.UploadChatImage(new UploadChatImageRequest
        {
            Base64Data = "data:application/pdf;base64,JVBERi0xLjQ=",
            FileName = "test.pdf",
            ContentType = "application/pdf"
        }, default);
        Assert.IsType<BadRequestObjectResult>(badMime);
    }
}
