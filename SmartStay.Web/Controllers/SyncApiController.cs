using System.Collections.Concurrent;
using System.Data;
using System.Net.Http.Headers;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

/// <summary>
/// Cổng đồng bộ dữ liệu liên thông thời gian thực (Realtime Sync) giữa Web Admin, Web App và Android App
/// </summary>
[Authorize]
[ApiController]
[Route("api/sync")]
public class SyncApiController : ControllerBase
{
    public const long MaxMediaUploadBytes = 20_971_520; // 20 MB
    private readonly SmartStayDbContext _db;
    private readonly IHubContext<SmartStayHub> _hubContext;
    private readonly ILogger<SyncApiController> _logger;

    // Bộ đệm đồng bộ tức thì (In-Memory Realtime State) kết hợp Database Supabase
    private static readonly ConcurrentDictionary<string, SyncRoomItem> _liveRooms = new(StringComparer.OrdinalIgnoreCase);
    private static readonly ConcurrentDictionary<string, SyncTicketItem> _liveTickets = new(StringComparer.OrdinalIgnoreCase);
    private static readonly ConcurrentQueue<SyncNoticeItem> _liveNotices = new();
    private static SyncResidentMeterState _latestResidentMeter = new();
    private static readonly ConcurrentQueue<SyncResidentMeterLogItem> _residentMeterLogs = new();
    private static readonly ConcurrentDictionary<string, SyncMarketItem> _liveMarketItems = InitDefaultMarketItems();
    private static readonly ConcurrentQueue<SyncCallLogItem> _liveCallLogs = new();
    private static readonly HttpClient _storageHttp = new() { Timeout = TimeSpan.FromSeconds(45) };
    private readonly IConfiguration _config;

    private static string? NormalizePlayableVideoUrl(string? rawUrl)
    {
        if (string.IsNullOrWhiteSpace(rawUrl)) return null;
        var trimmed = rawUrl.Trim();
        if (trimmed.StartsWith("demo://", StringComparison.OrdinalIgnoreCase) ||
            trimmed.Contains("interactive-examples.mdn.mozilla.net/media/cc0-videos/flower", StringComparison.OrdinalIgnoreCase) ||
            trimmed.Contains("w3schools.com/html/mov_bbb.mp4", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }
        return trimmed;
    }

    private static void AddDbParam(IDbCommand cmd, string name, object? value)
    {
        var p = cmd.CreateParameter();
        p.ParameterName = name;
        p.Value = value ?? DBNull.Value;
        cmd.Parameters.Add(p);
    }

    private static ConcurrentDictionary<string, SyncMarketItem> InitDefaultMarketItems()
    {
        var dict = new ConcurrentDictionary<string, SyncMarketItem>(StringComparer.OrdinalIgnoreCase);
        dict["MKT-001"] = new SyncMarketItem
        {
            MaTin = "MKT-001",
            TieuDe = "Quạt đứng Senko 3 tốc độ gió có hẹn giờ",
            DanhMuc = "electronics",
            GiaBan = 120000,
            GiaGoc = 350000,
            KyHieuPhong = "P.305",
            NguoiBan = "Hồ Ngọc Bảo (P.305)",
            TinhTrang = "Còn rất mới 95%",
            MoTa = "Dùng được 4 tháng, chạy êm ru, có remote điều khiển. Pass lại do phòng đã có máy lạnh.",
            HinhAnhUrl = "https://images.unsplash.com/photo-1585338107529-13afc5f02586?auto=format&fit=crop&w=600&q=80",
            VideoUrl = null,
            SoSaoTrungBinh = 4.9,
            SoLuotDanhGia = 2,
            TaoLuc = DateTime.UtcNow.AddHours(-6),
            DanhGias = new List<SyncMarketReviewItem>
            {
                new() { NguoiDanhGia = "Trần Minh Quân", KyHieuPhong = "P.302", SoSao = 5, BinhLuan = "Quạt chạy cực êm, chủ phòng giao đồ đúng hẹn ngay sảnh!", ThoiGian = "Hôm qua 19:20" },
                new() { NguoiDanhGia = "Lê Thảo Vy", KyHieuPhong = "P.204", SoSao = 5, BinhLuan = "Video quay test gió rất thật, ngoại hình còn mới tinh 95%.", ThoiGian = "Hôm nay 08:45" }
            }
        };
        dict["MKT-002"] = new SyncMarketItem
        {
            MaTin = "MKT-002",
            TieuDe = "Combo 5 cuốn giáo trình Cấu trúc dữ liệu & Giải thuật",
            DanhMuc = "free",
            GiaBan = 0,
            GiaGoc = 0,
            KyHieuPhong = "P.201",
            NguoiBan = "Nguyễn Dương Bảo (P.201)",
            TinhTrang = "TẶNG MIỄN PHÍ 0Đ",
            MoTa = "Mình đã học xong môn, tặng lại cho các bạn khóa dưới cần ôn thi cuối kỳ.",
            HinhAnhUrl = "https://images.unsplash.com/photo-1497633762265-9d179a990aa6?auto=format&fit=crop&w=600&q=80",
            VideoUrl = null,
            SoSaoTrungBinh = 5.0,
            SoLuotDanhGia = 1,
            TaoLuc = DateTime.UtcNow.AddHours(-4),
            DanhGias = new List<SyncMarketReviewItem>
            {
                new() { NguoiDanhGia = "Phạm Anh Khoa", KyHieuPhong = "P.105", SoSao = 5, BinhLuan = "Sách sạch đẹp như mới, cảm ơn bạn P.201 rất nhiệt tình!", ThoiGian = "Hôm nay 10:15" }
            }
        };
        dict["MKT-003"] = new SyncMarketItem
        {
            MaTin = "MKT-003",
            TieuDe = "Ấm đun nước siêu tốc Sunhouse Inox 1.8L",
            DanhMuc = "electronics",
            GiaBan = 70000,
            GiaGoc = 180000,
            KyHieuPhong = "P.401",
            NguoiBan = "Trần Hoàng Gia Bảo (P.401)",
            TinhTrang = "Inox 304",
            MoTa = "Đun sôi siêu nhanh trong 3 phút, tự ngắt điện an toàn khi sôi, còn nguyên hộp.",
            HinhAnhUrl = "https://images.unsplash.com/photo-1544816155-12df9643f363?auto=format&fit=crop&w=600&q=80",
            VideoUrl = null,
            SoSaoTrungBinh = 4.8,
            SoLuotDanhGia = 1,
            TaoLuc = DateTime.UtcNow.AddHours(-2),
            DanhGias = new List<SyncMarketReviewItem>
            {
                new() { NguoiDanhGia = "Hoàng Gia Huy", KyHieuPhong = "P.403", SoSao = 5, BinhLuan = "Đã kiểm tra đun thử, sôi rất nhanh và sạch sẽ.", ThoiGian = "Hôm nay 13:05" }
            }
        };
        return dict;
    }

    public SyncApiController(
        SmartStayDbContext db,
        IHubContext<SmartStayHub> hubContext,
        IConfiguration config,
        ILogger<SyncApiController> logger)
    {
        _db = db;
        _hubContext = hubContext;
        _config = config;
        _logger = logger;
    }

    public static void UpsertLiveRoomCache(
        string kyHieuPhong,
        string trangThai,
        decimal giaThue,
        int soTang = 3,
        decimal? dienTich = null,
        int sucChua = 2,
        int maPhong = 0)
    {
        if (string.IsNullOrWhiteSpace(kyHieuPhong)) return;
        var code = kyHieuPhong.Trim();
        _liveRooms.AddOrUpdate(
            code,
            _ => new SyncRoomItem
            {
                MaPhong = maPhong > 0 ? maPhong : (int.TryParse(new string(code.Where(char.IsDigit).ToArray()), out var num) ? num : 0),
                KyHieuPhong = code,
                SoTang = soTang > 0 ? soTang : 3,
                TrangThai = string.IsNullOrWhiteSpace(trangThai) ? "Trống" : trangThai.Trim(),
                GiaThue = giaThue > 0 ? giaThue : 3500000m,
                DienTich = dienTich ?? 25m,
                SucChua = sucChua > 0 ? sucChua : 2
            },
            (_, cur) =>
            {
                if (maPhong > 0) cur.MaPhong = maPhong;
                if (!string.IsNullOrWhiteSpace(trangThai)) cur.TrangThai = trangThai.Trim();
                if (giaThue > 0) cur.GiaThue = giaThue;
                if (soTang > 0) cur.SoTang = soTang;
                if (dienTich.HasValue && dienTich.Value > 0) cur.DienTich = dienTich.Value;
                if (sucChua > 0) cur.SucChua = sucChua;
                return cur;
            });
    }

    private static string NormalizeSearchText(string? input)
    {
        if (string.IsNullOrWhiteSpace(input)) return string.Empty;
        var decomposed = input.Trim().ToLowerInvariant().Normalize(System.Text.NormalizationForm.FormD);
        var sb = new System.Text.StringBuilder(decomposed.Length);
        foreach (var ch in decomposed)
        {
            if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(ch) != System.Globalization.UnicodeCategory.NonSpacingMark)
            {
                sb.Append(ch == 'đ' ? 'd' : ch);
            }
        }
        return sb.ToString();
    }

    public static DanhMucSuCo? MatchIncidentCategory(
        IReadOnlyList<DanhMucSuCo> categories,
        string? danhMuc,
        string? moTa,
        string? tieuDe)
    {
        if (categories == null || categories.Count == 0) return null;

        var rawCandidates = new[] { danhMuc, moTa, tieuDe }
            .Where(s => !string.IsNullOrWhiteSpace(s))
            .Select(NormalizeSearchText)
            .ToList();

        // 1. Khớp trực tiếp theo tên danh mục trong DB (ưu tiên trường danhMuc trước)
        foreach (var candidate in rawCandidates)
        {
            var direct = categories.FirstOrDefault(c =>
            {
                var normName = NormalizeSearchText(c.TenDanhMuc);
                return !string.IsNullOrWhiteSpace(normName)
                    && (candidate.Contains(normName, StringComparison.Ordinal)
                        || normName.Contains(candidate, StringComparison.Ordinal));
            });
            if (direct != null) return direct;
        }

        // 2. Khớp theo bộ từ khóa chuyên ngành (chặn lỗi chọn "Đường ống nước & Vòi sen" nhưng rơi về "Máy lạnh")
        var combined = string.Join(" ", rawCandidates);
        if (!string.IsNullOrWhiteSpace(combined))
        {
            var keywordGroups = new (string[] InputKeywords, string[] CategoryKeywords)[]
            {
                (
                    new[] { "nuoc", "voi sen", "ong nuoc", "duong ong", "ro nuoc", "ro ri", "bon rua", "nha tam", "ve sinh", "toilet", "thoat nuoc", "may nuoc nong", "binh nong lanh" },
                    new[] { "nuoc", "ong", "ve sinh", "cap thoat" }
                ),
                (
                    new[] { "may lanh", "dieu hoa", "dieu hoa khong khi", "dan lanh", "dan nong", "bom gas", "lanh", "ac" },
                    new[] { "may lanh", "dieu hoa", "lam mat" }
                ),
                (
                    new[] { "dien", "o cam", "bong den", "den", "cb", "aptomat", "cau dao", "chap dien", "mat dien" },
                    new[] { "dien", "chieu sang" }
                ),
                (
                    new[] { "khoa", "van tay", "iot", "the tu", "nfc", "wifi", "wi-fi", "internet", "mang" },
                    new[] { "khoa", "iot", "an ninh", "mang", "wifi", "internet" }
                ),
                (
                    new[] { "noi that", "ban le", "tu quan ao", "cua", "giuong", "ban", "ghe", "son", "tuong", "san go" },
                    new[] { "noi that", "co so", "xay dung", "tuong" }
                )
            };

            foreach (var (inputKeys, catKeys) in keywordGroups)
            {
                if (inputKeys.Any(k => combined.Contains(k, StringComparison.Ordinal)))
                {
                    var matched = categories.FirstOrDefault(c =>
                    {
                        var normName = NormalizeSearchText(c.TenDanhMuc);
                        return catKeys.Any(ck => normName.Contains(ck, StringComparison.Ordinal));
                    });
                    if (matched != null) return matched;
                }
            }
        }

        return categories.FirstOrDefault(c => NormalizeSearchText(c.TenDanhMuc).Contains("khac", StringComparison.Ordinal))
               ?? categories[0];
    }

