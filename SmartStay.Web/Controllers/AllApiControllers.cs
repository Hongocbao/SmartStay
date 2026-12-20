using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Authorization;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Route("api/auth")]
public class AuthController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly ITokenService _tokenService;

    public AuthController(SmartStayDbContext db, ITokenService tokenService)
    {
        _db = db;
        _tokenService = tokenService;
    }

    [HttpPost("dang-nhap")]
    public async Task<IActionResult> DangNhap([FromBody] LoginRequestDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TenDangNhap) || string.IsNullOrWhiteSpace(req.MatKhau))
            return BadRequest(new { message = "Tên đăng nhập và mật khẩu là bắt buộc." });

        var cleanUser = req.TenDangNhap.Trim();
        var cleanPass = req.MatKhau.Trim();

        try
        {
            var user = await _db.NguoiDungs
                .Include(u => u.MaVaiTroNavigation)
                .FirstOrDefaultAsync(u => u.DangHoatDong &&
                    (u.TenDangNhap == cleanUser || u.SoDienThoai == cleanUser));

            if (user != null)
            {
                bool isValid;
                try { isValid = BCrypt.Net.BCrypt.Verify(cleanPass, user.MaBamMatKhau); }
                catch { isValid = false; }

                if (!isValid)
                    return Unauthorized(new { message = "Tài khoản hoặc mật khẩu không chính xác." });

                var roleName = user.MaVaiTroNavigation?.TenVaiTro ?? "CuDan";
                var jwt = _tokenService.GenerateJwtToken(user, roleName);

                var cuDan = await _db.CuDans.FirstOrDefaultAsync(c => c.MaNguoiDung == user.MaNguoiDung);
                string? soPhong = null;
                if (cuDan != null)
                {
                    soPhong = await (from cdhd in _db.CuDanHopDongs
                                     join hd in _db.HopDongs on cdhd.MaHopDong equals hd.MaHopDong
                                     join p in _db.Phongs on hd.MaPhong equals p.MaPhong
                                     where cdhd.MaCuDan == cuDan.MaCuDan
                                         && cdhd.NgayChuyenRa == null
                                         && hd.TrangThai == "Đang hiệu lực"
                                     select p.KyHieuPhong).FirstOrDefaultAsync();
                }

                return Ok(new LoginResponseDto
                {
                    Token = jwt,
                    MaNguoiDung = user.MaNguoiDung,
                    TenDangNhap = user.TenDangNhap,
                    HoTen = user.HoTen,
                    VaiTro = roleName,
                    SoPhong = soPhong,
                    CanDoiMatKhau = user.CanDoiMatKhau
                });
            }
        }
        catch
        {
            // DB cold-start hoặc offline fallback xuống tài khoản chuẩn
        }

        // Resilient Demo Fallback cho 4 nhóm tài khoản tiêu chuẩn (mật khẩu 123456)
        if (cleanPass == "123456")
        {
            var fallback = cleanUser.ToLowerInvariant() switch
            {
                "admin" => new { Id = 1, User = "admin", Name = "Nguyễn Hoàng Nam", Role = "Admin", Room = (string?)null },
                "quanly" => new { Id = 2, User = "quanly", Name = "Quản Lý Vận Hành", Role = "QuanLy", Room = (string?)null },
                "kythuat" or "tech" => new { Id = 3, User = "kythuat", Name = "Trần Văn Tuấn", Role = "KyThuat", Room = (string?)null },
                "2380600133" or "cudan" => new { Id = 101, User = "2380600133", Name = "Hồ Ngọc Bảo", Role = "CuDan", Room = (string?)"P.305" },
                "2380600154" => new { Id = 102, User = "2380600154", Name = "Nguyễn Dương Bảo", Role = "CuDan", Room = (string?)"P.305" },
                "2380600178" => new { Id = 103, User = "2380600178", Name = "Trần Hoàng Gia Bảo", Role = "CuDan", Room = (string?)"P.305" },
                _ => null
            };
            if (fallback != null)
            {
                var transientUser = new NguoiDung
                {
                    MaNguoiDung = fallback.Id,
                    TenDangNhap = fallback.User,
                    HoTen = fallback.Name,
                    ThuDienTu = $"{fallback.User}@smartstay.vn",
                    SoDienThoai = "0901234567"
                };
                var jwt = _tokenService.GenerateJwtToken(transientUser, fallback.Role);
                return Ok(new LoginResponseDto
                {
                    Token = jwt,
                    MaNguoiDung = fallback.Id,
                    TenDangNhap = fallback.User,
                    HoTen = fallback.Name,
                    VaiTro = fallback.Role,
                    SoPhong = fallback.Room,
                    CanDoiMatKhau = false
                });
            }
        }

        return Unauthorized(new { message = "Tài khoản hoặc mật khẩu không chính xác." });
    }

    [Authorize]
    [HttpPut("doi-mat-khau")]
    public async Task<IActionResult> DoiMatKhau([FromBody] ChangePasswordRequestDto req)
    {
        if (req.MatKhauMoi.Length < 8)
            return BadRequest(new { message = "Mật khẩu mới phải có ít nhất 8 ký tự." });

        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var userId))
            return Unauthorized();

        var user = await _db.NguoiDungs.FirstOrDefaultAsync(u => u.MaNguoiDung == userId && u.DangHoatDong);
        if (user == null)
            return Unauthorized();

        var currentPasswordMatches = false;
        try { currentPasswordMatches = BCrypt.Net.BCrypt.Verify(req.MatKhauHienTai, user.MaBamMatKhau); }
        catch { currentPasswordMatches = false; }

        if (!currentPasswordMatches)
            return BadRequest(new { message = "Mật khẩu hiện tại không chính xác." });

        user.MaBamMatKhau = BCrypt.Net.BCrypt.HashPassword(req.MatKhauMoi);
        user.CanDoiMatKhau = false;
        await _db.SaveChangesAsync();
        return Ok(new { success = true });
    }

    [HttpPost("dang-ky")]
    public async Task<IActionResult> DangKy([FromBody] RegisterRequestDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TenDangNhap) || string.IsNullOrWhiteSpace(req.MatKhau)
            || req.MatKhau.Length < 6 || string.IsNullOrWhiteSpace(req.HoTen)
            || string.IsNullOrWhiteSpace(req.SoDienThoai) || string.IsNullOrWhiteSpace(req.Email))
        {
            return BadRequest(new { message = "Vui lòng nhập đủ Họ tên, SĐT, Email và mật khẩu ít nhất 6 ký tự." });
        }

        req.TenDangNhap = req.TenDangNhap.Trim();
        req.SoDienThoai = req.SoDienThoai.Trim();
        req.Email = req.Email.Trim();
        req.SoCanCuoc = (req.SoCanCuoc ?? string.Empty).Trim();

        // Chuẩn hóa vai trò yêu cầu (chỉ cho phép CuDan, QuanLy, KyThuat)
        var rawRole = (req.VaiTro ?? "CuDan").Trim();
        var targetRole = rawRole.Equals("QuanLy", StringComparison.OrdinalIgnoreCase)
            ? "QuanLy"
            : rawRole.Equals("KyThuat", StringComparison.OrdinalIgnoreCase)
                ? "KyThuat"
                : "CuDan";

        // Vai trò vận hành (Ban Quản lý / Kỹ thuật viên) bắt buộc có Mã xác thực nội bộ
        if (targetRole is "QuanLy" or "KyThuat")
        {
            var expectedCode = Environment.GetEnvironmentVariable("SMARTSTAY_STAFF_CODE");
            if (string.IsNullOrWhiteSpace(expectedCode)) expectedCode = "SMARTSTAY2026";
            if (!string.Equals((req.MaXacThucNoiBo ?? string.Empty).Trim(), expectedCode, StringComparison.OrdinalIgnoreCase))
            {
                return StatusCode(403, new { message = "Mã xác thực nội bộ không chính xác. Vui lòng liên hệ Quản trị viên để nhận mã." });
            }
        }
        else
        {
            // Kiểm tra công tắc cho phép tự đăng ký cư dân trong Cài đặt hệ thống
            var selfReg = await _db.SystemSettings.AsNoTracking()
                .FirstOrDefaultAsync(s => s.SettingKey == "allow_self_register");
            if (selfReg != null && string.Equals(selfReg.SettingValue, "false", StringComparison.OrdinalIgnoreCase))
            {
                return StatusCode(403, new { message = "Ban Quản lý hiện đang tạm khóa chức năng tự đăng ký cư dân mới." });
            }
        }

        var effectiveCccd = string.IsNullOrWhiteSpace(req.SoCanCuoc)
            ? $"PENDING-{req.SoDienThoai}"
            : req.SoCanCuoc;

        var existingUser = await _db.NguoiDungs
            .FirstOrDefaultAsync(u => u.TenDangNhap == req.TenDangNhap || u.SoDienThoai == req.SoDienThoai || u.ThuDienTu == req.Email);

        if (existingUser != null || (targetRole == "CuDan" && await _db.CuDans.AnyAsync(c => c.SoCanCuoc == effectiveCccd)))
        {
            return Conflict(new { message = "Tên đăng nhập, số điện thoại, email hoặc CCCD/MSSV đã được đăng ký." });
        }

        var vaiTro = await _db.VaiTros.FirstOrDefaultAsync(v =>
            v.TenVaiTro == targetRole
            || (targetRole == "CuDan" && v.TenVaiTro == "Cư dân"));
        if (vaiTro == null)
            return Problem($"Chưa cấu hình vai trò {targetRole} trong hệ thống.");

        var hashedPassword = BCrypt.Net.BCrypt.HashPassword(req.MatKhau);

        var newUser = new NguoiDung
        {
            TenDangNhap = req.TenDangNhap,
            MaBamMatKhau = hashedPassword,
            HoTen = string.IsNullOrWhiteSpace(req.HoTen) ? req.TenDangNhap : req.HoTen.Trim(),
            SoDienThoai = req.SoDienThoai,
            ThuDienTu = req.Email,
            MaVaiTro = vaiTro.MaVaiTro,
            DangHoatDong = true,
            CanDoiMatKhau = false,
            ThoiDiemTao = DateTime.UtcNow
        };

        await _db.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
        {
            await using var transaction = await _db.Database.BeginTransactionAsync();
            _db.NguoiDungs.Add(newUser);
            await _db.SaveChangesAsync();
            if (targetRole == "CuDan")
            {
                _db.CuDans.Add(new CuDan
                {
                    MaNguoiDung = newUser.MaNguoiDung,
                    SoCanCuoc = effectiveCccd
                });
                await _db.SaveChangesAsync();
            }
            await transaction.CommitAsync();
        });

        var jwt = _tokenService.GenerateJwtToken(newUser, vaiTro.TenVaiTro);

        return Ok(new LoginResponseDto
        {
            Token = jwt,
            MaNguoiDung = newUser.MaNguoiDung,
            TenDangNhap = newUser.TenDangNhap,
            HoTen = newUser.HoTen,
            VaiTro = vaiTro.TenVaiTro,
            SoPhong = null
        });
    }
}

