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

public sealed class ChatReactionsTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static ClaimsPrincipal MakePrincipal(int userId, string role = "CuDan") =>
        new(new ClaimsIdentity(new[]
        {
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, role)
        }, "Test"));

    private SocialChatApiController NewSocialCtrl(SmartStay.Web.Data.SmartStayDbContext db, int userId, string role = "CuDan")
    {
        var ctrl = new SocialChatApiController(
            db,
            new SpamPenaltyService(db),
            new ConfigurationBuilder().Build(),
            NullLogger<SocialChatApiController>.Instance);
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext { User = MakePrincipal(userId, role) }
        };
        return ctrl;
    }

    [Fact]
    public async Task ToggleMessageReaction_PersistsGroupsAndTogglesOff_AndBlocksNonMembers()
    {
        using var db = _env.NewDb();
        var socialA = NewSocialCtrl(db, _env.ResidentA);
        var socialB = NewSocialCtrl(db, _env.ResidentB);
        var socialOutsider = NewSocialCtrl(db, _env.GuestProspect);

        // ResidentA & ResidentB become friends -> creates direct room
        var sendReq = Assert.IsType<OkObjectResult>(
            await socialA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(sendReq.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await socialB.AcceptFriendRequest(fid, default));
        var roomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        // ResidentA sends a message
        var sent = Assert.IsType<OkObjectResult>(await socialA.SendMessage(
            roomId,
            new SendChatMessageRequest { MessageType = "text", Content = "Tối nay ăn tối cùng nhau nhé?" },
            default));
        var msgId = JsonSerializer.SerializeToElement(sent.Value)
            .GetProperty("data")
            .GetProperty("messageId")
            .GetInt64();

        // Non-member cannot react -> 403 Forbidden
        var outsiderRes = Assert.IsType<ObjectResult>(await socialOutsider.ToggleMessageReaction(
            msgId,
            new ToggleReactionRequest { Emoji = "❤️" },
            default));
        Assert.Equal(StatusCodes.Status403Forbidden, outsiderRes.StatusCode);

        // ResidentA & ResidentB both react with ❤️
        var addA = Assert.IsType<OkObjectResult>(await socialA.ToggleMessageReaction(
            msgId,
            new ToggleReactionRequest { Emoji = "❤️" },
            default));
        var addAData = JsonSerializer.SerializeToElement(addA.Value).GetProperty("data");
        Assert.Equal("added", addAData.GetProperty("action").GetString());
        Assert.Equal(1, addAData.GetProperty("reactions").GetArrayLength());

        var addB = Assert.IsType<OkObjectResult>(await socialB.ToggleMessageReaction(
            msgId,
            new ToggleReactionRequest { Emoji = "❤️" },
            default));
        var addBData = JsonSerializer.SerializeToElement(addB.Value).GetProperty("data");
        Assert.Equal("added", addBData.GetProperty("action").GetString());
        var firstGroup = addBData.GetProperty("reactions")[0];
        Assert.Equal("❤️", firstGroup.GetProperty("emoji").GetString());
        Assert.Equal(2, firstGroup.GetProperty("count").GetInt32());

        // GET messages returns persisted grouped reactions
        var listRes = Assert.IsType<OkObjectResult>(await socialB.GetRoomMessages(roomId, 60, null, default));
        var messages = JsonSerializer.SerializeToElement(listRes.Value).GetProperty("data");
        var targetMsg = messages.EnumerateArray().First(m => m.GetProperty("messageId").GetInt64() == msgId);
        Assert.Equal(2, targetMsg.GetProperty("reactions")[0].GetProperty("count").GetInt32());

        // ResidentA toggles ❤️ again -> removed, count drops to 1
        var remA = Assert.IsType<OkObjectResult>(await socialA.ToggleMessageReaction(
            msgId,
            new ToggleReactionRequest { Emoji = "❤️" },
            default));
        var remAData = JsonSerializer.SerializeToElement(remA.Value).GetProperty("data");
        Assert.Equal("removed", remAData.GetProperty("action").GetString());
        Assert.Equal(1, remAData.GetProperty("reactions")[0].GetProperty("count").GetInt32());
    }
}
