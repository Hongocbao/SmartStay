using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Data;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

[Collection("GeminiEnvSensitive")]
public sealed class QaRemediationTests : IDisposable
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

    private static T WithUser<T>(T ctrl, ClaimsPrincipal user, string? host = null) where T : ControllerBase
    {
        var http = new DefaultHttpContext { User = user };
        if (!string.IsNullOrWhiteSpace(host))
        {
            http.Request.Scheme = "https";
            http.Request.Host = new HostString(host);
        }
        ctrl.ControllerContext = new ControllerContext { HttpContext = http };
        return ctrl;
    }

    // =========================================================================
    // 1. P0 PRIVACY: ThongBao CaNhan isolation (Announcements + Sync Snapshot)
    // =========================================================================
    [Fact]
    public async Task ThongBao_CaNhan_NeverLeaksAcrossResidents_InAnnouncementsAndSnapshot()
    {
        using var db = _env.NewDb();
        var now = DateTime.UtcNow;
        db.ThongBaos.AddRange(
            new ThongBao
            {
                TieuDe = "Thông báo chung toàn tòa",
                NoiDung = "Bảo trì thang máy 14h",
                PhamViNhan = "Toàn tòa nhà",
                NguoiTao = _env.AdminId,
                ThoiDiemCongBo = now,
                ThoiDiemTao = now
            },
            new ThongBao
            {
                TieuDe = "Phiếu DKP riêng của Cư dân A",
                NoiDung = "Thông báo cá nhân dành riêng cho A",
                PhamViNhan = "CaNhan",
                MaNguoiNhan = _env.ResidentA,
                NguoiTao = _env.AdminId,
                ThoiDiemCongBo = now.AddMinutes(1),
                ThoiDiemTao = now.AddMinutes(1)
            },
            new ThongBao
            {
                TieuDe = "Cảnh báo spam & DKP riêng của Cư dân B",
                NoiDung = "KHÔNG ĐƯỢC LỘ sang tài khoản A",
                PhamViNhan = "CaNhan",
                MaNguoiNhan = _env.ResidentB,
                NguoiTao = _env.AdminId,
                ThoiDiemCongBo = now.AddMinutes(2),
                ThoiDiemTao = now.AddMinutes(2)
            },
            new ThongBao
            {
                TieuDe = "Bản tin Cá nhân thiếu MaNguoiNhan",
                NoiDung = "Không được lộ ra công khai",
                PhamViNhan = "Cá nhân",
                MaNguoiNhan = null,
                NguoiTao = _env.AdminId,
                ThoiDiemCongBo = now.AddMinutes(3),
                ThoiDiemTao = now.AddMinutes(3)
            });
        await db.SaveChangesAsync();

        var sec = _env.NewService(db);
        var resAPrincipal = BuildPrincipal(_env.ResidentA, "CuDan", "Res A", "A.101");
        var adminPrincipal = BuildPrincipal(_env.AdminId, "Admin", "Admin");

        // 1a. GET /api/community/announcements as ResidentA
        var featCtrlA = WithUser(new PersistenceFeatureApiController(db, sec), resAPrincipal);
        var annRes = Assert.IsType<OkObjectResult>(await featCtrlA.GetAnnouncements(CancellationToken.None));
        var annItems = JsonSerializer.SerializeToElement(annRes.Value).GetProperty("items");
        var annTitles = annItems.EnumerateArray().Select(x => x.GetProperty("title").GetString()!).ToList();

        Assert.Contains("Thông báo chung toàn tòa", annTitles);
        Assert.Contains("Phiếu DKP riêng của Cư dân A", annTitles);
        Assert.DoesNotContain("Cảnh báo spam & DKP riêng của Cư dân B", annTitles);
        Assert.DoesNotContain("Bản tin Cá nhân thiếu MaNguoiNhan", annTitles);

        // 1b. GET /api/sync/snapshot as ResidentA
        var syncCtrlA = WithUser(
            new SyncApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<SyncApiController>.Instance),
            resAPrincipal);
        var snapRes = Assert.IsType<OkObjectResult>(await syncCtrlA.GetRealtimeSnapshot());
        var snapNotices = ToJson(snapRes.Value).GetProperty("thongBaos");
        var snapTitles = snapNotices.EnumerateArray().Select(x => x.GetProperty("tieuDe").GetString()!).ToList();

        Assert.Contains("Thông báo chung toàn tòa", snapTitles);
        Assert.Contains("Phiếu DKP riêng của Cư dân A", snapTitles);
        Assert.DoesNotContain("Cảnh báo spam & DKP riêng của Cư dân B", snapTitles);
        Assert.DoesNotContain("Bản tin Cá nhân thiếu MaNguoiNhan", snapTitles);

        // 1c. Admin vẫn xem đầy đủ danh sách thông báo để quản trị
        var featCtrlAdmin = WithUser(new PersistenceFeatureApiController(db, sec), adminPrincipal);
        var adminAnnRes = Assert.IsType<OkObjectResult>(await featCtrlAdmin.GetAnnouncements(CancellationToken.None));
        var adminTitles = JsonSerializer.SerializeToElement(adminAnnRes.Value)
            .GetProperty("items")
            .EnumerateArray()
            .Select(x => x.GetProperty("title").GetString()!)
            .ToList();
        Assert.Contains("Cảnh báo spam & DKP riêng của Cư dân B", adminTitles);
    }

    // =========================================================================
    // 2. P0 PRIVACY: PhieuSuCo & comments cross-room 403 (kể cả khi seed fallback MaCuDan)
    // =========================================================================
    [Fact]
    public async Task PhieuSuCo_OtherRoomMaintenanceTicket_HiddenFromResidentAndReturns403OnAccessAndComment()
    {
        using var db = _env.NewDb();
        var lp = await db.LoaiPhongs.FirstAsync();
        var dm = await db.DanhMucSuCos.FirstAsync();

        // Tạo phòng bảo trì P.306 và gán MaCuDan = CuDanAId giống lỗi fallback trong seed_demo_smartstay.sql
        var roomP306 = new Phong
        {
            MaToaNha = _env.BuildingA,
            MaLoaiPhong = lp.MaLoaiPhong,
            KyHieuPhong = "P.306",
            SoTang = 3,
            SucChua = 2,
            GiaThue = 3500000m,
            TrangThai = "Bảo trì"
        };
        db.Phongs.Add(roomP306);
        await db.SaveChangesAsync();

        var otherRoomTicket = new PhieuSuCo
        {
            SoPhieuSuCo = "SC-202612-03",
            MaPhong = roomP306.MaPhong,
            MaCuDan = _env.CuDanAId, // Fallback MaCuDan trùng cư dân A nhưng KHÁC phòng!
            MaDanhMuc = dm.MaDanhMuc,
            TieuDe = "Thay CB chống giật phòng P.306 (Bảo trì)",
            MoTa = "Phiếu bảo trì phòng P.306",
            UuTien = "Khẩn cấp",
            TrangThai = "Đang xử lý",
            ThoiDiemTao = DateTime.UtcNow
        };
        var ownRoomTicket = new PhieuSuCo
        {
            SoPhieuSuCo = "SC-202612-04",
            MaPhong = _env.RoomA,
            MaCuDan = _env.CuDanAId,
            MaDanhMuc = dm.MaDanhMuc,
            TieuDe = "Máy lạnh phòng A.101 kêu to",
            MoTa = "Phiếu thuộc đúng phòng cư dân A",
            UuTien = "Cao",
            TrangThai = "Đang xử lý",
            ThoiDiemTao = DateTime.UtcNow
        };
        db.PhieuSuCos.AddRange(otherRoomTicket, ownRoomTicket);
        await db.SaveChangesAsync();

        var sec = _env.NewService(db);
        var resAPrincipal = BuildPrincipal(_env.ResidentA, "CuDan", "Res A", "A.101");
        var resACtx = await sec.ResolveUserContextAsync(resAPrincipal);
        Assert.NotNull(resACtx);

        // 2a. GetIncidentsAsync chỉ trả phiếu thuộc phòng A.101, TUYỆT ĐỐI KHÔNG trả SC-202612-03 (P.306)
        var listRes = await sec.GetIncidentsAsync(resACtx!, null, null);
        Assert.True(listRes.Success);
        Assert.Contains(listRes.Data!, i => i.TicketCode == "SC-202612-04");
        Assert.DoesNotContain(listRes.Data!, i => i.TicketCode == "SC-202612-03");

        // 2b. GetIncidentDetailAsync trả 403 Forbidden cho SC-202612-03
        var detailRes = await sec.GetIncidentDetailAsync(resACtx!, otherRoomTicket.MaPhieuSuCo, null);
        Assert.False(detailRes.Success);
        Assert.Equal(403, detailRes.HttpStatus);

        // 2c. IncidentConversationApiController trả 403 Forbidden cho xem & gửi bình luận phiếu phòng khác
        var convCtrl = WithUser(new IncidentConversationApiController(db, sec), resAPrincipal);
        var getCommentsOther = Assert.IsType<ObjectResult>(await convCtrl.GetComments(otherRoomTicket.MaPhieuSuCo, CancellationToken.None));
        Assert.Equal(403, getCommentsOther.StatusCode);

        var postCommentOther = Assert.IsType<ObjectResult>(await convCtrl.AddComment(
            otherRoomTicket.MaPhieuSuCo,
            new AddIncidentCommentRequest { Content = "Thử gửi bình luận chéo phòng" },
            CancellationToken.None));
        Assert.Equal(403, postCommentOther.StatusCode);

        var postByCodeOther = Assert.IsType<ObjectResult>(await convCtrl.AddCommentByCode(
            "SC-202612-03",
            new AddIncidentCommentRequest { Content = "Thử gửi theo mã phiếu phòng khác" },
            CancellationToken.None));
        Assert.Equal(403, postByCodeOther.StatusCode);

        // Phiếu không tồn tại thật vẫn trả 404
        Assert.IsType<NotFoundObjectResult>(await convCtrl.GetComments(999999, CancellationToken.None));

        // 2d. GET /api/suco và GET /api/sync/snapshot cũng lọc cứng theo MaPhong
        var suCoCtrl = WithUser(new SuCoApiController(db), resAPrincipal);
        var suCoRes = Assert.IsType<OkObjectResult>(await suCoCtrl.LayDanhSachSuCo());
        var suCoCodes = JsonSerializer.SerializeToElement(suCoRes.Value)
            .GetProperty("data")
            .EnumerateArray()
            .Select(x => x.GetProperty("ticketCode").GetString()!)
            .ToList();
        Assert.Contains("SC-202612-04", suCoCodes);
        Assert.DoesNotContain("SC-202612-03", suCoCodes);

        var syncCtrl = WithUser(
            new SyncApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<SyncApiController>.Instance),
            resAPrincipal);
        var snapRes = Assert.IsType<OkObjectResult>(await syncCtrl.GetRealtimeSnapshot());
        var snapTicketCodes = ToJson(snapRes.Value)
            .GetProperty("suCos")
            .EnumerateArray()
            .Select(x => x.GetProperty("soPhieuSuCo").GetString()!)
            .ToList();
        Assert.Contains("SC-202612-04", snapTicketCodes);
        Assert.DoesNotContain("SC-202612-03", snapTicketCodes);
    }

    // =========================================================================
    // 3. P0 ANTI-DUPLICATION: Co-living P.305 invoices + Split-Bill 2 members & unpaid %
    // =========================================================================
    [Fact]
    public async Task CoLivingP305_InvoicesNeverDuplicate_AndSplitBillShowsBothRoommatesAndUnpaidStatus()
    {
        using var db = _env.NewDb();
        var rResident = await db.VaiTros.FirstAsync(v => v.TenVaiTro == "CuDan");
        var lp = await db.LoaiPhongs.FirstAsync();
        var now = DateTime.UtcNow;

        // Tạo phòng P.305 ở ghép với 2 thành viên: Hồ Ngọc Bảo & Nguyễn Dương Bảo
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
        var userBao1 = new NguoiDung
        {
            TenDangNhap = "2380600133",
            HoTen = "Hồ Ngọc Bảo",
            MaBamMatKhau = "x",
            MaVaiTro = rResident.MaVaiTro,
            DangHoatDong = true,
            ThoiDiemTao = now
        };
        var userBao2 = new NguoiDung
        {
            TenDangNhap = "nguyenduongbao",
            HoTen = "Nguyễn Dương Bảo",
            MaBamMatKhau = "x",
            MaVaiTro = rResident.MaVaiTro,
            DangHoatDong = true,
            ThoiDiemTao = now
        };
        db.Phongs.Add(roomP305);
        db.NguoiDungs.AddRange(userBao1, userBao2);
        await db.SaveChangesAsync();

        var cdBao1 = new CuDan { MaNguoiDung = userBao1.MaNguoiDung, SoCanCuoc = "079203000133" };
        var cdBao2 = new CuDan { MaNguoiDung = userBao2.MaNguoiDung, SoCanCuoc = "079203000244" };
        db.CuDans.AddRange(cdBao1, cdBao2);
        await db.SaveChangesAsync();

        var contractP305 = new HopDong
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
        db.HopDongs.Add(contractP305);
        await db.SaveChangesAsync();

        db.CuDanHopDongs.AddRange(
            new CuDanHopDong { MaHopDong = contractP305.MaHopDong, MaCuDan = cdBao1.MaCuDan, LaDaiDien = true },
            new CuDanHopDong { MaHopDong = contractP305.MaHopDong, MaCuDan = cdBao2.MaCuDan, LaDaiDien = false });

        var invDec = new HoaDon
        {
            SoHoaDon = "HD-202612-P305",
            MaHopDong = contractP305.MaHopDong,
            KyTinhTien = new DateOnly(2026, 12, 1),
            NgayPhatHanh = new DateOnly(2026, 12, 1),
            NgayDenHan = new DateOnly(2026, 12, 15),
            TongTien = 4_159_000m,
            TrangThai = "Chưa thanh toán",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = now
        };
        var invNov = new HoaDon
        {
            SoHoaDon = "HD-202611-P305",
            MaHopDong = contractP305.MaHopDong,
            KyTinhTien = new DateOnly(2026, 11, 1),
            NgayPhatHanh = new DateOnly(2026, 11, 1),
            NgayDenHan = new DateOnly(2026, 11, 10),
            TongTien = 4_100_000m,
            TrangThai = "Đã thanh toán",
            NguoiTao = _env.AdminId,
            ThoiDiemTao = now
        };
        db.HoaDons.AddRange(invDec, invNov);
        await db.SaveChangesAsync();

        db.ChiTietHoaDons.AddRange(
            new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "TienPhong", MoTa = "Tiền thuê phòng P.305 kỳ 12/2026", SoLuong = 1, DonGia = 3_500_000m, ThanhTien = 3_500_000m },
            new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Dien", MoTa = "Tiền điện (120 kWh)", SoLuong = 120, DonGia = 2116.67m, ThanhTien = 254_000m },
            new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "Nuoc", MoTa = "Tiền nước (8 m³)", SoLuong = 8, DonGia = 13125m, ThanhTien = 105_000m },
            new ChiTietHoaDon { MaHoaDon = invDec.MaHoaDon, LoaiKhoanThu = "DichVu", MoTa = "Phí dịch vụ cố định", SoLuong = 1, DonGia = 300_000m, ThanhTien = 300_000m });

        // Seed 1 bản ghi RoomSplitBill lỗi cũ (chỉ 1 thành viên + isPaid=true + sai tổng 8.318.000 đ)
        db.RoomSplitBills.Add(new RoomSplitBill
        {
            RoomCode = "P.305",
            BillingPeriod = "2026-10",
            InvoiceCode = "HD-OLD-P305",
            SplitMethod = "equal",
            TotalAmount = 8_318_000m,
            FixedCost = 7_600_000m,
            UtilityCost = 718_000m,
            MembersJson = "[{\"name\":\"Hồ Ngọc Bảo\",\"mssv\":\"2380600133\",\"code\":\"BAO1\",\"isPaid\":true,\"stayDays\":30,\"customRatio\":1.0}]",
            UpdatedByUserId = userBao1.MaNguoiDung,
            UpdatedAt = now.AddDays(-5)
        });
        await db.SaveChangesAsync();

        var bao1Principal = BuildPrincipal(userBao1.MaNguoiDung, "CuDan", "Hồ Ngọc Bảo", "P.305");
        var bao2Principal = BuildPrincipal(userBao2.MaNguoiDung, "CuDan", "Nguyễn Dương Bảo", "P.305");

        // 3a. GET /api/hoadon KHÔNG nhân đôi hóa đơn và KHÔNG nhân đôi ChiTietHoaDon
        var hdCtrl = WithUser(
            new HoaDonApiController(db, new InvoiceCalculationService(), NullLogger<HoaDonApiController>.Instance),
            bao1Principal,
            host: "smartstay-admin.onrender.com");
        var invRes = Assert.IsType<OkObjectResult>(await hdCtrl.LayDanhSachHoaDon());
        var invRoot = JsonSerializer.SerializeToElement(invRes.Value);
        var invArr = invRoot.GetProperty("invoices").EnumerateArray().ToList();

        Assert.Equal(2, invArr.Count); // Đúng 1 hóa đơn T12 + 1 hóa đơn T11 (không nhân đôi thành 4)
        var decJson = invArr.Single(x => x.GetProperty("invoiceCode").GetString() == "HD-202612-P305");
        Assert.Equal(3_500_000m, decJson.GetProperty("roomPrice").GetDecimal());
        Assert.Equal(300_000m, decJson.GetProperty("servicePrice").GetDecimal());
        Assert.Equal(254_000m, decJson.GetProperty("electricPrice").GetDecimal());
        Assert.Equal(105_000m, decJson.GetProperty("waterPrice").GetDecimal());
        Assert.Equal(4_159_000m, decJson.GetProperty("totalAmount").GetDecimal());
        Assert.Equal(4, decJson.GetProperty("items").GetArrayLength()); // Đúng 4 dòng, không nhân thành 8

        // 3b. Thành viên ở ghép thứ 2 (Nguyễn Dương Bảo) cũng được phép gửi biên lai hóa đơn P.305
        var hdCtrlBao2 = WithUser(
            new HoaDonApiController(db, new InvoiceCalculationService(), NullLogger<HoaDonApiController>.Instance),
            bao2Principal);
        var payRes = await hdCtrlBao2.XacNhanThanhToan(invDec.MaHoaDon, new XacNhanThanhToanDto
        {
            SoTien = 2_079_500m,
            PhuongThucThanhToan = "VietQR",
            MaGiaoDich = "FT-TEST-P305-BAO2"
        });
        Assert.IsType<OkObjectResult>(payRes);

        // Khôi phục lại trạng thái chưa thanh toán để kiểm tra SplitBill 0% đã thu
        var reloadDec = await db.HoaDons.FirstAsync(h => h.MaHoaDon == invDec.MaHoaDon);
        reloadDec.TrangThai = "Chưa thanh toán";
        db.ThanhToans.RemoveRange(await db.ThanhToans.Where(t => t.MaHoaDon == invDec.MaHoaDon).ToListAsync());
        await db.SaveChangesAsync();

        // 3c. GET /api/split-bills/current đồng bộ đủ 2 thành viên P.305, tổng đúng 4.159.000 đ, và paidPercent = 0%
        var sec = _env.NewService(db);
        var splitCtrl = WithUser(new PersistenceFeatureApiController(db, sec), bao1Principal);
        var splitRes = Assert.IsType<OkObjectResult>(await splitCtrl.GetCurrentSplitBill("P.305", "2026-12", CancellationToken.None));
        var splitData = ToJson(splitRes.Value).GetProperty("data");

        Assert.Equal("HD-202612-P305", splitData.GetProperty("invoiceCode").GetString());
        Assert.Equal(4_159_000m, splitData.GetProperty("totalAmount").GetDecimal());
        Assert.Equal(3_800_000m, splitData.GetProperty("fixedCost").GetDecimal());
        Assert.Equal(359_000m, splitData.GetProperty("utilityCost").GetDecimal());
        Assert.Equal(0.0, splitData.GetProperty("paidPercent").GetDouble());
        Assert.Equal(2, splitData.GetProperty("memberCount").GetInt32());

        var members = splitData.GetProperty("members").EnumerateArray().ToList();
        Assert.Equal(2, members.Count);
        Assert.Contains(members, m => m.GetProperty("name").GetString() == "Hồ Ngọc Bảo" && !m.GetProperty("isPaid").GetBoolean());
        Assert.Contains(members, m => m.GetProperty("name").GetString() == "Nguyễn Dương Bảo" && !m.GetProperty("isPaid").GetBoolean());

        // 3d. DashboardSummaryService không nhân đôi công nợ P.305
        var dashSvc = new DashboardSummaryService(db, NullLogger<DashboardSummaryService>.Instance);
        var summary = await dashSvc.GetSummaryAsync("A");
        Assert.Equal(1, summary.UncollectedInvoices);
        Assert.Equal(4_159_000m, summary.UncollectedAmount);
    }

    // =========================================================================
    // 4. AI Copilot Fallback RAG: @P.999 không tồn tại báo rõ thay vì trả tổng quan
    // =========================================================================
    [Fact]
    public async Task AiCopilot_MentioningNonExistentRoomP999_ExplicitlyReportsRoomNotFound()
    {
        using var db = _env.NewDb();
        var sec = _env.NewService(db);
        var dash = new DashboardSummaryService(db, NullLogger<DashboardSummaryService>.Instance);
        var ai = new AiCopilotService(db, sec, dash, new ConfigurationBuilder().Build(), NullLogger<AiCopilotService>.Instance);

        var res = await ai.ChatAsync(TestEnv.Principal(_env.AdminId), new AiCopilotChatRequestDto
        {
            TinNhan = "Kiểm tra hóa đơn và sự cố của @P.999",
            PageContext = new AiPageContextDto
            {
                Route = "/Home/Index",
                PageTitle = "Tổng quan vận hành",
                Mentions = new List<string> { "@P.999" }
            }
        });

        Assert.NotNull(res);
        Assert.Contains("Không tìm thấy phòng", res!.TraLoi, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("P.999", res.TraLoi, StringComparison.OrdinalIgnoreCase);
    }

    // =========================================================================
    // 5. VietQR Image Proxy: SSRF allowlist & CORS + cache
    // =========================================================================
    [Theory]
    [InlineData("http://img.vietqr.io/image/970422-123-compact2.png")]
    [InlineData("https://127.0.0.1/image/970422-123-compact2.png")]
    [InlineData("https://169.254.169.254/latest/meta-data/")]
    [InlineData("https://img.vietqr.io.evil.com/image/test.png")]
    [InlineData("https://img.vietqr.io@evil.com/image/test.png")]
    [InlineData("https://img.vietqr.io/not-image/test.png")]
    [InlineData("https://img.vietqr.io/image/../secret.png")]
    public async Task VietQrProxy_BlocksDisallowedOrSsrfUrls(string badUrl)
    {
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var ctrl = new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance);
        ctrl.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        var res = await ctrl.GetImage(url: badUrl);
        var bad = Assert.IsType<BadRequestObjectResult>(res);
        Assert.Equal("SSRF_BLOCKED", JsonSerializer.SerializeToElement(bad.Value).GetProperty("errorCode").GetString());
    }

    [Fact]
    public async Task VietQrProxy_AllowsImgVietQrIo_SetsCorsHeaders_AndCachesResult()
    {
        var upstreamCalls = 0;
        var pngBytes = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
        var fakeHttp = new HttpClient(new StubHandler(_ =>
        {
            upstreamCalls++;
            var resp = new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(pngBytes) };
            resp.Content.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            return resp;
        }));

        using var cache = new MemoryCache(new MemoryCacheOptions());
        var ctrl = new VietQrProxyApiController(cache, NullLogger<VietQrProxyApiController>.Instance, fakeHttp);
        ctrl.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        var validUrl = "https://img.vietqr.io/image/970422-0909123456-compact2.png?amount=4159000";
        var first = Assert.IsType<FileContentResult>(await ctrl.GetImage(url: validUrl));
        Assert.Equal("image/png", first.ContentType);
        Assert.Equal(pngBytes, first.FileContents);
        Assert.Equal("*", ctrl.Response.Headers["Access-Control-Allow-Origin"].ToString());
        Assert.Equal("cross-origin", ctrl.Response.Headers["Cross-Origin-Resource-Policy"].ToString());

        // Lần gọi thứ 2 lấy từ IMemoryCache -> không gọi upstream thêm lần nữa
        var second = Assert.IsType<FileContentResult>(await ctrl.GetImage(url: validUrl));
        Assert.Equal(pngBytes, second.FileContents);
        Assert.Equal(1, upstreamCalls);
    }

    // =========================================================================
    // 6. Endpoints /api/phong, Kanban Category, Room Sync, Booking CHUA_CO_PHONG, Chat Storage
    // =========================================================================
    [Fact]
    public async Task PhongApi_KanbanCategory_RoomSync_BookingNormalization_AndChatUploadOnlySupabase()
    {
        using var db = _env.NewDb();
        db.DanhMucSuCos.AddRange(
            new DanhMucSuCo { TenDanhMuc = "Máy lạnh" },
            new DanhMucSuCo { TenDanhMuc = "Nước" },
            new DanhMucSuCo { TenDanhMuc = "Nội thất" });
        await db.SaveChangesAsync();

        var adminPrincipal = BuildPrincipal(_env.AdminId, "Admin", "Admin");
        var prospectPrincipal = BuildPrincipal(_env.GuestProspect, "CuDan", "Khách Mới", "CHUA_CO_PHONG");

        // 6a. GET /api/phong trả 200 và lọc tòa nhà A/B chính xác
        var phongCtrl = WithUser(new PhongApiController(db), adminPrincipal);
        var roomsA = Assert.IsType<OkObjectResult>(await phongCtrl.LayDanhSachPhong(building: "A"));
        var itemsA = JsonSerializer.SerializeToElement(roomsA.Value).GetProperty("items").EnumerateArray().ToList();
        Assert.Single(itemsA);
        Assert.Equal("A.101", itemsA[0].GetProperty("roomCode").GetString());

        // 6b. Kanban DanhMucSuCo mapping: "Đường ống nước & Vòi sen" -> "Nước" (KHÔNG rơi về "Máy lạnh")
        var cats = await db.DanhMucSuCos.AsNoTracking().OrderBy(c => c.MaDanhMuc).ToListAsync();
        var matchedCat = SyncApiController.MatchIncidentCategory(cats, "Đường ống nước & Vòi sen", "Rò nước vòi sen", "[TEST] Rò nước");
        Assert.NotNull(matchedCat);
        Assert.Equal("Nước", matchedCat!.TenDanhMuc);

        // 6c. Cập nhật phòng P.BB9 qua RoomDiscoveryApiController lưu đè TrangThai & GiaThue vào bảng Phong & Sync snapshot
        var discoveryAdmin = WithUser(
            new RoomDiscoveryApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<RoomDiscoveryApiController>.Instance),
            adminPrincipal);
        var saveRoom = await discoveryAdmin.CapNhatPhongVaMedia(new UpdateRoomDiscoveryDto
        {
            KyHieuPhong = "P.BB9",
            SoTang = 3,
            DienTich = 25,
            SucChua = 2,
            GiaThue = 3_900_000m,
            TrangThai = "Bảo trì"
        });
        Assert.IsType<OkObjectResult>(saveRoom);
        var dbPbb9 = await db.Phongs.AsNoTracking().FirstOrDefaultAsync(p => p.KyHieuPhong == "P.BB9");
        Assert.NotNull(dbPbb9);
        Assert.Equal("Bảo trì", dbPbb9!.TrangThai);
        Assert.Equal(3_900_000m, dbPbb9.GiaThue);

        var syncCtrl = WithUser(
            new SyncApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<SyncApiController>.Instance),
            adminPrincipal);
        var snap = Assert.IsType<OkObjectResult>(await syncCtrl.GetRealtimeSnapshot());
        var snapRooms = ToJson(snap.Value).GetProperty("phongs").EnumerateArray().ToList();
        var snapPbb9 = snapRooms.Single(r => r.GetProperty("kyHieuPhong").GetString() == "P.BB9");
        Assert.Equal("Bảo trì", snapPbb9.GetProperty("trangThai").GetString());
        Assert.Equal(3_900_000m, snapPbb9.GetProperty("giaThue").GetDecimal());

        // 6d. Đặt phòng cho CHUA_CO_PHONG: chuẩn hóa B.501 (không thành P.B.501) và bắt buộc loaiYeuCau = 'ThueMoi'
        var discoveryProspect = WithUser(
            new RoomDiscoveryApiController(db, _env.Hub, new ConfigurationBuilder().Build(), NullLogger<RoomDiscoveryApiController>.Instance),
            prospectPrincipal);
        var bookingRes = Assert.IsType<OkObjectResult>(await discoveryProspect.TaoPhieuDangKyPhong(new CreateRoomRegistrationDto
        {
            KyHieuPhong = "B.501",
            PhongHienTai = "CHUA_CO_PHONG",
            LoaiYeuCau = "ChuyenPhong",
            HoTen = "[TEST] Khách Mới",
            SoDienThoai = "0988777666",
            NgayDuKienVaoO = "2026-12-25"
        }));
        var bookingItem = ToJson(bookingRes.Value).GetProperty("item");
        Assert.Equal("B.501", bookingItem.GetProperty("kyHieuPhong").GetString());
        Assert.Equal("ThueMoi", bookingItem.GetProperty("loaiYeuCau").GetString());
        Assert.Equal(JsonValueKind.Null, bookingItem.GetProperty("phongHienTai").ValueKind);
        Assert.Equal("B.501", RoomDiscoveryApiController.NormalizeRoomCode("P.B.501"));

        // 6e. Chat image upload: chỉ lưu lên Supabase bucket chat-media, KHÔNG fallback đĩa cục bộ /uploads/
        var pngHeader = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D };
        var okStorageHttp = new HttpClient(new StubHandler(req =>
        {
            Assert.Contains("/storage/v1/object/chat-media/", req.RequestUri!.AbsoluteUri);
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent("{\"Key\":\"chat-media/ok.png\"}") };
        }));
        var chatCfg = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Supabase:Url"] = "https://example.supabase.co",
                ["Supabase:ServiceRoleKey"] = "test-service-role-key"
            })
            .Build();
        var chatOkCtrl = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), chatCfg, NullLogger<SocialChatApiController>.Instance, null, okStorageHttp),
            BuildPrincipal(_env.ResidentA, "CuDan", "Res A", "A.101"));
        var imgReq = new UploadChatImageRequest
        {
            Base64Data = Convert.ToBase64String(pngHeader),
            ContentType = "image/png"
        };
        var upOk = Assert.IsType<OkObjectResult>(await chatOkCtrl.UploadChatImage(imgReq, CancellationToken.None));
        var upOkJson = JsonSerializer.SerializeToElement(upOk.Value);
        Assert.Equal("chat-media", upOkJson.GetProperty("bucket").GetString());
        Assert.StartsWith("https://example.supabase.co/storage/v1/object/public/chat-media/", upOkJson.GetProperty("publicUrl").GetString());

        var failStorageHttp = new HttpClient(new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.Forbidden)
        {
            Content = new StringContent("{\"error\":\"RLS denied\"}")
        }));
        var chatFailCtrl = WithUser(
            new SocialChatApiController(db, new SpamPenaltyService(db), chatCfg, NullLogger<SocialChatApiController>.Instance, null, failStorageHttp),
            BuildPrincipal(_env.ResidentA, "CuDan", "Res A", "A.101"));
        var upFail = Assert.IsType<ObjectResult>(await chatFailCtrl.UploadChatImage(imgReq, CancellationToken.None));
        Assert.Equal(503, upFail.StatusCode);
    }

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(responder(request));
    }
}