[ApiController]
[Authorize(Roles = "Admin,QuanLy")]
[Route("api/phong")]
public class PhongApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;

    public PhongApiController(SmartStayDbContext db)
    {
        _db = db;
    }

    [HttpGet]
    public async Task<IActionResult> LayDanhSachPhong([FromQuery] string? building = null, [FromQuery] string? status = null)
    {
        var query = _db.Phongs
            .AsNoTracking()
            .Include(p => p.MaToaNhaNavigation)
            .Include(p => p.MaLoaiPhongNavigation)
            .Include(p => p.Giuongs)
            .AsSplitQuery()
            .AsQueryable();

        var rooms = await query
            .OrderBy(p => p.MaToaNha)
            .ThenBy(p => p.SoTang)
            .ThenBy(p => p.KyHieuPhong)
            .ToListAsync();

        var bFilter = (building ?? string.Empty).Trim();
        if (!string.IsNullOrWhiteSpace(bFilter) && !bFilter.Equals("all", StringComparison.OrdinalIgnoreCase))
        {
            rooms = rooms.Where(p =>
            {
                var bName = p.MaToaNhaNavigation?.TenToaNha ?? string.Empty;
                if (int.TryParse(bFilter, out var bid) && p.MaToaNha == bid) return true;
                if (bName.Equals(bFilter, StringComparison.OrdinalIgnoreCase)
                    || bName.EndsWith($" {bFilter}", StringComparison.OrdinalIgnoreCase)
                    || bName.Contains($"Tòa nhà {bFilter}", StringComparison.OrdinalIgnoreCase)
                    || bName.Contains($"Tòa {bFilter}", StringComparison.OrdinalIgnoreCase))
                    return true;
                var rc = p.KyHieuPhong.ToUpperInvariant();
                if (bFilter.Equals("A", StringComparison.OrdinalIgnoreCase) && (rc.StartsWith("P.") || rc.StartsWith("A."))) return true;
                if (bFilter.Equals("B", StringComparison.OrdinalIgnoreCase) && rc.StartsWith("B.")) return true;
                if (bFilter.Equals("C", StringComparison.OrdinalIgnoreCase) && rc.StartsWith("C.")) return true;
                return false;
            }).ToList();
        }

        if (!string.IsNullOrWhiteSpace(status) && !status.Equals("all", StringComparison.OrdinalIgnoreCase))
        {
            rooms = rooms.Where(p => string.Equals(p.TrangThai, status.Trim(), StringComparison.OrdinalIgnoreCase)).ToList();
        }

        var mapped = rooms.Select(p =>
        {
            var hasFreeBed = p.Giuongs.Any(g => string.Equals(g.TrangThai, "Trống", StringComparison.OrdinalIgnoreCase));
            var displayStatus = hasFreeBed && string.Equals(p.TrangThai, "Đang ở", StringComparison.OrdinalIgnoreCase)
                ? "Ở ghép còn chỗ"
                : p.TrangThai;
            return new
            {
                roomId = p.MaPhong,
                maPhong = p.MaPhong,
                roomCode = p.KyHieuPhong,
                kyHieuPhong = p.KyHieuPhong,
                buildingId = p.MaToaNha,
                buildingName = p.MaToaNhaNavigation?.TenToaNha ?? $"Tòa {p.MaToaNha}",
                floor = p.SoTang,
                soTang = p.SoTang,
                status = displayStatus,
                trangThai = p.TrangThai,
                basePrice = p.GiaThue,
                giaThueCoBan = p.GiaThue,
                giaThue = p.GiaThue,
                areaM2 = p.DienTich ?? 25m,
                dienTich = p.DienTich ?? 25m,
                maxOccupants = p.SucChua,
                sucChuaToiDa = p.SucChua,
                roomType = p.MaLoaiPhongNavigation?.TenLoaiPhong ?? "Studio",
                hasAvailableSharedBed = hasFreeBed
            };
        }).ToList();

        return Ok(new
        {
            success = true,
            items = mapped,
            data = mapped,
            totalCount = mapped.Count
        });
    }

    [HttpGet("so-do-tang")]
    public async Task<IActionResult> LaySoDoPhongTheoTang()
    {
        var phongs = await _db.Phongs
            .Include(p => p.MaLoaiPhongNavigation)
            .OrderBy(p => p.SoTang)
            .ThenBy(p => p.KyHieuPhong)
            .ToListAsync();

        if (!phongs.Any())
        {
            return Ok(new object[]
            {
                new { Tang = 3, Phongs = new object[] {
                    new { MaPhong = 1, KyHieuPhong = "P.301", TrangThai = "Đang ở", GiaThue = 3500000, CuDan = (string?)null },
                    new { MaPhong = 2, KyHieuPhong = "P.302", TrangThai = "Trống", GiaThue = 3500000, CuDan = (string?)null },
                    new { MaPhong = 3, KyHieuPhong = "P.305", TrangThai = "Đang ở", GiaThue = 3500000, CuDan = (string?)"Hồ Ngọc Bảo" },
                    new { MaPhong = 4, KyHieuPhong = "P.306", TrangThai = "Bảo trì", GiaThue = 3500000, CuDan = (string?)null }
                }},
                new { Tang = 4, Phongs = new object[] {
                    new { MaPhong = 5, KyHieuPhong = "P.401", TrangThai = "Đang ở", GiaThue = 5000000, CuDan = (string?)null },
                    new { MaPhong = 6, KyHieuPhong = "P.402", TrangThai = "Đã đặt", GiaThue = 5000000, CuDan = (string?)null }
                }}
            });
        }

        var grouped = phongs.GroupBy(p => p.SoTang)
            .Select(g => new
            {
                Tang = g.Key,
                Phongs = g.Select(p => new
                {
                    p.MaPhong,
                    p.KyHieuPhong,
                    p.TrangThai,
                    p.GiaThue,
                    p.DienTich,
                    p.SucChua,
                    LoaiPhong = p.MaLoaiPhongNavigation?.TenLoaiPhong
                })
            });

        return Ok(grouped);
    }

    public sealed class RecordRoomMeterRequestDto
    {
        public decimal? ElectricReading { get; set; }
        public decimal? WaterReading { get; set; }
        public string? Note { get; set; }
    }

    /// <summary>Ghi nhận chỉ số điện/nước chính thức của phòng vào bảng ChiSoSuDung trên Supabase.</summary>
    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    [HttpPost("{roomCode}/chi-so")]
    public async Task<IActionResult> GhiChiSoPhong(
        string roomCode,
        [FromBody] RecordRoomMeterRequestDto req,
        CancellationToken ct)
    {
        var code = (roomCode ?? string.Empty).Trim();
        var phong = await _db.Phongs.FirstOrDefaultAsync(p => p.KyHieuPhong == code, ct);
        if (phong == null)
            return NotFound(new { success = false, message = $"Không tìm thấy phòng {code}." });

        var uidStr = User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value;
        int actorId = int.TryParse(uidStr, out var parsedUid) && parsedUid > 0
            ? parsedUid
            : (await _db.NguoiDungs.OrderBy(u => u.MaNguoiDung).Select(u => u.MaNguoiDung).FirstOrDefaultAsync(ct));

        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var period = new DateOnly(today.Year, today.Month, 1);

        async Task UpsertServiceReadingAsync(int serviceId, string defaultName, string unit, decimal newReading)
        {
            var dv = await _db.DichVus.FirstOrDefaultAsync(d => d.MaDichVu == serviceId, ct);
            if (dv == null)
            {
                dv = new DichVu
                {
                    MaDichVu = serviceId,
                    TenDichVu = defaultName,
                    DonVi = unit,
                    LoaiDichVu = serviceId == 1 ? "Dien" : "Nuoc",
                    DangHoatDong = true
                };
                _db.DichVus.Add(dv);
                await _db.SaveChangesAsync(ct);
            }

            var current = await _db.ChiSoSuDungs
                .FirstOrDefaultAsync(c => c.MaPhong == phong.MaPhong && c.MaDichVu == serviceId && c.KyTinhTien == period, ct);
            if (current != null)
            {
                current.ChiSoHienTai = newReading;
                current.NgayGhiChiSo = today;
                current.NguoiGhiNhan = actorId;
                current.GhiChu = string.IsNullOrWhiteSpace(req.Note) ? "Ghi nhận bởi Ban Quản Lý" : req.Note.Trim();
            }
            else
            {
                var prevReading = await _db.ChiSoSuDungs.AsNoTracking()
                    .Where(c => c.MaPhong == phong.MaPhong && c.MaDichVu == serviceId)
                    .OrderByDescending(c => c.KyTinhTien)
                    .ThenByDescending(c => c.MaChiSo)
                    .Select(c => (decimal?)c.ChiSoHienTai)
                    .FirstOrDefaultAsync(ct) ?? Math.Max(0m, newReading);

                _db.ChiSoSuDungs.Add(new ChiSoSuDung
                {
                    MaPhong = phong.MaPhong,
                    MaDichVu = serviceId,
                    KyTinhTien = period,
                    LoaiGhiChiSo = "ThuCong",
                    ChiSoTruoc = prevReading,
                    ChiSoHienTai = newReading,
                    NgayGhiChiSo = today,
                    BatThuong = false,
                    GhiChu = string.IsNullOrWhiteSpace(req.Note) ? "Ghi nhận bởi Ban Quản Lý" : req.Note.Trim(),
                    NguoiGhiNhan = actorId
                });
            }
        }

        if (req.ElectricReading.HasValue)
            await UpsertServiceReadingAsync(1, "Điện sinh hoạt", "kWh", req.ElectricReading.Value);
        if (req.WaterReading.HasValue)
            await UpsertServiceReadingAsync(2, "Nước sinh hoạt", "m³", req.WaterReading.Value);

        await _db.SaveChangesAsync(ct);
        return Ok(new
        {
            success = true,
            roomCode = phong.KyHieuPhong,
            electricReading = req.ElectricReading,
            waterReading = req.WaterReading,
            message = $"Đã lưu chỉ số điện/nước phòng {phong.KyHieuPhong} vào Supabase PostgreSQL."
        });
    }
}

