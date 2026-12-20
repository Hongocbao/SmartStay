using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Reflection;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

public sealed class BrowserbaseRound2RemediationTests : IDisposable
{
    private readonly TestEnv _env = new();
    public void Dispose() => _env.Dispose();

    private static readonly JsonSerializerOptions CamelJson = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };
    private static JsonElement ToJson(object? value) => JsonSerializer.SerializeToElement(value, CamelJson);

    private static ClaimsPrincipal BuildPrincipal(int userId, string role, string fullName = "Test User", string? roomCode = null)
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString()),
            new(ClaimTypes.Role, role),
            new("FullName", fullName)
        };
        if (!string.IsNullOrWhiteSpace(roomCode))
        {
            claims.Add(new Claim("RoomCode", roomCode));
        }
        return new ClaimsPrincipal(new ClaimsIdentity(claims, "test"));
    }

    private static T WithUser<T>(T ctrl, ClaimsPrincipal user, string? host = null, string? accept = null) where T : ControllerBase
    {
        var http = new DefaultHttpContext { User = user };
        if (!string.IsNullOrWhiteSpace(host))
        {
            http.Request.Scheme = "https";
            http.Request.Host = new HostString(host);
        }
        if (!string.IsNullOrWhiteSpace(accept))
        {
            http.Request.Headers.Accept = accept;
        }
        ctrl.ControllerContext = new ControllerContext { HttpContext = http };
        return ctrl;
    }

    private static T WithMvcUser<T>(T ctrl, ClaimsPrincipal user) where T : Controller
    {
        ctrl.ControllerContext = new ControllerContext
        {
            HttpContext = new DefaultHttpContext { User = user }
        };
        return ctrl;
    }

    // =========================================================================
    // 1. P0 VIETQR: EMVCo CRC-16/CCITT-FALSE, safe img.vietqr.io redirect (.png -> .svg),
    //    PNG rendering cho Flutter Web CanvasKit, chặn redirect SSRF off-host & loop > 3 hop
    // =========================================================================
    [Fact]
    public void VietQrPayloadGenerator_ProducesValidEmvCoCrc16AndNapas247Payload()
    {
        // Chuẩn test vector CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF): "123456789" -> "29B1"
        Assert.Equal("29B1", VietQrPayloadGenerator.ComputeCrc16CcittFalse("123456789"));

        var payload = VietQrPayloadGenerator.BuildEmvCoPayload(
            "970422",
            "0987654321",
            4_159_000m,
            "HD-202612-P305 P.305");

        Assert.StartsWith("000201010212", payload); // Payload format 01 + Dynamic QR 12
        Assert.Contains("A000000727", payload);     // NAPAS GUID
        Assert.Contains("970422", payload);         // MB Bank BIN
        Assert.Contains("0987654321", payload);     // Account number
        Assert.Contains("QRIBFTTA", payload);       // NAPAS 247 account transfer
        Assert.Contains("5303704", payload);        // VND
        Assert.Contains("54074159000", payload);    // Amount 4159000
        Assert.Contains("5802VN", payload);         // Country VN
        Assert.Contains("HD-202612-P305 P.305", payload);

        // Xác minh 4 ký tự CRC cuối khớp chính xác CRC-16/CCITT-FALSE
        var prefix = payload[..^4];
        var crc = payload[^4..];
        Assert.EndsWith("6304", prefix);
        Assert.Equal(VietQrPayloadGenerator.ComputeCrc16CcittFalse(prefix), crc);

        // Xác minh QRCoder sinh ảnh PNG hợp lệ (PNG magic header)
        var png = VietQrPayloadGenerator.RenderPngBytes(payload);
        Assert.True(png.Length > 100);
        Assert.Equal(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }, png.Take(8).ToArray());
    }

    [Fact]
    public async Task VietQrProxy_FollowsSafeImgVietQrRedirect_RendersPngForFlutter_AndSvgForBrowser()
    {
        var svgBytes = Encoding.UTF8.GetBytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"200\" height=\"200\"></svg>");
        var fakeHttp = new HttpClient(new StubHandler(req =>
        {
            if (req.RequestUri!.AbsolutePath.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
            {
                var redir = new HttpResponseMessage(HttpStatusCode.MovedPermanently);
                redir.Headers.Location = new Uri(req.RequestUri.AbsoluteUri.Replace(".png", ".svg"));
                return redir;
            }
            var ok = new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(svgBytes) };
            ok.Content.Headers.ContentType = new MediaTypeHeaderValue("image/svg+xml");
            return ok;
        }));

        using var cache = new MemoryCache(new MemoryCacheOptions());
        var url = "https://img.vietqr.io/image/970422-0987654321-compact2.png?amount=4159000&addInfo=HD-202612-P305";

        // 1a. Flutter Web CanvasKit (Accept: */*, không hỗ trợ SVG) -> tự dựng PNG chuẩn EMVCo 200 OK
        var flutterCtrl = WithUser(
            new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance, fakeHttp),
            new ClaimsPrincipal(),
            accept: "*/*");
        var flutterRes = Assert.IsType<FileContentResult>(await flutterCtrl.GetImage(url: url));
        Assert.Equal("image/png", flutterRes.ContentType);
        Assert.Equal(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }, flutterRes.FileContents.Take(8).ToArray());
        Assert.Equal("*", flutterCtrl.Response.Headers["Access-Control-Allow-Origin"].ToString());
        Assert.Equal("emvco-png", flutterCtrl.Response.Headers["X-SmartStay-Qr-Source"].ToString());

        // 1b. Web Admin <img> (Accept chứa image/svg+xml) -> trả SVG branded của img.vietqr.io 200 OK
        var webCtrl = WithUser(
            new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance, fakeHttp),
            new ClaimsPrincipal(),
            accept: "image/avif,image/webp,image/svg+xml,image/*,*/*;q=0.8");
        var webRes = Assert.IsType<FileContentResult>(await webCtrl.GetImage(url: url));
        Assert.Equal("image/svg+xml", webRes.ContentType);
        Assert.Equal(svgBytes, webRes.FileContents);
        Assert.Equal("vietqr-svg", webCtrl.Response.Headers["X-SmartStay-Qr-Source"].ToString());
    }

    [Fact]
    public async Task VietQrProxy_BlocksOffHostRedirect_AndExceedingMaxRedirectHops()
    {
        // Off-host SSRF redirect -> 502 SSRF_REDIRECT_BLOCKED
        var ssrfHttp = new HttpClient(new StubHandler(_ =>
        {
            var redir = new HttpResponseMessage(HttpStatusCode.Found);
            redir.Headers.Location = new Uri("https://evil.example.com/image/secret.png");
            return redir;
        }));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var ssrfCtrl = WithUser(
            new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance, ssrfHttp),
            new ClaimsPrincipal());
        var ssrfRes = Assert.IsType<ObjectResult>(await ssrfCtrl.GetImage(url: "https://img.vietqr.io/image/970422-123-compact2.png"));
        Assert.Equal(502, ssrfRes.StatusCode);
        Assert.Equal("SSRF_REDIRECT_BLOCKED", JsonSerializer.SerializeToElement(ssrfRes.Value).GetProperty("errorCode").GetString());

        // Redirect loop > 3 hops trên cùng host img.vietqr.io -> 502 TOO_MANY_REDIRECTS
        var loopHttp = new HttpClient(new StubHandler(req =>
        {
            var redir = new HttpResponseMessage(HttpStatusCode.MovedPermanently);
            redir.Headers.Location = new Uri("https://img.vietqr.io/image/970422-123-compact2.png?hop=next");
            return redir;
        }));
        var loopCtrl = WithUser(
            new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance, loopHttp),
            new ClaimsPrincipal());
        var loopRes = Assert.IsType<ObjectResult>(await loopCtrl.GetImage(url: "https://img.vietqr.io/image/970422-123-compact2.png"));
        Assert.Equal(502, loopRes.StatusCode);
        Assert.Equal("TOO_MANY_REDIRECTS", JsonSerializer.SerializeToElement(loopRes.Value).GetProperty("errorCode").GetString());
    }

    // =========================================================================
    // 2. P0 DEDUP ChiTietHoaDon (14 dòng trùng khác PK -> 7 dòng chuẩn) &
    //    GET /api/split-bills/current không truyền period hoặc period=latest tự lấy kỳ mới nhất
    // =========================================================================
    [Fact]
    public async Task HoaDonAndSplitBill_DeduplicateIdenticalChiTietRowsWithDifferentPks_AndDefaultToLatestPeriod()
    {
        using var db = _env.NewDb();
        var rResident = await db.VaiTros.FirstAsync(v => v.TenVaiTro == "CuDan");
        var lp = await db.LoaiPhongs.FirstAsync();
        var now = DateTime.UtcNow;

        db.CauHinhToChucs.Add(new CauHinhToChuc
        {
            TenToChuc = "SmartStay Co-Living",
            MaNganHang = "970422",
            SoTaiKhoanNganHang = "0987654321",
            TenChuTaiKhoan = "SMARTSTAY MANAGEMENT",
            SoNgayHanThanhToan = 10
        });

        var roomP305 = new Phong
        {
            MaToaNha = _env.BuildingA,
            MaLoaiPhong = lp.MaLoaiPhong,
            KyHieuPhong = "P.305",
            SoTang = 3,
            SucChua = 3,
            GiaThue = 3_500_000m,
            TrangThai = "Đang ở"
        };
        var u1 = new NguoiDung { TenDangNhap = "2380600133", HoTen = "Hồ Ngọc Bảo", MaBamMatKhau = "x", MaVaiTro = rResident.MaVaiTro, DangHoatDong = true, ThoiDiemTao = now };
        var u2 = new NguoiDung { TenDangNhap = "nguyenduongbao", HoTen = "Nguyễn Dương Bảo", MaBamMatKhau = "x", MaVaiTro = rResident.MaVaiTro, DangHoatDong = true, ThoiDiemTao = now };
        db.Phongs.Add(roomP305);
        db.NguoiDungs.AddRange(u1, u2);
        await db.SaveChangesAsync();

        var cd1 = new CuDan { MaNguoiDung = u1.MaNguoiDung, SoCanCuoc = "079203001133" };
        var cd2 = new CuDan { MaNguoiDung = u2.MaNguoiDung, SoCanCuoc = "079203001244" };
        db.CuDans.AddRange(cd1, cd2);
        await db.SaveChangesAsync();

        var contract = new HopDong
        {
            SoHopDong = "HD-2026-P305",
            MaPhong = roomP305.MaPhong,
            NgayBatDau = new DateOnly(2026, 6, 1),
            NgayKetThuc = new DateOnly(2027, 6, 30),
            TienThueHangThang = 3_500_000m,
            TienDatCoc = 3_500_000m,
            TrangThai = "Đang hiệu lực",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = now
        };
        db.HopDongs.Add(contract);
        await db.SaveChangesAsync();

        db.CuDanHopDongs.AddRange(
            new CuDanHopDong { MaHopDong = contract.MaHopDong, MaCuDan = cd1.MaCuDan, LaDaiDien = true },
            new CuDanHopDong { MaHopDong = contract.MaHopDong, MaCuDan = cd2.MaCuDan, LaDaiDien = false });

        var invOct = new HoaDon
        {
            SoHoaDon = "HD-202610-P305",
            MaHopDong = contract.MaHopDong,
            KyTinhTien = new DateOnly(2026, 10, 1),
            TongTien = 4_347_400m,
            TrangThai = "Đã thanh toán",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = now.AddMonths(-2)
        };
        var invDec = new HoaDon
        {
            SoHoaDon = "HD-202612-P305",
            MaHopDong = contract.MaHopDong,
            KyTinhTien = new DateOnly(2026, 12, 1),
            TongTien = 4_159_000m,
            TrangThai = "Chưa thanh toán",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = now
        };
        db.HoaDons.AddRange(invOct, invDec);
        await db.SaveChangesAsync();

        // Tái hiện chính xác lỗi dữ liệu trùng trong Supabase: 2 bộ x 7 dòng = 14 dòng khác MaChiTiet PK!
        for (var copy = 0; copy < 2; copy++)
        {
            db.ChiTietHoaDons.AddRange(
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "TienPhong", MoTa = "Tiền thuê phòng P.305 kỳ 12/2026", SoLuong = 1, DonGia = 3_500_000m, ThanhTien = 3_500_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Dien", MoTa = "Điện Bậc 1 (0.00 - 50.00 kWh)", SoLuong = 50, DonGia = 1800m, ThanhTien = 90_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Dien", MoTa = "Điện Bậc 2 (51.00 - 100.00 kWh)", SoLuong = 50, DonGia = 2200m, ThanhTien = 110_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Dien", MoTa = "Điện Bậc 3 (101.00 - 200.00 kWh)", SoLuong = 20, DonGia = 2700m, ThanhTien = 54_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Nuoc", MoTa = "Nước Bậc 1 (0.00 - 5.00 m³)", SoLuong = 5, DonGia = 12_000m, ThanhTien = 60_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Nuoc", MoTa = "Nước Bậc 2 (6.00 - 10.00 m³)", SoLuong = 3, DonGia = 15_000m, ThanhTien = 45_000m },
                new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "DichVu", MoTa = "Dịch vụ cố định (Wi-Fi, Rác, Bảo trì)", SoLuong = 1, DonGia = 300_000m, ThanhTien = 300_000m });
        }
        await db.SaveChangesAsync();
        Assert.Equal(14, await db.ChiTietHoaDons.CountAsync(x => x.MaHoaDon == invDec.MaHoaDon));

        var resPrincipal = BuildPrincipal(u1.MaNguoiDung, "CuDan", "Hồ Ngọc Bảo", "P.305");

        // 2a. GET /api/hoadon khử trùng 14 dòng -> 7 dòng, số tiền chuẩn và kèm vietQrPayload EMVCo
        var hdCtrl = WithUser(
            new HoaDonApiController(db, new InvoiceCalculationService(), NullLogger<HoaDonApiController>.Instance),
            resPrincipal,
            host: "smartstay-admin.onrender.com");
        var hdRes = Assert.IsType<OkObjectResult>(await hdCtrl.LayDanhSachHoaDon());
        var dec = JsonSerializer.SerializeToElement(hdRes.Value)
            .GetProperty("invoices")
            .EnumerateArray()
            .Single(x => x.GetProperty("invoiceCode").GetString() == "HD-202612-P305");

        Assert.Equal(7, dec.GetProperty("items").GetArrayLength());
        Assert.Equal(3_500_000m, dec.GetProperty("roomPrice").GetDecimal());
        Assert.Equal(300_000m, dec.GetProperty("servicePrice").GetDecimal());
        Assert.Equal(254_000m, dec.GetProperty("electricPrice").GetDecimal());
        Assert.Equal(105_000m, dec.GetProperty("waterPrice").GetDecimal());
        Assert.Equal(120m, dec.GetProperty("electricKwh").GetDecimal());
        Assert.Equal(8m, dec.GetProperty("waterM3").GetDecimal());
        Assert.Equal(4_159_000m, dec.GetProperty("totalAmount").GetDecimal());
        Assert.Contains("A000000727", dec.GetProperty("vietQrPayload").GetString()!);

        // 2b. GET /api/split-bills/current khi period=null hoặc period="latest" tự chọn kỳ 2026-12 & khử trùng chi tiết
        var sec = _env.NewService(db);
        var splitCtrl = WithUser(new PersistenceFeatureApiController(db, sec), resPrincipal);

        foreach (var queryPeriod in new string?[] { null, "", "latest" })
        {
            var spRes = Assert.IsType<OkObjectResult>(await splitCtrl.GetCurrentSplitBill("P.305", queryPeriod, CancellationToken.None));
            var data = ToJson(spRes.Value).GetProperty("data");

            Assert.Equal("2026-12", data.GetProperty("billingPeriod").GetString());
            Assert.Equal("HD-202612-P305", data.GetProperty("invoiceCode").GetString());
            Assert.Equal(3_800_000m, data.GetProperty("fixedCost").GetDecimal());
            Assert.Equal(359_000m, data.GetProperty("utilityCost").GetDecimal());
            Assert.Equal(4_159_000m, data.GetProperty("totalAmount").GetDecimal());
            Assert.Equal(0.0, data.GetProperty("paidPercent").GetDouble());
            Assert.Contains("A000000727", data.GetProperty("vietQrPayload").GetString()!);

            var members = data.GetProperty("members").EnumerateArray().ToList();
            Assert.Equal(2, members.Count);
            Assert.All(members, m =>
            {
                Assert.False(m.GetProperty("isPaid").GetBoolean());
                Assert.Contains("A000000727", m.GetProperty("vietQrPayload").GetString()!);
                Assert.True(m.GetProperty("shareAmount").GetDecimal() > 2_000_000m);
            });
        }
    }

    // =========================================================================
    // 3. P0 CALL HISTORY: GET /api/calls/history?contextType=social_chat không truyền contextId
    //    trả 200 đã lọc chặt theo JWT (chỉ người tham gia thấy, Admin & người ngoài nhận [])
    // =========================================================================
    [Fact]
    public async Task SocialChat_CallHistory_WithoutContextId_Returns200FilteredStrictlyByJwt()
    {
        using var db = _env.NewDb();
        var socialA = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            BuildPrincipal(_env.ResidentA, "CuDan"));
        var socialB = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), new ConfigurationBuilder().Build(), NullLogger<SocialChatApiController>.Instance),
            BuildPrincipal(_env.ResidentB, "CuDan"));

        var reqFriend = Assert.IsType<OkObjectResult>(await socialA.SendFriendRequest(new FriendTargetRequest { TargetUserId = _env.ResidentB }, default));
        var fid = JsonSerializer.SerializeToElement(reqFriend.Value).GetProperty("friendshipId").GetInt64();
        var accept = Assert.IsType<OkObjectResult>(await socialB.AcceptFriendRequest(fid, default));
        var roomId = JsonSerializer.SerializeToElement(accept.Value).GetProperty("roomId").GetInt64();

        var svc = _env.NewService(db);
        var ctxA = (await svc.ResolveUserContextAsync(BuildPrincipal(_env.ResidentA, "CuDan"), default))!;
        var ctxB = (await svc.ResolveUserContextAsync(BuildPrincipal(_env.ResidentB, "CuDan"), default))!;
        var ctxAdmin = (await svc.ResolveUserContextAsync(BuildPrincipal(_env.AdminId, "Admin"), default))!;
        var ctxGuest = (await svc.ResolveUserContextAsync(BuildPrincipal(_env.GuestProspect, "CuDan"), default))!;

        var init = await svc.InitiateCallAsync(ctxA, new InitiateCallRequestDto
        {
            ContextType = CallContextType.SocialChat,
            ContextId = roomId.ToString(),
            SocialRoomId = roomId,
            TargetUserId = _env.ResidentB,
            CallMode = "Audio"
        }, "127.0.0.1", default);
        Assert.True(init.Success, init.Message);
        await svc.EndCallAsync(ctxA, init.Data!.SessionId, new CallDecisionRequestDto { Reason = "Hoàn tất" }, "127.0.0.1", default);

        // Resident A & B không truyền contextId -> 200 OK và thấy đúng cuộc gọi của mình
        var histA = await svc.GetCallHistoryAsync(ctxA, CallContextType.SocialChat, null, default);
        Assert.True(histA.Success);
        Assert.Equal(200, histA.HttpStatus);
        Assert.Single(histA.Data!);
        Assert.Equal(roomId.ToString(), histA.Data![0].ContextId);

        var histB = await svc.GetCallHistoryAsync(ctxB, CallContextType.SocialChat, "", default);
        Assert.True(histB.Success);
        Assert.Equal(200, histB.HttpStatus);
        Assert.Single(histB.Data!);

        // Admin & người ngoài không truyền contextId -> 200 OK nhưng DANH SÁCH RỖNG (tuyệt đối không lộ cuộc gọi riêng tư)
        var histAdmin = await svc.GetCallHistoryAsync(ctxAdmin, CallContextType.SocialChat, null, default);
        Assert.True(histAdmin.Success);
        Assert.Equal(200, histAdmin.HttpStatus);
        Assert.Empty(histAdmin.Data!);

        var histGuest = await svc.GetCallHistoryAsync(ctxGuest, CallContextType.SocialChat, null, default);
        Assert.True(histGuest.Success);
        Assert.Equal(200, histGuest.HttpStatus);
        Assert.Empty(histGuest.Data!);

        // Nếu truyền contextId không hợp lệ -> vẫn 400 INVALID_CONTEXT_ID
        var badId = await svc.GetCallHistoryAsync(ctxA, CallContextType.SocialChat, "not-a-number", default);
        Assert.False(badId.Success);
        Assert.Equal(400, badId.HttpStatus);
        Assert.Equal("INVALID_CONTEXT_ID", badId.ErrorCode);

        // Nếu truyền contextId phòng người khác -> vẫn 403 FORBIDDEN
        var adminRoomHist = await svc.GetCallHistoryAsync(ctxAdmin, CallContextType.SocialChat, roomId.ToString(), default);
        Assert.False(adminRoomHist.Success);
        Assert.Equal(403, adminRoomHist.HttpStatus);
    }

    // =========================================================================
    // 4. P1 RBAC: KyThuat chỉ-xem /Phong/SoDo & /ThongBao/Index, vẫn bị chặn ghi/giá;
    //    CuDan /CuDan/ThongBao lọc cứng CaNhan không lộ thông báo tài khoản khác
    // =========================================================================
    [Fact]
    public async Task KyThuat_HasReadOnlyAccessToSoDoAndThongBao_AndCuDanThongBaoIsolatesCaNhan()
    {
        // 4a. Kiểm tra thuộc tính [Authorize] của PhongController, ThongBaoController & SyncApiController
        var soDoAuth = typeof(PhongController).GetMethod(nameof(PhongController.SoDo))!.GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(soDoAuth);
        Assert.Contains("KyThuat", soDoAuth!.Roles!);

        var publishAuth = typeof(PhongController).GetMethod(nameof(PhongController.QuanLyDangPhong))!.GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(publishAuth);
        Assert.DoesNotContain("KyThuat", publishAuth!.Roles!);

        var updateRoomAuth = typeof(SyncApiController).GetMethod(nameof(SyncApiController.CapNhatTrangThaiPhong))!.GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(updateRoomAuth);
        Assert.DoesNotContain("KyThuat", updateRoomAuth!.Roles!);

        var tbAuth = typeof(ThongBaoController).GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(tbAuth);
        Assert.Contains("KyThuat", tbAuth!.Roles!);

        using var db = _env.NewDb();
        var now = DateTime.UtcNow;
        db.ThongBaos.AddRange(
            new ThongBao { TieuDe = "Bảo trì máy bơm tòa A", NoiDung = "08:00 - 10:00", PhamViNhan = "Toàn bộ", NguoiTao = _env.AdminId, ThoiDiemCongBo = now, ThoiDiemTao = now },
            new ThongBao { TieuDe = "Bản tin Cá nhân của Cư dân A", NoiDung = "Riêng tư A", PhamViNhan = "CaNhan", MaNguoiNhan = _env.ResidentA, NguoiTao = _env.AdminId, ThoiDiemCongBo = now, ThoiDiemTao = now },
            new ThongBao { TieuDe = "Lệnh xử phạt spam riêng Cư dân B", NoiDung = "Riêng tư B", PhamViNhan = "CaNhan", MaNguoiNhan = _env.ResidentB, NguoiTao = _env.AdminId, ThoiDiemCongBo = now, ThoiDiemTao = now });
        await db.SaveChangesAsync();

        var techPrincipal = BuildPrincipal(999, "KyThuat", "KTV Tuấn");

        // 4b. PhongController.SoDo() cho KyThuat bật cờ chỉ-xem (IsTechReadOnly = true)
        var phongMvc = WithMvcUser(new PhongController(), techPrincipal);
        Assert.IsType<ViewResult>(phongMvc.SoDo());
        Assert.True((bool)phongMvc.ViewBag.IsTechReadOnly);

        // 4c. SyncApiController.GetRealtimeSnapshot() cho KyThuat ẩn giá thuê phòng (GiaThue == 0)
        var syncCtrl = WithUser(
            new SyncApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<SyncApiController>.Instance),
            techPrincipal);
        var snap = Assert.IsType<OkObjectResult>(await syncCtrl.GetRealtimeSnapshot());
        var snapRooms = ToJson(snap.Value).GetProperty("phongs").EnumerateArray().ToList();
        Assert.NotEmpty(snapRooms);
        Assert.All(snapRooms, r => Assert.Equal(0m, r.GetProperty("giaThue").GetDecimal()));

        // 4d. ThongBaoController.Index() cho KyThuat chỉ-xem (CanManage == false) và không lộ CaNhan của cư dân
        var tbMvc = WithMvcUser(new ThongBaoController(db), techPrincipal);
        var tbView = Assert.IsType<ViewResult>(await tbMvc.Index(CancellationToken.None));
        var tbModel = Assert.IsType<ThongBaoPageViewModel>(tbView.Model);
        Assert.False(tbModel.CanManage);
        Assert.Contains(tbModel.Notices, n => n.TieuDe == "Bảo trì máy bơm tòa A");
        Assert.DoesNotContain(tbModel.Notices, n => n.TieuDe.Contains("Cư dân A"));
        Assert.DoesNotContain(tbModel.Notices, n => n.TieuDe.Contains("Cư dân B"));

        // 4e. CuDanController.ThongBao() cho ResidentA chỉ thấy công khai + CaNhan của A, KHÔNG lộ CaNhan của B
        var cdMvc = WithMvcUser(new CuDanController(db, NullLogger<CuDanController>.Instance), BuildPrincipal(_env.ResidentA, "CuDan", "Res A", "A.101"));
        var cdView = Assert.IsType<ViewResult>(await cdMvc.ThongBao(CancellationToken.None));
        var cdModel = Assert.IsType<ThongBaoPageViewModel>(cdView.Model);
        Assert.False(cdModel.CanManage);
        Assert.Contains(cdModel.Notices, n => n.TieuDe == "Bảo trì máy bơm tòa A");
        Assert.Contains(cdModel.Notices, n => n.TieuDe == "Bản tin Cá nhân của Cư dân A");
        Assert.DoesNotContain(cdModel.Notices, n => n.TieuDe == "Lệnh xử phạt spam riêng Cư dân B");
    }

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(responder(request));
    }
}
