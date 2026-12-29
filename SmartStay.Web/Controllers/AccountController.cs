using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Models;

namespace SmartStay.Web.Controllers;

public class AccountController : Controller
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<AccountController> _logger;

    public AccountController(SmartStayDbContext db, ILogger<AccountController> logger)
    {
        _db = db;
        _logger = logger;
    }

    /// Chế độ tách cổng mặc định: Web Admin chỉ dành cho nhân sự nội bộ (Admin, Quản lý, Kỹ thuật viên).
    /// Đặt SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL=true để mở lại cổng Cư dân trên Web Admin bất kỳ lúc nào (không xóa source code).
    public static bool IsStaffOnlyWebPortal =>
        !string.Equals(
            Environment.GetEnvironmentVariable("SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL"),
            "true",
            StringComparison.OrdinalIgnoreCase);

    public static string ResidentPortalUrl =>
        !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("RESIDENT_PORTAL_URL"))
            ? Environment.GetEnvironmentVariable("RESIDENT_PORTAL_URL")!.Trim()
            : "https://smartstay-client-rp4w.onrender.com";

    private sealed record DemoAccountInfo(int UserId, string Username, string Role, string FullName, string Email, string? RoomCode);

    private static DemoAccountInfo? TryGetDemoAccount(string cleanUser, string cleanPass)
    {
        if (cleanPass != "123456") return null;
        return cleanUser.ToLowerInvariant() switch
        {
            "admin" => new(1, "admin", "Admin", "Nguyễn Hoàng Nam", "admin@smartstay.vn", null),
            "quanly" => new(2, "quanly", "QuanLy", "Quản Lý Vận Hành", "quanly@smartstay.vn", null),
            "kythuat" or "tech" => new(3, "kythuat", "KyThuat", "Trần Văn Tuấn", "kythuat@smartstay.vn", null),
            "2380600133" or "cudan" => new(101, "2380600133", "CuDan", "Hồ Ngọc Bảo", "hongocbao@smartstay.vn", "P.305"),
            "2380600154" => new(102, "2380600154", "CuDan", "Nguyễn Dương Bảo", "nguyenduongbao@smartstay.vn", "P.305"),
            "2380600178" => new(103, "2380600178", "CuDan", "Trần Hoàng Gia Bảo", "tranhoanggiabao@smartstay.vn", "P.305"),
            _ => null
        };
    }

    #region 1. ĐĂNG NHẬP CHUNG / QUẢN TRỊ VIÊN
    [AllowAnonymous]
    [HttpGet]
    public IActionResult Login(string? returnUrl = null)
    {
        if (User.Identity?.IsAuthenticated == true)
        {
            var currentRole = User.FindFirst(ClaimTypes.Role)?.Value ?? "Admin";
            if (IsStaffOnlyWebPortal && string.Equals(currentRole, "CuDan", StringComparison.OrdinalIgnoreCase))
            {
                return Redirect(ResidentPortalUrl);
            }
            return RedirectToRoleHome(currentRole);
        }

        ViewBag.StaffOnlyPortal = IsStaffOnlyWebPortal;
        ViewBag.ResidentPortalUrl = ResidentPortalUrl;

        var model = new LoginViewModel
        {
            VaiTro = "Admin",
            ReturnUrl = returnUrl
        };

        return View(model);
    }

    [AllowAnonymous]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Login(LoginViewModel model)
    {
        var isAjax = string.Equals(
            Request.Headers["X-Requested-With"],
            "XMLHttpRequest",
            StringComparison.OrdinalIgnoreCase);

        if (!ModelState.IsValid)
        {
            if (isAjax)
            {
                var firstErr = ModelState.Values
                    .SelectMany(v => v.Errors)
                    .Select(e => e.ErrorMessage)
                    .FirstOrDefault(m => !string.IsNullOrWhiteSpace(m))
                    ?? "Vui lòng nhập đầy đủ tài khoản và mật khẩu.";
                return BadRequest(new { success = false, message = firstErr });
            }
            return View(model);
        }

        var cleanUser = model.TenDangNhap.Trim();
        var cleanPass = model.MatKhau;
        var requestedRole = string.IsNullOrWhiteSpace(model.VaiTro) || model.VaiTro == "Auto"
            ? "Auto"
            : (model.VaiTro == "CuDan" ? "CuDan" : "Admin");

        string userIdStr = string.Empty;
        string username = cleanUser;
        string fullName = string.Empty;
        string email = string.Empty;
        string role = string.Empty;
        string? roomCode = null;
        string? avatarUrl = null;
        var isAuthenticated = false;

        try
        {
            var dbUser = await _db.NguoiDungs
                .Include(u => u.MaVaiTroNavigation)
                .FirstOrDefaultAsync(u => u.DangHoatDong &&
                    (u.TenDangNhap == cleanUser || u.SoDienThoai == cleanUser || u.ThuDienTu == cleanUser));

            if (dbUser != null)
            {
                var passwordMatches = false;
                try { passwordMatches = BCrypt.Net.BCrypt.Verify(cleanPass, dbUser.MaBamMatKhau); }
                catch (BCrypt.Net.SaltParseException) { passwordMatches = false; }

                role = dbUser.MaVaiTroNavigation?.TenVaiTro ?? string.Empty;
                var roleMatches = requestedRole == "Auto"
                    || (requestedRole == "Admin"
                        ? role is "Admin" or "QuanLy" or "KyThuat"
                        : role == requestedRole);

                if (passwordMatches && roleMatches)
                {
                    isAuthenticated = true;
                    userIdStr = dbUser.MaNguoiDung.ToString();
                    username = dbUser.TenDangNhap;
                    fullName = dbUser.HoTen;
                    email = dbUser.ThuDienTu ?? string.Empty;
                    avatarUrl = dbUser.AvatarUrl;
                    if (role == "CuDan")
                    {
                        roomCode = await (from cdhd in _db.CuDanHopDongs
                                          join hd in _db.HopDongs on cdhd.MaHopDong equals hd.MaHopDong
                                          join p in _db.Phongs on hd.MaPhong equals p.MaPhong
                                          where cdhd.MaCuDanNavigation.MaNguoiDung == dbUser.MaNguoiDung && cdhd.NgayChuyenRa == null
                                          select p.KyHieuPhong).FirstOrDefaultAsync();
                    }
                }
            }
            else
            {
                // Tài khoản demo dự phòng nếu DB chưa seed đủ tài khoản mẫu
                var demo = TryGetDemoAccount(cleanUser, cleanPass);
                if (demo != null && (requestedRole == "Auto"
                    || (requestedRole == "Admin"
                        ? demo.Role is "Admin" or "QuanLy" or "KyThuat"
                        : demo.Role == requestedRole)))
                {
                    isAuthenticated = true;
                    userIdStr = demo.UserId.ToString();
                    username = demo.Username;
                    fullName = demo.FullName;
                    email = demo.Email;
                    role = demo.Role;
                    roomCode = demo.RoomCode;
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "DB chưa sẵn sàng khi đăng nhập Web, kiểm tra danh sách tài khoản chuẩn.");
            var demo = TryGetDemoAccount(cleanUser, cleanPass);
            if (demo != null && (requestedRole == "Auto"
                || (requestedRole == "Admin"
                    ? demo.Role is "Admin" or "QuanLy" or "KyThuat"
                    : demo.Role == requestedRole)))
            {
                isAuthenticated = true;
                userIdStr = demo.UserId.ToString();
                username = demo.Username;
                fullName = demo.FullName;
                email = demo.Email;
                role = demo.Role;
                roomCode = demo.RoomCode;
            }
        }

        ViewBag.StaffOnlyPortal = IsStaffOnlyWebPortal;
        ViewBag.ResidentPortalUrl = ResidentPortalUrl;

        if (!isAuthenticated)
        {
            const string errMsg = "Tài khoản hoặc mật khẩu không chính xác. Vui lòng kiểm tra lại.";
            if (isAjax)
            {
                return Unauthorized(new { success = false, message = errMsg });
            }
            ModelState.AddModelError("", errMsg);
            return View(model);
        }

        if (IsStaffOnlyWebPortal && string.Equals(role, "CuDan", StringComparison.OrdinalIgnoreCase))
        {
            const string residentErrMsg = "Tài khoản Cư dân vui lòng đăng nhập tại Ứng dụng / Cổng Cư dân SmartStay.";
            if (isAjax)
            {
                return StatusCode(StatusCodes.Status403Forbidden, new
                {
                    success = false,
                    isResidentPortalRedirect = true,
                    residentPortalUrl = ResidentPortalUrl,
                    message = residentErrMsg
                });
            }
            ViewBag.ResidentPortalRedirectUrl = ResidentPortalUrl;
            ModelState.AddModelError("", residentErrMsg);
            return View(model);
        }

        var displayRoleName = role switch
        {
            "Admin" => "Quản trị viên (Admin)",
            "QuanLy" => "Ban Quản lý",
            "KyThuat" => "Kỹ thuật viên",
            _ => "Cư dân"
        };

        var claims = new List<Claim>
        {
            new Claim(ClaimTypes.NameIdentifier, userIdStr),
            new Claim(ClaimTypes.Name, username),
            new Claim(ClaimTypes.Role, role),
            new Claim(ClaimTypes.Email, email),
            new Claim("FullName", fullName),
            new Claim("Username", username),
            new Claim("RoleName", displayRoleName)
        };

        if (!string.IsNullOrEmpty(roomCode))
        {
            claims.Add(new Claim("RoomCode", roomCode));
        }

        var claimsIdentity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);
        var authProperties = new AuthenticationProperties
        {
            IsPersistent = model.GhiNho,
            ExpiresUtc = DateTimeOffset.UtcNow.AddHours(8)
        };

        await HttpContext.SignInAsync(
            CookieAuthenticationDefaults.AuthenticationScheme,
            new ClaimsPrincipal(claimsIdentity),
            authProperties);

        _logger.LogInformation("Người dùng {User} đã đăng nhập với vai trò {Role}.", username, role);

        var targetUrl = !string.IsNullOrEmpty(model.ReturnUrl) && Url.IsLocalUrl(model.ReturnUrl)
            ? model.ReturnUrl
            : (role switch
            {
                "KyThuat" => Url.Action("Kanban", "SuCo"),
                "CuDan" => Url.Action("Index", "CuDan"),
                _ => Url.Action("Index", "Home")
            } ?? "/");

        if (isAjax)
        {
            return Json(new
            {
                success = true,
                fullName,
                username,
                role,
                roleName = displayRoleName,
                roomCode,
                avatarUrl,
                redirectUrl = targetUrl
            });
        }

        if (!string.IsNullOrEmpty(model.ReturnUrl) && Url.IsLocalUrl(model.ReturnUrl))
        {
            return Redirect(model.ReturnUrl);
        }

        return RedirectToRoleHome(role);
    }
    #endregion

    #region 2. CỔNG ĐĂNG NHẬP RIÊNG CHO CƯ DÂN
    [AllowAnonymous]
    [HttpGet]
    public IActionResult CuDanLogin(string? returnUrl = null)
    {
        if (IsStaffOnlyWebPortal)
        {
            return Redirect(ResidentPortalUrl);
        }

        if (User.Identity?.IsAuthenticated == true)
        {
            var currentRole = User.FindFirst(ClaimTypes.Role)?.Value;
            if (currentRole == "CuDan")
            {
                return RedirectToAction("Index", "CuDan");
            }
        }

        var model = new CuDanLoginViewModel
        {
            TenDangNhap = "2380600133",
            MatKhau = "123456",
            ReturnUrl = returnUrl
        };

        return View(model);
    }

    [AllowAnonymous]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> CuDanLogin(CuDanLoginViewModel model)
    {
        if (!ModelState.IsValid)
        {
            return View(model);
        }

        var cleanUser = (model.TenDangNhap ?? "").Trim();
        var cleanPass = (model.MatKhau ?? "").Trim();

        var fullName = string.Empty;
        var email = string.Empty;
        var roomCode = string.Empty;
        var isAuthenticated = false;

        try
        {
            var dbUser = await _db.NguoiDungs
                .Include(u => u.CuDan)
                .Include(u => u.MaVaiTroNavigation)
                .FirstOrDefaultAsync(u => u.TenDangNhap == cleanUser || u.SoDienThoai == cleanUser || (u.CuDan != null && u.CuDan.SoCanCuoc == cleanUser));

            if (dbUser != null)
            {
                var passwordMatch = false;
                try
                {
                    passwordMatch = BCrypt.Net.BCrypt.Verify(cleanPass, dbUser.MaBamMatKhau);
                }
                catch (BCrypt.Net.SaltParseException)
                {
                    passwordMatch = false;
                }

                if (passwordMatch && dbUser.DangHoatDong && dbUser.CuDan != null &&
                    (dbUser.MaVaiTroNavigation?.TenVaiTro == "CuDan" || dbUser.MaVaiTroNavigation?.TenVaiTro == "Cư dân"))
                {
                    isAuthenticated = true;
                    fullName = dbUser.HoTen;
                    email = dbUser.ThuDienTu ?? $"{cleanUser}@smartstay.vn";
                    roomCode = await (from cdhd in _db.CuDanHopDongs
                                      join hd in _db.HopDongs on cdhd.MaHopDong equals hd.MaHopDong
                                      join p in _db.Phongs on hd.MaPhong equals p.MaPhong
                                      where cdhd.MaCuDan == dbUser.CuDan!.MaCuDan
                                            && cdhd.NgayChuyenRa == null
                                            && hd.TrangThai == "Đang hiệu lực"
                                      select p.KyHieuPhong).FirstOrDefaultAsync() ?? string.Empty;
                }
            }
            else
            {
                var demo = TryGetDemoAccount(cleanUser, cleanPass);
                if (demo != null && demo.Role == "CuDan")
                {
                    isAuthenticated = true;
                    fullName = demo.FullName;
                    email = demo.Email;
                    roomCode = demo.RoomCode ?? string.Empty;
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Lỗi khi truy vấn tài khoản từ Database, chuyển sang danh sách chuẩn.");
            var demo = TryGetDemoAccount(cleanUser, cleanPass);
            if (demo != null && demo.Role == "CuDan")
            {
                isAuthenticated = true;
                fullName = demo.FullName;
                email = demo.Email;
                roomCode = demo.RoomCode ?? string.Empty;
            }
        }

        if (!isAuthenticated)
        {
            ModelState.AddModelError("", "Tài khoản hoặc mật khẩu không chính xác.");
            return View(model);
        }

        // Thiết lập Cookie phiên Cư dân
        var claims = new List<Claim>
        {
            new Claim(ClaimTypes.NameIdentifier, cleanUser),
            new Claim(ClaimTypes.Name, fullName),
            new Claim(ClaimTypes.Role, "CuDan"),
            new Claim(ClaimTypes.Email, email),
            new Claim("FullName", fullName),
            new Claim("Username", cleanUser),
            new Claim("RoleName", "Cư Dân")
        };
        if (!string.IsNullOrWhiteSpace(roomCode))
        {
            claims.Add(new Claim("RoomCode", roomCode));
        }

        var claimsIdentity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);
        var authProperties = new AuthenticationProperties
        {
            IsPersistent = model.GhiNho,
            ExpiresUtc = DateTimeOffset.UtcNow.AddHours(8)
        };

        await HttpContext.SignInAsync(
            CookieAuthenticationDefaults.AuthenticationScheme,
            new ClaimsPrincipal(claimsIdentity),
            authProperties);

        TempData["SuccessMessage"] = string.IsNullOrWhiteSpace(roomCode)
            ? $"Chào mừng {fullName}! Tài khoản của bạn hiện chưa có phòng lưu trú."
            : $"Chào mừng cư dân {fullName} đã quay trở lại căn hộ {roomCode}!";
        return RedirectToAction("Index", "CuDan");
    }
    #endregion

    #region 3. CỔNG ĐĂNG KÝ TÀI KHOẢN CƯ DÂN
    [AllowAnonymous]
    [HttpGet("/Account/Register")]
    [HttpGet("/Account/CuDanRegister")]
    public IActionResult Register()
    {
        ViewBag.StaffOnlyPortal = IsStaffOnlyWebPortal;
        ViewBag.ResidentPortalUrl = ResidentPortalUrl;

        var model = new CuDanRegisterViewModel
        {
            VaiTro = IsStaffOnlyWebPortal ? "QuanLy" : "CuDan",
            ToaNha = "Chưa đăng ký phòng",
            SoPhong = "CHUA_CO_PHONG",
            GioiTinh = "Nam",
            DongYDieuKhoan = true
        };

        return View("~/Views/Account/Register.cshtml", model);
    }

    [AllowAnonymous]
    [HttpPost("/Account/Register")]
    [HttpPost("/Account/CuDanRegister")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Register(CuDanRegisterViewModel model)
    {
        ViewBag.StaffOnlyPortal = IsStaffOnlyWebPortal;
        ViewBag.ResidentPortalUrl = ResidentPortalUrl;

        if (!ModelState.IsValid)
        {
            return View("~/Views/Account/Register.cshtml", model);
        }

        var cleanPhone = model.SoDienThoai.Trim();
        var cleanEmail = model.ThuDienTu.Trim();
        var cleanUsername = string.IsNullOrWhiteSpace(model.TenDangNhap) ? cleanPhone : model.TenDangNhap.Trim();
        var cleanCccd = string.IsNullOrWhiteSpace(model.SoCanCuoc)
            ? $"PENDING-{cleanPhone}"
            : model.SoCanCuoc.Trim();
        var cleanName = model.HoTen.Trim();
        var rawRole = (model.VaiTro ?? "CuDan").Trim();
        var targetRole = rawRole.Equals("QuanLy", StringComparison.OrdinalIgnoreCase)
            ? "QuanLy"
            : rawRole.Equals("KyThuat", StringComparison.OrdinalIgnoreCase)
                ? "KyThuat"
                : "CuDan";

        try
        {
            if (IsStaffOnlyWebPortal && targetRole == "CuDan")
            {
                ModelState.AddModelError(string.Empty, "Đăng ký tài khoản Cư dân được thực hiện trực tiếp trên Ứng dụng Cư dân SmartStay.");
                return View("~/Views/Account/Register.cshtml", model);
            }

            if (targetRole is "QuanLy" or "KyThuat")
            {
                var expectedCode = Environment.GetEnvironmentVariable("SMARTSTAY_STAFF_CODE");
                if (string.IsNullOrWhiteSpace(expectedCode)) expectedCode = "SMARTSTAY2026";
                if (!string.Equals((model.MaXacThucNoiBo ?? string.Empty).Trim(), expectedCode, StringComparison.OrdinalIgnoreCase))
                {
                    ModelState.AddModelError(string.Empty, "Mã xác thực nội bộ không chính xác (vui lòng nhập đúng mã cấp bởi Quản trị viên).");
                    return View("~/Views/Account/Register.cshtml", model);
                }
            }
            else
            {
                // Tôn trọng công tắc cho phép tự đăng ký cư dân trong Cài đặt hệ thống (mặc định true)
                var selfRegSetting = await _db.SystemSettings
                    .AsNoTracking()
                    .FirstOrDefaultAsync(s => s.SettingKey == "allow_self_register");
                if (selfRegSetting != null && string.Equals(selfRegSetting.SettingValue, "false", StringComparison.OrdinalIgnoreCase))
                {
                    ModelState.AddModelError(string.Empty, "Ban Quản lý hiện đang tạm khóa chức năng tự đăng ký cư dân mới.");
                    return View("~/Views/Account/Register.cshtml", model);
                }
            }

            var existingUser = await _db.NguoiDungs
                .FirstOrDefaultAsync(u =>
                    u.TenDangNhap == cleanUsername
                    || u.SoDienThoai == cleanPhone
                    || u.ThuDienTu == cleanEmail);

            var identityExists = targetRole == "CuDan" && await _db.CuDans.AnyAsync(c => c.SoCanCuoc == cleanCccd);
            if (existingUser != null || identityExists)
            {
                ModelState.AddModelError(string.Empty, "Tên đăng nhập, số điện thoại, email hoặc CCCD/MSSV này đã được đăng ký.");
                return View("~/Views/Account/Register.cshtml", model);
            }

            var vaiTroRow = await _db.VaiTros.FirstOrDefaultAsync(v =>
                v.TenVaiTro == targetRole
                || (targetRole == "CuDan" && v.TenVaiTro == "Cư dân"));
            if (vaiTroRow == null)
            {
                ModelState.AddModelError(string.Empty, $"Hệ thống chưa cấu hình vai trò {targetRole}. Vui lòng liên hệ Quản trị viên.");
                return View("~/Views/Account/Register.cshtml", model);
            }

            var newUser = new NguoiDung
            {
                TenDangNhap = cleanUsername,
                MaBamMatKhau = BCrypt.Net.BCrypt.HashPassword(model.MatKhau),
                HoTen = cleanName,
                SoDienThoai = cleanPhone,
                ThuDienTu = cleanEmail,
                MaVaiTro = vaiTroRow.MaVaiTro,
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
                    // Tạo hồ sơ Cư dân ở trạng thái CHUA_CO_PHONG (chưa gán phòng, không có dữ liệu mẫu)
                    var newCuDan = new CuDan
                    {
                        MaNguoiDung = newUser.MaNguoiDung,
                        SoCanCuoc = cleanCccd,
                        NgaySinh = model.NgaySinh.HasValue ? DateOnly.FromDateTime(model.NgaySinh.Value) : null,
                        GioiTinh = string.IsNullOrWhiteSpace(model.GioiTinh) ? null : model.GioiTinh.Trim(),
                        DiaChiThuongTru = null,
                        TenNguoiLienHeKhanCap = null,
                        SoDienThoaiKhanCap = null
                    };
                    _db.CuDans.Add(newCuDan);
                    await _db.SaveChangesAsync();
                }

                await transaction.CommitAsync();
            });

            _logger.LogInformation("Đã đăng ký tài khoản mới thành công: {User} (Role={Role})", cleanUsername, targetRole);

            var displayRoleName = targetRole switch
            {
                "QuanLy" => "Ban Quản lý",
                "KyThuat" => "Kỹ thuật viên",
                _ => "Cư Dân"
            };

            var claims = new List<Claim>
            {
                new(ClaimTypes.NameIdentifier, newUser.MaNguoiDung.ToString()),
                new(ClaimTypes.Name, newUser.TenDangNhap),
                new(ClaimTypes.Role, targetRole),
                new(ClaimTypes.Email, cleanEmail),
                new("FullName", cleanName),
                new("Username", cleanUsername),
                new("RoleName", displayRoleName)
            };

            var claimsIdentity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);
            await HttpContext.SignInAsync(
                CookieAuthenticationDefaults.AuthenticationScheme,
                new ClaimsPrincipal(claimsIdentity),
                new AuthenticationProperties { IsPersistent = false, ExpiresUtc = DateTimeOffset.UtcNow.AddHours(8) });

            TempData["SuccessMessage"] = targetRole == "CuDan"
                ? $"Đăng ký tài khoản cư dân {cleanName} thành công! Bạn hiện ở trạng thái chưa có phòng và có thể gửi phiếu đăng ký thuê phòng ngay."
                : $"Đăng ký tài khoản {displayRoleName} ({cleanName}) thành công!";
            return RedirectToRoleHome(targetRole);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Không thể lưu đăng ký cư dân {User}.", cleanUsername);
            ModelState.AddModelError(string.Empty, "Không thể tạo tài khoản lúc này. Vui lòng thử lại sau.");
            return View("~/Views/Account/Register.cshtml", model);
        }
    }
    #endregion

    #region 4. ĐĂNG XUẤT & ĐIỀU HƯỚNG
    [HttpGet]
    public async Task<IActionResult> Logout()
    {
        await HttpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return RedirectToAction("Login", "Account");
    }

    [HttpGet]
    public IActionResult AccessDenied()
    {
        return View();
    }

    private IActionResult RedirectToRoleHome(string role)
    {
        return role switch
        {
            "KyThuat" => RedirectToAction("Kanban", "SuCo"),
            "CuDan" => RedirectToAction("Index", "CuDan"),
            _ => RedirectToAction("Index", "Home") // Admin
        };
    }
    #endregion
}