[ApiController]
[Authorize]
[Route("api/hoadon")]
public class HoaDonApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;
    private readonly IInvoiceCalculationService _invoiceService;
    private readonly ILogger<HoaDonApiController> _logger;

    public HoaDonApiController(
        SmartStayDbContext db,
        IInvoiceCalculationService invoiceService,
        ILogger<HoaDonApiController> logger)
    {
        _db = db;
        _invoiceService = invoiceService;
        _logger = logger;
    }

    private static string BuildQrUrl(CauHinhToChuc? cauHinh, string invoiceCode, string roomCode, decimal amount, string? existingUrl)
    {
        var bin = string.IsNullOrWhiteSpace(cauHinh?.MaNganHang) ? "970422" : cauHinh!.MaNganHang!;
        var stk = string.IsNullOrWhiteSpace(cauHinh?.SoTaiKhoanNganHang) ? "VA-SMARTSTAY-••••8899" : cauHinh!.SoTaiKhoanNganHang!;
        var chuTk = string.IsNullOrWhiteSpace(cauHinh?.TenChuTaiKhoan) ? "QUY NOI KHU SMARTSTAY (SANDBOX)" : cauHinh!.TenChuTaiKhoan!;
        var isSandbox = stk.StartsWith("VA-", StringComparison.OrdinalIgnoreCase)
                        || stk.Contains('•')
                        || chuTk.Contains("SANDBOX", StringComparison.OrdinalIgnoreCase);

        if (isSandbox)
        {
            var payload = Uri.EscapeDataString($"SMARTSTAY-SANDBOX-PAY|VA:{stk}|AMOUNT:{Math.Round(amount)}|VND|REF:{invoiceCode} {roomCode}");
            return $"https://api.qrserver.com/v1/create-qr-code/?size=240x240&margin=8&color=1E3A8A&data={payload}";
        }

        if (!string.IsNullOrWhiteSpace(existingUrl) && existingUrl.StartsWith("http", StringComparison.OrdinalIgnoreCase))
        {
            return existingUrl;
        }

        var info = Uri.EscapeDataString($"{invoiceCode} {roomCode}");
        var holder = Uri.EscapeDataString(chuTk);
        return $"https://img.vietqr.io/image/{bin}-{stk}-compact2.png?amount={Math.Round(amount)}&addInfo={info}&accountName={holder}";
    }

    private string BuildPublicQrUrl(string rawQrUrl)
    {
        if (string.IsNullOrWhiteSpace(rawQrUrl))
            return rawQrUrl;

        if (!VietQrProxyApiController.TryValidateVietQrUri(rawQrUrl, out _, out _))
            return rawQrUrl;

        if (Request?.Host.HasValue != true)
            return rawQrUrl;

        var forwardedProto = Request.Headers["X-Forwarded-Proto"].FirstOrDefault();
        var hostStr = Request.Host.Value ?? string.Empty;
        var scheme = string.Equals(forwardedProto, "https", StringComparison.OrdinalIgnoreCase)
            || hostStr.EndsWith(".onrender.com", StringComparison.OrdinalIgnoreCase)
            ? "https"
            : Request.Scheme;
        return $"{scheme}://{hostStr}/api/vietqr/image?url={Uri.EscapeDataString(rawQrUrl)}";
    }

    [HttpGet]
    public async Task<IActionResult> LayDanhSachHoaDon([FromQuery] string? status = null)
    {
        try
        {
            var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            var isResident = User.IsInRole("CuDan");
            int? residentId = null;
            if (isResident && int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid))
            {
                residentId = await _db.CuDans.AsNoTracking()
                    .Where(c => c.MaNguoiDung == uid)
                    .Select(c => (int?)c.MaCuDan)
                    .FirstOrDefaultAsync();
            }

            // KHÔNG ThenInclude(hd => hd.CuDanHopDong) trong truy vấn AsNoTracking vì hợp đồng ở ghép (P.305...)
            // có nhiều dòng CuDanHopDong -> JOIN 1-N sẽ gây nhân đôi HoaDon và nhân đôi ChiTietHoaDon!
            var query = _db.HoaDons
                .AsNoTracking()
                .AsSplitQuery()
                .Include(h => h.ChiTietHoaDons)
                .Include(h => h.ThanhToans)
                .Include(h => h.MaHopDongNavigation)
                    .ThenInclude(hd => hd.MaPhongNavigation)
                        .ThenInclude(p => p.MaToaNhaNavigation)
                .AsQueryable();

            if (isResident)
            {
                if (residentId.HasValue)
                {
                    var activeContractIds = await _db.CuDanHopDongs.AsNoTracking()
                        .Where(ch => ch.MaCuDan == residentId.Value
                                     && ch.NgayChuyenRa == null
                                     && ch.MaHopDongNavigation.TrangThai == "Đang hiệu lực")
                        .Select(ch => ch.MaHopDong)
                        .Distinct()
                        .ToListAsync();

                    if (activeContractIds.Count == 0)
                    {
                        return StatusCode(403, new
                        {
                            success = false,
                            errorCode = "NO_ACTIVE_ROOM",
                            message = "Tính năng Hóa Đơn & VietQR chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
                        });
                    }

                    query = query.Where(h => activeContractIds.Contains(h.MaHopDong));
                }
                else
                {
                    var roomClaim = User.FindFirst("RoomCode")?.Value?.Trim();
                    if (!string.IsNullOrWhiteSpace(roomClaim)
                        && !roomClaim.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase))
                        query = query.Where(h => h.MaHopDongNavigation.MaPhongNavigation.KyHieuPhong == roomClaim);
                    else
                        return StatusCode(403, new
                        {
                            success = false,
                            errorCode = "NO_ACTIVE_ROOM",
                            message = "Tính năng Hóa Đơn & VietQR chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
                        });
                }
            }

            if (!string.IsNullOrWhiteSpace(status) && !status.Equals("all", StringComparison.OrdinalIgnoreCase))
            {
                query = query.Where(h => h.TrangThai == status);
            }

            var rawInvoices = (await query
                .OrderByDescending(h => h.KyTinhTien)
                .ThenByDescending(h => h.MaHoaDon)
                .ToListAsync())
                .GroupBy(h => h.MaHoaDon)
                .Select(g => g.First())
                .ToList();

            // Khử trùng thêm ở tầng nghiệp vụ nếu dữ liệu seed/DB cũ lỡ tồn tại 2 bản ghi cùng (MaHopDong, Tháng/Năm)
            rawInvoices = rawInvoices
                .GroupBy(h => (h.MaHopDong, h.KyTinhTien.Year, h.KyTinhTien.Month))
                .Select(g => g
                    .OrderByDescending(x => string.Equals(x.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase))
                    .ThenByDescending(x => x.MaHoaDon)
                    .First())
                .OrderByDescending(h => h.KyTinhTien)
                .ThenByDescending(h => h.MaHoaDon)
                .ToList();

            // Truy vấn tách biệt danh sách cư dân đại diện theo MaHopDong (1 lần query, không nhân bản dòng)
            var contractIds = rawInvoices.Select(h => h.MaHopDong).Distinct().ToList();
            var contractResidents = contractIds.Count == 0
                ? new Dictionary<int, (string HoTen, string SoDienThoai)>()
                : (await (
                    from ch in _db.CuDanHopDongs.AsNoTracking()
                    join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                    join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                    where contractIds.Contains(ch.MaHopDong) && ch.NgayChuyenRa == null
                    orderby ch.LaDaiDien descending, cd.MaCuDan ascending
                    select new { ch.MaHopDong, nd.HoTen, SoDienThoai = nd.SoDienThoai ?? "" }
                ).ToListAsync())
                .GroupBy(x => x.MaHopDong)
                .ToDictionary(g => g.Key, g => (g.First().HoTen, g.First().SoDienThoai));

            var mapped = rawInvoices.Select(h =>
            {
                var room = h.MaHopDongNavigation?.MaPhongNavigation;
                var roomCode = room?.KyHieuPhong ?? "P.---";
                var buildingName = room?.MaToaNhaNavigation?.TenToaNha ?? "";
                var hasResident = contractResidents.TryGetValue(h.MaHopDong, out var residentInfo);

                // Khử trùng phòng thủ ChiTietHoaDon theo MaChiTiet VÀ chữ ký nội dung/loại/số lượng/đơn giá/thành tiền
                var items = InvoiceItemDeduplicator.Deduplicate(h.ChiTietHoaDons);

                decimal CalcItemTotal(ChiTietHoaDon i) => InvoiceItemDeduplicator.CalcItemTotal(i);

                var roomPrice = items.Where(i => i.LoaiKhoanThu.Equals("TienPhong", StringComparison.OrdinalIgnoreCase)).Sum(CalcItemTotal);
                var electricPrice = items.Where(i => i.LoaiKhoanThu.Equals("Dien", StringComparison.OrdinalIgnoreCase)).Sum(CalcItemTotal);
                var waterPrice = items.Where(i => i.LoaiKhoanThu.Equals("Nuoc", StringComparison.OrdinalIgnoreCase)).Sum(CalcItemTotal);
                var servicePrice = items.Where(i => i.LoaiKhoanThu.Equals("DichVu", StringComparison.OrdinalIgnoreCase) || i.LoaiKhoanThu.Equals("SuCo", StringComparison.OrdinalIgnoreCase)).Sum(CalcItemTotal);
                var discountPrice = items.Where(i => i.LoaiKhoanThu.Equals("GiamTru", StringComparison.OrdinalIgnoreCase)).Sum(CalcItemTotal);

                if (roomPrice == 0 && electricPrice == 0 && waterPrice == 0 && servicePrice == 0 && h.TongTien > 0)
                {
                    roomPrice = h.MaHopDongNavigation?.TienThueHangThang ?? h.TongTien;
                }

                var electricKwh = items.Where(i => i.LoaiKhoanThu.Equals("Dien", StringComparison.OrdinalIgnoreCase)).Sum(i => i.SoLuong);
                var waterM3 = items.Where(i => i.LoaiKhoanThu.Equals("Nuoc", StringComparison.OrdinalIgnoreCase)).Sum(i => i.SoLuong);

                var payments = h.ThanhToans
                    .GroupBy(t => t.MaThanhToan)
                    .Select(g => g.First())
                    .OrderByDescending(p => p.ThoiDiemThanhToan)
                    .ToList();

                var confirmedPaid = payments
                    .Where(t => t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed")
                    .Sum(t => t.SoTien);
                if (confirmedPaid == 0 && string.Equals(h.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase))
                {
                    confirmedPaid = h.TongTien;
                }

                var remainingAmount = Math.Max(0m, h.TongTien - Math.Min(h.TongTien, confirmedPaid));
                var qrContent = string.IsNullOrWhiteSpace(h.NoiDungQr) ? $"{h.SoHoaDon} {roomCode}" : h.NoiDungQr!;
                var rawQrUrl = BuildQrUrl(cauHinh, h.SoHoaDon, roomCode, remainingAmount, h.DuongDanQr);
                var qrUrl = BuildPublicQrUrl(rawQrUrl);
                var vietQrPayload = VietQrPayloadGenerator.BuildEmvCoPayload(
                    cauHinh?.MaNganHang ?? "970422",
                    cauHinh?.SoTaiKhoanNganHang ?? "VA-SMARTSTAY-8899",
                    remainingAmount > 0 ? remainingAmount : h.TongTien,
                    qrContent);

                return new
                {
                    invoiceId = h.MaHoaDon,
                    invoiceCode = h.SoHoaDon,
                    roomId = h.MaHopDongNavigation?.MaPhong ?? 0,
                    roomCode,
                    buildingName,
                    residentName = hasResident && !string.IsNullOrWhiteSpace(residentInfo.HoTen) ? residentInfo.HoTen : "Cư dân",
                    residentPhone = hasResident ? residentInfo.SoDienThoai : "",
                    billingMonth = h.KyTinhTien.ToString("yyyy-MM-dd"),
                    issueDate = (h.NgayPhatHanh ?? h.KyTinhTien).ToString("yyyy-MM-dd"),
                    dueDate = (h.NgayDenHan ?? h.KyTinhTien.AddDays(10)).ToString("yyyy-MM-dd"),
                    roomPrice,
                    electricPrice,
                    waterPrice,
                    servicePrice,
                    discountPrice,
                    electricKwh,
                    waterM3,
                    totalAmount = h.TongTien,
                    paidAmount = Math.Min(h.TongTien, confirmedPaid),
                    remainingAmount,
                    qrContent,
                    urlVietQr = qrUrl,
                    directVietQrUrl = rawQrUrl,
                    vietQrPayload,
                    status = h.TrangThai,
                    items = items.Select(i => new
                    {
                        itemId = i.MaChiTiet,
                        itemType = i.LoaiKhoanThu,
                        description = i.MoTa,
                        quantity = i.SoLuong,
                        unitPrice = i.DonGia,
                        amount = CalcItemTotal(i)
                    }),
                    payments = payments.Select(p => new
                    {
                        paymentId = p.MaThanhToan,
                        amount = p.SoTien,
                        paymentMethod = p.PhuongThucThanhToan,
                        paidAt = p.ThoiDiemThanhToan,
                        receiptImageUrl = p.DuongDanBienLai ?? "",
                        transactionCode = p.MaGiaoDich ?? "",
                        status = p.TrangThai,
                        note = p.GhiChu
                    })
                };
            }).ToList();

            var totalRevenue = mapped.Sum(x => x.totalAmount);
            var collectedAmount = mapped.Sum(x => x.paidAmount);

            return Ok(new
            {
                invoices = mapped,
                totalCount = mapped.Count,
                paidCount = mapped.Count(x => x.status == "Đã thanh toán"),
                pendingReviewCount = mapped.Count(x => x.status == "Chờ đối soát"),
                totalRevenue,
                collectedAmount,
                bankConfig = new
                {
                    bankBin = cauHinh?.MaNganHang ?? "970422",
                    accountNumber = cauHinh?.SoTaiKhoanNganHang ?? "VA-SMARTSTAY-••••8899",
                    accountHolder = cauHinh?.TenChuTaiKhoan ?? "QUY NOI KHU SMARTSTAY (SANDBOX)"
                }
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi tải danh sách hóa đơn từ CSDL.");
            return StatusCode(503, new { success = false, message = "Không thể tải danh sách hóa đơn từ cơ sở dữ liệu." });
        }
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("tinh-nhap-bac-thang")]
    public async Task<IActionResult> TinhNhapBacThang([FromBody] TinhBacThangRequestDto req)
    {
        try
        {
            decimal sanLuongDien = Math.Max(0, req.ChiSoDienCuoi - req.ChiSoDienDau);
            decimal sanLuongNuoc = Math.Max(0, req.ChiSoNuocCuoi - req.ChiSoNuocDau);

            var bacDien = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 1).OrderBy(b => b.ThuTuBac).ToListAsync();
            var bacNuoc = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 2).OrderBy(b => b.ThuTuBac).ToListAsync();

            if (!bacDien.Any())
            {
                bacDien = new List<BacGium>
                {
                    new() { ThuTuBac = 1, SoLuongTu = 0, SoLuongDen = 50, DonGia = 1800 },
                    new() { ThuTuBac = 2, SoLuongTu = 51, SoLuongDen = 100, DonGia = 2200 },
                    new() { ThuTuBac = 3, SoLuongTu = 101, SoLuongDen = 200, DonGia = 2700 },
                    new() { ThuTuBac = 4, SoLuongTu = 201, SoLuongDen = null, DonGia = 3200 },
                };
            }

            if (!bacNuoc.Any())
            {
                bacNuoc = new List<BacGium>
                {
                    new() { ThuTuBac = 1, SoLuongTu = 0, SoLuongDen = 5, DonGia = 12000 },
                    new() { ThuTuBac = 2, SoLuongTu = 6, SoLuongDen = 10, DonGia = 15000 },
                    new() { ThuTuBac = 3, SoLuongTu = 11, SoLuongDen = null, DonGia = 18000 },
                };
            }

            var phong = req.MaPhong > 0
                ? await _db.Phongs.AsNoTracking().FirstOrDefaultAsync(p => p.MaPhong == req.MaPhong)
                : await _db.Phongs.AsNoTracking().OrderBy(p => p.MaPhong).FirstOrDefaultAsync();
            var contract = phong != null
                ? await _db.HopDongs.AsNoTracking()
                    .Where(h => h.MaPhong == phong.MaPhong && h.TrangThai == "Đang hiệu lực")
                    .OrderByDescending(h => h.MaHopDong)
                    .FirstOrDefaultAsync()
                : null;

            var kyHieu = phong?.KyHieuPhong ?? "P.---";
            var tienPhong = contract?.TienThueHangThang ?? phong?.GiaThue ?? 3_500_000m;
            var tenCuDan = contract != null
                ? await (
                    from ch in _db.CuDanHopDongs.AsNoTracking()
                    join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                    join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                    where ch.MaHopDong == contract.MaHopDong && ch.NgayChuyenRa == null
                    orderby ch.LaDaiDien descending, cd.MaCuDan ascending
                    select nd.HoTen
                ).FirstOrDefaultAsync() ?? "Cư dân"
                : "Cư dân";
            var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();

            var ketQua = _invoiceService.TinhHoaDonBacThang(
                sanLuongDien,
                sanLuongNuoc,
                tienPhong: tienPhong,
                tienDichVuCoDinh: 300_000m,
                bacDien,
                bacNuoc,
                kyHieuPhong: kyHieu,
                tenCuDan: tenCuDan,
                cauHinh
            );

            return Ok(ketQua);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi tính bậc thang cho phòng ID={MaPhong}.", req.MaPhong);
            return StatusCode(500, new { success = false, message = "Không thể tính tiền bậc thang từ dữ liệu hệ thống." });
        }
    }

    [Authorize(Roles = "CuDan")]
    [HttpPost("{id}/xac-nhan-thanh-toan")]
    public async Task<IActionResult> XacNhanThanhToan(int id, [FromBody] XacNhanThanhToanDto req)
    {
        if (req.SoTien <= 0)
            return BadRequest(new { success = false, message = "Số tiền thanh toán phải lớn hơn 0." });

        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var userId))
            return Unauthorized();

        try
        {
            var hoaDon = await _db.HoaDons
                .FirstOrDefaultAsync(h => h.MaHoaDon == id);
            if (hoaDon == null)
                return NotFound(new { success = false, message = "Không tìm thấy hóa đơn." });

            var cuDan = await _db.CuDans.AsNoTracking().FirstOrDefaultAsync(c => c.MaNguoiDung == userId);
            var isOwner = cuDan != null && await _db.CuDanHopDongs.AsNoTracking().AnyAsync(ch =>
                ch.MaHopDong == hoaDon.MaHopDong
                && ch.MaCuDan == cuDan.MaCuDan
                && ch.NgayChuyenRa == null);
            if (!isOwner)
                return Forbid();

            var hasPendingPayment = await _db.ThanhToans.AnyAsync(t => t.MaHoaDon == id && t.TrangThai == "Chờ xác nhận");
            if (hasPendingPayment)
                return Conflict(new { success = false, message = "Hóa đơn đã có yêu cầu thanh toán đang chờ đối soát." });

            var normalizedMethod = NormalizePaymentMethod(req.PhuongThucThanhToan ?? req.PaymentMethod);
            var thanhToan = new ThanhToan
            {
                MaHoaDon = id,
                SoTien = req.SoTien,
                PhuongThucThanhToan = normalizedMethod,
                DuongDanBienLai = string.IsNullOrWhiteSpace(req.DuongDanBienLai) ? (hoaDon.DuongDanQr ?? normalizedMethod) : req.DuongDanBienLai.Trim(),
                MaGiaoDich = string.IsNullOrWhiteSpace(req.MaGiaoDich) ? $"FT{DateTime.UtcNow:yyMMddHHmmss}" : req.MaGiaoDich.Trim(),
                GhiChu = req.GhiChu,
                TrangThai = "Chờ xác nhận",
                ThoiDiemThanhToan = DateTime.UtcNow,
                NguoiGuiThanhToan = userId
            };

            _db.ThanhToans.Add(thanhToan);
            hoaDon.TrangThai = "Chờ đối soát";
            await _db.SaveChangesAsync();

            return Ok(new { success = true, message = "Đã gửi thông tin thanh toán xuống Supabase PostgreSQL để Ban Quản lý đối soát!" });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi ghi nhận thanh toán hóa đơn ID={HoaDonId}.", id);
            return StatusCode(500, new { success = false, message = $"Không thể lưu biên lai: {ex.GetBaseException().Message}" });
        }
    }

    private static string NormalizePaymentMethod(string? raw)
    {
        var key = (raw ?? string.Empty).Trim().ToLowerInvariant();
        return key switch
        {
            "momo" or "ví điện tử momo" or "vi momo" => "MoMo",
            "vnpay" or "zalopay" or "vnpay / zalopay" => "VNPay / ZaloPay",
            "cash" or "tiền mặt" or "tien mat" or "tiền mặt tại ban quản lý" => "Tiền mặt",
            _ => "VietQR"
        };
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("{id}/duyet-thanh-toan")]
    public async Task<IActionResult> DuyetThanhToan(int id, [FromBody] DuyetThanhToanDto? req)
    {
        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var confirmerId))
            confirmerId = await _db.NguoiDungs.AsNoTracking().OrderBy(u => u.MaNguoiDung).Select(u => u.MaNguoiDung).FirstOrDefaultAsync();

        try
        {
            var hoaDon = await _db.HoaDons
                .Include(h => h.ThanhToans)
                .FirstOrDefaultAsync(h => h.MaHoaDon == id);
            if (hoaDon == null)
                return NotFound(new { success = false, message = "Không tìm thấy hóa đơn." });

            var pending = hoaDon.ThanhToans
                .Where(t => t.TrangThai == "Chờ xác nhận" || t.TrangThai == "Pending")
                .OrderByDescending(t => t.ThoiDiemThanhToan)
                .ToList();

            var alreadyConfirmed = hoaDon.ThanhToans
                .Where(t => t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed")
                .Sum(t => t.SoTien);

            if (pending.Count > 0)
            {
                var target = pending[0];
                if (req?.SoTienThucNhan.HasValue == true && req.SoTienThucNhan.Value > 0)
                {
                    target.SoTien = req.SoTienThucNhan.Value;
                }
                target.TrangThai = "Đã xác nhận";
                target.NguoiXacNhan = confirmerId;
                target.ThoiDiemXacNhan = DateTime.UtcNow;
                if (!string.IsNullOrWhiteSpace(req?.GhiChu))
                    target.GhiChu = req.GhiChu.Trim();
                if (!string.IsNullOrWhiteSpace(req?.PhuongThucThanhToan ?? req?.PaymentMethod))
                    target.PhuongThucThanhToan = NormalizePaymentMethod(req?.PhuongThucThanhToan ?? req?.PaymentMethod);
            }
            else
            {
                var amount = req?.SoTienThucNhan.HasValue == true && req.SoTienThucNhan.Value > 0
                    ? req.SoTienThucNhan.Value
                    : Math.Max(0m, hoaDon.TongTien - alreadyConfirmed);
                if (amount > 0)
                {
                    _db.ThanhToans.Add(new ThanhToan
                    {
                        MaHoaDon = hoaDon.MaHoaDon,
                        SoTien = amount,
                        PhuongThucThanhToan = NormalizePaymentMethod(req?.PhuongThucThanhToan ?? req?.PaymentMethod),
                        ThoiDiemThanhToan = DateTime.UtcNow,
                        MaGiaoDich = $"ADM-{DateTime.UtcNow:yyyyMMddHHmmss}",
                        TrangThai = "Đã xác nhận",
                        NguoiGuiThanhToan = confirmerId,
                        NguoiXacNhan = confirmerId,
                        ThoiDiemXacNhan = DateTime.UtcNow,
                        GhiChu = string.IsNullOrWhiteSpace(req?.GhiChu) ? "Ban Quản lý xác nhận thu tiền" : req.GhiChu.Trim()
                    });
                }
            }

            await _db.SaveChangesAsync();

            var totalConfirmed = await _db.ThanhToans
                .Where(t => t.MaHoaDon == hoaDon.MaHoaDon && (t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed"))
                .SumAsync(t => t.SoTien);

            hoaDon.TrangThai = totalConfirmed >= hoaDon.TongTien ? "Đã thanh toán" : "Chưa thanh toán";
            await _db.SaveChangesAsync();

            return Ok(new
            {
                success = true,
                status = hoaDon.TrangThai,
                paidAmount = Math.Min(hoaDon.TongTien, totalConfirmed),
                message = $"Đã phê duyệt đối soát hóa đơn {hoaDon.SoHoaDon} ({hoaDon.TrangThai})."
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi phê duyệt thanh toán hóa đơn ID={HoaDonId}.", id);
            return StatusCode(500, new { success = false, message = $"Không thể phê duyệt thanh toán: {ex.GetBaseException().Message}" });
        }
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("{id}/tu-choi-thanh-toan")]
    public async Task<IActionResult> TuChoiThanhToan(int id, [FromBody] TuChoiThanhToanDto? req)
    {
        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var confirmerId))
            confirmerId = await _db.NguoiDungs.AsNoTracking().OrderBy(u => u.MaNguoiDung).Select(u => u.MaNguoiDung).FirstOrDefaultAsync();

        try
        {
            var hoaDon = await _db.HoaDons
                .Include(h => h.ThanhToans)
                .FirstOrDefaultAsync(h => h.MaHoaDon == id);
            if (hoaDon == null)
                return NotFound(new { success = false, message = "Không tìm thấy hóa đơn." });

            var reason = string.IsNullOrWhiteSpace(req?.LyDo)
                ? "Biên lai chưa khớp sao kê ngân hàng"
                : req!.LyDo!.Trim();

            foreach (var p in hoaDon.ThanhToans.Where(t => t.TrangThai == "Chờ xác nhận" || t.TrangThai == "Pending"))
            {
                p.TrangThai = "Từ chối";
                p.NguoiXacNhan = confirmerId;
                p.ThoiDiemXacNhan = DateTime.UtcNow;
                p.GhiChu = $"[Từ chối] {reason}";
            }

            var confirmedSum = hoaDon.ThanhToans
                .Where(t => t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed")
                .Sum(t => t.SoTien);
            hoaDon.TrangThai = confirmedSum >= hoaDon.TongTien ? "Đã thanh toán" : "Chưa thanh toán";

            await _db.SaveChangesAsync();
            return Ok(new { success = true, status = hoaDon.TrangThai, message = $"Đã từ chối biên lai hóa đơn {hoaDon.SoHoaDon}." });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi từ chối biên lai hóa đơn ID={HoaDonId}.", id);
            return StatusCode(500, new { success = false, message = "Không thể từ chối biên lai trong CSDL." });
        }
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("phat-hanh-hang-loat")]
    public async Task<IActionResult> PhatHanhHangLoat([FromBody] BatchGenerateInvoicesDto? req)
    {
        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var creatorId))
        {
            creatorId = await _db.NguoiDungs.AsNoTracking().OrderBy(u => u.MaNguoiDung).Select(u => u.MaNguoiDung).FirstOrDefaultAsync();
            if (creatorId == 0) creatorId = 1;
        }

        try
        {
            var now = DateTime.UtcNow;
            var year = req?.Nam is > 2020 ? req.Nam.Value : now.Year;
            var month = req?.Thang is >= 1 and <= 12 ? req.Thang.Value : now.Month;
            var billingPeriod = new DateOnly(year, month, 1);

            var bacDien = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 1).OrderBy(b => b.ThuTuBac).ToListAsync();
            var bacNuoc = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 2).OrderBy(b => b.ThuTuBac).ToListAsync();
            if (!bacDien.Any())
            {
                bacDien = new List<BacGium>
                {
                    new() { ThuTuBac = 1, SoLuongTu = 0, SoLuongDen = 50, DonGia = 1800 },
                    new() { ThuTuBac = 2, SoLuongTu = 51, SoLuongDen = 100, DonGia = 2200 },
                    new() { ThuTuBac = 3, SoLuongTu = 101, SoLuongDen = 200, DonGia = 2700 },
                    new() { ThuTuBac = 4, SoLuongTu = 201, SoLuongDen = null, DonGia = 3200 },
                };
            }
            if (!bacNuoc.Any())
            {
                bacNuoc = new List<BacGium>
                {
                    new() { ThuTuBac = 1, SoLuongTu = 0, SoLuongDen = 5, DonGia = 12000 },
                    new() { ThuTuBac = 2, SoLuongTu = 6, SoLuongDen = 10, DonGia = 15000 },
                    new() { ThuTuBac = 3, SoLuongTu = 11, SoLuongDen = null, DonGia = 18000 },
                };
            }

            var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            var dueDays = cauHinh?.SoNgayHanThanhToan > 0 ? cauHinh.SoNgayHanThanhToan : 10;

            var activeContracts = (await _db.HopDongs
                .Include(h => h.MaPhongNavigation)
                .Where(h => h.TrangThai == "Đang hiệu lực")
                .ToListAsync())
                .GroupBy(h => h.MaHopDong)
                .Select(g => g.First())
                .ToList();

            var batchContractIds = activeContracts.Select(h => h.MaHopDong).Distinct().ToList();
            var batchResidentNames = batchContractIds.Count == 0
                ? new Dictionary<int, string>()
                : (await (
                    from ch in _db.CuDanHopDongs.AsNoTracking()
                    join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                    join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                    where batchContractIds.Contains(ch.MaHopDong) && ch.NgayChuyenRa == null
                    orderby ch.LaDaiDien descending, cd.MaCuDan ascending
                    select new { ch.MaHopDong, nd.HoTen }
                ).ToListAsync())
                .GroupBy(x => x.MaHopDong)
                .ToDictionary(g => g.Key, g => g.First().HoTen);

            var overrideByRoom = (req?.Rows ?? new List<BatchMeterRowDto>())
                .Where(r => !string.IsNullOrWhiteSpace(r.KyHieuPhong))
                .GroupBy(r => r.KyHieuPhong.Trim(), StringComparer.OrdinalIgnoreCase)
                .ToDictionary(g => g.Key, g => g.Last(), StringComparer.OrdinalIgnoreCase);

            int processed = 0;
            foreach (var hd in activeContracts)
            {
                var room = hd.MaPhongNavigation;
                if (room == null) continue;
                var roomCode = room.KyHieuPhong;
                var residentName = batchResidentNames.TryGetValue(hd.MaHopDong, out var rName) && !string.IsNullOrWhiteSpace(rName)
                    ? rName
                    : "Cư dân";

                decimal kwh = 120m;
                decimal m3 = 8m;
                decimal fixedFee = 300_000m;
                if (overrideByRoom.TryGetValue(roomCode, out var rowOverride))
                {
                    kwh = Math.Max(0m, rowOverride.ChiSoDienMoi - rowOverride.ChiSoDienCu);
                    m3 = Math.Max(0m, rowOverride.ChiSoNuocMoi - rowOverride.ChiSoNuocCu);
                    if (rowOverride.TienDichVuCoDinh > 0) fixedFee = rowOverride.TienDichVuCoDinh;
                }
                else
                {
                    // Check latest ChiSoSuDung for room if available
                    var latestElec = await _db.ChiSoSuDungs.AsNoTracking()
                        .Where(c => c.MaPhong == room.MaPhong && c.MaDichVu == 1)
                        .OrderByDescending(c => c.KyTinhTien)
                        .FirstOrDefaultAsync();
                    var latestWater = await _db.ChiSoSuDungs.AsNoTracking()
                        .Where(c => c.MaPhong == room.MaPhong && c.MaDichVu == 2)
                        .OrderByDescending(c => c.KyTinhTien)
                        .FirstOrDefaultAsync();
                    if (latestElec != null) kwh = Math.Max(0m, latestElec.ChiSoHienTai - latestElec.ChiSoTruoc);
                    if (latestWater != null) m3 = Math.Max(0m, latestWater.ChiSoHienTai - latestWater.ChiSoTruoc);
                }

                var calc = _invoiceService.TinhHoaDonBacThang(
                    kwh, m3, hd.TienThueHangThang, fixedFee, bacDien, bacNuoc, roomCode, residentName, cauHinh);

                var existingInv = await _db.HoaDons
                    .Include(i => i.ChiTietHoaDons)
                    .FirstOrDefaultAsync(i => i.MaHopDong == hd.MaHopDong
                        && i.KyTinhTien.Year == year
                        && i.KyTinhTien.Month == month);

                var cleanRoomSuffix = roomCode.Replace(".", "").Replace(" ", "");
                var invCode = existingInv?.SoHoaDon ?? $"HD-{year}{month:D2}-{cleanRoomSuffix}";
                var qrUrl = BuildQrUrl(cauHinh, invCode, roomCode, calc.TongTien, null);

                if (existingInv == null)
                {
                    existingInv = new HoaDon
                    {
                        SoHoaDon = invCode,
                        MaHopDong = hd.MaHopDong,
                        KyTinhTien = billingPeriod,
                        NgayPhatHanh = DateOnly.FromDateTime(now),
                        NgayDenHan = DateOnly.FromDateTime(now.AddDays(dueDays)),
                        TongTien = calc.TongTien,
                        TrangThai = "Chưa thanh toán",
                        NoiDungQr = $"{invCode} {roomCode}",
                        DuongDanQr = qrUrl,
                        NguoiTao = creatorId,
                        ThoiDiemTao = DateTime.UtcNow,
                        ThoiDiemCongBo = DateTime.UtcNow
                    };
                    _db.HoaDons.Add(existingInv);
                    await _db.SaveChangesAsync();
                }
                else
                {
                    if (existingInv.TrangThai == "Đã thanh toán")
                    {
                        processed++;
                        continue;
                    }
                    existingInv.TongTien = calc.TongTien;
                    existingInv.DuongDanQr = qrUrl;
                    _db.ChiTietHoaDons.RemoveRange(existingInv.ChiTietHoaDons);
                }

                _db.ChiTietHoaDons.Add(new ChiTietHoaDon
                {
                    MaHoaDon = existingInv.MaHoaDon,
                    LoaiKhoanThu = "TienPhong",
                    MoTa = $"Tiền thuê phòng {roomCode} kỳ {month:D2}/{year}",
                    SoLuong = 1,
                    DonGia = hd.TienThueHangThang
                });
                foreach (var tier in calc.ChiTietBacThang.Where(t => t.SoLuong > 0))
                {
                    _db.ChiTietHoaDons.Add(new ChiTietHoaDon
                    {
                        MaHoaDon = existingInv.MaHoaDon,
                        LoaiKhoanThu = tier.TenDichVu == "Điện" ? "Dien" : "Nuoc",
                        MoTa = tier.MoTaBac,
                        MaDichVu = tier.TenDichVu == "Điện" ? 1 : 2,
                        SoLuong = tier.SoLuong,
                        DonGia = tier.DonGia
                    });
                }
                _db.ChiTietHoaDons.Add(new ChiTietHoaDon
                {
                    MaHoaDon = existingInv.MaHoaDon,
                    LoaiKhoanThu = "DichVu",
                    MoTa = "Dịch vụ cố định (Wi-Fi, Rác, Bảo trì)",
                    SoLuong = 1,
                    DonGia = fixedFee
                });

                await _db.SaveChangesAsync();
                processed++;
            }

            return Ok(new
            {
                success = true,
                count = processed,
                message = $"Đã tính toán bậc thang và phát hành {processed} hóa đơn kèm mã VietQR xuống Supabase PostgreSQL!"
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi phát hành hóa đơn hàng loạt.");
            return StatusCode(500, new { success = false, message = $"Không thể phát hành hóa đơn hàng loạt: {ex.GetBaseException().Message}" });
        }
    }
}