    [HttpGet("snapshot")]
    public async Task<IActionResult> GetRealtimeSnapshot()
    {
        var isAdminOrManager = User.IsInRole("Admin") || User.IsInRole("QuanLy");
        var isStaff = isAdminOrManager || User.IsInRole("KyThuat");
        int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var currentUserId);

        int? residentActiveRoomId = null;
        string? residentActiveRoomCode = null;
        if (!isStaff && currentUserId > 0)
        {
            var activeResidence = await (
                from cd in _db.CuDans.AsNoTracking()
                join ch in _db.CuDanHopDongs.AsNoTracking() on cd.MaCuDan equals ch.MaCuDan
                join hd in _db.HopDongs.AsNoTracking() on ch.MaHopDong equals hd.MaHopDong
                join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                where cd.MaNguoiDung == currentUserId
                      && ch.NgayChuyenRa == null
                      && hd.TrangThai == "Đang hiệu lực"
                orderby hd.MaHopDong descending
                select new { p.MaPhong, p.KyHieuPhong }
            ).FirstOrDefaultAsync();
            if (activeResidence != null)
            {
                residentActiveRoomId = activeResidence.MaPhong;
                residentActiveRoomCode = activeResidence.KyHieuPhong;
            }
        }

        static bool IsPersonalScope(string? scope)
        {
            var s = (scope ?? string.Empty).Trim();
            return s.Equals("CaNhan", StringComparison.OrdinalIgnoreCase)
                   || s.Equals("Cá nhân", StringComparison.OrdinalIgnoreCase)
                   || s.Contains("CaNhan", StringComparison.OrdinalIgnoreCase)
                   || s.Contains("Cá nhân", StringComparison.OrdinalIgnoreCase);
        }

        var roomsResult = new List<SyncRoomItem>();
        var ticketsResult = isStaff
            ? new List<SyncTicketItem>(_liveTickets.Values)
            : (!string.IsNullOrWhiteSpace(residentActiveRoomCode)
                ? _liveTickets.Values
                    .Where(t => string.Equals(t.KyHieuPhong, residentActiveRoomCode, StringComparison.OrdinalIgnoreCase))
                    .ToList()
                : new List<SyncTicketItem>());
        var noticesResult = isAdminOrManager
            ? new List<SyncNoticeItem>(_liveNotices)
            : _liveNotices
                .Where(n => (!n.MaNguoiNhan.HasValue || n.MaNguoiNhan.Value == currentUserId)
                            && (!IsPersonalScope(n.PhamViNhan) || (n.MaNguoiNhan.HasValue && n.MaNguoiNhan.Value == currentUserId)))
                .ToList();
        var marketItems = new Dictionary<string, SyncMarketItem>(_liveMarketItems, StringComparer.OrdinalIgnoreCase);
        var guestPassesResult = new List<object>();
        var splitBillsResult = new List<object>();
        var callLogsResult = new List<SyncCallLogItem>();
        var meterLogsResult = new List<SyncResidentMeterLogItem>(_residentMeterLogs.Reverse().Take(15));
        var latestMeter = _latestResidentMeter;

