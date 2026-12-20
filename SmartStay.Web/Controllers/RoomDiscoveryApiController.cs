using System.Collections.Concurrent;
using System.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;

namespace SmartStay.Web.Controllers;

/// <summary>
/// Cổng API cho Module "Khám phá, Xem Video Tour & Đăng ký thuê phòng trực tuyến"
/// Hỗ trợ lưu bền vững Supabase PostgreSQL (Phong, PhongMedia, PhieuDangKyPhong) + Đồng bộ Real-time (SignalR & Event Stream)
/// </summary>
[Authorize]
[ApiController]
[Route("api/phong-cho-thue")]
public class RoomDiscoveryApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly IHubContext<SmartStayHub> _hubContext;
    private readonly IConfiguration _config;
    private readonly ILogger<RoomDiscoveryApiController> _logger;

    private static volatile bool _ensuredFeaturedCol;
    private static long _eventSeq = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    private static readonly ConcurrentQueue<RoomDiscoveryEventDto> _recentEvents = new();
    private static readonly ConcurrentDictionary<string, RoomListingDto> _liveListings = InitDefaultListings();
    private static readonly ConcurrentDictionary<string, RoomRegistrationDto> _liveRegistrations = new(StringComparer.OrdinalIgnoreCase);

    public RoomDiscoveryApiController(
        SmartStayDbContext db,
        IHubContext<SmartStayHub> hubContext,
        IConfiguration config,
        ILogger<RoomDiscoveryApiController> logger)
    {
        _db = db;
        _hubContext = hubContext;
        _config = config;
        _logger = logger;
    }

    private async Task EnsureFeaturedColumnAsync(IDbConnection conn)
    {
        if (_ensuredFeaturedCol) return;
        var statements = new[]
        {
            @"ALTER TABLE IF EXISTS ""Phong"" ADD COLUMN IF NOT EXISTS ""LaPhongNoiBat"" BOOLEAN NOT NULL DEFAULT FALSE;",
            @"ALTER TABLE IF EXISTS ""PhieuDangKyPhong"" ADD COLUMN IF NOT EXISTS ""PhongHienTai"" VARCHAR(32) NULL;"
        };
        foreach (var sql in statements)
        {
            try
            {
                using var cmd = conn.CreateCommand();
                cmd.CommandText = sql;
                if (cmd is System.Data.Common.DbCommand dbCmd)
                    await dbCmd.ExecuteNonQueryAsync();
                else
                    cmd.ExecuteNonQuery();
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "EnsureFeaturedColumnAsync statement skipped: {Sql}", sql);
            }
        }
        _ensuredFeaturedCol = true;
    }

    private static void AddParam(IDbCommand cmd, string name, object? value)
    {
        var p = cmd.CreateParameter();
        p.ParameterName = name;
        p.Value = value ?? DBNull.Value;
        cmd.Parameters.Add(p);
    }

    private static RoomDiscoveryEventDto PushRealtimeEvent(string roomCode, string eventType, string message)
    {
        var evt = new RoomDiscoveryEventDto
        {
            Seq = Interlocked.Increment(ref _eventSeq),
            KyHieuPhong = roomCode,
            EventType = eventType,
            Message = message,
            UpdatedAt = DateTime.UtcNow
        };
        _recentEvents.Enqueue(evt);
        while (_recentEvents.Count > 60)
        {
            _recentEvents.TryDequeue(out _);
        }
        return evt;
    }

    private static ConcurrentDictionary<string, RoomListingDto> InitDefaultListings()
    {
        var dict = new ConcurrentDictionary<string, RoomListingDto>(StringComparer.OrdinalIgnoreCase);
        var seeds = new[]
        {
            new RoomListingDto
            {
                MaPhong = 102, KyHieuPhong = "P.102", TieuDe = "Studio Deluxe Tầng 1 • Ban công xanh thoáng mát",
                LoaiPhong = "Studio Deluxe", SoTang = 1, DienTich = 32.5m, SucChua = 2, GiaThue = 4500000,
                TrangThai = "Trống", DangMoChoThue = true, LaPhongNoiBat = true, LuotXem = 148, DiemDanhGia = 4.9,
                MoTa = "Căn hộ Studio 32.5m² full nội thất gỗ sáng, cửa kính lớn đón gió tự nhiên, bếp riêng khép kín và khóa thông minh vân tay IoT.",
                TienIchNoiBat = new() { "Khóa vân tay IoT", "Máy lạnh Inverter", "Ban công riêng", "Kệ bếp & Tủ lạnh", "Wi-Fi 6" },
                HinhAnhUrls = new()
                {
                    "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1554995207-c18c203602cb?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1505693416388-ac5ce068fe85?auto=format&fit=crop&w=900&q=80"
                },
                VideoTourUrl = null,
                CapNhatLuc = DateTime.UtcNow.AddHours(-3)
            },
            new RoomListingDto
            {
                MaPhong = 203, KyHieuPhong = "P.203", TieuDe = "Co-Living Đơn Tầng 2 • Góc làm việc tràn ngập ánh sáng",
                LoaiPhong = "Co-Living Đơn", SoTang = 2, DienTich = 24.0m, SucChua = 1, GiaThue = 3200000,
                TrangThai = "Trống", DangMoChoThue = true, LaPhongNoiBat = false, LuotXem = 112, DiemDanhGia = 4.8,
                MoTa = "Thiết kế tối giản chuẩn sinh viên/kỹ sư trẻ, có sẵn bàn học rộng, tủ quần áo âm tường và đồng hồ điện nước thông minh theo dõi qua App.",
                TienIchNoiBat = new() { "Bàn học rộng", "Khóa vân tay IoT", "Máy lạnh Inverter", "Wi-Fi 6", "Hầm giữ xe 24/7" },
                HinhAnhUrls = new()
                {
                    "https://images.unsplash.com/photo-1502672260266-1c1ef2d93688?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?auto=format&fit=crop&w=900&q=80"
                },
                VideoTourUrl = null,
                CapNhatLuc = DateTime.UtcNow.AddHours(-2)
            },
            new RoomListingDto
            {
                MaPhong = 302, KyHieuPhong = "P.302", TieuDe = "Co-Living Ban Công Tầng 3 • View thành phố cực thoáng",
                LoaiPhong = "Co-Living Đơn", SoTang = 3, DienTich = 26.0m, SucChua = 2, GiaThue = 3500000,
                TrangThai = "Trống", DangMoChoThue = true, LaPhongNoiBat = true, LuotXem = 196, DiemDanhGia = 5.0,
                MoTa = "Phòng được quan tâm nhiều nhất tuần này! Tầng trung yên tĩnh, cửa sổ lớn hai mặt thoáng, máy giặt dùng chung miễn phí cuối hành lang.",
                TienIchNoiBat = new() { "View thành phố", "Ban công riêng", "Khóa vân tay IoT", "Máy lạnh Inverter", "Giặt sấy miễn phí" },
                HinhAnhUrls = new()
                {
                    "https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80"
                },
                VideoTourUrl = null,
                CapNhatLuc = DateTime.UtcNow.AddHours(-1)
            },
            new RoomListingDto
            {
                MaPhong = 402, KyHieuPhong = "P.402", TieuDe = "Studio Ban Công Tầng 4 • Không gian yên tĩnh làm việc",
                LoaiPhong = "Studio Ban công", SoTang = 4, DienTich = 28.0m, SucChua = 2, GiaThue = 3900000,
                TrangThai = "Trống", DangMoChoThue = true, LaPhongNoiBat = false, LuotXem = 89, DiemDanhGia = 4.9,
                MoTa = "Trang bị rèm cản sáng 2 lớp, đệm cao su non, nhà vệ sinh kính cường lực tách khu khô-ướt sạch sẽ.",
                TienIchNoiBat = new() { "Rèm cản sáng", "Ban công thoáng", "Khóa vân tay IoT", "Nóng lạnh năng lượng" },
                HinhAnhUrls = new()
                {
                    "https://images.unsplash.com/photo-1505693416388-ac5ce068fe85?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1554995207-c18c203602cb?auto=format&fit=crop&w=900&q=80"
                },
                VideoTourUrl = null,
                CapNhatLuc = DateTime.UtcNow.AddMinutes(-45)
            },
            new RoomListingDto
            {
                MaPhong = 501, KyHieuPhong = "P.501", TieuDe = "Sky View Penthouse Tầng 5 • Sân thượng BBQ riêng",
                LoaiPhong = "Sky View Penthouse", SoTang = 5, DienTich = 45.0m, SucChua = 3, GiaThue = 6200000,
                TrangThai = "Trống", DangMoChoThue = true, LaPhongNoiBat = true, LuotXem = 234, DiemDanhGia = 5.0,
                MoTa = "Căn hộ áp mái cao cấp nhất SmartStay với ban công sân vườn 10m², sofa tiếp khách, tivi 4K và tủ bếp chữ L hiện đại.",
                TienIchNoiBat = new() { "Sân thượng BBQ", "Smart TV 4K", "Khóa vân tay IoT", "Bếp từ đôi", "Sofa tiếp khách" },
                HinhAnhUrls = new()
                {
                    "https://images.unsplash.com/photo-1600585154340-be6161a56a0c?auto=format&fit=crop&w=900&q=80",
                    "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80"
                },
                VideoTourUrl = null,
                CapNhatLuc = DateTime.UtcNow.AddMinutes(-20)
            }
        };

        foreach (var s in seeds)
        {
            dict[s.KyHieuPhong] = s;
        }
        return dict;
    }

    private static List<string> ParseAmenities(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return new() { "Khóa vân tay IoT", "Máy lạnh Inverter", "Wi-Fi 6 tốc độ cao", "Ban công thoáng" };
        }
        return raw.Split(new[] { ',', ';', '|' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(x => x.Trim())
            .Where(x => x.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    private static string NormalizeVideoUrl(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return string.Empty;
        var s = raw.Trim();
        if (s.StartsWith("demo://", StringComparison.OrdinalIgnoreCase) ||
            s.Contains("interactive-examples.mdn.mozilla.net/media/cc0-videos/flower", StringComparison.OrdinalIgnoreCase) ||
            s.Contains("w3schools.com/html/mov_bbb.mp4", StringComparison.OrdinalIgnoreCase))
        {
            return string.Empty;
        }
        return s;
    }

    [HttpGet("danh-sach")]
    public async Task<IActionResult> LayDanhSachPhongChoThue([FromQuery] long sinceEventSeq = 0)
    {
        var merged = new Dictionary<string, RoomListingDto>(_liveListings, StringComparer.OrdinalIgnoreCase);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);

                var mediaByRoomId = new Dictionary<int, (List<string> Images, string? Video)>();
                using (var cmdMedia = conn.CreateCommand())
                {
                    cmdMedia.CommandText = @"SELECT ""MaPhong"", ""LoaiMedia"", ""Url"" FROM ""PhongMedia"" ORDER BY ""ThuTu"" ASC, ""Id"" ASC";
                    using var rm = await cmdMedia.ExecuteReaderAsync();
                    while (await rm.ReadAsync())
                    {
                        var roomId = rm.GetInt32(0);
                        var type = rm.IsDBNull(1) ? "Image" : rm.GetString(1);
                        var url = rm.IsDBNull(2) ? "" : rm.GetString(2);
                        if (string.IsNullOrWhiteSpace(url)) continue;
                        if (!mediaByRoomId.TryGetValue(roomId, out var bucket))
                        {
                            bucket = (new List<string>(), null);
                        }
                        if (type.Equals("Video", StringComparison.OrdinalIgnoreCase))
                        {
                            bucket.Video = NormalizeVideoUrl(url);
                        }
                        else if (!bucket.Images.Contains(url))
                        {
                            bucket.Images.Add(url);
                        }
                        mediaByRoomId[roomId] = bucket;
                    }
                }

                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = @"
                        SELECT p.""MaPhong"", p.""KyHieuPhong"", p.""SoTang"", p.""DienTich"", p.""SucChua"",
                               p.""GiaThue"", p.""TrangThai"", p.""MoTa"",
                               lp.""TenLoaiPhong"",
                               p.""TieuDeChoThue"", p.""TienIchNoiBat"", p.""DangMoChoThue"",
                               COALESCE(p.""LaPhongNoiBat"", FALSE),
                               p.""LuotXem"", p.""DiemDanhGia"", p.""CapNhatLuc""
                        FROM ""Phong"" p
                        LEFT JOIN ""LoaiPhong"" lp ON lp.""MaLoaiPhong"" = p.""MaLoaiPhong""
                        ORDER BY p.""SoTang"" ASC, p.""KyHieuPhong"" ASC";
                    using var r = await cmd.ExecuteReaderAsync();
                    while (await r.ReadAsync())
                    {
                        var maPhong = r.GetInt32(0);
                        var code = r.GetString(1);
                        var floor = r.GetInt32(2);
                        var area = r.IsDBNull(3) ? 26.0m : r.GetDecimal(3);
                        var cap = r.GetInt32(4);
                        var price = r.GetDecimal(5);
                        var status = r.IsDBNull(6) ? "Trống" : r.GetString(6);
                        var desc = r.IsDBNull(7) ? "" : r.GetString(7);
                        var roomType = r.IsDBNull(8) ? "Studio SmartStay" : r.GetString(8);
                        var title = r.IsDBNull(9) ? $"Căn hộ {code} • {roomType}" : r.GetString(9);
                        var amenitiesRaw = r.IsDBNull(10) ? null : r.GetString(10);
                        var isOpen = !r.IsDBNull(11) && r.GetBoolean(11);
                        var isFeatured = !r.IsDBNull(12) && r.GetBoolean(12);
                        var views = r.IsDBNull(13) ? 28 : r.GetInt32(13);
                        var rating = r.IsDBNull(14) ? 4.8 : r.GetDouble(14);
                        var updatedAt = r.IsDBNull(15) ? DateTime.UtcNow : r.GetDateTime(15);

                        var hasMedia = mediaByRoomId.TryGetValue(maPhong, out var mediaBucket);
                        var images = hasMedia && mediaBucket.Images.Count > 0
                            ? mediaBucket.Images
                            : (merged.TryGetValue(code, out var fallbackItem) && fallbackItem.HinhAnhUrls.Count > 0
                                ? fallbackItem.HinhAnhUrls
                                : new List<string> { "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80" });
                        var videoUrl = hasMedia && !string.IsNullOrWhiteSpace(mediaBucket.Video)
                            ? mediaBucket.Video
                            : (merged.TryGetValue(code, out var fbVid) ? fbVid.VideoTourUrl : null);

                        merged[code] = new RoomListingDto
                        {
                            MaPhong = maPhong,
                            KyHieuPhong = code,
                            TieuDe = string.IsNullOrWhiteSpace(title) ? $"Căn hộ {code} • {roomType}" : title,
                            LoaiPhong = roomType,
                            SoTang = floor,
                            DienTich = area,
                            SucChua = cap,
                            GiaThue = price,
                            TrangThai = status,
                            MoTa = string.IsNullOrWhiteSpace(desc) ? "Phòng thiết kế hiện đại chuẩn SmartStay, đầy đủ tiện nghi & an ninh khóa vân tay IoT." : desc,
                            TienIchNoiBat = ParseAmenities(amenitiesRaw),
                            DangMoChoThue = isOpen,
                            LaPhongNoiBat = isFeatured,
                            LuotXem = views,
                            DiemDanhGia = rating,
                            HinhAnhUrls = images,
                            VideoTourUrl = videoUrl,
                            CapNhatLuc = updatedAt
                        };
                        _liveListings[code] = merged[code];
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to query room discovery listings from Supabase PostgreSQL.");
            return StatusCode(503, new { success = false, message = "Không thể tải danh sách phòng từ cơ sở dữ liệu." });
        }

        var events = _recentEvents
            .Where(e => e.Seq > sinceEventSeq)
            .OrderBy(e => e.Seq)
            .ToList();

        return Ok(new
        {
            success = true,
            latestEventSeq = Interlocked.Read(ref _eventSeq),
            recentEvents = events,
            phongs = merged.Values
                .OrderBy(p => p.SoTang)
                .ThenBy(p => p.KyHieuPhong)
                .ToList()
        });
    }

    public static string NormalizeRoomCode(string? raw)
    {
        var code = (raw ?? string.Empty).Trim().ToUpperInvariant();
        if (string.IsNullOrWhiteSpace(code) || code.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase))
            return string.Empty;

        // Sửa tiền tố lặp như "P.B.501" -> "B.501", "P.C.401" -> "C.401"
        var doubledPrefix = System.Text.RegularExpressions.Regex.Match(code, @"^P\.([A-Z]+\.[A-Z0-9]+)$");
        if (doubledPrefix.Success)
            return doubledPrefix.Groups[1].Value;

        // Giữ nguyên mọi mã phòng đã có tiền tố tòa/khu hợp lệ: B.501, C.401, A.101, P.305, P.BB9...
        if (System.Text.RegularExpressions.Regex.IsMatch(code, @"^[A-Z]+\.[A-Z0-9]+$"))
            return code;

        return "P." + code;
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("cap-nhat-phong")]
    public async Task<IActionResult> CapNhatPhongVaMedia([FromBody] UpdateRoomDiscoveryDto req)
    {
        if (string.IsNullOrWhiteSpace(req.KyHieuPhong))
            return BadRequest(new { success = false, message = "Mã phòng (KyHieuPhong) là bắt buộc." });

        var code = NormalizeRoomCode(req.KyHieuPhong);
        if (string.IsNullOrWhiteSpace(code))
            return BadRequest(new { success = false, message = "Mã phòng (KyHieuPhong) không hợp lệ." });

        var existing = _liveListings.TryGetValue(code, out var cur) ? cur : null;
        var effectiveTitle = string.IsNullOrWhiteSpace(req.TieuDe)
            ? (existing?.TieuDe ?? $"Căn hộ thông minh {code}")
            : req.TieuDe.Trim();
        var effectiveStatus = string.IsNullOrWhiteSpace(req.TrangThai)
            ? (existing?.TrangThai ?? "Trống")
            : req.TrangThai.Trim();
        var effectivePrice = req.GiaThue > 0 ? req.GiaThue : (existing?.GiaThue ?? 3500000m);
        var effectiveArea = req.DienTich > 0 ? req.DienTich : (existing?.DienTich ?? 26m);
        var effectiveFloor = req.SoTang > 0 ? req.SoTang : (existing?.SoTang ?? 3);
        var effectiveCap = req.SucChua > 0 ? req.SucChua : (existing?.SucChua ?? 2);
        var effectiveType = string.IsNullOrWhiteSpace(req.LoaiPhong)
            ? (existing?.LoaiPhong ?? "Studio SmartStay")
            : req.LoaiPhong.Trim();
        var effectiveDesc = string.IsNullOrWhiteSpace(req.MoTa)
            ? (existing?.MoTa ?? "Phòng tiện nghi đầy đủ, an ninh IoT 24/7.")
            : req.MoTa.Trim();
        var effectiveAmenities = req.TienIchNoiBat != null && req.TienIchNoiBat.Count > 0
            ? req.TienIchNoiBat.Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x.Trim()).Distinct().ToList()
            : (existing?.TienIchNoiBat ?? new() { "Khóa vân tay IoT", "Máy lạnh Inverter", "Wi-Fi 6" });
        var effectiveImages = req.HinhAnhUrls != null && req.HinhAnhUrls.Count > 0
            ? req.HinhAnhUrls.Where(x => !string.IsNullOrWhiteSpace(x)).Select(x => x.Trim()).Distinct().ToList()
            : (existing?.HinhAnhUrls ?? new() { "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80" });
        var effectiveVideo = req.VideoTourUrl != null
            ? (string.IsNullOrWhiteSpace(req.VideoTourUrl) ? null : NormalizeVideoUrl(req.VideoTourUrl))
            : existing?.VideoTourUrl;
        var isOpen = req.DangMoChoThue ?? (existing?.DangMoChoThue ?? true);
        var isFeatured = req.LaPhongNoiBat ?? (existing?.LaPhongNoiBat ?? false);

        int resolvedRoomId = req.MaPhong > 0 ? req.MaPhong : (existing?.MaPhong ?? 0);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);

                // 1. Tìm hoặc thêm mới vào bảng "Phong"
                using (var cmdFind = conn.CreateCommand())
                {
                    cmdFind.CommandText = @"SELECT ""MaPhong"" FROM ""Phong"" WHERE UPPER(""KyHieuPhong"") = UPPER(@p0) LIMIT 1";
                    AddParam(cmdFind, "@p0", code);
                    var scalar = await cmdFind.ExecuteScalarAsync();
                    if (scalar != null && scalar != DBNull.Value)
                    {
                        resolvedRoomId = Convert.ToInt32(scalar);
                    }
                }

                if (resolvedRoomId > 0)
                {
                    using var cmdUpd = conn.CreateCommand();
                    cmdUpd.CommandText = @"
                        UPDATE ""Phong""
                        SET ""SoTang"" = @p1,
                            ""GiaThue"" = @p2,
                            ""DienTich"" = @p3,
                            ""SucChua"" = @p4,
                            ""TrangThai"" = @p5,
                            ""MoTa"" = @p6,
                            ""TieuDeChoThue"" = @p7,
                            ""TienIchNoiBat"" = @p8,
                            ""DangMoChoThue"" = @p9,
                            ""LaPhongNoiBat"" = @p10,
                            ""CapNhatLuc"" = NOW()
                        WHERE ""MaPhong"" = @p0";
                    AddParam(cmdUpd, "@p0", resolvedRoomId);
                    AddParam(cmdUpd, "@p1", effectiveFloor);
                    AddParam(cmdUpd, "@p2", effectivePrice);
                    AddParam(cmdUpd, "@p3", effectiveArea);
                    AddParam(cmdUpd, "@p4", effectiveCap);
                    AddParam(cmdUpd, "@p5", effectiveStatus);
                    AddParam(cmdUpd, "@p6", effectiveDesc);
                    AddParam(cmdUpd, "@p7", effectiveTitle);
                    AddParam(cmdUpd, "@p8", string.Join(",", effectiveAmenities));
                    AddParam(cmdUpd, "@p9", isOpen);
                    AddParam(cmdUpd, "@p10", isFeatured);
                    await cmdUpd.ExecuteNonQueryAsync();
                }
                else
                {
                    using var cmdIns = conn.CreateCommand();
                    cmdIns.CommandText = @"
                        INSERT INTO ""Phong"" (""MaToaNha"", ""MaLoaiPhong"", ""KyHieuPhong"", ""SoTang"", ""DienTich"", ""SucChua"", ""GiaThue"", ""TrangThai"", ""MoTa"", ""TieuDeChoThue"", ""TienIchNoiBat"", ""DangMoChoThue"", ""LaPhongNoiBat"", ""LuotXem"", ""DiemDanhGia"", ""CapNhatLuc"")
                        VALUES (
                            COALESCE((SELECT ""MaToaNha"" FROM ""ToaNha"" ORDER BY ""MaToaNha"" LIMIT 1), 1),
                            COALESCE((SELECT ""MaLoaiPhong"" FROM ""LoaiPhong"" ORDER BY ""MaLoaiPhong"" LIMIT 1), 1),
                            @p0, @p1, @p2, @p3, @p4, @p5, @p6, @p7, @p8, @p9, @p10, 15, 4.9, NOW()
                        )
                        RETURNING ""MaPhong""";
                    AddParam(cmdIns, "@p0", code);
                    AddParam(cmdIns, "@p1", effectiveFloor);
                    AddParam(cmdIns, "@p2", effectiveArea);
                    AddParam(cmdIns, "@p3", effectiveCap);
                    AddParam(cmdIns, "@p4", effectivePrice);
                    AddParam(cmdIns, "@p5", effectiveStatus);
                    AddParam(cmdIns, "@p6", effectiveDesc);
                    AddParam(cmdIns, "@p7", effectiveTitle);
                    AddParam(cmdIns, "@p8", string.Join(",", effectiveAmenities));
                    AddParam(cmdIns, "@p9", isOpen);
                    AddParam(cmdIns, "@p10", isFeatured);
                    var insertedId = await cmdIns.ExecuteScalarAsync();
                    if (insertedId != null && insertedId != DBNull.Value)
                    {
                        resolvedRoomId = Convert.ToInt32(insertedId);
                    }
                }

                // 2. Đồng bộ danh sách Ảnh & Video Tour vào bảng "PhongMedia"
                if (resolvedRoomId > 0)
                {
                    using (var cmdDel = conn.CreateCommand())
                    {
                        cmdDel.CommandText = @"DELETE FROM ""PhongMedia"" WHERE ""MaPhong"" = @p0";
                        AddParam(cmdDel, "@p0", resolvedRoomId);
                        await cmdDel.ExecuteNonQueryAsync();
                    }

                    for (int i = 0; i < effectiveImages.Count; i++)
                    {
                        using var cmdImg = conn.CreateCommand();
                        cmdImg.CommandText = @"
                            INSERT INTO ""PhongMedia"" (""MaPhong"", ""KyHieuPhong"", ""LoaiMedia"", ""Url"", ""MoTa"", ""ThuTu"")
                            VALUES (@p0, @p1, 'Image', @p2, @p3, @p4)";
                        AddParam(cmdImg, "@p0", resolvedRoomId);
                        AddParam(cmdImg, "@p1", code);
                        AddParam(cmdImg, "@p2", effectiveImages[i]);
                        AddParam(cmdImg, "@p3", $"Ảnh phòng {code} #{i + 1}");
                        AddParam(cmdImg, "@p4", i);
                        await cmdImg.ExecuteNonQueryAsync();
                    }

                    if (!string.IsNullOrWhiteSpace(effectiveVideo))
                    {
                        using var cmdVid = conn.CreateCommand();
                        cmdVid.CommandText = @"
                            INSERT INTO ""PhongMedia"" (""MaPhong"", ""KyHieuPhong"", ""LoaiMedia"", ""Url"", ""MoTa"", ""ThuTu"")
                            VALUES (@p0, @p1, 'Video', @p2, @p3, 99)";
                        AddParam(cmdVid, "@p0", resolvedRoomId);
                        AddParam(cmdVid, "@p1", code);
                        AddParam(cmdVid, "@p2", effectiveVideo);
                        AddParam(cmdVid, "@p3", $"Video Tour thực tế phòng {code}");
                        await cmdVid.ExecuteNonQueryAsync();
                    }
                }
            }
            else
            {
                // Đồng bộ ghi đè trực tiếp TrangThai & GiaThue vào bảng "Phong" trên các DB provider khác (SQLite/SQL Server)
                var efRoom = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong.ToUpper() == code);
                if (efRoom != null)
                {
                    efRoom.SoTang = effectiveFloor;
                    efRoom.GiaThue = effectivePrice;
                    efRoom.DienTich = effectiveArea;
                    efRoom.SucChua = effectiveCap;
                    efRoom.TrangThai = effectiveStatus;
                    efRoom.MoTa = effectiveDesc;
                    resolvedRoomId = efRoom.MaPhong;
                }
                else
                {
                    var toaNhaId = await _db.ToaNhas.OrderBy(t => t.MaToaNha).Select(t => t.MaToaNha).FirstOrDefaultAsync();
                    var loaiPhongId = await _db.LoaiPhongs.OrderBy(l => l.MaLoaiPhong).Select(l => l.MaLoaiPhong).FirstOrDefaultAsync();
                    if (toaNhaId > 0 && loaiPhongId > 0)
                    {
                        var newRoom = new Models.Phong
                        {
                            MaToaNha = toaNhaId,
                            MaLoaiPhong = loaiPhongId,
                            KyHieuPhong = code,
                            SoTang = effectiveFloor,
                            DienTich = effectiveArea,
                            SucChua = effectiveCap,
                            GiaThue = effectivePrice,
                            TrangThai = effectiveStatus,
                            MoTa = effectiveDesc
                        };
                        _db.Phongs.Add(newRoom);
                        await _db.SaveChangesAsync();
                        resolvedRoomId = newRoom.MaPhong;
                    }
                }
                await _db.SaveChangesAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist room listing/media update for {RoomCode}.", code);
            return StatusCode(500, new { success = false, message = "Không thể lưu thông tin & media phòng xuống cơ sở dữ liệu." });
        }

        // Đồng bộ bộ đệm Realtime của /Phong/SoDo ngay lập tức sau khi lưu bảng "Phong"
        SyncApiController.UpsertLiveRoomCache(code, effectiveStatus, effectivePrice, effectiveFloor, effectiveArea, effectiveCap, resolvedRoomId);

        var saved = new RoomListingDto
        {
            MaPhong = resolvedRoomId > 0 ? resolvedRoomId : (existing?.MaPhong ?? Math.Abs(code.GetHashCode() % 900) + 100),
            KyHieuPhong = code,
            TieuDe = effectiveTitle,
            LoaiPhong = effectiveType,
            SoTang = effectiveFloor,
            DienTich = effectiveArea,
            SucChua = effectiveCap,
            GiaThue = effectivePrice,
            TrangThai = effectiveStatus,
            MoTa = effectiveDesc,
            TienIchNoiBat = effectiveAmenities,
            DangMoChoThue = isOpen,
            LaPhongNoiBat = isFeatured,
            LuotXem = existing?.LuotXem ?? 25,
            DiemDanhGia = existing?.DiemDanhGia ?? 4.9,
            HinhAnhUrls = effectiveImages,
            VideoTourUrl = effectiveVideo,
            CapNhatLuc = DateTime.UtcNow
        };
        _liveListings[code] = saved;

        // Phát thông báo Real-time cho toàn bộ thiết bị Cư dân / Khách tìm phòng
        var toastMsg = $"Phòng {code} vừa được cập nhật thông tin ({effectivePrice:N0} đ/tháng • {effectiveStatus})";
        var evt = PushRealtimeEvent(code, "room_updated", toastMsg);

        try
        {
            await _hubContext.Clients.All.SendAsync("RoomListingUpdated", new
            {
                RoomCode = code,
                RentPrice = effectivePrice,
                Status = effectiveStatus,
                Title = effectiveTitle,
                IsOpenForRent = isOpen,
                IsFeatured = isFeatured,
                VideoTourUrl = effectiveVideo,
                Message = toastMsg,
                Seq = evt.Seq,
                UpdatedAt = evt.UpdatedAt
            });
            await _hubContext.Clients.All.SendAsync("RoomStatusChanged", new
            {
                RoomId = saved.MaPhong,
                RoomCode = code,
                Status = effectiveStatus
            });
        }
        catch (Exception hubEx)
        {
            _logger.LogWarning(hubEx, "SignalR broadcast failed for RoomListingUpdated {RoomCode}.", code);
        }

        return Ok(new { success = true, item = saved, realtimeEvent = evt });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("chuyen-trang-thai-nhanh")]
    public async Task<IActionResult> ChuyenTrangThaiNhanh([FromBody] QuickToggleRoomListingDto req)
    {
        if (string.IsNullOrWhiteSpace(req.KyHieuPhong))
            return BadRequest(new { success = false, message = "Thiếu mã phòng (KyHieuPhong)." });

        var code = NormalizeRoomCode(req.KyHieuPhong);
        if (string.IsNullOrWhiteSpace(code))
            return BadRequest(new { success = false, message = "Mã phòng (KyHieuPhong) không hợp lệ." });

        var existing = _liveListings.TryGetValue(code, out var cur) ? cur : null;
        var nextOpen = req.DangMoChoThue ?? (existing?.DangMoChoThue ?? true);
        var nextFeatured = req.LaPhongNoiBat ?? (existing?.LaPhongNoiBat ?? false);
        var nextStatus = existing?.TrangThai ?? "Trống";
        if (req.DangMoChoThue == true && !string.Equals(nextStatus, "Trống", StringComparison.OrdinalIgnoreCase))
        {
            nextStatus = "Trống";
        }

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);

                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    UPDATE ""Phong""
                    SET ""DangMoChoThue"" = @p1,
                        ""LaPhongNoiBat"" = @p2,
                        ""TrangThai"" = CASE WHEN @p1 = TRUE THEN 'Trống' ELSE ""TrangThai"" END,
                        ""CapNhatLuc"" = NOW()
                    WHERE UPPER(""KyHieuPhong"") = UPPER(@p0)";
                AddParam(cmd, "@p0", code);
                AddParam(cmd, "@p1", nextOpen);
                AddParam(cmd, "@p2", nextFeatured);
                await cmd.ExecuteNonQueryAsync();
            }
            else if (req.DangMoChoThue == true)
            {
                var efRoom = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong.ToUpper() == code);
                if (efRoom != null)
                {
                    efRoom.TrangThai = "Trống";
                    await _db.SaveChangesAsync();
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to update quick toggle state for room {RoomCode}.", code);
            return StatusCode(500, new { success = false, message = "Không thể cập nhật trạng thái cho thuê xuống CSDL." });
        }

        SyncApiController.UpsertLiveRoomCache(code, nextStatus, existing?.GiaThue ?? 0m, existing?.SoTang ?? 3, existing?.DienTich, existing?.SucChua ?? 2, existing?.MaPhong ?? 0);

        if (existing != null)
        {
            existing.DangMoChoThue = nextOpen;
            existing.LaPhongNoiBat = nextFeatured;
            existing.TrangThai = nextStatus;
            existing.CapNhatLuc = DateTime.UtcNow;
        }
        else
        {
            _liveListings[code] = new RoomListingDto
            {
                KyHieuPhong = code,
                TieuDe = $"Căn hộ thông minh {code}",
                TrangThai = nextStatus,
                DangMoChoThue = nextOpen,
                LaPhongNoiBat = nextFeatured,
                CapNhatLuc = DateTime.UtcNow
            };
        }

        var updatedItem = _liveListings[code];
        var parts = new List<string>();
        if (req.DangMoChoThue.HasValue)
            parts.Add(nextOpen ? "Mở cho thuê" : "Tạm ẩn cho thuê");
        if (req.LaPhongNoiBat.HasValue)
            parts.Add(nextFeatured ? "Ghim Nổi bật" : "Bỏ ghim Nổi bật");
        var actionSummary = parts.Count > 0 ? string.Join(" • ", parts) : "Cập nhật hiển thị";
        var toastMsg = $"Phòng {code}: {actionSummary}";
        var evt = PushRealtimeEvent(code, "room_updated", toastMsg);

        try
        {
            await _hubContext.Clients.All.SendAsync("RoomListingUpdated", new
            {
                RoomCode = code,
                RentPrice = updatedItem.GiaThue,
                Status = updatedItem.TrangThai,
                Title = updatedItem.TieuDe,
                IsOpenForRent = updatedItem.DangMoChoThue,
                IsFeatured = updatedItem.LaPhongNoiBat,
                VideoTourUrl = updatedItem.VideoTourUrl,
                Message = toastMsg,
                Seq = evt.Seq,
                UpdatedAt = evt.UpdatedAt
            });
            if (req.DangMoChoThue == true)
            {
                await _hubContext.Clients.All.SendAsync("RoomStatusChanged", new
                {
                    RoomId = updatedItem.MaPhong,
                    RoomCode = code,
                    Status = updatedItem.TrangThai
                });
            }
        }
        catch (Exception hubEx)
        {
            _logger.LogWarning(hubEx, "SignalR broadcast failed during ChuyenTrangThaiNhanh for {RoomCode}.", code);
        }

        return Ok(new { success = true, item = updatedItem, realtimeEvent = evt });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("upload-media-file")]
    [RequestSizeLimit(20_971_520)]
    public async Task<IActionResult> UploadMediaFileFromForm([FromForm] IFormFile? file, [FromForm] string? folder = "room-tours")
    {
        if (file == null || file.Length == 0)
            return BadRequest(new { success = false, message = "Vui lòng chọn tệp ảnh hoặc video hợp lệ." });

        if (file.Length > SyncApiController.MaxMediaUploadBytes)
            return StatusCode(413, new { success = false, message = "Dung lượng tệp vượt quá giới hạn tối đa 20MB." });

        var contentType = string.IsNullOrWhiteSpace(file.ContentType) ? "application/octet-stream" : file.ContentType;
        await using var stream = file.OpenReadStream();
        var (ok, publicUrl, storage, errorMessage) = await SyncApiController.UploadStreamToSupabaseStorageAsync(
            stream,
            file.FileName,
            contentType,
            folder ?? "room-tours",
            _config,
            _logger,
            file.Length);

        if (!ok)
        {
            var code = storage == "payload-too-large" ? 413 : 502;
            return StatusCode(code, new
            {
                success = false,
                storage,
                message = errorMessage ?? "Không thể tải tệp lên Supabase Storage."
            });
        }

        return Ok(new
        {
            success = true,
            publicUrl,
            storage,
            fileName = file.FileName,
            contentType
        });
    }

    [HttpPost("{kyHieuPhong}/tang-luot-xem")]
    public async Task<IActionResult> TangLuotXemPhong(string kyHieuPhong)
    {
        if (string.IsNullOrWhiteSpace(kyHieuPhong)) return Ok(new { success = false });
        var code = kyHieuPhong.Trim().ToUpperInvariant();
        if (_liveListings.TryGetValue(code, out var cached))
        {
            cached.LuotXem += 1;
        }
        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"UPDATE ""Phong"" SET ""LuotXem"" = COALESCE(""LuotXem"", 0) + 1 WHERE UPPER(""KyHieuPhong"") = UPPER(@p0)";
                AddParam(cmd, "@p0", code);
                await cmd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Failed to increment LuotXem counter for room {RoomCode}.", code);
        }
        return Ok(new { success = true, kyHieuPhong = code });
    }

    private bool IsStaffUser()
    {
        var roleClaim = User.FindFirst(System.Security.Claims.ClaimTypes.Role)?.Value;
        var norm = CallSignalingEngine.NormalizeRole(roleClaim);
        return norm is "Admin" or "QuanLy" or "KyThuat"
            || User.IsInRole("Admin")
            || User.IsInRole("QuanLy")
            || User.IsInRole("KyThuat");
    }

    [HttpGet("dang-ky")]
    public async Task<IActionResult> LayDanhSachPhieuDangKy([FromQuery] string? trangThai = null, [FromQuery] string? soDienThoai = null)
    {
        var merged = new Dictionary<string, RoomRegistrationDto>(_liveRegistrations, StringComparer.OrdinalIgnoreCase);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);
                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    SELECT p.""MaPhieu"", p.""MaPhong"", p.""KyHieuPhong"", p.""MaCuDan"", p.""LoaiYeuCau"",
                           p.""HoTen"", p.""SoDienThoai"", p.""SoCanCuoc"", p.""NgayDuKienVaoO"", p.""GhiChu"",
                           p.""TrangThai"", p.""LyDoTuChoi"", p.""MaHopDongTao"", p.""TaoLuc"", p.""CapNhatLuc"",
                           p.""PhongHienTai"", h.""SoHopDong""
                    FROM ""PhieuDangKyPhong"" p
                    LEFT JOIN ""HopDong"" h ON h.""MaHopDong"" = p.""MaHopDongTao""
                    ORDER BY p.""TaoLuc"" DESC
                    LIMIT 150";
                using var r = await cmd.ExecuteReaderAsync();
                while (await r.ReadAsync())
                {
                    var maPhieu = r.GetString(0);
                    DateTime moveInDate = DateTime.UtcNow.AddDays(3);
                    if (!r.IsDBNull(8))
                    {
                        var rawDate = r.GetValue(8);
                        if (rawDate is DateOnly dOnly) moveInDate = dOnly.ToDateTime(TimeOnly.MinValue);
                        else if (rawDate is DateTime dt) moveInDate = dt;
                    }
                    merged[maPhieu] = new RoomRegistrationDto
                    {
                        MaPhieu = maPhieu,
                        MaPhong = r.GetInt32(1),
                        KyHieuPhong = r.GetString(2),
                        MaCuDan = r.IsDBNull(3) ? null : r.GetInt32(3),
                        LoaiYeuCau = r.IsDBNull(4) ? "ThueMoi" : r.GetString(4),
                        HoTen = r.GetString(5),
                        SoDienThoai = r.GetString(6),
                        SoCanCuoc = r.IsDBNull(7) ? null : r.GetString(7),
                        NgayDuKienVaoO = moveInDate.ToString("yyyy-MM-dd"),
                        GhiChu = r.IsDBNull(9) ? null : r.GetString(9),
                        TrangThai = r.IsDBNull(10) ? "ChoDuyet" : r.GetString(10),
                        LyDoTuChoi = r.IsDBNull(11) ? null : r.GetString(11),
                        MaHopDongTao = r.IsDBNull(12) ? null : r.GetInt32(12),
                        TaoLuc = r.IsDBNull(13) ? DateTime.UtcNow : DateTime.SpecifyKind(r.GetDateTime(13), DateTimeKind.Utc),
                        CapNhatLuc = r.IsDBNull(14) ? DateTime.UtcNow : DateTime.SpecifyKind(r.GetDateTime(14), DateTimeKind.Utc),
                        PhongHienTai = r.IsDBNull(15) ? null : r.GetString(15),
                        DraftContractCode = r.IsDBNull(16) ? null : r.GetString(16)
                    };
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to query PhieuDangKyPhong from SmartStayDB.");
            return StatusCode(503, new { success = false, message = "Không thể tải danh sách phiếu đăng ký phòng từ CSDL." });
        }

        IEnumerable<RoomRegistrationDto> query = merged.Values;

        // Bổ sung UserId (MaNguoiDung) cho mỗi phiếu đăng ký để Admin có thể Gọi Video trực tiếp tới đúng tài khoản đăng ký
        var allDtos = merged.Values.ToList();
        if (allDtos.Count > 0)
        {
            var residentIds = allDtos.Where(x => x.MaCuDan.HasValue).Select(x => x.MaCuDan!.Value).Distinct().ToList();
            var phones = allDtos
                .Where(x => !string.IsNullOrWhiteSpace(x.SoDienThoai))
                .Select(x => x.SoDienThoai.Trim())
                .Distinct()
                .ToList();

            var resToUser = residentIds.Count > 0
                ? await _db.CuDans.AsNoTracking()
                    .Where(c => residentIds.Contains(c.MaCuDan))
                    .ToDictionaryAsync(c => c.MaCuDan, c => c.MaNguoiDung)
                : new Dictionary<int, int>();

            var phoneToUser = phones.Count > 0
                ? (await _db.NguoiDungs.AsNoTracking()
                    .Where(u => u.SoDienThoai != null && phones.Contains(u.SoDienThoai))
                    .Select(u => new { u.SoDienThoai, u.MaNguoiDung })
                    .ToListAsync())
                    .GroupBy(x => x.SoDienThoai!.Trim(), StringComparer.OrdinalIgnoreCase)
                    .ToDictionary(g => g.Key, g => g.First().MaNguoiDung, StringComparer.OrdinalIgnoreCase)
                : new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

            foreach (var dto in allDtos)
            {
                if (dto.MaCuDan.HasValue && resToUser.TryGetValue(dto.MaCuDan.Value, out var uidFromRes))
                {
                    dto.UserId = uidFromRes;
                }
                else if (!string.IsNullOrWhiteSpace(dto.SoDienThoai)
                    && phoneToUser.TryGetValue(dto.SoDienThoai.Trim(), out var uidFromPhone))
                {
                    dto.UserId = uidFromPhone;
                }
            }
        }

        // Cư dân chỉ được xem danh sách phiếu đăng ký của chính mình
        if (!IsStaffUser())
        {
            int? residentId = null;
            string? residentPhone = null;
            string? residentFullName = null;
            if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0)
            {
                var userInfo = await _db.NguoiDungs.AsNoTracking()
                    .Where(u => u.MaNguoiDung == uid)
                    .Select(u => new { u.SoDienThoai, u.HoTen })
                    .FirstOrDefaultAsync();
                residentPhone = userInfo?.SoDienThoai?.Trim();
                residentFullName = userInfo?.HoTen?.Trim();

                residentId = await _db.CuDans.AsNoTracking()
                    .Where(c => c.MaNguoiDung == uid)
                    .Select(c => (int?)c.MaCuDan)
                    .FirstOrDefaultAsync();
            }
            query = query.Where(x =>
                (residentId.HasValue && x.MaCuDan == residentId.Value) ||
                (!string.IsNullOrWhiteSpace(residentPhone) && string.Equals(x.SoDienThoai?.Trim(), residentPhone, StringComparison.OrdinalIgnoreCase)) ||
                (!string.IsNullOrWhiteSpace(residentFullName) && string.Equals(x.HoTen?.Trim(), residentFullName, StringComparison.OrdinalIgnoreCase)));
        }

        if (!string.IsNullOrWhiteSpace(trangThai))
        {
            query = query.Where(x => x.TrangThai.Equals(trangThai.Trim(), StringComparison.OrdinalIgnoreCase));
        }
        if (!string.IsNullOrWhiteSpace(soDienThoai))
        {
            var phone = soDienThoai.Trim();
            query = query.Where(x => x.SoDienThoai.Contains(phone, StringComparison.OrdinalIgnoreCase));
        }

        var items = query.OrderByDescending(x => x.TaoLuc).ToList();
        return Ok(new
        {
            success = true,
            pendingCount = items.Count(x => x.TrangThai.Equals("ChoDuyet", StringComparison.OrdinalIgnoreCase)),
            items
        });
    }

    [HttpPost("dang-ky")]
    public async Task<IActionResult> TaoPhieuDangKyPhong([FromBody] CreateRoomRegistrationDto req)
    {
        if (string.IsNullOrWhiteSpace(req.KyHieuPhong) || string.IsNullOrWhiteSpace(req.HoTen) || string.IsNullOrWhiteSpace(req.SoDienThoai))
        {
            return BadRequest(new { success = false, message = "Vui lòng nhập đầy đủ Phòng, Họ tên và Số điện thoại." });
        }

        var code = NormalizeRoomCode(req.KyHieuPhong);
        if (string.IsNullOrWhiteSpace(code))
            return BadRequest(new { success = false, message = "Mã phòng đăng ký không hợp lệ." });

        int? resolvedResidentId = req.MaCuDan;
        var rawCurrentRoom = NormalizeRoomCode(req.PhongHienTai);
        string? resolvedCurrentRoom = string.IsNullOrWhiteSpace(rawCurrentRoom) ? null : rawCurrentRoom;

        if (!IsStaffUser() && int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var authUid) && authUid > 0)
        {
            resolvedResidentId = await _db.CuDans.AsNoTracking()
                .Where(c => c.MaNguoiDung == authUid)
                .Select(c => (int?)c.MaCuDan)
                .FirstOrDefaultAsync();
        }

        var maPhieu = string.IsNullOrWhiteSpace(req.MaPhieu)
            ? $"DKP-{DateTime.UtcNow:yyyyMMdd}-{Random.Shared.Next(1000, 9999)}"
            : req.MaPhieu.Trim();
        var loai = string.IsNullOrWhiteSpace(req.LoaiYeuCau) ? "ThueMoi" : req.LoaiYeuCau.Trim();
        var moveInDate = DateOnly.TryParse(req.NgayDuKienVaoO, out var parsedDate)
            ? parsedDate
            : DateOnly.FromDateTime(DateTime.UtcNow.AddDays(3));

        // Kiểm tra phòng đang ở thực tế của cư dân trong DB:
        // Nếu cư dân CHUA_CO_PHONG (không có hợp đồng hiệu lực) -> bắt buộc loaiYeuCau = 'ThueMoi' & PhongHienTai = null
        string? activeRoomInDb = null;
        if (resolvedResidentId.HasValue)
        {
            activeRoomInDb = await (
                from cdhd in _db.CuDanHopDongs.AsNoTracking()
                join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                where cdhd.MaCuDan == resolvedResidentId.Value
                      && cdhd.NgayChuyenRa == null
                      && hd.TrangThai == "Đang hiệu lực"
                orderby hd.MaHopDong descending
                select p.KyHieuPhong
            ).FirstOrDefaultAsync();
        }

        if (!IsStaffUser())
        {
            if (string.IsNullOrWhiteSpace(activeRoomInDb))
            {
                loai = "ThueMoi";
                resolvedCurrentRoom = null;
            }
            else if (string.IsNullOrWhiteSpace(resolvedCurrentRoom) && loai.Equals("ChuyenPhong", StringComparison.OrdinalIgnoreCase))
            {
                resolvedCurrentRoom = activeRoomInDb;
            }
        }
        else if (string.IsNullOrWhiteSpace(resolvedCurrentRoom) && !string.IsNullOrWhiteSpace(activeRoomInDb) && loai.Equals("ChuyenPhong", StringComparison.OrdinalIgnoreCase))
        {
            resolvedCurrentRoom = activeRoomInDb;
        }

        int resolvedRoomId = req.MaPhong ?? (_liveListings.TryGetValue(code, out var foundRoom) ? foundRoom.MaPhong : 1);

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);

                using (var cmdFind = conn.CreateCommand())
                {
                    cmdFind.CommandText = @"SELECT COALESCE((SELECT ""MaPhong"" FROM ""Phong"" WHERE UPPER(""KyHieuPhong"") = UPPER(@p0) LIMIT 1), (SELECT ""MaPhong"" FROM ""Phong"" ORDER BY ""MaPhong"" LIMIT 1))";
                    AddParam(cmdFind, "@p0", code);
                    var scalar = await cmdFind.ExecuteScalarAsync();
                    if (scalar != null && scalar != DBNull.Value)
                    {
                        resolvedRoomId = Convert.ToInt32(scalar);
                    }
                }

                using var cmd = conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO ""PhieuDangKyPhong"" (
                        ""MaPhieu"", ""MaPhong"", ""KyHieuPhong"", ""PhongHienTai"", ""MaCuDan"", ""LoaiYeuCau"",
                        ""HoTen"", ""SoDienThoai"", ""SoCanCuoc"", ""NgayDuKienVaoO"", ""GhiChu"", ""TrangThai""
                    )
                    VALUES (
                        @p0, @p1, @p2, @p10,
                        COALESCE(@p3, (SELECT c.""MaCuDan"" FROM ""CuDan"" c INNER JOIN ""NguoiDung"" u ON u.""MaNguoiDung"" = c.""MaNguoiDung"" WHERE u.""SoDienThoai"" = @p6 LIMIT 1)),
                        @p4, @p5, @p6, @p7, @p8, @p9, 'ChoDuyet'
                    )
                    ON CONFLICT (""MaPhieu"") DO NOTHING";
                AddParam(cmd, "@p0", maPhieu);
                AddParam(cmd, "@p1", resolvedRoomId);
                AddParam(cmd, "@p2", code);
                AddParam(cmd, "@p3", resolvedResidentId);
                AddParam(cmd, "@p4", loai);
                AddParam(cmd, "@p5", req.HoTen.Trim());
                AddParam(cmd, "@p6", req.SoDienThoai.Trim());
                AddParam(cmd, "@p7", string.IsNullOrWhiteSpace(req.SoCanCuoc) ? null : req.SoCanCuoc.Trim());
                AddParam(cmd, "@p8", moveInDate.ToDateTime(TimeOnly.MinValue));
                AddParam(cmd, "@p9", string.IsNullOrWhiteSpace(req.GhiChu) ? null : req.GhiChu.Trim());
                AddParam(cmd, "@p10", resolvedCurrentRoom);
                await cmd.ExecuteNonQueryAsync();
            }
            else
            {
                var matchedRoom = await _db.Phongs.AsNoTracking()
                    .FirstOrDefaultAsync(p => p.KyHieuPhong.ToUpper() == code)
                    ?? await _db.Phongs.AsNoTracking().OrderBy(p => p.MaPhong).FirstOrDefaultAsync();
                if (matchedRoom != null) resolvedRoomId = matchedRoom.MaPhong;

                if (!await _db.PhieuDangKyPhongs.AnyAsync(p => p.MaPhieu == maPhieu))
                {
                    _db.PhieuDangKyPhongs.Add(new Models.PhieuDangKyPhong
                    {
                        MaPhieu = maPhieu,
                        MaPhong = resolvedRoomId,
                        KyHieuPhong = code,
                        MaCuDan = resolvedResidentId,
                        LoaiYeuCau = loai,
                        HoTen = req.HoTen.Trim(),
                        SoDienThoai = req.SoDienThoai.Trim(),
                        SoCanCuoc = string.IsNullOrWhiteSpace(req.SoCanCuoc) ? null : req.SoCanCuoc.Trim(),
                        NgayDuKienVaoO = moveInDate,
                        GhiChu = string.IsNullOrWhiteSpace(req.GhiChu) ? null : req.GhiChu.Trim(),
                        TrangThai = "ChoDuyet",
                        TaoLuc = DateTime.UtcNow,
                        CapNhatLuc = DateTime.UtcNow
                    });
                    await _db.SaveChangesAsync();
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to persist PhieuDangKyPhong {MaPhieu} for room {RoomCode}.", maPhieu, code);
            return StatusCode(500, new { success = false, message = "Không thể lưu phiếu đăng ký phòng xuống cơ sở dữ liệu." });
        }

        var dto = new RoomRegistrationDto
        {
            MaPhieu = maPhieu,
            MaPhong = resolvedRoomId,
            KyHieuPhong = code,
            PhongHienTai = resolvedCurrentRoom,
            MaCuDan = resolvedResidentId,
            LoaiYeuCau = loai,
            HoTen = req.HoTen.Trim(),
            SoDienThoai = req.SoDienThoai.Trim(),
            SoCanCuoc = req.SoCanCuoc?.Trim(),
            NgayDuKienVaoO = moveInDate.ToString("yyyy-MM-dd"),
            GhiChu = req.GhiChu?.Trim(),
            TrangThai = "ChoDuyet",
            TaoLuc = DateTime.UtcNow,
            CapNhatLuc = DateTime.UtcNow
        };
        _liveRegistrations[maPhieu] = dto;

        var routeSummary = !string.IsNullOrWhiteSpace(resolvedCurrentRoom)
            ? $"{resolvedCurrentRoom} → {code}"
            : code;
        var evt = PushRealtimeEvent(code, "booking_created", $"Có yêu cầu {(loai == "ChuyenPhong" ? "chuyển phòng" : "đăng ký thuê")} {routeSummary} mới từ {dto.HoTen}");
        try
        {
            await _hubContext.Clients.All.SendAsync("BookingRequestCreated", dto);
        }
        catch (Exception hubEx)
        {
            _logger.LogWarning(hubEx, "SignalR broadcast failed for BookingRequestCreated {MaPhieu}.", maPhieu);
        }

        return Ok(new { success = true, item = dto, realtimeEvent = evt });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("dang-ky/{maPhieu}/xu-ly")]
    public async Task<IActionResult> XuLyPhieuDangKy(string maPhieu, [FromBody] ProcessRoomRegistrationDto req)
    {
        if (string.IsNullOrWhiteSpace(maPhieu))
            return BadRequest(new { success = false, message = "Thiếu mã phiếu." });

        var approve = req.TrangThai?.Equals("DaDuyet", StringComparison.OrdinalIgnoreCase) == true || req.Approve;
        var nextStatus = approve ? "DaDuyet" : "TuChoi";
        var rejectReason = approve ? null : (string.IsNullOrWhiteSpace(req.LyDoTuChoi) ? "Phòng hiện không còn trống theo thời gian yêu cầu." : req.LyDoTuChoi.Trim());
        string roomCode = req.KyHieuPhong?.Trim().ToUpperInvariant() ?? "";
        string? currentRoomCode = null;
        string requestType = "ThueMoi";
        string applicantPhone = string.Empty;
        int? targetResidentId = null;
        int? createdContractId = null;
        string? draftContractCode = null;

        if (_liveRegistrations.TryGetValue(maPhieu, out var cachedReg))
        {
            cachedReg.TrangThai = nextStatus;
            cachedReg.LyDoTuChoi = rejectReason;
            cachedReg.CapNhatLuc = DateTime.UtcNow;
            if (string.IsNullOrWhiteSpace(roomCode)) roomCode = cachedReg.KyHieuPhong;
            currentRoomCode = cachedReg.PhongHienTai;
            requestType = cachedReg.LoaiYeuCau;
            applicantPhone = cachedReg.SoDienThoai;
            targetResidentId = cachedReg.MaCuDan;
        }

        try
        {
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                if (conn.State != ConnectionState.Open) await conn.OpenAsync();
                await EnsureFeaturedColumnAsync(conn);

                int dbRoomId = 0;
                using (var cmdGet = conn.CreateCommand())
                {
                    cmdGet.CommandText = @"SELECT ""MaPhong"", ""KyHieuPhong"", ""PhongHienTai"", ""LoaiYeuCau"", ""MaCuDan"", ""SoDienThoai"" FROM ""PhieuDangKyPhong"" WHERE ""MaPhieu"" = @p0 LIMIT 1";
                    AddParam(cmdGet, "@p0", maPhieu);
                    using var r = await cmdGet.ExecuteReaderAsync();
                    if (await r.ReadAsync())
                    {
                        dbRoomId = r.GetInt32(0);
                        roomCode = r.GetString(1);
                        currentRoomCode = r.IsDBNull(2) ? currentRoomCode : r.GetString(2);
                        requestType = r.IsDBNull(3) ? requestType : r.GetString(3);
                        targetResidentId = r.IsDBNull(4) ? targetResidentId : r.GetInt32(4);
                        applicantPhone = r.IsDBNull(5) ? applicantPhone : r.GetString(5);
                    }
                }

                if (approve && dbRoomId > 0)
                {
                    // Chuyển trạng thái phòng sang 'Đang ở' và tạm ẩn nút mở cho thuê (trừ trường hợp phòng ở ghép còn chỗ)
                    using (var cmdRoom = conn.CreateCommand())
                    {
                        cmdRoom.CommandText = @"UPDATE ""Phong"" SET ""TrangThai"" = 'Đang ở', ""DangMoChoThue"" = FALSE, ""CapNhatLuc"" = NOW() WHERE ""MaPhong"" = @p0";
                        AddParam(cmdRoom, "@p0", dbRoomId);
                        await cmdRoom.ExecuteNonQueryAsync();
                    }

                    // Nếu MaCuDan chưa điền trên phiếu đăng ký, đối chiếu từ NguoiDung.SoDienThoai
                    if (!targetResidentId.HasValue && !string.IsNullOrWhiteSpace(applicantPhone))
                    {
                        using var cmdFindRes = conn.CreateCommand();
                        cmdFindRes.CommandText = @"
                            SELECT c.""MaCuDan""
                            FROM ""CuDan"" c
                            INNER JOIN ""NguoiDung"" u ON u.""MaNguoiDung"" = c.""MaNguoiDung""
                            WHERE u.""SoDienThoai"" = @p0
                            LIMIT 1";
                        AddParam(cmdFindRes, "@p0", applicantPhone.Trim());
                        var resObj = await cmdFindRes.ExecuteScalarAsync();
                        if (resObj != null && resObj != DBNull.Value)
                        {
                            targetResidentId = Convert.ToInt32(resObj);
                        }
                    }

                    // Nếu là chuyển phòng, đánh dấu ngày chuyển ra ở hợp đồng cũ trước khi gắn phòng mới
                    if (targetResidentId.HasValue && requestType.Equals("ChuyenPhong", StringComparison.OrdinalIgnoreCase))
                    {
                        using var cmdCloseOld = conn.CreateCommand();
                        cmdCloseOld.CommandText = @"
                            UPDATE ""CuDanHopDong""
                            SET ""NgayChuyenRa"" = CURRENT_DATE
                            WHERE ""MaCuDan"" = @p0 AND ""NgayChuyenRa"" IS NULL";
                        AddParam(cmdCloseOld, "@p0", targetResidentId.Value);
                        await cmdCloseOld.ExecuteNonQueryAsync();
                    }

                    // Kích hoạt hợp đồng chính thức 'Đang hiệu lực' (hoặc gắn vào hợp đồng ở ghép đang hiệu lực của phòng)
                    draftContractCode = $"HD-{DateTime.UtcNow:yyyyMMdd}-{Random.Shared.Next(100, 999)}";
                    try
                    {
                        using (var cmdExisting = conn.CreateCommand())
                        {
                            cmdExisting.CommandText = @"
                                SELECT ""MaHopDong""
                                FROM ""HopDong""
                                WHERE ""MaPhong"" = @p0 AND ""TrangThai"" = 'Đang hiệu lực'
                                ORDER BY ""MaHopDong"" DESC
                                LIMIT 1";
                            AddParam(cmdExisting, "@p0", dbRoomId);
                            var existingObj = await cmdExisting.ExecuteScalarAsync();
                            if (existingObj != null && existingObj != DBNull.Value)
                            {
                                createdContractId = Convert.ToInt32(existingObj);
                            }
                        }

                        if (!createdContractId.HasValue)
                        {
                            using var cmdHd = conn.CreateCommand();
                            cmdHd.CommandText = @"
                                INSERT INTO ""HopDong"" (""SoHopDong"", ""MaPhong"", ""NgayBatDau"", ""NgayKetThuc"", ""TienThueHangThang"", ""TienDatCoc"", ""TrangThai"", ""NguoiTao"")
                                SELECT @p0, p.""MaPhong"", CURRENT_DATE, CURRENT_DATE + INTERVAL '12 months', p.""GiaThue"", p.""GiaThue"" * 2, 'Đang hiệu lực',
                                       COALESCE((SELECT ""MaNguoiDung"" FROM ""NguoiDung"" ORDER BY ""MaNguoiDung"" LIMIT 1), 1)
                                FROM ""Phong"" p
                                WHERE p.""MaPhong"" = @p1
                                RETURNING ""MaHopDong""";
                            AddParam(cmdHd, "@p0", draftContractCode);
                            AddParam(cmdHd, "@p1", dbRoomId);
                            var hdObj = await cmdHd.ExecuteScalarAsync();
                            if (hdObj != null && hdObj != DBNull.Value)
                            {
                                createdContractId = Convert.ToInt32(hdObj);
                            }
                        }

                        if (createdContractId.HasValue && targetResidentId.HasValue)
                        {
                            using var cmdLink = conn.CreateCommand();
                            cmdLink.CommandText = @"
                                INSERT INTO ""CuDanHopDong"" (""MaHopDong"", ""MaCuDan"", ""LaDaiDien"", ""NgayChuyenVao"")
                                VALUES (
                                    @hdId,
                                    @cuDanId,
                                    NOT EXISTS (SELECT 1 FROM ""CuDanHopDong"" WHERE ""MaHopDong"" = @hdId AND ""NgayChuyenRa"" IS NULL),
                                    CURRENT_DATE
                                )
                                ON CONFLICT DO NOTHING";
                            AddParam(cmdLink, "@hdId", createdContractId.Value);
                            AddParam(cmdLink, "@cuDanId", targetResidentId.Value);
                            await cmdLink.ExecuteNonQueryAsync();
                        }
                    }
                    catch (Exception hdEx)
                    {
                        _logger.LogWarning(hdEx, "Could not create/link active HopDong for registration {MaPhieu}.", maPhieu);
                    }
                }

                using var cmdUpd = conn.CreateCommand();
                cmdUpd.CommandText = @"
                    UPDATE ""PhieuDangKyPhong""
                    SET ""TrangThai"" = @p1,
                        ""LyDoTuChoi"" = @p2,
                        ""MaHopDongTao"" = COALESCE(@p3, ""MaHopDongTao""),
                        ""CapNhatLuc"" = NOW()
                    WHERE ""MaPhieu"" = @p0";
                AddParam(cmdUpd, "@p0", maPhieu);
                AddParam(cmdUpd, "@p1", nextStatus);
                AddParam(cmdUpd, "@p2", rejectReason);
                AddParam(cmdUpd, "@p3", createdContractId);
                await cmdUpd.ExecuteNonQueryAsync();
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to process PhieuDangKyPhong {MaPhieu}.", maPhieu);
            return StatusCode(500, new { success = false, message = "Không thể xử lý phiếu đăng ký phòng trong CSDL." });
        }

        // Gửi thông báo ngược về cho cư dân vào bảng ThongBao
        try
        {
            int? recipientUserId = null;
            if (targetResidentId.HasValue)
            {
                recipientUserId = await _db.CuDans.AsNoTracking()
                    .Where(c => c.MaCuDan == targetResidentId.Value)
                    .Select(c => (int?)c.MaNguoiDung)
                    .FirstOrDefaultAsync();
            }
            if (!recipientUserId.HasValue && !string.IsNullOrWhiteSpace(applicantPhone))
            {
                recipientUserId = await _db.NguoiDungs.AsNoTracking()
                    .Where(u => u.SoDienThoai == applicantPhone)
                    .Select(u => (int?)u.MaNguoiDung)
                    .FirstOrDefaultAsync();
            }

            int actorUserId = 1;
            if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var parsedActor) && parsedActor > 0)
            {
                actorUserId = parsedActor;
            }
            else
            {
                var firstUser = await _db.NguoiDungs.AsNoTracking().Select(u => u.MaNguoiDung).FirstOrDefaultAsync();
                if (firstUser > 0) actorUserId = firstUser;
            }

            var actionLabel = requestType.Equals("ChuyenPhong", StringComparison.OrdinalIgnoreCase)
                ? (!string.IsNullOrWhiteSpace(currentRoomCode) ? $"chuyển phòng {currentRoomCode} → {roomCode}" : $"chuyển sang phòng {roomCode}")
                : $"thuê phòng {roomCode}";

            var notifTitle = approve
                ? $"Phiếu {maPhieu} đã được duyệt ({roomCode})"
                : $"Phiếu {maPhieu} không được duyệt ({roomCode})";
            var notifBody = approve
                ? $"Yêu cầu {actionLabel} (mã phiếu {maPhieu}) đã được Ban Quản Lý duyệt. Phòng {roomCode} đã được giữ chỗ" +
                  (!string.IsNullOrWhiteSpace(draftContractCode) ? $" và khởi tạo bản nháp hợp đồng {draftContractCode}." : ".")
                : $"Yêu cầu {actionLabel} (mã phiếu {maPhieu}) đã bị từ chối. Lý do: {rejectReason}";

            if (await _db.NguoiDungs.AnyAsync(u => u.MaNguoiDung == actorUserId))
            {
                _db.ThongBaos.Add(new SmartStay.Web.Models.ThongBao
                {
                    TieuDe = notifTitle,
                    NoiDung = notifBody,
                    PhamViNhan = recipientUserId.HasValue ? "CaNhan" : "ToanHeThong",
                    MaNguoiNhan = recipientUserId,
                    TrangThai = "DaCongBo",
                    ThoiDiemCongBo = DateTime.UtcNow,
                    NguoiTao = actorUserId,
                    ThoiDiemTao = DateTime.UtcNow
                });
                await _db.SaveChangesAsync();
            }
        }
        catch (Exception notifEx)
        {
            _logger.LogWarning(notifEx, "Could not create ThongBao for registration {MaPhieu}.", maPhieu);
        }

        if (approve && !string.IsNullOrWhiteSpace(roomCode) && _liveListings.TryGetValue(roomCode, out var liveRoom))
        {
            liveRoom.TrangThai = "Đã đặt";
            liveRoom.DangMoChoThue = false;
            liveRoom.CapNhatLuc = DateTime.UtcNow;
        }

        if (_liveRegistrations.TryGetValue(maPhieu, out var regUpdated))
        {
            regUpdated.MaHopDongTao = createdContractId;
            regUpdated.DraftContractCode = draftContractCode;
            regUpdated.LyDoTuChoi = rejectReason;
        }

        var msg = approve
            ? $"Phòng {roomCode} đã được duyệt giữ chỗ & tạo bản nháp hợp đồng ({draftContractCode ?? maPhieu})"
            : $"Phiếu đăng ký {maPhieu} cho phòng {roomCode} đã bị từ chối: {rejectReason}";
        var evt = PushRealtimeEvent(roomCode, approve ? "booking_approved" : "booking_rejected", msg);

        try
        {
            await _hubContext.Clients.All.SendAsync("RoomListingUpdated", new
            {
                RoomCode = roomCode,
                Status = approve ? "Đã đặt" : "Trống",
                Message = msg,
                Seq = evt.Seq,
                UpdatedAt = evt.UpdatedAt
            });
            await _hubContext.Clients.All.SendAsync("BookingRequestProcessed", new
            {
                MaPhieu = maPhieu,
                TrangThai = nextStatus,
                KyHieuPhong = roomCode,
                LyDoTuChoi = rejectReason,
                DraftContractCode = draftContractCode
            });
        }
        catch (Exception hubEx)
        {
            _logger.LogWarning(hubEx, "SignalR broadcast failed during XuLyPhieuDangKy {MaPhieu}.", maPhieu);
        }

        return Ok(new
        {
            success = true,
            maPhieu,
            trangThai = nextStatus,
            kyHieuPhong = roomCode,
            phongHienTai = currentRoomCode,
            lyDoTuChoi = rejectReason,
            maHopDongTao = createdContractId,
            draftContractCode,
            realtimeEvent = evt
        });
    }
}