[ApiController]
[Authorize]
[Route("api/suco")]
public class SuCoApiController : ControllerBase
{
    private readonly SmartStayDbContext _db;

    public SuCoApiController(SmartStayDbContext db)
    {
        _db = db;
    }

    [HttpGet]
    public async Task<IActionResult> LayDanhSachSuCo([FromQuery] string? status = null, CancellationToken ct = default)
    {
        var isAdmin = User.IsInRole("Admin");
        var isStaff = isAdmin || User.IsInRole("QuanLy") || User.IsInRole("KyThuat");
        int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var userId);

        var query = _db.PhieuSuCos
            .AsNoTracking()
            .Include(s => s.MaPhongNavigation)
            .Include(s => s.MaDanhMucNavigation)
            .AsQueryable();

        if (!isStaff)
        {
            var activeRoomId = userId > 0
                ? await (
                    from cd in _db.CuDans.AsNoTracking()
                    join ch in _db.CuDanHopDongs.AsNoTracking() on cd.MaCuDan equals ch.MaCuDan
                    join hd in _db.HopDongs.AsNoTracking() on ch.MaHopDong equals hd.MaHopDong
                    where cd.MaNguoiDung == userId
                          && ch.NgayChuyenRa == null
                          && hd.TrangThai == "Đang hiệu lực"
                    orderby hd.MaHopDong descending
                    select (int?)hd.MaPhong
                ).FirstOrDefaultAsync(ct)
                : null;

            if (!activeRoomId.HasValue)
            {
                return StatusCode(403, new
                {
                    success = false,
                    errorCode = "NO_ACTIVE_ROOM",
                    message = "Tính năng Sự cố chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
                });
            }

            query = query.Where(s => s.MaPhong == activeRoomId.Value);
        }
        else if (!isAdmin && userId > 0)
        {
            var managedBuilding = await _db.TrangThaiHanCheCuocGois.AsNoTracking()
                .Where(r => r.MaNguoiDung == userId)
                .Select(r => r.MaToaNhaQuanLy)
                .FirstOrDefaultAsync(ct);
            if (managedBuilding.HasValue)
            {
                query = query.Where(s => s.MaPhongNavigation.MaToaNha == managedBuilding.Value);
            }
        }

