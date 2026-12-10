using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public sealed class FriendSearchPrivacyTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static T WithUser<T>(T ctrl, int userId, string role) where T : ControllerBase
    {
        var claims = new[]
        {
            new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
            new Claim(ClaimTypes.Role, role)
        };
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext
            {
                User = new ClaimsPrincipal(new ClaimsIdentity(claims, "Test"))
            }
        };
        return ctrl;
    }

    [Fact]
    public async Task SearchResidents_PreventsEnumeration_ExcludesStaff_AndMasksStrangerSensitiveData()
    {
        using var db = _env.NewDb();

        // Cập nhật SĐT & Email rõ ràng cho Admin, ManagerA, ResidentB và GuestProspect
        var adminUser = await db.NguoiDungs.FirstAsync(u => u.MaNguoiDung == _env.AdminId);
        adminUser.SoDienThoai = "0900000001";
        adminUser.ThuDienTu = "admin@smartstay.vn";

        var mgrUser = await db.NguoiDungs.FirstAsync(u => u.MaNguoiDung == _env.ManagerAId);
        mgrUser.SoDienThoai = "0900000002";
        mgrUser.ThuDienTu = "quanly@smartstay.vn";

        var resB = await db.NguoiDungs.FirstAsync(u => u.MaNguoiDung == _env.ResidentB);
        resB.SoDienThoai = "0901234567";
        resB.ThuDienTu = "cuDanB@smartstay.vn";

        var guest = await db.NguoiDungs.FirstAsync(u => u.MaNguoiDung == _env.GuestProspect);
        guest.SoDienThoai = "0911223344";
        await db.SaveChangesAsync();

        var ctrlA = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            _env.ResidentA,
            "CuDan");

        // 1. Truy vấn rỗng -> PHẢI trả về [] (không bao giờ dump danh sách cư dân)
        var emptyRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("", default));
        Assert.Equal(0, JsonSerializer.SerializeToElement(emptyRes.Value).GetProperty("data").GetArrayLength());

        // 2. Truy vấn chuỗi con / partial ("090", "090123", "res", "B.101") -> PHẢI trả về []
        foreach (var partial in new[] { "090", "090123", "4567", "B.101", "res" })
        {
            var partialRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents(partial, default));
            Assert.Equal(0, JsonSerializer.SerializeToElement(partialRes.Value).GetProperty("data").GetArrayLength());
        }

        // 3. Tìm chính xác SĐT Admin / Quản Lý -> PHẢI trả về [] (loại trừ hoàn toàn nhân sự)
        var adminSearch = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("0900000001", default));
        Assert.Equal(0, JsonSerializer.SerializeToElement(adminSearch.Value).GetProperty("data").GetArrayLength());

        var mgrSearch = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("0900000002", default));
        Assert.Equal(0, JsonSerializer.SerializeToElement(mgrSearch.Value).GetProperty("data").GetArrayLength());

        // 4. Tìm chính xác SĐT tài khoản chưa có phòng (CHUA_CO_PHONG) -> PHẢI trả về []
        var prospectSearch = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("0911223344", default));
        Assert.Equal(0, JsonSerializer.SerializeToElement(prospectSearch.Value).GetProperty("data").GetArrayLength());

        // 5. Gửi lời mời kết bạn tới Admin -> bị chặn 403 Forbidden
        var reqToAdmin = Assert.IsType<ObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.AdminId }, default));
        Assert.Equal(403, reqToAdmin.StatusCode);

        // 6. Tìm chính xác SĐT đủ số của ResidentB (khi chưa kết bạn) -> đúng 1 kết quả, che SĐT 090***4567, ẩn số phòng!
        var exactPhoneRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("0901234567", default));
        var phoneData = JsonSerializer.SerializeToElement(exactPhoneRes.Value).GetProperty("data");
        Assert.Equal(1, phoneData.GetArrayLength());
        var peer = phoneData[0];
        Assert.Equal(_env.ResidentB, peer.GetProperty("userId").GetInt32());
        Assert.Equal("090***4567", peer.GetProperty("phone").GetString());
        Assert.Equal("", peer.GetProperty("roomCode").GetString());
        Assert.DoesNotContain("0901234567", peer.ToString());
        Assert.DoesNotContain("B.101", peer.ToString());

        // 7. Tìm chính xác Email hoặc Username cũng khớp đúng 1 kết quả đã che thông tin
        var exactEmailRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("cudanb@smartstay.vn", default));
        Assert.Equal(1, JsonSerializer.SerializeToElement(exactEmailRes.Value).GetProperty("data").GetArrayLength());

        var exactUserRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("resB", default));
        Assert.Equal(1, JsonSerializer.SerializeToElement(exactUserRes.Value).GetProperty("data").GetArrayLength());

        // 8. Sau khi kết bạn thành công (accepted) -> hiển thị đầy đủ thông tin bạn bè
        var sendReq = Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var friendshipId = JsonSerializer.SerializeToElement(sendReq.Value).GetProperty("friendshipId").GetInt64();
        var ctrlB = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            _env.ResidentB,
            "CuDan");
        Assert.IsType<OkObjectResult>(await ctrlB.AcceptFriendRequest(friendshipId, default));

        var afterFriendRes = Assert.IsType<OkObjectResult>(await ctrlA.SearchResidents("0901234567", default));
        var friendPeer = JsonSerializer.SerializeToElement(afterFriendRes.Value).GetProperty("data")[0];
        Assert.Equal("accepted", friendPeer.GetProperty("relationStatus").GetString());
        Assert.Equal("B.101", friendPeer.GetProperty("roomCode").GetString());
    }

    [Fact]
    public async Task FriendRequestLifecycle_IncomingOutgoingAcceptDeclineAndCancel_WorksEndToEnd()
    {
        using var db = _env.NewDb();

        var ctrlA = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            _env.ResidentA,
            "CuDan");
        var ctrlB = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            _env.ResidentB,
            "CuDan");

        // 1. ResidentA gửi lời mời -> A thấy trong outgoing, B thấy trong incoming
        var send1 = Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid1 = JsonSerializer.SerializeToElement(send1.Value).GetProperty("friendshipId").GetInt64();

        var listA1 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetFriendships(default)).Value).GetProperty("data");
        Assert.Equal(1, listA1.GetProperty("outgoingCount").GetInt32());
        Assert.Equal(0, listA1.GetProperty("incomingCount").GetInt32());
        Assert.Equal(_env.ResidentB, listA1.GetProperty("outgoing")[0].GetProperty("userId").GetInt32());

        var listB1 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetFriendships(default)).Value).GetProperty("data");
        Assert.Equal(1, listB1.GetProperty("incomingCount").GetInt32());
        Assert.Equal(0, listB1.GetProperty("outgoingCount").GetInt32());
        Assert.Equal(_env.ResidentA, listB1.GetProperty("incoming")[0].GetProperty("userId").GetInt32());

        // 2. ResidentB từ chối -> biến mất ở cả incoming lẫn outgoing
        Assert.IsType<OkObjectResult>(await ctrlB.RejectFriendRequest(fid1, default));
        var listB2 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetFriendships(default)).Value).GetProperty("data");
        Assert.Equal(0, listB2.GetProperty("incomingCount").GetInt32());

        // 3. ResidentA gửi lại rồi tự hủy lời mời
        Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        Assert.IsType<OkObjectResult>(await ctrlA.UnfriendOrCancel(_env.ResidentB, default));
        var listA3 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetFriendships(default)).Value).GetProperty("data");
        Assert.Equal(0, listA3.GetProperty("outgoingCount").GetInt32());

        // 4. ResidentA gửi lại -> ResidentB chấp nhận -> cả 2 thành bạn bè + tự tạo phòng chat 1-1 ngay
        var send3 = Assert.IsType<OkObjectResult>(await ctrlA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid3 = JsonSerializer.SerializeToElement(send3.Value).GetProperty("friendshipId").GetInt64();
        var acceptRes = Assert.IsType<OkObjectResult>(await ctrlB.AcceptFriendRequest(fid3, default));
        var acceptJson = JsonSerializer.SerializeToElement(acceptRes.Value);
        Assert.Equal("accepted", acceptJson.GetProperty("status").GetString());
        Assert.True(acceptJson.GetProperty("roomId").GetInt64() > 0);

        var listA4 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetFriendships(default)).Value).GetProperty("data");
        var listB4 = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetFriendships(default)).Value).GetProperty("data");
        Assert.Equal(1, listA4.GetProperty("friends").GetArrayLength());
        Assert.Equal(1, listB4.GetProperty("friends").GetArrayLength());
        Assert.Equal(0, listB4.GetProperty("incomingCount").GetInt32());

        var roomsA = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlA.GetMyChatRooms(default)).Value).GetProperty("data");
        var roomsB = JsonSerializer.SerializeToElement(Assert.IsType<OkObjectResult>(await ctrlB.GetMyChatRooms(default)).Value).GetProperty("data");
        Assert.Equal(1, roomsA.GetArrayLength());
        Assert.Equal(1, roomsB.GetArrayLength());
    }
}
