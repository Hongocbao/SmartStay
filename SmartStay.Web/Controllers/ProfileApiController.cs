using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize]
[Route("api/profile/me")]
public sealed class ProfileApiController : ControllerBase
{
    private const int MaxAvatarBytes = 5 * 1024 * 1024;
    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;
    private readonly IConfiguration _config;
    private readonly ILogger<ProfileApiController> _logger;

    public ProfileApiController(SmartStayDbContext db, IIncidentCallSecurityService security,
        IConfiguration config, ILogger<ProfileApiController> logger)
    {
        _db = db;
        _security = security;
        _config = config;
        _logger = logger;
    }

    [HttpGet]
    public async Task<IActionResult> GetMine(CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope == null) return Unauthorized();
        var row = await _db.NguoiDungs.AsNoTracking()
            .Where(x => x.MaNguoiDung == scope.UserId && x.DangHoatDong)
            .Select(x => new { x.HoTen, x.ThuDienTu, x.SoDienThoai, x.AvatarUrl })
            .FirstOrDefaultAsync(ct);
        if (row == null) return Unauthorized();
        var resident = await _db.CuDans.AsNoTracking()
            .Where(x => x.MaNguoiDung == scope.UserId)
            .Select(x => new
            {
                x.MaCuDan,
                x.NgaySinh,
                x.GioiTinh,
                x.SoCanCuoc,
                x.DiaChiThuongTru,
                x.TenNguoiLienHeKhanCap,
                x.SoDienThoaiKhanCap
            })
            .FirstOrDefaultAsync(ct);

        object? activeContractDto = null;
        string? activeRoomCode = null;
        int? activeRoomId = null;
        string? buildingName = null;
        int? floorNumber = null;
        var roommatesList = new List<object>();

        if (resident != null)
        {
            var activeLink = await (
                from cdhd in _db.CuDanHopDongs.AsNoTracking()
                join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                join p in _db.Phongs.AsNoTracking() on hd.MaPhong equals p.MaPhong
                join tn in _db.ToaNhas.AsNoTracking() on p.MaToaNha equals tn.MaToaNha into tnJoin
                from tn in tnJoin.DefaultIfEmpty()
                where cdhd.MaCuDan == resident.MaCuDan
                      && cdhd.NgayChuyenRa == null
                      && hd.TrangThai == "Đang hiệu lực"
                orderby hd.MaHopDong descending
                select new
                {
                    Contract = hd,
                    Room = p,
                    BuildingName = tn != null ? tn.TenToaNha : null
                }
            ).FirstOrDefaultAsync(ct);

            if (activeLink != null)
            {
                activeRoomId = activeLink.Room.MaPhong;
                activeRoomCode = activeLink.Room.KyHieuPhong;
                buildingName = activeLink.BuildingName ?? $"Tầng {activeLink.Room.SoTang}";
                floorNumber = activeLink.Room.SoTang;

                var roomAssets = await _db.TaiSanPhongs.AsNoTracking()
                    .Where(a => a.MaPhong == activeLink.Room.MaPhong)
                    .OrderBy(a => a.MaTaiSan)
                    .Select(a => new
                    {
                        assetId = a.MaTaiSan,
                        assetName = a.TenTaiSan,
                        quantity = a.SoLuong,
                        condition = a.TinhTrang,
                        compensationValue = 0m
                    })
                    .ToListAsync(ct);

                activeContractDto = new
                {
                    contractId = activeLink.Contract.MaHopDong,
                    contractCode = activeLink.Contract.SoHopDong,
                    roomCode = activeLink.Room.KyHieuPhong,
                    buildingName,
                    startDate = activeLink.Contract.NgayBatDau.ToString("yyyy-MM-dd"),
                    endDate = activeLink.Contract.NgayKetThuc.ToString("yyyy-MM-dd"),
                    monthlyRent = activeLink.Contract.TienThueHangThang,
                    depositAmount = activeLink.Contract.TienDatCoc,
                    terms = activeLink.Contract.DieuKhoan ?? string.Empty,
                    status = activeLink.Contract.TrangThai,
                    assets = roomAssets
                };

                var coTenants = await (
                    from cdhd in _db.CuDanHopDongs.AsNoTracking()
                    join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                    join cd in _db.CuDans.AsNoTracking() on cdhd.MaCuDan equals cd.MaCuDan
                    join u in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals u.MaNguoiDung
                    where hd.MaPhong == activeLink.Room.MaPhong
                          && hd.TrangThai == "Đang hiệu lực"
                          && cdhd.NgayChuyenRa == null
                    orderby cdhd.LaDaiDien descending, cd.MaCuDan ascending
                    select new
                    {
                        userId = u.MaNguoiDung,
                        fullName = u.HoTen,
                        username = u.TenDangNhap,
                        phone = u.SoDienThoai ?? string.Empty,
                        isRepresentative = cdhd.LaDaiDien
                    }
                ).ToListAsync(ct);

                for (var i = 0; i < coTenants.Count; i++)
                {
                    var m = coTenants[i];
                    var cleanCode = Regex.Replace(m.username ?? $"TV{i + 1}", @"[^a-zA-Z0-9]", "").ToUpperInvariant();
                    if (cleanCode.Length > 8) cleanCode = cleanCode[^8..];
                    if (string.IsNullOrEmpty(cleanCode)) cleanCode = $"TV{i + 1}";
                    roommatesList.Add(new
                    {
                        userId = m.userId,
                        name = m.fullName,
                        roleBadge = m.isRepresentative ? "Đại diện phòng" : $"Thành viên {i + 1}",
                        mssv = m.username ?? string.Empty,
                        code = cleanCode,
                        phone = m.phone,
                        isPaid = false,
                        stayDays = 30,
                        customRatio = coTenants.Count > 0 ? Math.Round(1.0 / coTenants.Count, 4) : 1.0
                    });
                }
            }
        }