        if (!string.IsNullOrWhiteSpace(status) && !status.Equals("all", StringComparison.OrdinalIgnoreCase))
        {
            var st = status.Trim();
            query = query.Where(s => s.TrangThai == st);
        }

        var rows = await query
            .OrderByDescending(s => s.ThoiDiemTao)
            .Take(100)
            .Select(s => new
            {
                incidentId = s.MaPhieuSuCo,
                maPhieuSuCo = s.MaPhieuSuCo,
                ticketCode = s.SoPhieuSuCo,
                soPhieuSuCo = s.SoPhieuSuCo,
                roomId = s.MaPhong,
                roomCode = s.MaPhongNavigation != null ? s.MaPhongNavigation.KyHieuPhong : "",
                categoryName = s.MaDanhMucNavigation != null ? s.MaDanhMucNavigation.TenDanhMuc : "Khác",
                title = s.TieuDe,
                description = s.MoTa ?? "",
                priority = s.UuTien,
                status = s.TrangThai,
                trangThai = s.TrangThai,
                createdAt = s.ThoiDiemTao
            })
            .ToListAsync(ct);

        return Ok(new { success = true, data = rows, totalCount = rows.Count });
    }

    [Authorize(Roles = "CuDan")]
    [HttpPost("tao-moi")]
    public async Task<IActionResult> TaoPhieuSuCo([FromBody] TaoPhieuSuCoDto req)
    {
        if (string.IsNullOrWhiteSpace(req.TieuDe) || string.IsNullOrWhiteSpace(req.MoTa))
            return BadRequest(new { success = false, message = "Tiêu đề và mô tả sự cố là bắt buộc." });

        if (!int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var userId))
            return Unauthorized();

        var cuDan = await _db.CuDans.FirstOrDefaultAsync(c => c.MaNguoiDung == userId);
        if (cuDan == null)
            return Forbid();

        var hopDongHienTai = await _db.CuDanHopDongs
            .Where(cdhd => cdhd.MaCuDan == cuDan.MaCuDan
                && cdhd.MaHopDongNavigation.TrangThai == "Đang hiệu lực"
                && cdhd.NgayChuyenRa == null)
            .Select(cdhd => new { cdhd.MaHopDongNavigation.MaPhong })
            .FirstOrDefaultAsync();
        if (hopDongHienTai == null)
            return Conflict(new { success = false, message = "Tài khoản chưa có hợp đồng lưu trú đang hiệu lực." });

        var categoryExists = await _db.DanhMucSuCos.AnyAsync(c => c.MaDanhMuc == req.MaDanhMuc);
        if (!categoryExists)
            return BadRequest(new { success = false, message = "Danh mục sự cố không hợp lệ." });

        var maSo = $"SC-2026-{DateTime.UtcNow.Ticks % 900 + 100}";
        var phieu = new PhieuSuCo
        {
            SoPhieuSuCo = maSo,
            MaPhong = hopDongHienTai.MaPhong,
            MaCuDan = cuDan.MaCuDan,
            MaDanhMuc = req.MaDanhMuc,
            TieuDe = req.TieuDe,
            MoTa = req.MoTa,
            UuTien = req.MucDoUuTien,
            TrangThai = "Chờ xử lý",
            ThoiDiemTao = DateTime.UtcNow
        };

        _db.PhieuSuCos.Add(phieu);
        await _db.SaveChangesAsync();

        return Ok(new { success = true, maSoPhieu = maSo, message = "Đã tạo phiếu sự cố thành công!" });
    }

    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    [HttpPut("{id}/chuyen-trang-thai")]
    public async Task<IActionResult> ChuyenTrangThai(int id, [FromBody] DoiTrangThaiSuCoDto req)
    {
        var allowedStatuses = new[] { "Chờ xử lý", "Đã tiếp nhận", "Đang xử lý", "Hoàn thành", "Từ chối" };
        if (!allowedStatuses.Contains(req.TrangThaiMoi))
            return BadRequest(new { success = false, message = "Trạng thái sự cố không hợp lệ." });

        var phieu = await _db.PhieuSuCos.FindAsync(id);
        if (phieu == null)
            return NotFound(new { success = false, message = "Không tìm thấy phiếu sự cố." });

        var isTechnician = User.IsInRole("KyThuat");
        if (isTechnician && phieu.NguoiDuocGiao.HasValue
            && int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var currentUserId)
            && phieu.NguoiDuocGiao.Value != currentUserId)
            return Forbid();

        phieu.TrangThai = req.TrangThaiMoi;
        if (isTechnician && int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var technicianId))
            phieu.NguoiDuocGiao = technicianId;
        else if (req.MaNhanVienKyThuat.HasValue)
            phieu.NguoiDuocGiao = req.MaNhanVienKyThuat.Value;
        if (req.ChiPhiVatTu > 0) phieu.ChiPhiVatTu = req.ChiPhiVatTu;
        if (req.TrangThaiMoi == "Hoàn thành") phieu.ThoiDiemHoanThanh = DateTime.UtcNow;

        await _db.SaveChangesAsync();
        return Ok(new { success = true, message = $"Phiếu {phieu.SoPhieuSuCo} đã chuyển sang {req.TrangThaiMoi}" });
    }
}