public class RoomDiscoveryEventDto
{
    public long Seq { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string EventType { get; set; } = "room_updated";
    public string Message { get; set; } = string.Empty;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

public class RoomListingDto
{
    public int MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string TieuDe { get; set; } = string.Empty;
    public string LoaiPhong { get; set; } = string.Empty;
    public int SoTang { get; set; }
    public decimal DienTich { get; set; }
    public int SucChua { get; set; }
    public decimal GiaThue { get; set; }
    public string TrangThai { get; set; } = "Trống";
    public string MoTa { get; set; } = string.Empty;
    public List<string> TienIchNoiBat { get; set; } = new();
    public bool DangMoChoThue { get; set; } = true;
    public bool LaPhongNoiBat { get; set; }
    public int LuotXem { get; set; } = 20;
    public double DiemDanhGia { get; set; } = 4.8;
    public List<string> HinhAnhUrls { get; set; } = new();
    public string? VideoTourUrl { get; set; }
    public DateTime CapNhatLuc { get; set; } = DateTime.UtcNow;
}

public class UpdateRoomDiscoveryDto
{
    public int MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string? TieuDe { get; set; }
    public string? LoaiPhong { get; set; }
    public int SoTang { get; set; }
    public decimal DienTich { get; set; }
    public int SucChua { get; set; }
    public decimal GiaThue { get; set; }
    public string? TrangThai { get; set; }
    public string? MoTa { get; set; }
    public List<string>? TienIchNoiBat { get; set; }
    public bool? DangMoChoThue { get; set; }
    public bool? LaPhongNoiBat { get; set; }
    public List<string>? HinhAnhUrls { get; set; }
    public string? VideoTourUrl { get; set; }
}

public class QuickToggleRoomListingDto
{
    public string KyHieuPhong { get; set; } = string.Empty;
    public bool? DangMoChoThue { get; set; }
    public bool? LaPhongNoiBat { get; set; }
}

public class RoomRegistrationDto
{
    public string MaPhieu { get; set; } = string.Empty;
    public int MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string? PhongHienTai { get; set; }
    public int? MaCuDan { get; set; }
    public int? UserId { get; set; }
    public string LoaiYeuCau { get; set; } = "ThueMoi";
    public string HoTen { get; set; } = string.Empty;
    public string SoDienThoai { get; set; } = string.Empty;
    public string? SoCanCuoc { get; set; }
    public string NgayDuKienVaoO { get; set; } = string.Empty;
    public string? GhiChu { get; set; }
    public string TrangThai { get; set; } = "ChoDuyet";
    public string? LyDoTuChoi { get; set; }
    public int? MaHopDongTao { get; set; }
    public string? DraftContractCode { get; set; }
    public DateTime TaoLuc { get; set; } = DateTime.UtcNow;
    public DateTime CapNhatLuc { get; set; } = DateTime.UtcNow;
}

public class CreateRoomRegistrationDto
{
    public string? MaPhieu { get; set; }
    public int? MaPhong { get; set; }
    public string KyHieuPhong { get; set; } = string.Empty;
    public string? PhongHienTai { get; set; }
    public int? MaCuDan { get; set; }
    public string? LoaiYeuCau { get; set; }
    public string HoTen { get; set; } = string.Empty;
    public string SoDienThoai { get; set; } = string.Empty;
    public string? SoCanCuoc { get; set; }
    public string? NgayDuKienVaoO { get; set; }
    public string? GhiChu { get; set; }
}

public class ProcessRoomRegistrationDto
{
    public bool Approve { get; set; }
    public string? TrangThai { get; set; }
    public string? KyHieuPhong { get; set; }
    public string? LyDoTuChoi { get; set; }
}