        var hasRoom = !string.IsNullOrWhiteSpace(activeRoomCode);

        return Ok(new
        {
            success = true,
            data = new
            {
                fullName = row.HoTen,
                email = row.ThuDienTu,
                phone = row.SoDienThoai,
                avatarUrl = row.AvatarUrl,
                residentId = resident?.MaCuDan ?? 0,
                idCardNumber = resident?.SoCanCuoc,
                gender = resident?.GioiTinh,
                dateOfBirth = resident?.NgaySinh?.ToString("yyyy-MM-dd"),
                permanentAddress = resident?.DiaChiThuongTru,
                emergencyContactName = resident?.TenNguoiLienHeKhanCap,
                emergencyContactPhone = resident?.SoDienThoaiKhanCap,
                hasRoom,
                roomId = activeRoomId,
                roomCode = activeRoomCode,
                buildingName,
                floorNumber,
                activeContract = activeContractDto,
                roommates = roommatesList
            }
        });
    }

    [HttpPut]
    public async Task<IActionResult> UpdateMine([FromBody] UpdateMyProfileRequest request, CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope == null) return Unauthorized();
        var fullName = request.FullName?.Trim();
        var phone = request.Phone?.Trim();
        var email = request.Email?.Trim();
        if (string.IsNullOrWhiteSpace(fullName) || fullName.Length > 100)
            return BadRequest(new { success = false, message = "Họ tên không hợp lệ (tối đa 100 ký tự)." });
        if (phone?.Length > 15 || email?.Length > 100 ||
            (!string.IsNullOrEmpty(email) && !Regex.IsMatch(email, @"^[^\s@]+@[^\s@]+\.[^\s@]+$")))
            return BadRequest(new { success = false, message = "Email hoặc số điện thoại không hợp lệ." });

        var user = await _db.NguoiDungs.FirstOrDefaultAsync(x => x.MaNguoiDung == scope.UserId && x.DangHoatDong, ct);
        if (user == null) return Unauthorized();
        user.HoTen = fullName;
        user.SoDienThoai = string.IsNullOrWhiteSpace(phone) ? null : phone;
        user.ThuDienTu = string.IsNullOrWhiteSpace(email) ? null : email;

        var resident = await _db.CuDans.FirstOrDefaultAsync(x => x.MaNguoiDung == scope.UserId, ct);
        if (resident != null)
        {
            if (!string.IsNullOrWhiteSpace(request.IdCardNumber))
                resident.SoCanCuoc = Limit(request.IdCardNumber, 20)!;
            resident.GioiTinh = Limit(request.Gender, 20);
            resident.NgaySinh = request.DateOfBirth;
            resident.DiaChiThuongTru = Limit(request.PermanentAddress, 250);
            resident.TenNguoiLienHeKhanCap = Limit(request.EmergencyContactName, 100);
            resident.SoDienThoaiKhanCap = Limit(request.EmergencyContactPhone, 15);
        }

        try { await _db.SaveChangesAsync(ct); }
        catch (DbUpdateException)
        {
            return Conflict(new { success = false, message = "Email hoặc số điện thoại đã được tài khoản khác sử dụng." });
        }
        return Ok(new { success = true, message = "Đã lưu hồ sơ lên máy chủ." });
    }

    [HttpPost("avatar")]
    [RequestSizeLimit(7_000_000)]
    public async Task<IActionResult> UploadAvatar([FromBody] UploadMyAvatarRequest request, CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope == null) return Unauthorized();
        var mime = request.ContentType?.Trim().ToLowerInvariant();
        if (mime is not ("image/jpeg" or "image/png" or "image/webp"))
            return BadRequest(new { success = false, message = "Avatar chỉ hỗ trợ JPEG, PNG hoặc WebP." });
        byte[] bytes;
        try { bytes = Convert.FromBase64String(request.Base64Data ?? string.Empty); }
        catch (FormatException) { return BadRequest(new { success = false, message = "Dữ liệu ảnh không hợp lệ." }); }
        if (bytes.Length == 0 || bytes.Length > MaxAvatarBytes)
            return StatusCode(413, new { success = false, message = "Ảnh đại diện phải nhỏ hơn 5 MB." });
        if (!HasImageSignature(bytes, mime))
            return BadRequest(new { success = false, message = "Nội dung tệp không khớp định dạng ảnh." });

        var safeName = Regex.Replace(request.FileName ?? "avatar", @"[^a-zA-Z0-9._-]", "_");
        await using var stream = new MemoryStream(bytes, writable: false);
        var (ok, publicUrl, _, errorMessage) = await SyncApiController.UploadStreamToSupabaseStorageAsync(
            stream, safeName, mime, $"avatars/{scope.UserId}", _config, _logger, bytes.LongLength);
        if (!ok) return StatusCode(502, new { success = false, message = errorMessage ?? "Không tải được avatar lên Storage." });

        var user = await _db.NguoiDungs.FirstOrDefaultAsync(x => x.MaNguoiDung == scope.UserId && x.DangHoatDong, ct);
        if (user == null) return Unauthorized();
        user.AvatarUrl = publicUrl;
        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, data = new { avatarUrl = publicUrl } });
    }

    [HttpPut("avatar")]
    public async Task<IActionResult> SaveAvatarSelection([FromBody] SaveAvatarSelectionRequest request, CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope == null) return Unauthorized();
        var value = request.AvatarUrl?.Trim();
        var allowedPresets = new HashSet<string>(StringComparer.Ordinal)
            { "preset:indigo", "preset:emerald", "preset:amber", "preset:rose", "preset:violet", "preset:cyan" };
        if (!string.IsNullOrEmpty(value) && !allowedPresets.Contains(value)
            && !IsOwnedAvatarUrl(value, scope.UserId))
            return BadRequest(new { success = false, message = "Ảnh đại diện chỉ nhận preset có sẵn hoặc ảnh đã tải lên tài khoản này." });
        var user = await _db.NguoiDungs.FirstOrDefaultAsync(x => x.MaNguoiDung == scope.UserId && x.DangHoatDong, ct);
        if (user == null) return Unauthorized();
        user.AvatarUrl = string.IsNullOrEmpty(value) ? null : value;
        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, data = new { avatarUrl = user.AvatarUrl } });
    }

    private bool IsOwnedAvatarUrl(string value, int userId)
    {
        var baseUrl = (_config["Supabase:Url"] ?? Environment.GetEnvironmentVariable("SUPABASE_URL")
            ?? "https://odasdzyuriucofavonjl.supabase.co").TrimEnd('/');
        if (!Uri.TryCreate(baseUrl, UriKind.Absolute, out var root)
            || !Uri.TryCreate(value, UriKind.Absolute, out var uri)) return false;
        return uri.Scheme == Uri.UriSchemeHttps && uri.Host.Equals(root.Host, StringComparison.OrdinalIgnoreCase)
            && uri.Port == root.Port
            && uri.AbsolutePath.StartsWith($"/storage/v1/object/public/smartstay-media/avatars/{userId}/", StringComparison.Ordinal);
    }

    private static bool HasImageSignature(byte[] bytes, string mime) => mime switch
    {
        "image/jpeg" => bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF,
        "image/png" => bytes.Length >= 8 && bytes.Take(8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }),
        "image/webp" => bytes.Length >= 12 && System.Text.Encoding.ASCII.GetString(bytes, 0, 4) == "RIFF"
            && System.Text.Encoding.ASCII.GetString(bytes, 8, 4) == "WEBP",
        _ => false
    };

    private static string? Limit(string? value, int max) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim()[..Math.Min(value.Trim().Length, max)];
}

public sealed class UpdateMyProfileRequest
{
    public string? FullName { get; set; }
    public string? Phone { get; set; }
    public string? Email { get; set; }
    public string? IdCardNumber { get; set; }
    public string? Gender { get; set; }
    public DateOnly? DateOfBirth { get; set; }
    public string? PermanentAddress { get; set; }
    public string? EmergencyContactName { get; set; }
    public string? EmergencyContactPhone { get; set; }
}

public sealed class UploadMyAvatarRequest
{
    public string? FileName { get; set; }
    public string? ContentType { get; set; }
    public string? Base64Data { get; set; }
}

public sealed class SaveAvatarSelectionRequest
{
    public string? AvatarUrl { get; set; }
}