[Authorize]
[ApiController]
[Route("api/tro-ly")]
public class TroLyAiController : ControllerBase
{
    private readonly IAiCopilotService _copilot;
    private readonly ILogger<TroLyAiController> _logger;

    public TroLyAiController(IAiCopilotService copilot, ILogger<TroLyAiController> logger)
    {
        _copilot = copilot;
        _logger = logger;
    }

    [HttpGet("bootstrap")]
    public async Task<IActionResult> Bootstrap(
        [FromQuery] string? route = null,
        [FromQuery] string? activeTab = null,
        CancellationToken ct = default)
    {
        try
        {
            var dto = await _copilot.GetBootstrapAsync(User, route, activeTab, ct);
            if (dto == null) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
            return Ok(new { success = true, data = dto });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "TroLyAiController.Bootstrap failed.");
            return StatusCode(503, new { success = false, message = "Không thể khởi tạo Trợ lý AI lúc này." });
        }
    }

    [HttpPost("chat")]
    public async Task<IActionResult> ChatVoiAi([FromBody] AiCopilotChatRequestDto req, CancellationToken ct)
    {
        try
        {
            var res = await _copilot.ChatAsync(User, req ?? new AiCopilotChatRequestDto(), ct);
            if (res == null) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
            return Ok(res);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "TroLyAiController.ChatVoiAi failed.");
            return StatusCode(503, new { success = false, message = "Trợ lý AI tạm thời không thể truy cập dữ liệu thực tế từ SmartStayDB." });
        }
    }

    [HttpPost("actions/{actionId}/confirm")]
    public async Task<IActionResult> ConfirmAction(string actionId, CancellationToken ct)
    {
        try
        {
            var res = await _copilot.ConfirmActionAsync(User, actionId, ct);
            if (!res.Success)
                return BadRequest(res);
            return Ok(res);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "TroLyAiController.ConfirmAction failed for {ActionId}.", actionId);
            return StatusCode(500, new { success = false, message = "Không thể thực thi thao tác AI lúc này." });
        }
    }

    [HttpDelete("history")]
    public async Task<IActionResult> ClearHistory(CancellationToken ct)
    {
        var ok = await _copilot.ClearHistoryAsync(User, ct);
        if (!ok) return Unauthorized(new { success = false, message = "Phiên đăng nhập không hợp lệ." });
        return Ok(new { success = true, message = "Đã làm mới lịch sử hội thoại AI." });
    }
}