        try
        {
            var dbPhongs = await _db.Phongs
                .AsNoTracking()
                .OrderBy(p => p.SoTang)
                .ThenBy(p => p.KyHieuPhong)
                .Select(p => new SyncRoomItem
                {
                    MaPhong = p.MaPhong,
                    KyHieuPhong = p.KyHieuPhong,
                    SoTang = p.SoTang,
                    TrangThai = p.TrangThai,
                    GiaThue = isAdminOrManager ? p.GiaThue : 0m,
                    DienTich = p.DienTich,
                    SucChua = p.SucChua
                })
                .ToListAsync();

            // Dữ liệu bảng "Phong" trên Supabase là nguồn sự thật chuẩn (tránh cache _liveRooms cũ ghi đè lại sau F5)
            foreach (var p in dbPhongs)
            {
                roomsResult.Add(p);
            }
            foreach (var liveRoom in _liveRooms.Values)
            {
                if (roomsResult.All(r => !r.KyHieuPhong.Equals(liveRoom.KyHieuPhong, StringComparison.OrdinalIgnoreCase)))
                {
                    roomsResult.Add(isAdminOrManager
                        ? liveRoom
                        : new SyncRoomItem
                        {
                            MaPhong = liveRoom.MaPhong,
                            KyHieuPhong = liveRoom.KyHieuPhong,
                            SoTang = liveRoom.SoTang,
                            TrangThai = liveRoom.TrangThai,
                            GiaThue = 0m,
                            DienTich = liveRoom.DienTich,
                            SucChua = liveRoom.SucChua
                        });
                }
            }

            // Lọc cứng PhieuSuCo cho CuDan theo đúng MaPhong hiện tại (không lộ phiếu phòng khác như P.306/C.306)
            List<SyncTicketItem> dbSuCos;
            if (!isStaff && !residentActiveRoomId.HasValue)
            {
                dbSuCos = new List<SyncTicketItem>();
            }
            else
            {
                var suCoQuery = _db.PhieuSuCos
                    .AsNoTracking()
                    .Include(s => s.MaPhongNavigation)
                    .AsQueryable();

                if (!isStaff && residentActiveRoomId.HasValue)
                {
                    suCoQuery = suCoQuery.Where(s => s.MaPhong == residentActiveRoomId.Value);
                }

                dbSuCos = await suCoQuery
                    .OrderByDescending(s => s.ThoiDiemTao)
                    .Take(25)
                    .Select(s => new SyncTicketItem
                    {
                        MaPhieuSuCo = s.MaPhieuSuCo,
                        SoPhieuSuCo = s.SoPhieuSuCo,
                        KyHieuPhong = s.MaPhongNavigation != null ? s.MaPhongNavigation.KyHieuPhong : string.Empty,
                        TieuDe = s.TieuDe,
                        MoTa = s.MoTa ?? string.Empty,
                        UuTien = s.UuTien,
                        TrangThai = s.TrangThai,
                        ThoiDiemTao = s.ThoiDiemTao,
                        ChiPhiVatTu = s.ChiPhiVatTu ?? 0
                    })
                    .ToListAsync();
            }

            var ticketIds = dbSuCos.Select(x => x.MaPhieuSuCo).ToList();
            if (ticketIds.Count > 0)
            {
                var ticketMedia = await _db.HinhAnhSuCos
                    .AsNoTracking()
                    .Where(m => ticketIds.Contains(m.MaPhieuSuCo))
                    .OrderByDescending(m => m.ThoiDiemTaiLen)
                    .Select(m => new { m.MaPhieuSuCo, m.DuongDanTep, m.LoaiTep })
                    .ToListAsync();
                var mediaLookup = ticketMedia.GroupBy(m => m.MaPhieuSuCo).ToDictionary(g => g.Key, g => g.ToList());
                foreach (var s in dbSuCos)
                {
                    if (mediaLookup.TryGetValue(s.MaPhieuSuCo, out var files))
                    {
                        s.HinhAnhUrl = files.FirstOrDefault(f => string.Equals(f.LoaiTep, "Image", StringComparison.OrdinalIgnoreCase))?.DuongDanTep;
                        s.VideoUrl = NormalizePlayableVideoUrl(files.FirstOrDefault(f => string.Equals(f.LoaiTep, "Video", StringComparison.OrdinalIgnoreCase))?.DuongDanTep);
                    }
                }
            }

            foreach (var s in dbSuCos)
            {
                if (_liveTickets.TryGetValue(s.SoPhieuSuCo, out var overrideTicket))
                {
                    s.TrangThai = overrideTicket.TrangThai;
                }
                if (ticketsResult.All(t => !t.SoPhieuSuCo.Equals(s.SoPhieuSuCo, StringComparison.OrdinalIgnoreCase)))
                {
                    ticketsResult.Add(s);
                }
            }

            // Lọc cứng ThongBao cho CuDan: bản tin CaNhan/MaNguoiNhan CHỈ trả cho đúng currentUserId
            var thongBaoQuery = _db.ThongBaos.AsNoTracking().AsQueryable();
            if (!isAdminOrManager)
            {
                thongBaoQuery = thongBaoQuery.Where(t =>
                    (!t.MaNguoiNhan.HasValue || t.MaNguoiNhan.Value == currentUserId)
                    && (t.PhamViNhan == null
                        || (t.PhamViNhan.ToLower() != "canhan" && t.PhamViNhan.ToLower() != "cá nhân")
                        || (t.MaNguoiNhan.HasValue && t.MaNguoiNhan.Value == currentUserId)));
            }

            var dbThongBaos = await thongBaoQuery
                .OrderByDescending(t => t.ThoiDiemCongBo ?? t.ThoiDiemTao)
                .ThenByDescending(t => t.MaThongBao)
                .Take(15)
                .Select(t => new SyncNoticeItem
                {
                    MaThongBao = t.MaThongBao,
                    TieuDe = t.TieuDe,
                    NoiDung = t.NoiDung,
                    PhamViNhan = t.PhamViNhan,
                    MaNguoiNhan = t.MaNguoiNhan,
                    LaKhanCap = t.TieuDe.Contains("Khẩn") || t.TieuDe.Contains("Quan trọng"),
                    ThoiDiemCongBo = t.ThoiDiemCongBo ?? t.ThoiDiemTao
                })
                .ToListAsync();

            foreach (var n in dbThongBaos)
            {
                if (!isAdminOrManager)
                {
                    if (n.MaNguoiNhan.HasValue && n.MaNguoiNhan.Value != currentUserId) continue;
                    if (IsPersonalScope(n.PhamViNhan) && (!n.MaNguoiNhan.HasValue || n.MaNguoiNhan.Value != currentUserId)) continue;
                }
                if (noticesResult.All(x => x.MaThongBao != n.MaThongBao && !x.TieuDe.Equals(n.TieuDe, StringComparison.OrdinalIgnoreCase)))
                {
                    noticesResult.Add(n);
                }
            }

            // Đọc các bảng lưu trữ bền vững trên Supabase PostgreSQL
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();

                // 1. Chợ đồ cũ
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"SELECT ""MaTin"", ""TieuDe"", ""DanhMuc"", ""GiaBan"", ""GiaGoc"", ""KyHieuPhong"", ""NguoiBan"", ""TinhTrang"", ""MoTa"", ""HinhAnhUrl"", ""VideoUrl"", ""TrangThai"", ""NguoiGiuCho"", ""SoSaoTrungBinh"", ""SoLuotDanhGia"", ""TaoLuc"", ""MaPhong"", ""MaCuDanBan"", ""MaCuDanGiuCho"" FROM ""ChoDoCuTin"" ORDER BY ""TaoLuc"" DESC LIMIT 50";
                    using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        var maTin = r.GetString(0);
                        marketItems[maTin] = new SyncMarketItem
                        {
                            MaTin = maTin,
                            TieuDe = r.GetString(1),
                            DanhMuc = r.GetString(2),
                            GiaBan = r.GetDecimal(3),
                            GiaGoc = r.GetDecimal(4),
                            KyHieuPhong = r.GetString(5),
                            NguoiBan = r.GetString(6),
                            TinhTrang = r.GetString(7),
                            MoTa = r.GetString(8),
                            HinhAnhUrl = r.IsDBNull(9) ? null : r.GetString(9),
                            VideoUrl = r.IsDBNull(10) ? null : NormalizePlayableVideoUrl(r.GetString(10)),
                            TrangThai = r.IsDBNull(11) ? "Đang bán" : r.GetString(11),
                            NguoiGiuCho = r.IsDBNull(12) ? null : r.GetString(12),
                            SoSaoTrungBinh = r.GetDouble(13),
                            SoLuotDanhGia = r.GetInt32(14),
                            TaoLuc = r.GetDateTime(15),
                            MaPhong = r.IsDBNull(16) ? null : r.GetInt32(16),
                            MaCuDanBan = r.IsDBNull(17) ? null : r.GetInt32(17),
                            MaCuDanGiuCho = r.IsDBNull(18) ? null : r.GetInt32(18),
                            DanhGias = new List<SyncMarketReviewItem>()
                        };
                    }
                }

                // 2. Đánh giá Chợ đồ cũ
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"SELECT ""MaTin"", ""NguoiDanhGia"", ""KyHieuPhong"", ""SoSao"", ""BinhLuan"", ""ThoiGian"" FROM ""ChoDoCuDanhGia"" ORDER BY ""TaoLuc"" DESC LIMIT 100";
                    using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        var maTin = r.GetString(0);
                        if (marketItems.TryGetValue(maTin, out var item))
                        {
                            item.DanhGias.Add(new SyncMarketReviewItem
                            {
                                NguoiDanhGia = r.GetString(1),
                                KyHieuPhong = r.GetString(2),
                                SoSao = r.GetInt32(3),
                                BinhLuan = r.GetString(4),
                                ThoiGian = r.GetString(5)
                            });
                        }
                    }
                }

                // 3. Vé khách vãng lai
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"SELECT ""MaVe"", ""KyHieuPhong"", ""TenKhach"", ""SoDienThoai"", ""MaPin"", ""HieuLucDen"", ""TrangThai"", ""TaoLuc"" FROM ""VeKhachVangLai"" ORDER BY ""TaoLuc"" DESC LIMIT 20";
                    using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        guestPassesResult.Add(new
                        {
                            maVe = r.GetString(0),
                            kyHieuPhong = r.GetString(1),
                            tenKhach = r.GetString(2),
                            soDienThoai = r.IsDBNull(3) ? "" : r.GetString(3),
                            maPin = r.GetString(4),
                            hieuLucDen = r.GetString(5),
                            trangThai = r.GetString(6),
                            taoLuc = r.GetDateTime(7)
                        });
                    }
                }

                // 4. Chia tiền phòng ở ghép
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"SELECT ""MaChia"", ""KyHieuPhong"", ""TieuDe"", ""TongTien"", ""SoThanhVien"", ""MoiNguoi"", ""TrangThai"", ""TaoLuc"" FROM ""ChiaTienPhong"" ORDER BY ""TaoLuc"" DESC LIMIT 20";
                    using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        splitBillsResult.Add(new
                        {
                            maChia = r.GetString(0),
                            kyHieuPhong = r.GetString(1),
                            tieuDe = r.GetString(2),
                            tongTien = r.GetDecimal(3),
                            soThanhVien = r.GetInt32(4),
                            moiNguoi = r.GetDecimal(5),
                            trangThai = r.GetString(6),
                            taoLuc = r.GetDateTime(7)
                        });
                    }
                }

                // 5. Sổ tự kiểm tra OCR
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"SELECT ""KyHieuPhong"", ""CheDo"", ""DienKyTruoc"", ""DienMoiChup"", ""NuocKyTruoc"", ""NuocMoiChup"", ""TongTienTamTinh"", ""TomTatTieuThu"", ""NguonCapNhat"", ""TaoLuc"" FROM ""ChiSoTuKiemTra"" ORDER BY ""TaoLuc"" DESC LIMIT 15";
                    using var r = await cmd.ExecuteReaderAsync();
                    var dbLogs = new List<SyncResidentMeterLogItem>();
                    var isFirst = true;
                    while (await r.ReadAsync())
                    {
                        if (isFirst)
                        {
                            isFirst = false;
                            latestMeter = new SyncResidentMeterState
                            {
                                KyHieuPhong = r.GetString(0),
                                CheDo = r.GetString(1),
                                DienKyTruoc = r.GetDouble(2),
                                DienMoiChup = r.GetDouble(3),
                                NuocKyTruoc = r.GetDouble(4),
                                NuocMoiChup = r.GetDouble(5),
                                TongTienTamTinh = r.GetDouble(6),
                                NguonCapNhat = r.IsDBNull(8) ? "Supabase" : r.GetString(8),
                                CapNhatLuc = r.GetDateTime(9)
                            };
                        }
                        if (!r.IsDBNull(7) && !string.IsNullOrWhiteSpace(r.GetString(7)))
                        {
                            dbLogs.Add(new SyncResidentMeterLogItem
                            {
                                ThoiDiem = r.GetDateTime(9).ToLocalTime().ToString("dd/MM HH:mm"),
                                CheDo = r.GetString(1) == "electric" ? "Chỉ tính Điện" : (r.GetString(1) == "water" ? "Chỉ tính Nước" : "Điện + Nước"),
                                TomTatTieuThu = r.GetString(7),
                                TongTienTamTinh = r.GetDouble(6)
                            });
                        }
                    }
                    if (dbLogs.Count > 0) meterLogsResult = dbLogs;
                }

                // 6. Nhật ký cuộc gọi — LỌC CỨNG theo userId từ JWT & loại trừ tuyệt đối social_chat (chống lộ lịch sử người khác)
                callLogsResult = new List<SyncCallLogItem>();
                var currentUidRaw = User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value;
                if (int.TryParse(currentUidRaw, out var currentUid) && currentUid > 0)
                {
                    using var cmd = conn.CreateCommand();
                    cmd.CommandText = @"
                        SELECT ""MaCuocGoi"", ""NguoiGoi"", ""VaiTroNguoiGoi"", ""NguoiNhan"", ""VaiTroNguoiNhan"", ""LoaiCuocGoi"", ""NoiDungTraoDoi"", ""ThoiLuongGiay"", ""TrangThai"", ""ThoiDiem""
                        FROM ""NhatKyCuocGoi""
                        WHERE COALESCE(context_type, 'incident') <> 'social_chat'
                          AND (
                                caller_id = @uid
                             OR ""MaNguoiGoi"" = @uid
                             OR ""MaNguoiNhan"" = @uid
                             OR participant_ids = '[' || @uid::TEXT || ']'
                             OR participant_ids LIKE '[' || @uid::TEXT || ',%'
                             OR participant_ids LIKE '%,' || @uid::TEXT || ',%'
                             OR participant_ids LIKE '%,' || @uid::TEXT || ']'
                          )
                        ORDER BY ""ThoiDiem"" DESC
                        LIMIT 20";
                    AddDbParam(cmd, "@uid", currentUid);
                    using var r = await cmd.ExecuteReaderAsync();
                    var dbCalls = new List<SyncCallLogItem>();
                    while (await r.ReadAsync())
                    {
                        dbCalls.Add(new SyncCallLogItem
                        {
                            MaCuocGoi = r.GetString(0),
                            NguoiGoi = r.GetString(1),
                            VaiTroNguoiGoi = r.GetString(2),
                            NguoiNhan = r.GetString(3),
                            VaiTroNguoiNhan = r.GetString(4),
                            LoaiCuocGoi = r.GetString(5),
                            NoiDungTraoDoi = r.GetString(6),
                            ThoiLuongGiay = r.GetInt32(7),
                            TrangThai = r.GetString(8),
                            ThoiDiem = r.GetDateTime(9)
                        });
                    }
                    callLogsResult = dbCalls;
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to load realtime snapshot from SmartStayDB; serving live memory fallback.");
        }

        return Ok(new
        {
            success = true,
            timestamp = DateTime.UtcNow,
            phongs = roomsResult,
            suCos = ticketsResult.OrderByDescending(t => t.ThoiDiemTao).ToList(),
            thongBaos = noticesResult.OrderByDescending(n => n.ThoiDiemCongBo).ToList(),
            chiSoCuDan = latestMeter,
            soTheoDoiCuDan = meterLogsResult,
            choDoCu = marketItems.Values.OrderByDescending(m => m.TaoLuc).ToList(),
            veKhach = guestPassesResult,
            chiaTiens = splitBillsResult,
            cuocGois = callLogsResult
        });
    }

    [HttpPost("chi-so-cu-dan")]
    public async Task<IActionResult> DongBoChiSoTuKiemTraCuDan([FromBody] SyncResidentMeterDto req)
    {
        _latestResidentMeter = new SyncResidentMeterState
        {
            KyHieuPhong = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? string.Empty : req.KyHieuPhong.Trim(),
            CheDo = string.IsNullOrWhiteSpace(req.CheDo) ? "both" : req.CheDo.Trim(),
            DienKyTruoc = req.DienKyTruoc > 0 ? req.DienKyTruoc : 1420,
            DienMoiChup = req.DienMoiChup > 0 ? req.DienMoiChup : 1540,
            NuocKyTruoc = req.NuocKyTruoc > 0 ? req.NuocKyTruoc : 84,
            NuocMoiChup = req.NuocMoiChup > 0 ? req.NuocMoiChup : 92,
            TongTienTamTinh = req.TongTienTamTinh,
            NguonCapNhat = string.IsNullOrWhiteSpace(req.NguonCapNhat) ? "Android/Web" : req.NguonCapNhat.Trim(),
            CapNhatLuc = DateTime.UtcNow
        };

        if (req.LuuVaoSoCaNhan && !string.IsNullOrWhiteSpace(req.TomTatTieuThu))
        {
            _residentMeterLogs.Enqueue(new SyncResidentMeterLogItem
            {
                ThoiDiem = string.IsNullOrWhiteSpace(req.NhanThoiGian)
                    ? $"Vừa xong ({_latestResidentMeter.NguonCapNhat})"
                    : req.NhanThoiGian.Trim(),
                CheDo = _latestResidentMeter.CheDo == "electric"
                    ? "Chỉ tính Điện"
                    : (_latestResidentMeter.CheDo == "water" ? "Chỉ tính Nước" : "Điện + Nước"),
                TomTatTieuThu = req.TomTatTieuThu.Trim(),
                TongTienTamTinh = req.TongTienTamTinh
            });
        }

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""ChiSoTuKiemTra"" (
                        ""MaPhong"", ""MaCuDan"", ""MaChiSoChinhThuc"",
                        ""KyHieuPhong"", ""CheDo"", ""DienKyTruoc"", ""DienMoiChup"",
                        ""NuocKyTruoc"", ""NuocMoiChup"", ""TongTienTamTinh"",
                        ""TomTatTieuThu"", ""NguonCapNhat"", ""TrangThaiDuyet""
                    ) VALUES (
                        COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p0) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                        (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                        (SELECT cs.""MaChiSo"" FROM ""ChiSoSuDung"" cs ORDER BY cs.""MaChiSo"" DESC LIMIT 1),
                        @p0, @p1, @p2, @p3, @p4, @p5, @p6, @p7, @p8, 'Đã đồng bộ quản lý'
                    )";
                AddDbParam(cmd, "@p0", _latestResidentMeter.KyHieuPhong);
                AddDbParam(cmd, "@p1", _latestResidentMeter.CheDo);
                AddDbParam(cmd, "@p2", _latestResidentMeter.DienKyTruoc);
                AddDbParam(cmd, "@p3", _latestResidentMeter.DienMoiChup);
                AddDbParam(cmd, "@p4", _latestResidentMeter.NuocKyTruoc);
                AddDbParam(cmd, "@p5", _latestResidentMeter.NuocMoiChup);
                AddDbParam(cmd, "@p6", _latestResidentMeter.TongTienTamTinh);
                AddDbParam(cmd, "@p7", req.TomTatTieuThu);
                AddDbParam(cmd, "@p8", _latestResidentMeter.NguonCapNhat);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist ChiSoTuKiemTra for room {RoomCode}.", _latestResidentMeter.KyHieuPhong);
            return StatusCode(500, new { success = false, message = "Không thể lưu chỉ số tự kiểm tra xuống CSDL." });
        }

        return Ok(new
        {
            success = true,
            chiSoCuDan = _latestResidentMeter,
            soTheoDoiCuDan = _residentMeterLogs.Reverse().Take(15).ToList()
        });
    }

    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    [HttpPost("duyet-chi-so-cu-dan")]
    public async Task<IActionResult> DuyetChiSoCuDanSangHoaDon([FromBody] SyncResidentMeterDto req)
    {
        var roomCode = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? _latestResidentMeter.KyHieuPhong : req.KyHieuPhong.Trim();
        var elecOld = req.DienKyTruoc > 0 ? (decimal)req.DienKyTruoc : (decimal)_latestResidentMeter.DienKyTruoc;
        var elecNew = req.DienMoiChup > 0 ? (decimal)req.DienMoiChup : (decimal)_latestResidentMeter.DienMoiChup;
        long? maChiSo = null;

        try
        {
            var room = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == roomCode)
                       ?? await _db.Phongs.FirstOrDefaultAsync();
            var dichVuDien = await _db.DichVus.FirstOrDefaultAsync(d => d.MaDichVu == 1)
                             ?? await _db.DichVus.FirstOrDefaultAsync();
            var user = await _db.NguoiDungs.FirstOrDefaultAsync();

            if (room != null && dichVuDien != null && user != null)
            {
                var kyTinh = new DateOnly(DateTime.UtcNow.Year, DateTime.UtcNow.Month, 1);
                var existingReading = await _db.ChiSoSuDungs.FirstOrDefaultAsync(
                    cs => cs.MaPhong == room.MaPhong && cs.MaDichVu == dichVuDien.MaDichVu && cs.KyTinhTien == kyTinh);

                if (existingReading != null)
                {
                    existingReading.ChiSoTruoc = elecOld;
                    existingReading.ChiSoHienTai = elecNew;
                    await _db.SaveChangesAsync();
                    maChiSo = existingReading.MaChiSo;
                }
                else
                {
                    var fresh = new ChiSoSuDung
                    {
                        MaPhong = room.MaPhong,
                        MaDichVu = dichVuDien.MaDichVu,
                        KyTinhTien = kyTinh,
                        LoaiGhiChiSo = "OCR",
                        ChiSoTruoc = elecOld,
                        ChiSoHienTai = elecNew,
                        NgayGhiChiSo = DateOnly.FromDateTime(DateTime.UtcNow),
                        GhiChu = "Đồng bộ & duyệt từ chỉ số OCR cư dân",
                        NguoiGhiNhan = user.MaNguoiDung
                    };
                    _db.ChiSoSuDungs.Add(fresh);
                    await _db.SaveChangesAsync();
                    maChiSo = fresh.MaChiSo;
                }

                if (_db.Database.IsNpgsql() && maChiSo.HasValue)
                {
                    var conn = _db.Database.GetDbConnection();
                    if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                    using var cmd = conn.CreateCommand();
                    cmd.CommandText = @"UPDATE ""ChiSoTuKiemTra"" SET ""MaChiSoChinhThuc"" = @p0, ""TrangThaiDuyet"" = 'Đã duyệt chính thức' WHERE UPPER(""KyHieuPhong"") = UPPER(@p1)";
                    AddDbParam(cmd, "@p0", maChiSo.Value);
                    AddDbParam(cmd, "@p1", roomCode);
                    await cmd.ExecuteNonQueryAsync();
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to approve resident meter reading for room {RoomCode}.", roomCode);
            return StatusCode(500, new { success = false, message = "Không thể duyệt và lưu chỉ số chính thức xuống CSDL." });
        }

        return Ok(new
        {
            success = true,
            kyHieuPhong = roomCode,
            maChiSoChinhThuc = maChiSo,
            trangThaiDuyet = "Đã duyệt chính thức"
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("cap-nhat-phong")]
    public async Task<IActionResult> CapNhatTrangThaiPhong([FromBody] CapNhatPhongSyncDto req)
    {
        if (string.IsNullOrWhiteSpace(req.KyHieuPhong) || string.IsNullOrWhiteSpace(req.TrangThai))
            return BadRequest(new { success = false, message = "Thiếu mã phòng hoặc trạng thái." });

        var code = req.KyHieuPhong.Trim();
        _liveRooms[code] = new SyncRoomItem
        {
            MaPhong = int.TryParse(new string(code.Where(char.IsDigit).ToArray()), out var num) ? num : 305,
            KyHieuPhong = code,
            SoTang = req.SoTang ?? 3,
            TrangThai = req.TrangThai.Trim(),
            GiaThue = req.GiaThue ?? 3500000,
            DienTich = req.DienTich ?? 25,
            SucChua = 3
        };

        try
        {
            var phong = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == code);
            if (phong != null)
            {
                phong.TrangThai = req.TrangThai.Trim();
                if (req.GiaThue.HasValue && req.GiaThue.Value > 0)
                    phong.GiaThue = req.GiaThue.Value;
                if (req.DienTich.HasValue && req.DienTich.Value > 0)
                    phong.DienTich = req.DienTich.Value;
                await _db.SaveChangesAsync();
            }
            else
            {
                var toaNha = await _db.ToaNhas.OrderBy(t => t.MaToaNha).FirstOrDefaultAsync();
                var loaiPhong = await _db.LoaiPhongs.OrderBy(l => l.MaLoaiPhong).FirstOrDefaultAsync();
                if (toaNha != null && loaiPhong != null)
                {
                    var newRoom = new Phong
                    {
                        MaToaNha = toaNha.MaToaNha,
                        MaLoaiPhong = loaiPhong.MaLoaiPhong,
                        KyHieuPhong = code.Length > 20 ? code[..20] : code,
                        SoTang = req.SoTang ?? 3,
                        DienTich = req.DienTich ?? 25m,
                        SucChua = 2,
                        GiaThue = req.GiaThue is > 0 ? req.GiaThue.Value : 3500000m,
                        TrangThai = req.TrangThai.Trim()
                    };
                    _db.Phongs.Add(newRoom);
                    await _db.SaveChangesAsync();
                    _liveRooms[code].MaPhong = newRoom.MaPhong;
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist status update for room {RoomCode}.", code);
            return StatusCode(500, new { success = false, message = "Không thể cập nhật trạng thái phòng trong CSDL." });
        }

        return Ok(new { success = true, kyHieuPhong = code, trangThai = req.TrangThai });
    }

    public static SyncTicketItem UpsertLiveTicket(
        string? soPhieuSuCo,
        string? kyHieuPhong,
        string? tieuDe,
        string? moTa,
        string? uuTien,
        string? trangThai,
        string? hinhAnhUrl = null,
        string? videoUrl = null)
    {
        var code = string.IsNullOrWhiteSpace(soPhieuSuCo)
            ? $"SC-2026-{DateTime.UtcNow.Ticks % 900 + 100}"
            : soPhieuSuCo.Trim();

        var item = _liveTickets.GetOrAdd(code, _ => new SyncTicketItem
        {
            MaPhieuSuCo = (int)(DateTime.UtcNow.Ticks % 10000),
            SoPhieuSuCo = code,
            KyHieuPhong = string.IsNullOrWhiteSpace(kyHieuPhong) ? string.Empty : kyHieuPhong.Trim(),
            TieuDe = string.IsNullOrWhiteSpace(tieuDe) ? "Sự cố kỹ thuật" : tieuDe.Trim(),
            MoTa = string.IsNullOrWhiteSpace(moTa) ? (tieuDe ?? "") : moTa.Trim(),
            UuTien = string.IsNullOrWhiteSpace(uuTien) ? "Cao" : uuTien.Trim(),
            TrangThai = string.IsNullOrWhiteSpace(trangThai) ? "Chờ xử lý" : trangThai.Trim(),
            HinhAnhUrl = hinhAnhUrl,
            VideoUrl = videoUrl,
            ThoiDiemTao = DateTime.UtcNow
        });

        if (!string.IsNullOrWhiteSpace(trangThai)) item.TrangThai = trangThai.Trim();
        if (!string.IsNullOrWhiteSpace(tieuDe)) item.TieuDe = tieuDe.Trim();
        if (!string.IsNullOrWhiteSpace(moTa)) item.MoTa = moTa.Trim();
        if (!string.IsNullOrWhiteSpace(uuTien)) item.UuTien = uuTien.Trim();
        if (!string.IsNullOrWhiteSpace(kyHieuPhong)) item.KyHieuPhong = kyHieuPhong.Trim();
        if (!string.IsNullOrWhiteSpace(hinhAnhUrl)) item.HinhAnhUrl = hinhAnhUrl;
        if (!string.IsNullOrWhiteSpace(videoUrl)) item.VideoUrl = videoUrl;
        return item;
    }

    [HttpPost("su-co")]
    public async Task<IActionResult> DongBoPhieuSuCo([FromBody] DongBoSuCoSyncDto req)
    {
        var item = UpsertLiveTicket(
            req.SoPhieuSuCo,
            req.KyHieuPhong,
            req.TieuDe,
            req.MoTa,
            req.UuTien,
            req.TrangThai,
            req.HinhAnhUrl,
            req.VideoUrl);

        try
        {
            var existing = await _db.PhieuSuCos.FirstOrDefaultAsync(p => p.SoPhieuSuCo == item.SoPhieuSuCo);
            PhieuSuCo? persistedTicket = existing;
            if (existing != null)
            {
                if (!string.IsNullOrWhiteSpace(req.TrangThai)) existing.TrangThai = req.TrangThai.Trim();
                if (!string.IsNullOrWhiteSpace(req.TieuDe)) existing.TieuDe = req.TieuDe.Trim();
                if (!string.IsNullOrWhiteSpace(req.MoTa)) existing.MoTa = req.MoTa.Trim();
                if (!string.IsNullOrWhiteSpace(req.UuTien)) existing.UuTien = req.UuTien.Trim();
                await _db.SaveChangesAsync();
            }
            else
            {
                var room = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == item.KyHieuPhong)
                           ?? await _db.Phongs.FirstOrDefaultAsync();
                int? resolvedCuDanId = null;
                if (room != null)
                {
                    resolvedCuDanId = await (
                        from ch in _db.CuDanHopDongs.AsNoTracking()
                        join hd in _db.HopDongs.AsNoTracking() on ch.MaHopDong equals hd.MaHopDong
                        where hd.MaPhong == room.MaPhong
                              && hd.TrangThai == "Đang hiệu lực"
                              && ch.NgayChuyenRa == null
                        orderby ch.LaDaiDien descending, ch.MaCuDan ascending
                        select (int?)ch.MaCuDan
                    ).FirstOrDefaultAsync();
                }
                resolvedCuDanId ??= await _db.CuDans.AsNoTracking()
                    .OrderBy(c => c.MaCuDan)
                    .Select(c => (int?)c.MaCuDan)
                    .FirstOrDefaultAsync();

                var allCategories = await _db.DanhMucSuCos.AsNoTracking().OrderBy(d => d.MaDanhMuc).ToListAsync();
                var danhMuc = MatchIncidentCategory(allCategories, req.DanhMuc, req.MoTa, req.TieuDe);
                if (room != null && resolvedCuDanId.HasValue && danhMuc != null)
                {
                    persistedTicket = new PhieuSuCo
                    {
                        SoPhieuSuCo = item.SoPhieuSuCo,
                        MaPhong = room.MaPhong,
                        MaCuDan = resolvedCuDanId.Value,
                        MaDanhMuc = danhMuc.MaDanhMuc,
                        TieuDe = item.TieuDe,
                        MoTa = item.MoTa,
                        UuTien = item.UuTien,
                        TrangThai = item.TrangThai,
                        ThoiDiemTao = DateTime.UtcNow
                    };
                    _db.PhieuSuCos.Add(persistedTicket);
                    await _db.SaveChangesAsync();
                }
            }

            if (persistedTicket != null)
            {
                item.MaPhieuSuCo = persistedTicket.MaPhieuSuCo;
                int? uploaderId = int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0
                    ? uid
                    : null;
                var imgUrl = req.HinhAnhUrl?.Trim();
                if (!string.IsNullOrWhiteSpace(imgUrl) && imgUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) && imgUrl.Length <= 500)
                {
                    var imgExists = await _db.HinhAnhSuCos.AnyAsync(h => h.MaPhieuSuCo == persistedTicket.MaPhieuSuCo && h.DuongDanTep == imgUrl);
                    if (!imgExists)
                    {
                        _db.HinhAnhSuCos.Add(new HinhAnhSuCo
                        {
                            MaPhieuSuCo = persistedTicket.MaPhieuSuCo,
                            DuongDanTep = imgUrl,
                            LoaiTep = "Image",
                            LoaiHinhAnh = "TruocSuaChua",
                            NguoiTaiLen = uploaderId ?? 1,
                            ThoiDiemTaiLen = DateTime.UtcNow
                        });
                        await _db.SaveChangesAsync();
                    }
                }
                var vidUrl = NormalizePlayableVideoUrl(req.VideoUrl);
                if (!string.IsNullOrWhiteSpace(vidUrl) && vidUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) && vidUrl.Length <= 500)
                {
                    var vidExists = await _db.HinhAnhSuCos.AnyAsync(h => h.MaPhieuSuCo == persistedTicket.MaPhieuSuCo && h.DuongDanTep == vidUrl);
                    if (!vidExists)
                    {
                        _db.HinhAnhSuCos.Add(new HinhAnhSuCo
                        {
                            MaPhieuSuCo = persistedTicket.MaPhieuSuCo,
                            DuongDanTep = vidUrl,
                            LoaiTep = "Video",
                            LoaiHinhAnh = "TruocSuaChua",
                            NguoiTaiLen = uploaderId ?? 1,
                            ThoiDiemTaiLen = DateTime.UtcNow
                        });
                        await _db.SaveChangesAsync();
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist PhieuSuCo {TicketCode} to SmartStayDB.", item.SoPhieuSuCo);
            return StatusCode(500, new { success = false, message = "Không thể lưu phiếu sự cố xuống cơ sở dữ liệu." });
        }

        return Ok(new { success = true, ticket = item });
    }

    [HttpPost("cho-do-cu")]
    public async Task<IActionResult> DongBoTinChoDoCu([FromBody] DangTinChoDoCuDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TieuDe))
            return BadRequest(new { success = false, message = "Tiêu đề món đồ là bắt buộc." });

        var id = string.IsNullOrWhiteSpace(req.MaTin)
            ? $"MKT-{DateTime.UtcNow.Ticks % 9000 + 1000}"
            : req.MaTin.Trim();

        var item = new SyncMarketItem
        {
            MaTin = id,
            TieuDe = req.TieuDe.Trim(),
            DanhMuc = string.IsNullOrWhiteSpace(req.DanhMuc) ? "electronics" : req.DanhMuc.Trim(),
            GiaBan = req.GiaBan,
            GiaGoc = req.GiaGoc,
            KyHieuPhong = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? string.Empty : req.KyHieuPhong.Trim(),
            NguoiBan = string.IsNullOrWhiteSpace(req.NguoiBan) ? "Cư dân SmartStay" : req.NguoiBan.Trim(),
            TinhTrang = string.IsNullOrWhiteSpace(req.TinhTrang) ? "Mới đăng" : req.TinhTrang.Trim(),
            MoTa = string.IsNullOrWhiteSpace(req.MoTa) ? "Còn mới tốt, liên hệ trao đổi trực tiếp tại sảnh tòa nhà." : req.MoTa.Trim(),
            HinhAnhUrl = req.HinhAnhUrl,
            VideoUrl = NormalizePlayableVideoUrl(req.VideoUrl),
            TrangThai = string.IsNullOrWhiteSpace(req.TrangThai) ? "Đang bán" : req.TrangThai.Trim(),
            NguoiGiuCho = req.NguoiGiuCho,
            SoSaoTrungBinh = 5.0,
            SoLuotDanhGia = 0,
            TaoLuc = DateTime.UtcNow,
            DanhGias = new List<SyncMarketReviewItem>()
        };

        _liveMarketItems[id] = item;

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""ChoDoCuTin"" (
                        ""MaTin"", ""MaPhong"", ""MaCuDanBan"",
                        ""TieuDe"", ""DanhMuc"", ""GiaBan"", ""GiaGoc"",
                        ""KyHieuPhong"", ""NguoiBan"", ""TinhTrang"", ""MoTa"",
                        ""HinhAnhUrl"", ""VideoUrl"", ""TrangThai"", ""NguoiGiuCho"",
                        ""SoSaoTrungBinh"", ""SoLuotDanhGia"", ""TaoLuc""
                    )
                    VALUES (
                        @p0,
                        COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p5) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                        (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                        @p1, @p2, @p3, @p4, @p5, @p6, @p7, @p8, @p9, @p10, @p11, @p12, @p13, @p14, @p15
                    )
                    ON CONFLICT (""MaTin"") DO UPDATE SET
                        ""TieuDe"" = EXCLUDED.""TieuDe"",
                        ""GiaBan"" = EXCLUDED.""GiaBan"",
                        ""HinhAnhUrl"" = COALESCE(EXCLUDED.""HinhAnhUrl"", ""ChoDoCuTin"".""HinhAnhUrl""),
                        ""VideoUrl"" = COALESCE(EXCLUDED.""VideoUrl"", ""ChoDoCuTin"".""VideoUrl""),
                        ""TrangThai"" = EXCLUDED.""TrangThai"",
                        ""NguoiGiuCho"" = EXCLUDED.""NguoiGiuCho"";";
                AddDbParam(cmd, "@p0", item.MaTin);
                AddDbParam(cmd, "@p1", item.TieuDe);
                AddDbParam(cmd, "@p2", item.DanhMuc);
                AddDbParam(cmd, "@p3", item.GiaBan);
                AddDbParam(cmd, "@p4", item.GiaGoc);
                AddDbParam(cmd, "@p5", item.KyHieuPhong);
                AddDbParam(cmd, "@p6", item.NguoiBan);
                AddDbParam(cmd, "@p7", item.TinhTrang);
                AddDbParam(cmd, "@p8", item.MoTa);
                AddDbParam(cmd, "@p9", item.HinhAnhUrl);
                AddDbParam(cmd, "@p10", item.VideoUrl);
                AddDbParam(cmd, "@p11", item.TrangThai);
                AddDbParam(cmd, "@p12", item.NguoiGiuCho);
                AddDbParam(cmd, "@p13", item.SoSaoTrungBinh);
                AddDbParam(cmd, "@p14", item.SoLuotDanhGia);
                AddDbParam(cmd, "@p15", item.TaoLuc);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist ChoDoCuTin item {MaTin}.", item.MaTin);
            return StatusCode(500, new { success = false, message = "Không thể lưu tin Chợ Đồ Cũ xuống CSDL." });
        }

        return Ok(new
        {
            success = true,
            item,
            choDoCu = _liveMarketItems.Values.OrderByDescending(m => m.TaoLuc).ToList()
        });
    }

    [HttpPost("cho-do-cu/giu-cho")]
    public async Task<IActionResult> GiuChoTinChoDoCu([FromBody] GiuChoChoDoCuDto req)
    {
        if (string.IsNullOrWhiteSpace(req.MaTin))
            return BadRequest(new { success = false, message = "Thiếu mã tin sản phẩm." });

        var key = req.MaTin.Trim();
        var claimer = string.IsNullOrWhiteSpace(req.NguoiGiuCho) ? "Cư dân SmartStay" : req.NguoiGiuCho.Trim();

        if (_liveMarketItems.TryGetValue(key, out var item))
        {
            item.TrangThai = "Đã giữ chỗ";
            item.NguoiGiuCho = claimer;
        }

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    UPDATE ""ChoDoCuTin""
                    SET ""TrangThai"" = 'Đã giữ chỗ',
                        ""NguoiGiuCho"" = @p1,
                        ""MaCuDanGiuCho"" = COALESCE(""MaCuDanGiuCho"", (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" DESC LIMIT 1))
                    WHERE ""MaTin"" = @p0 OR ""TieuDe"" = @p0";
                AddDbParam(cmd, "@p0", key);
                AddDbParam(cmd, "@p1", claimer);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist reservation for ChoDoCuTin {MaTin}.", key);
            return StatusCode(500, new { success = false, message = "Không thể cập nhật trạng thái giữ chỗ xuống CSDL." });
        }

        return Ok(new { success = true, maTin = key, trangThai = "Đã giữ chỗ", nguoiGiuCho = claimer });
    }

    [HttpPost("cho-do-cu/danh-gia")]
    public async Task<IActionResult> DanhGiaTinChoDoCu([FromBody] DanhGiaChoDoCuDto req)
    {
        if (string.IsNullOrWhiteSpace(req.MaTin) || string.IsNullOrWhiteSpace(req.BinhLuan))
            return BadRequest(new { success = false, message = "Thiếu mã tin hoặc nội dung bình luận." });

        var key = req.MaTin.Trim();
        var item = _liveMarketItems.GetOrAdd(key, _ => new SyncMarketItem
        {
            MaTin = key,
            TieuDe = req.TieuDeFallback ?? "Sản phẩm Chợ Cư Dân",
            DanhMuc = "electronics",
            KyHieuPhong = "P.305",
            NguoiBan = "Cư dân SmartStay",
            TinhTrang = "Đã xác minh",
            TaoLuc = DateTime.UtcNow
        });

        var stars = Math.Clamp(req.SoSao, 1, 5);
        var reviewer = string.IsNullOrWhiteSpace(req.NguoiDanhGia) ? "Cư dân SmartStay" : req.NguoiDanhGia.Trim();
        var room = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? string.Empty : req.KyHieuPhong.Trim();
        var comment = req.BinhLuan.Trim();

        lock (item.DanhGias)
        {
            item.DanhGias.Insert(0, new SyncMarketReviewItem
            {
                NguoiDanhGia = reviewer,
                KyHieuPhong = room,
                SoSao = stars,
                BinhLuan = comment,
                ThoiGian = "Vừa xong"
            });
            item.SoLuotDanhGia = item.DanhGias.Count;
            item.SoSaoTrungBinh = Math.Round(item.DanhGias.Average(r => r.SoSao), 1);
        }

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                // Đảm bảo MaTin tồn tại trong ChoDoCuTin để thỏa mãn FK_ChoDoCuDanhGia_ChoDoCuTin
                using (var cmdEnsure = conn.CreateCommand())
                {
                    cmdEnsure.CommandText = @"
                        INSERT INTO ""ChoDoCuTin"" (""MaTin"", ""MaPhong"", ""MaCuDanBan"", ""TieuDe"", ""DanhMuc"", ""GiaBan"", ""GiaGoc"", ""KyHieuPhong"", ""NguoiBan"", ""TinhTrang"", ""MoTa"")
                        VALUES (
                            @p0,
                            COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p2) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                            (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                            @p1, 'electronics', 50000, 100000, @p2, 'Cư dân SmartStay', 'Đã xác minh', 'Sản phẩm Chợ Cư Dân'
                        )
                        ON CONFLICT (""MaTin"") DO NOTHING";
                    AddDbParam(cmdEnsure, "@p0", key);
                    AddDbParam(cmdEnsure, "@p1", item.TieuDe);
                    AddDbParam(cmdEnsure, "@p2", room);
                    await cmdEnsure.ExecuteNonQueryAsync();
                }
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"
                        INSERT INTO ""ChoDoCuDanhGia"" (""MaTin"", ""MaPhong"", ""MaCuDan"", ""NguoiDanhGia"", ""KyHieuPhong"", ""SoSao"", ""BinhLuan"", ""ThoiGian"")
                        VALUES (
                            @p0,
                            COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p2) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                            (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                            @p1, @p2, @p3, @p4, 'Vừa xong'
                        )";
                    AddDbParam(cmd, "@p0", key);
                    AddDbParam(cmd, "@p1", reviewer);
                    AddDbParam(cmd, "@p2", room);
                    AddDbParam(cmd, "@p3", stars);
                    AddDbParam(cmd, "@p4", comment);
                    await cmd.ExecuteNonQueryAsync();
                }
                using (var cmdUpd = conn.CreateCommand())
                {
                    cmdUpd.CommandText = @"UPDATE ""ChoDoCuTin"" SET ""SoSaoTrungBinh"" = @p1, ""SoLuotDanhGia"" = @p2 WHERE ""MaTin"" = @p0";
                    AddDbParam(cmdUpd, "@p0", key);
                    AddDbParam(cmdUpd, "@p1", item.SoSaoTrungBinh);
                    AddDbParam(cmdUpd, "@p2", item.SoLuotDanhGia);
                    await cmdUpd.ExecuteNonQueryAsync();
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist ChoDoCuDanhGia review for item {MaTin}.", key);
            return StatusCode(500, new { success = false, message = "Không thể lưu đánh giá sản phẩm xuống CSDL." });
        }

        return Ok(new { success = true, item });
    }

    [HttpPost("ve-khach")]
    public async Task<IActionResult> TaoVeKhach([FromBody] VeKhachSyncDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TenKhach))
            return BadRequest(new { success = false, message = "Tên khách là bắt buộc." });

        var maVe = string.IsNullOrWhiteSpace(req.MaVe) ? $"GP-{DateTime.UtcNow.Ticks % 9000 + 1000}" : req.MaVe.Trim();
        var room = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? string.Empty : req.KyHieuPhong.Trim();
        var pin = string.IsNullOrWhiteSpace(req.MaPin) ? $"{DateTime.UtcNow.Millisecond % 900000 + 100000}" : req.MaPin.Trim();
        var validUntil = string.IsNullOrWhiteSpace(req.HieuLucDen) ? "23:59 Hôm nay" : req.HieuLucDen.Trim();

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""VeKhachVangLai"" (""MaVe"", ""MaPhong"", ""MaCuDan"", ""KyHieuPhong"", ""TenKhach"", ""SoDienThoai"", ""MaPin"", ""HieuLucDen"", ""TrangThai"")
                    VALUES (
                        @p0,
                        COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p1) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                        (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                        @p1, @p2, @p3, @p4, @p5, 'Đang hiệu lực'
                    ) ON CONFLICT (""MaVe"") DO NOTHING";
                AddDbParam(cmd, "@p0", maVe);
                AddDbParam(cmd, "@p1", room);
                AddDbParam(cmd, "@p2", req.TenKhach.Trim());
                AddDbParam(cmd, "@p3", req.SoDienThoai ?? "");
                AddDbParam(cmd, "@p4", pin);
                AddDbParam(cmd, "@p5", validUntil);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist VeKhachVangLai {MaVe} for room {RoomCode}.", maVe, room);
            return StatusCode(500, new { success = false, message = "Không thể lưu vé khách vãng lai xuống CSDL." });
        }

        return Ok(new { success = true, maVe, maPin = pin });
    }

    [HttpPost("chia-tien")]
    public async Task<IActionResult> LuuChiaTien([FromBody] ChiaTienSyncDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TieuDe))
            return BadRequest(new { success = false, message = "Tiêu đề khoản chia là bắt buộc." });

        var maChia = string.IsNullOrWhiteSpace(req.MaChia) ? $"SPL-{DateTime.UtcNow.Ticks % 9000 + 1000}" : req.MaChia.Trim();
        var room = string.IsNullOrWhiteSpace(req.KyHieuPhong) ? string.Empty : req.KyHieuPhong.Trim();
        var members = Math.Max(1, req.SoThanhVien);
        var perMember = Math.Round(req.TongTien / members, 0);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""ChiaTienPhong"" (""MaChia"", ""MaPhong"", ""MaHoaDon"", ""MaCuDanTao"", ""KyHieuPhong"", ""TieuDe"", ""TongTien"", ""SoThanhVien"", ""MoiNguoi"", ""TrangThai"")
                    VALUES (
                        @p0,
                        COALESCE((SELECT p.""MaPhong"" FROM ""Phong"" p WHERE UPPER(p.""KyHieuPhong"") = UPPER(@p1) LIMIT 1), (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1)),
                        (SELECT h.""MaHoaDon"" FROM ""HoaDon"" h ORDER BY h.""MaHoaDon"" DESC LIMIT 1),
                        (SELECT c.""MaCuDan"" FROM ""CuDan"" c ORDER BY c.""MaCuDan"" LIMIT 1),
                        @p1, @p2, @p3, @p4, @p5, @p6
                    ) ON CONFLICT (""MaChia"") DO UPDATE SET ""TrangThai"" = EXCLUDED.""TrangThai""";
                AddDbParam(cmd, "@p0", maChia);
                AddDbParam(cmd, "@p1", room);
                AddDbParam(cmd, "@p2", req.TieuDe.Trim());
                AddDbParam(cmd, "@p3", req.TongTien);
                AddDbParam(cmd, "@p4", members);
                AddDbParam(cmd, "@p5", perMember);
                AddDbParam(cmd, "@p6", string.IsNullOrWhiteSpace(req.TrangThai) ? "Chờ đóng" : req.TrangThai.Trim());
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist ChiaTienPhong {MaChia} for room {RoomCode}.", maChia, room);
            return StatusCode(500, new { success = false, message = "Không thể lưu khoản chia tiền phòng xuống CSDL." });
        }

        return Ok(new { success = true, maChia, moiNguoi = perMember });
    }

    internal static async Task<(bool Success, string PublicUrl, string Storage, string? ErrorMessage)> UploadStreamToSupabaseStorageAsync(
        Stream stream,
        string? rawFileName,
        string mimeType,
        string? rawFolder,
        IConfiguration config,
        ILogger logger,
        long? knownLength = null)
    {
        var effectiveLength = knownLength ?? (stream.CanSeek ? stream.Length : (long?)null);
        if (effectiveLength.HasValue && effectiveLength.Value > MaxMediaUploadBytes)
        {
            return (false, string.Empty, "payload-too-large", "Dung lượng tệp vượt quá giới hạn 20MB.");
        }

        var safeName = Regex.Replace(string.IsNullOrWhiteSpace(rawFileName) ? "media.bin" : rawFileName, @"[^a-zA-Z0-9._-]", "_");
        var folder = string.IsNullOrWhiteSpace(rawFolder) ? "marketplace" : Regex.Replace(rawFolder, @"[^a-zA-Z0-9/_-]", "");
        folder = string.Join('/', folder.Split('/', StringSplitOptions.RemoveEmptyEntries)
            .Where(segment => segment != "." && segment != ".."));
        if (string.IsNullOrWhiteSpace(folder)) folder = "marketplace";
        var fileId = $"{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}_{safeName}";
        var objectPath = $"{folder}/{fileId}";

        var supabaseUrl = (config["Supabase:Url"]
                           ?? Environment.GetEnvironmentVariable("SUPABASE_URL")
                           ?? "https://odasdzyuriucofavonjl.supabase.co").TrimEnd('/');
        var supabaseKey = config["Supabase:ServiceRoleKey"]
                          ?? Environment.GetEnvironmentVariable("SUPABASE_SERVICE_ROLE_KEY")
                          ?? config["Supabase:AnonKey"]
                          ?? Environment.GetEnvironmentVariable("SUPABASE_ANON_KEY")
                          ?? "sb_publishable_GYfWQ4xJCkpgxjI2XBNVmg_6eWoUWP7";

        if (string.IsNullOrWhiteSpace(supabaseUrl) || string.IsNullOrWhiteSpace(supabaseKey))
        {
            logger.LogError("Supabase Storage upload aborted: missing Supabase URL or key.");
            return (false, string.Empty, "missing-config", "Thiếu cấu hình Supabase Storage trên máy chủ.");
        }

        try
        {
            var uploadUrl = $"{supabaseUrl}/storage/v1/object/smartstay-media/{objectPath}";
            using var msg = new HttpRequestMessage(HttpMethod.Post, uploadUrl);
            msg.Headers.Add("apikey", supabaseKey);
            msg.Headers.Authorization = new AuthenticationHeaderValue("Bearer", supabaseKey);
            msg.Headers.Add("x-upsert", "true");
            var streamContent = new StreamContent(stream);
            streamContent.Headers.ContentType = new MediaTypeHeaderValue(
                string.IsNullOrWhiteSpace(mimeType) ? "application/octet-stream" : mimeType);
            msg.Content = streamContent;

            using var resp = await _storageHttp.SendAsync(msg, HttpCompletionOption.ResponseHeadersRead);
            if (resp.IsSuccessStatusCode)
            {
                var publicUrl = $"{supabaseUrl}/storage/v1/object/public/smartstay-media/{objectPath}";
                return (true, publicUrl, "supabase-storage", null);
            }

            var errorBody = await resp.Content.ReadAsStringAsync();
            logger.LogError(
                "Supabase Storage upload failed with HTTP {StatusCode} for {ObjectPath}: {Body}",
                (int)resp.StatusCode,
                objectPath,
                errorBody);
            return (false, string.Empty, "supabase-storage-failed",
                $"Supabase Storage từ chối lưu tệp (HTTP {(int)resp.StatusCode}).");
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Exception while streaming media {ObjectPath} to Supabase Storage.", objectPath);
            return (false, string.Empty, "supabase-storage-error",
                "Lỗi kết nối tới Supabase Storage khi tải lên tệp media.");
        }
    }

    [HttpPost("upload-media")]
    [RequestSizeLimit(28_000_000)]
    public async Task<IActionResult> UploadMediaToSupabase([FromBody] UploadMediaSyncDto req)
    {
        if (string.IsNullOrWhiteSpace(req.Base64Data))
            return BadRequest(new { success = false, message = "Thiếu dữ liệu media." });

        var raw = req.Base64Data.Trim();
        var mimeType = string.IsNullOrWhiteSpace(req.ContentType) ? "video/mp4" : req.ContentType.Trim();
        var dataMatch = Regex.Match(raw, @"^data:([^;]+);base64,(.+)$", RegexOptions.Singleline);
        if (dataMatch.Success)
        {
            mimeType = dataMatch.Groups[1].Value;
            raw = dataMatch.Groups[2].Value;
        }

        byte[] bytes;
        try
        {
            bytes = Convert.FromBase64String(raw);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Invalid Base64 media upload payload rejected.");
            return BadRequest(new { success = false, message = "Dữ liệu Base64 không hợp lệ." });
        }

        if (bytes.LongLength > MaxMediaUploadBytes)
        {
            return StatusCode(413, new { success = false, message = "Dung lượng tệp vượt quá giới hạn tối đa 20MB." });
        }

        var folder = req.Folder?.Trim();
        if (string.Equals(folder, "incident-media", StringComparison.OrdinalIgnoreCase))
        {
            var security = HttpContext.RequestServices.GetRequiredService<IIncidentCallSecurityService>();
            var user = await security.ResolveUserContextAsync(User, HttpContext.RequestAborted);
            if (user == null) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
            if (!user.IsStaff && (!user.ActiveCuDanId.HasValue || !user.ActiveRoomId.HasValue))
                return Forbid();

            var allowedTypes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            {
                "image/jpeg", "image/png", "image/webp", "image/gif",
                "video/mp4", "video/webm", "video/quicktime"
            };
            if (!allowedTypes.Contains(mimeType))
                return BadRequest(new { success = false, message = "Chỉ chấp nhận ảnh JPEG/PNG/WebP/GIF hoặc video MP4/WebM/MOV." });
            folder = $"incident-media/{user.UserId}";
        }
        else if (string.Equals(folder, "avatars", StringComparison.OrdinalIgnoreCase))
        {
            return BadRequest(new { success = false, message = "Avatar phải dùng API hồ sơ để xác minh nội dung và gắn với tài khoản." });
        }

        await using var ms = new MemoryStream(bytes, writable: false);
        var (ok, publicUrl, storage, errorMessage) = await UploadStreamToSupabaseStorageAsync(
            ms,
            req.FileName ?? "video.mp4",
            mimeType,
            folder ?? "marketplace",
            _config,
            _logger,
            bytes.LongLength);

        if (!ok)
        {
            var code = storage == "payload-too-large" ? 413 : 502;
            return StatusCode(code, new { success = false, storage, message = errorMessage ?? "Không thể tải tệp lên Supabase Storage." });
        }

        return Ok(new { success = true, publicUrl, storage });
    }

    [HttpGet("media/{fileId}")]
    public IActionResult StreamUploadedMedia(string fileId)
    {
        return StatusCode(410, new
        {
            success = false,
            message = "Cổng media proxy cũ đã ngưng hỗ trợ; vui lòng sử dụng URL trực tiếp từ Supabase Storage."
        });
    }

    [HttpPost("cuoc-goi")]
    public async Task<IActionResult> LuuCuocGoi([FromBody] LuuCuocGoiSyncDto req)
    {
        var callCode = !string.IsNullOrWhiteSpace(req.CallId)
            ? req.CallId.Trim()
            : $"CALL-{DateTime.UtcNow.Ticks % 9000 + 1000}";

        var existing = _liveCallLogs.FirstOrDefault(c =>
            string.Equals(c.MaCuocGoi, callCode, StringComparison.OrdinalIgnoreCase));

        SyncCallLogItem log;
        if (existing != null)
        {
            existing.ThoiLuongGiay = Math.Max(existing.ThoiLuongGiay, Math.Max(0, req.ThoiLuongGiay));
            if (!string.IsNullOrWhiteSpace(req.TrangThai)) existing.TrangThai = req.TrangThai.Trim();
            if (!string.IsNullOrWhiteSpace(req.NoiDungTraoDoi)) existing.NoiDungTraoDoi = req.NoiDungTraoDoi.Trim();
            log = existing;
        }
        else
        {
            log = new SyncCallLogItem
            {
                MaCuocGoi = callCode,
                NguoiGoi = string.IsNullOrWhiteSpace(req.NguoiGoi) ? "Người dùng SmartStay" : req.NguoiGoi.Trim(),
                VaiTroNguoiGoi = string.IsNullOrWhiteSpace(req.VaiTroNguoiGoi) ? "CuDan" : req.VaiTroNguoiGoi.Trim(),
                NguoiNhan = string.IsNullOrWhiteSpace(req.NguoiNhan) ? "Ban Quản Lý Vận Hành" : req.NguoiNhan.Trim(),
                VaiTroNguoiNhan = string.IsNullOrWhiteSpace(req.VaiTroNguoiNhan) ? "QuanLy" : req.VaiTroNguoiNhan.Trim(),
                LoaiCuocGoi = string.IsNullOrWhiteSpace(req.LoaiCuocGoi) ? "Video" : req.LoaiCuocGoi.Trim(),
                NoiDungTraoDoi = string.IsNullOrWhiteSpace(req.NoiDungTraoDoi) ? "Trao đổi trực tiếp trên hệ thống" : req.NoiDungTraoDoi.Trim(),
                ThoiLuongGiay = Math.Max(0, req.ThoiLuongGiay),
                TrangThai = string.IsNullOrWhiteSpace(req.TrangThai) ? "Đã kết nối" : req.TrangThai.Trim(),
                ThoiDiem = DateTime.UtcNow
            };
            _liveCallLogs.Enqueue(log);
        }

        var currentUidRaw = User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value;
        int.TryParse(currentUidRaw, out var callerUid);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""NhatKyCuocGoi"" (
                        ""MaCuocGoi"", ""MaNguoiGoi"", ""MaNguoiNhan"", ""MaCuDan"", ""MaPhong"",
                        ""NguoiGoi"", ""VaiTroNguoiGoi"", ""NguoiNhan"", ""VaiTroNguoiNhan"",
                        ""LoaiCuocGoi"", ""NoiDungTraoDoi"", ""ThoiLuongGiay"", ""TrangThai"", ""ThoiDiem"",
                        context_type, context_id, caller_id, participant_ids
                    )
                    VALUES (
                        @p0,
                        CASE WHEN @uid > 0 THEN @uid ELSE (SELECT u.""MaNguoiDung"" FROM ""NguoiDung"" u ORDER BY u.""MaNguoiDung"" LIMIT 1) END,
                        NULL,
                        (SELECT c.""MaCuDan"" FROM ""CuDan"" c WHERE c.""MaNguoiDung"" = @uid LIMIT 1),
                        (SELECT p.""MaPhong"" FROM ""Phong"" p ORDER BY p.""MaPhong"" LIMIT 1),
                        @p1, @p2, @p3, @p4, @p5, @p6, @p7, @p8, @p9,
                        'incident', '', CASE WHEN @uid > 0 THEN @uid ELSE NULL END,
                        CASE WHEN @uid > 0 THEN '[' || @uid::TEXT || ']' ELSE '[]' END
                    )
                    ON CONFLICT (""MaCuocGoi"") DO UPDATE SET
                        ""ThoiLuongGiay"" = GREATEST(""NhatKyCuocGoi"".""ThoiLuongGiay"", EXCLUDED.""ThoiLuongGiay""),
                        ""TrangThai"" = EXCLUDED.""TrangThai"",
                        ""NoiDungTraoDoi"" = EXCLUDED.""NoiDungTraoDoi"";";
                AddDbParam(cmd, "@p0", log.MaCuocGoi);
                AddDbParam(cmd, "@uid", callerUid);
                AddDbParam(cmd, "@p1", log.NguoiGoi);
                AddDbParam(cmd, "@p2", log.VaiTroNguoiGoi);
                AddDbParam(cmd, "@p3", log.NguoiNhan);
                AddDbParam(cmd, "@p4", log.VaiTroNguoiNhan);
                AddDbParam(cmd, "@p5", log.LoaiCuocGoi);
                AddDbParam(cmd, "@p6", log.NoiDungTraoDoi);
                AddDbParam(cmd, "@p7", log.ThoiLuongGiay);
                AddDbParam(cmd, "@p8", log.TrangThai);
                AddDbParam(cmd, "@p9", log.ThoiDiem);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist NhatKyCuocGoi {CallId}.", log.MaCuocGoi);
            return StatusCode(500, new { success = false, message = "Không thể lưu nhật ký cuộc gọi xuống CSDL." });
        }

        return Ok(new
        {
            success = true,
            call = log,
            cuocGois = new[] { log }
        });
    }

    [HttpPost("call-signal")]
    public async Task<IActionResult> DispatchCallSignalRest([FromBody] CallSignalPacket req)
    {
        var secService = HttpContext.RequestServices.GetService<SmartStay.Web.Services.IIncidentCallSecurityService>();
        var userCtx = secService != null ? await secService.ResolveUserContextAsync(User) : null;
        if (userCtx == null)
        {
            return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
        }

        await secService!.RecordAuditAsync(userCtx.UserId, IncidentCallAuditActions.CallSignalRejected,
            "PhienGoiSuCo", req?.CallId, null, new { reason = "LegacyCallSignalingDisabled" },
            HttpContext.Connection.RemoteIpAddress?.ToString());
        return StatusCode(StatusCodes.Status410Gone, new
        {
            success = false,
            errorCode = "LEGACY_CALL_FLOW_DISABLED",
            message = "Luồng gọi cũ đã đóng. Hãy khởi tạo Incident/CallSession an toàn."
        });
    }

    [HttpGet("call-signal/poll")]
    public async Task<IActionResult> PollCallSignals(
        [FromQuery] string clientId,
        [FromQuery] string? role = "CuDan",
        [FromQuery] string? displayName = null,
        [FromQuery] string? roomCode = null,
        [FromQuery] long sinceSeq = 0,
        [FromQuery] string? activeCallId = null)
    {
        var secService = HttpContext.RequestServices.GetService<SmartStay.Web.Services.IIncidentCallSecurityService>();
        var userCtx = secService != null ? await secService.ResolveUserContextAsync(User) : null;
        if (userCtx == null)
        {
            return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
        }

        await secService!.RecordAuditAsync(userCtx.UserId, IncidentCallAuditActions.CallSignalRejected,
            "PhienGoiSuCo", activeCallId, null, new { reason = "LegacyCallPollingDisabled", sinceSeq },
            HttpContext.Connection.RemoteIpAddress?.ToString());
        return StatusCode(StatusCodes.Status410Gone, new
        {
            success = false,
            errorCode = "LEGACY_CALL_FLOW_DISABLED",
            message = "Luồng gọi cũ đã đóng. Hãy tham gia Incident/CallSession an toàn."
        });
    }

    [HttpGet("call-presence")]
    public async Task<IActionResult> GetCallPresence([FromQuery] string? excludeClientId = null)
    {
        var secService = HttpContext.RequestServices.GetService<SmartStay.Web.Services.IIncidentCallSecurityService>();
        var userCtx = secService != null ? await secService.ResolveUserContextAsync(User) : null;
        if (userCtx == null)
        {
            return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
        }

        return Ok(new
        {
            success = true,
            peers = CallSignalingEngine.GetOnlinePeers(excludeClientId, userCtx.Role)
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("thong-bao")]
    public async Task<IActionResult> DangThongBaoMoi([FromBody] DangThongBaoSyncDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TieuDe) || string.IsNullOrWhiteSpace(req.NoiDung))
            return BadRequest(new { success = false, message = "Thiếu tiêu đề hoặc nội dung thông báo." });

        var notice = new SyncNoticeItem
        {
            MaThongBao = (int)(DateTime.UtcNow.Ticks % 100000),
            TieuDe = req.TieuDe.Trim(),
            NoiDung = req.NoiDung.Trim(),
            PhamViNhan = string.IsNullOrWhiteSpace(req.PhamViNhan) ? "Toàn tòa nhà" : req.PhamViNhan.Trim(),
            LaKhanCap = req.LaKhanCap,
            ThoiDiemCongBo = DateTime.UtcNow
        };
        _liveNotices.Enqueue(notice);

        try
        {
            var tb = new ThongBao
            {
                TieuDe = notice.TieuDe,
                NoiDung = notice.NoiDung,
                PhamViNhan = notice.PhamViNhan,
                TrangThai = "Đã công bố",
                ThoiDiemCongBo = DateTime.UtcNow,
                ThoiDiemTao = DateTime.UtcNow,
                NguoiTao = int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0 ? uid : 1
            };
            _db.ThongBaos.Add(tb);
            await _db.SaveChangesAsync();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist ThongBao {Title} to SmartStayDB.", notice.TieuDe);
            return StatusCode(500, new { success = false, message = "Không thể lưu thông báo xuống CSDL." });
        }

        return Ok(new { success = true, maThongBao = notice.MaThongBao, tieuDe = notice.TieuDe });
    }
}

public class SyncRoomItem
{
    public int MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public int SoTang { get; set; }
    public string TrangThai { get; set; } = string.Empty;
    public decimal GiaThue { get; set; }
    public decimal? DienTich { get; set; }
    public int SucChua { get; set; }
}

public class SyncTicketItem
{
    public int MaPhieuSuCo { get; set; }
    public string SoPhieuSuCo { get; set; } = string.Empty;
    public string KyHieuPhong { get; set; } = string.Empty;
    public string TieuDe { get; set; } = string.Empty;
    public string MoTa { get; set; } = string.Empty;
    public string UuTien { get; set; } = "Cao";
    public string TrangThai { get; set; } = "Chờ xử lý";
    public DateTime ThoiDiemTao { get; set; } = DateTime.UtcNow;
    public decimal ChiPhiVatTu { get; set; }
    public string? HinhAnhUrl { get; set; }
    public string? VideoUrl { get; set; }
}

public class SyncNoticeItem
{
    public int MaThongBao { get; set; }
    public string TieuDe { get; set; } = string.Empty;
    public string NoiDung { get; set; } = string.Empty;
    public string PhamViNhan { get; set; } = "Toàn tòa nhà";
    public int? MaNguoiNhan { get; set; }
    public bool LaKhanCap { get; set; }
    public DateTime ThoiDiemCongBo { get; set; } = DateTime.UtcNow;
}

public class CapNhatPhongSyncDto
{
    public string KyHieuPhong { get; set; } = string.Empty;
    public string TrangThai { get; set; } = string.Empty;
    public int? SoTang { get; set; }
    public decimal? DienTich { get; set; }
    public decimal? GiaThue { get; set; }
}

public class DongBoSuCoSyncDto
{
    public string? SoPhieuSuCo { get; set; }
    public string? KyHieuPhong { get; set; }
    public string? DanhMuc { get; set; }
    public string? TieuDe { get; set; }
    public string? MoTa { get; set; }
    public string? UuTien { get; set; }
    public string? TrangThai { get; set; }
    public string? HinhAnhUrl { get; set; }
    public string? VideoUrl { get; set; }
}

public class DangThongBaoSyncDto
{
    public string TieuDe { get; set; } = string.Empty;
    public string NoiDung { get; set; } = string.Empty;
    public string PhamViNhan { get; set; } = "Toàn tòa nhà";
    public bool LaKhanCap { get; set; }
}

public class SyncResidentMeterState
{
    public string KyHieuPhong { get; set; } = string.Empty;
    public string CheDo { get; set; } = "both";
    public double DienKyTruoc { get; set; } = 1420;
    public double DienMoiChup { get; set; } = 1540;
    public double NuocKyTruoc { get; set; } = 84;
    public double NuocMoiChup { get; set; } = 92;
    public double TongTienTamTinh { get; set; } = 359000;
    public string NguonCapNhat { get; set; } = "Khởi tạo";
    public DateTime CapNhatLuc { get; set; } = DateTime.UtcNow;
}

public class SyncResidentMeterLogItem
{
    public string ThoiDiem { get; set; } = string.Empty;
    public string CheDo { get; set; } = string.Empty;
    public string TomTatTieuThu { get; set; } = string.Empty;
    public double TongTienTamTinh { get; set; }
}

public class SyncResidentMeterDto
{
    public int? MaPhong { get; set; }
    public int? MaCuDan { get; set; }
    public string? KyHieuPhong { get; set; }
    public string? CheDo { get; set; }
    public double DienKyTruoc { get; set; }
    public double DienMoiChup { get; set; }
    public double NuocKyTruoc { get; set; }
    public double NuocMoiChup { get; set; }
    public double TongTienTamTinh { get; set; }
    public string? TomTatTieuThu { get; set; }
    public string? NhanThoiGian { get; set; }
    public string? NguonCapNhat { get; set; }
    public bool LuuVaoSoCaNhan { get; set; }
}

public class SyncMarketReviewItem
{
    public int? MaCuDan { get; set; }
    public int? MaPhong { get; set; }
    public string NguoiDanhGia { get; set; } = string.Empty;
    public string KyHieuPhong { get; set; } = string.Empty;
    public int SoSao { get; set; } = 5;
    public string BinhLuan { get; set; } = string.Empty;
    public string ThoiGian { get; set; } = "Vừa xong";
}

public class SyncMarketItem
{
    public string MaTin { get; set; } = string.Empty;
    public int? MaPhong { get; set; }
    public int? MaCuDanBan { get; set; }
    public int? MaCuDanGiuCho { get; set; }
    public string TieuDe { get; set; } = string.Empty;
    public string DanhMuc { get; set; } = "electronics";
    public decimal GiaBan { get; set; }
    public decimal GiaGoc { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string NguoiBan { get; set; } = string.Empty;
    public string TinhTrang { get; set; } = "Mới đăng";
    public string MoTa { get; set; } = string.Empty;
    public string? HinhAnhUrl { get; set; }
    public string? VideoUrl { get; set; }
    public string TrangThai { get; set; } = "Đang bán";
    public string? NguoiGiuCho { get; set; }
    public double SoSaoTrungBinh { get; set; } = 5.0;
    public int SoLuotDanhGia { get; set; }
    public DateTime TaoLuc { get; set; } = DateTime.UtcNow;
    public List<SyncMarketReviewItem> DanhGias { get; set; } = new();
}

public class DangTinChoDoCuDto
{
    public string? MaTin { get; set; }
    public int? MaPhong { get; set; }
    public int? MaCuDanBan { get; set; }
    public string TieuDe { get; set; } = string.Empty;
    public string? DanhMuc { get; set; }
    public decimal GiaBan { get; set; }
    public decimal GiaGoc { get; set; }
    public string? KyHieuPhong { get; set; }
    public string? NguoiBan { get; set; }
    public string? TinhTrang { get; set; }
    public string? MoTa { get; set; }
    public string? HinhAnhUrl { get; set; }
    public string? VideoUrl { get; set; }
    public string? TrangThai { get; set; }
    public string? NguoiGiuCho { get; set; }
}

public class GiuChoChoDoCuDto
{
    public string MaTin { get; set; } = string.Empty;
    public int? MaCuDanGiuCho { get; set; }
    public string? NguoiGiuCho { get; set; }
}

public class VeKhachSyncDto
{
    public string? MaVe { get; set; }
    public int? MaPhong { get; set; }
    public int? MaCuDan { get; set; }
    public string? KyHieuPhong { get; set; }
    public string TenKhach { get; set; } = string.Empty;
    public string? SoDienThoai { get; set; }
    public string? MaPin { get; set; }
    public string? HieuLucDen { get; set; }
}

public class ChiaTienSyncDto
{
    public string? MaChia { get; set; }
    public int? MaPhong { get; set; }
    public int? MaHoaDon { get; set; }
    public int? MaCuDanTao { get; set; }
    public string? KyHieuPhong { get; set; }
    public string TieuDe { get; set; } = string.Empty;
    public decimal TongTien { get; set; }
    public int SoThanhVien { get; set; } = 3;
    public string? TrangThai { get; set; }
}

public class UploadMediaSyncDto
{
    public string? FileName { get; set; }
    public string? ContentType { get; set; }
    public string Base64Data { get; set; } = string.Empty;
    public string? Folder { get; set; }
}

public class DanhGiaChoDoCuDto
{
    public string MaTin { get; set; } = string.Empty;
    public int? MaPhong { get; set; }
    public int? MaCuDan { get; set; }
    public string? TieuDeFallback { get; set; }
    public string? NguoiDanhGia { get; set; }
    public string? KyHieuPhong { get; set; }
    public int SoSao { get; set; } = 5;
    public string BinhLuan { get; set; } = string.Empty;
}

public class SyncCallLogItem
{
    public string MaCuocGoi { get; set; } = string.Empty;
    public int? MaNguoiGoi { get; set; }
    public int? MaNguoiNhan { get; set; }
    public int? MaCuDan { get; set; }
    public int? MaPhong { get; set; }
    public string NguoiGoi { get; set; } = string.Empty;
    public string VaiTroNguoiGoi { get; set; } = "CuDan";
    public string NguoiNhan { get; set; } = string.Empty;
    public string VaiTroNguoiNhan { get; set; } = "QuanLy";
    public string LoaiCuocGoi { get; set; } = "Video";
    public string NoiDungTraoDoi { get; set; } = string.Empty;
    public int ThoiLuongGiay { get; set; }
    public string TrangThai { get; set; } = "Đã kết nối";
    public DateTime ThoiDiem { get; set; } = DateTime.UtcNow;
}

public class LuuCuocGoiSyncDto
{
    public string? CallId { get; set; }
    public int? MaNguoiGoi { get; set; }
    public int? MaNguoiNhan { get; set; }
    public int? MaCuDan { get; set; }
    public int? MaPhong { get; set; }
    public string? NguoiGoi { get; set; }
    public string? VaiTroNguoiGoi { get; set; }
    public string? NguoiNhan { get; set; }
    public string? VaiTroNguoiNhan { get; set; }
    public string? LoaiCuocGoi { get; set; }
    public string? NoiDungTraoDoi { get; set; }
    public int ThoiLuongGiay { get; set; }
    public string? TrangThai { get; set; }
}