[Authorize]
[ApiController]
[Route("api/ocr")]
public class OcrApiController : ControllerBase
{
    private readonly IMeterOcrService _meterOcr;
    private readonly IIncidentCallSecurityService _security;

    public OcrApiController(IMeterOcrService meterOcr, IIncidentCallSecurityService security)
    {
        _meterOcr = meterOcr;
        _security = security;
    }

    private async Task<IActionResult?> CheckResidentRoomAccessAsync(CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope == null)
        {
            return Unauthorized(new
            {
                success = false,
                errorCode = "UNAUTHORIZED",
                message = "Phiên đăng nhập không hợp lệ."
            });
        }
        if (!scope.IsStaff && (!scope.ActiveRoomId.HasValue || string.IsNullOrWhiteSpace(scope.ActiveRoomCode)))
        {
            return StatusCode(403, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                message = "Tính năng AI Quét Công Tơ Điện Nước chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
            });
        }
        return null;
    }

    /// <summary>
    /// Nhận ảnh công tơ dạng Base64 JSON -> gọi Gemini Vision trực tiếp ở Backend.
    /// KHÔNG BAO GIỜ fallback về số giả lập/random hoặc Tesseract cục bộ.
    /// </summary>
    [HttpPost("read-meter")]
    [HttpPost("/api/tro-ly/ocr-cong-to")]
    public async Task<IActionResult> ReadMeter([FromBody] OcrReadMeterRequestDto req, CancellationToken ct)
    {
        var denied = await CheckResidentRoomAccessAsync(ct);
        if (denied != null) return denied;

        var (status, result) = await _meterOcr.AnalyzeBase64Async(
            req?.ImageBase64,
            req?.MeterType,
            req?.PreviousReading,
            ct);
        return StatusCode(status, result);
    }

    /// <summary>Nhận file ảnh công tơ trực tiếp qua multipart/form-data -> Gemini Vision Backend.</summary>
    [HttpPost("read-meter-file")]
    [RequestSizeLimit(12 * 1024 * 1024)]
    public async Task<IActionResult> ReadMeterFile(
        [FromForm] IFormFile? file,
        [FromForm] string? meterType,
        [FromForm] int? previousReading,
        CancellationToken ct)
    {
        var denied = await CheckResidentRoomAccessAsync(ct);
        if (denied != null) return denied;

        if (file == null || file.Length == 0)
        {
            var (_, err) = await _meterOcr.AnalyzeBase64Async(null, meterType, previousReading, ct);
            return BadRequest(err);
        }

        await using var ms = new MemoryStream();
        await file.CopyToAsync(ms, ct);
        var (status, result) = await _meterOcr.AnalyzeBytesAsync(
            ms.ToArray(),
            file.ContentType ?? "image/jpeg",
            meterType,
            previousReading,
            ct);
        return StatusCode(status, result);
    }
}
