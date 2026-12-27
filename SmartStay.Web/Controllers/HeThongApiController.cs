using System.Diagnostics;
using System.Globalization;
using System.Net.Http;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Route("api/hethong")]
public class HeThongApiController : ControllerBase
{
    private static readonly HttpClient _defaultHealthHttp = new() { Timeout = TimeSpan.FromSeconds(5) };

    private readonly SmartStayDbContext _db;
    private readonly IConfiguration _config;
    private readonly ILogger<HeThongApiController> _logger;
    private readonly IHubContext<SmartStayHub>? _hubContext;
    private readonly HttpClient _http;

    public HeThongApiController(
        SmartStayDbContext db,
        IConfiguration config,
        ILogger<HeThongApiController> logger,
        IHubContext<SmartStayHub>? hubContext = null,
        HttpClient? httpClient = null)
    {
        _db = db;
        _config = config;
        _logger = logger;
        _hubContext = hubContext;
        _http = httpClient ?? _defaultHealthHttp;
    }

    [Authorize]
    [HttpGet("cauhinh")]
    public async Task<IActionResult> GetSystemConfig()
    {
        try
        {
            var org = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            var electricTiers = await _db.BacGia
                .AsNoTracking()
                .Where(b => b.MaDichVu == 1)
                .OrderBy(b => b.ThuTuBac)
                .ToListAsync();
            var waterTiers = await _db.BacGia
                .AsNoTracking()
                .Where(b => b.MaDichVu == 2)
                .OrderBy(b => b.ThuTuBac)
                .ToListAsync();
            var kv = await _db.SystemSettings.AsNoTracking()
                .ToDictionaryAsync(s => s.SettingKey, s => s.SettingValue, StringComparer.OrdinalIgnoreCase);

            string GetStr(string key, string fallback) =>
                kv.TryGetValue(key, out var v) && !string.IsNullOrWhiteSpace(v) ? v : fallback;
            int GetInt(string key, int fallback) =>
                kv.TryGetValue(key, out var v) && int.TryParse(v, out var n) ? n : fallback;
            decimal GetDec(string key, decimal fallback) =>
                kv.TryGetValue(key, out var v) && decimal.TryParse(v, NumberStyles.Any, CultureInfo.InvariantCulture, out var d) ? d : fallback;
            bool GetBool(string key, bool fallback) =>
                kv.TryGetValue(key, out var v) && bool.TryParse(v, out var b) ? b : fallback;

            return Ok(new
            {
                maToChuc = org?.MaToChuc ?? 1,
                tenToChuc = GetStr("building_name", org?.TenToChuc ?? "SmartStay Co-Living Residence"),
                buildingName = GetStr("building_name", org?.TenToChuc ?? "SmartStay Co-Living Residence"),
                buildingAddress = GetStr("building_address", "475A Điện Biên Phủ, Phường 25, Quận Bình Thạnh, TP.HCM"),
                hotline = GetStr("hotline", "1900 8899 24"),
                meterClosingDay = GetInt("meter_closing_day", 28),
                maNganHang = org?.MaNganHang ?? "970422",
                soTaiKhoanNganHang = org?.SoTaiKhoanNganHang ?? "VA-SMARTSTAY-••••8899",
                tenChuTaiKhoan = org?.TenChuTaiKhoan ?? "QUY NOI KHU SMARTSTAY (SANDBOX)",
                soNgayHanThanhToan = org?.SoNgayHanThanhToan ?? 10,
                fixedServiceFee = GetDec("fixed_service_fee", 200000m),
                slaUrgentHours = GetInt("sla_urgent_hours", 2),
                slaHighHours = GetInt("sla_high_hours", 8),
                slaMediumHours = GetInt("sla_medium_hours", 24),
                slaLowHours = GetInt("sla_low_hours", 72),
                allowSelfRegister = GetBool("allow_self_register", true),
                chatMaxImageMb = GetInt("chat_max_image_mb", 10),
                isSandboxMode = (org?.SoTaiKhoanNganHang ?? "").StartsWith("VA-", StringComparison.OrdinalIgnoreCase)
                    || (org?.TenChuTaiKhoan ?? "").Contains("SANDBOX", StringComparison.OrdinalIgnoreCase),
                electricTiers = electricTiers.Select(b => new
                {
                    maBacGia = b.MaBacGia,
                    thuTuBac = b.ThuTuBac,
                    soLuongTu = b.SoLuongTu,
                    soLuongDen = b.SoLuongDen,
                    donGia = b.DonGia
                }),
                waterTiers = waterTiers.Select(b => new
                {
                    maBacGia = b.MaBacGia,
                    thuTuBac = b.ThuTuBac,
                    soLuongTu = b.SoLuongTu,
                    soLuongDen = b.SoLuongDen,
                    donGia = b.DonGia
                })
            });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi đọc cấu hình hệ thống từ CSDL.");
            return StatusCode(503, new { success = false, message = "Không thể đọc cấu hình hệ thống từ cơ sở dữ liệu." });
        }
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPut("cauhinh")]
    public async Task<IActionResult> UpdateSystemConfig([FromBody] UpdateSystemConfigDto req)
    {
        try
        {
            int? updatedBy = null;
            if (int.TryParse(User.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var uid) && uid > 0)
            {
                if (await _db.NguoiDungs.AnyAsync(u => u.MaNguoiDung == uid))
                    updatedBy = uid;
            }

            var isAdmin = User.IsInRole("Admin");

            var org = await _db.CauHinhToChucs.OrderBy(c => c.MaToChuc).FirstOrDefaultAsync();
            if (org == null)
            {
                org = new CauHinhToChuc
                {
                    MaToChuc = 1,
                    TenToChuc = "SmartStay Co-Living Residence",
                    SoNgayHanThanhToan = 10
                };
                _db.CauHinhToChucs.Add(org);
            }

            // Bảo vệ thông tin tài khoản thụ hưởng VietQR: chỉ Admin hệ thống mới được phép thay đổi
            if (!isAdmin)
            {
                var currentBin = (org.MaNganHang ?? "970422").Trim();
                var currentAcc = (org.SoTaiKhoanNganHang ?? string.Empty).Trim();
                var currentHolder = (org.TenChuTaiKhoan ?? string.Empty).Trim();

                var bankBinChanged = !string.IsNullOrWhiteSpace(req.BankBin)
                    && !string.Equals(req.BankBin.Trim(), currentBin, StringComparison.OrdinalIgnoreCase);
                var accChanged = !string.IsNullOrWhiteSpace(req.AccountNumber)
                    && !string.Equals(req.AccountNumber.Trim(), currentAcc, StringComparison.OrdinalIgnoreCase);
                var holderChanged = !string.IsNullOrWhiteSpace(req.AccountHolder)
                    && !string.Equals(req.AccountHolder.Trim(), currentHolder, StringComparison.OrdinalIgnoreCase);

                if (bankBinChanged || accChanged || holderChanged)
                {
                    return StatusCode(403, new
                    {
                        success = false,
                        errorCode = "ADMIN_ONLY_BANK_CONFIG",
                        message = "Chỉ Quản trị viên hệ thống (Admin) mới được phép thay đổi tài khoản ngân hàng thụ hưởng VietQR."
                    });
                }
            }

            if (!string.IsNullOrWhiteSpace(req.BuildingName))
                org.TenToChuc = req.BuildingName.Trim();
            if (isAdmin)
            {
                if (!string.IsNullOrWhiteSpace(req.BankBin))
                    org.MaNganHang = req.BankBin.Trim();
                if (!string.IsNullOrWhiteSpace(req.AccountNumber))
                    org.SoTaiKhoanNganHang = req.AccountNumber.Trim();
                if (!string.IsNullOrWhiteSpace(req.AccountHolder))
                    org.TenChuTaiKhoan = req.AccountHolder.Trim().ToUpperInvariant();
            }
            if (req.DueDays is > 0 and <= 31)
                org.SoNgayHanThanhToan = req.DueDays;
            if (updatedBy.HasValue)
                org.NguoiCapNhat = updatedBy.Value;

            if (req.ElectricPrices is { Count: > 0 })
            {
                await UpsertServiceTiersAsync(1, "Điện sinh hoạt", "kWh", req.ElectricPrices, new[] { (0m, (decimal?)50m), (51m, 100m), (101m, 200m), (201m, null) });
            }

            if (req.WaterPrices is { Count: > 0 })
            {
                await UpsertServiceTiersAsync(2, "Nước sinh hoạt", "m³", req.WaterPrices, new[] { (0m, (decimal?)5m), (6m, 10m), (11m, null) });
            }

            var pairs = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            if (!string.IsNullOrWhiteSpace(req.BuildingName)) pairs["building_name"] = req.BuildingName.Trim();
            if (!string.IsNullOrWhiteSpace(req.BuildingAddress)) pairs["building_address"] = req.BuildingAddress.Trim();
            if (!string.IsNullOrWhiteSpace(req.Hotline)) pairs["hotline"] = req.Hotline.Trim();
            if (req.MeterClosingDay is >= 1 and <= 31) pairs["meter_closing_day"] = req.MeterClosingDay.Value.ToString(CultureInfo.InvariantCulture);
            if (req.FixedServiceFee.HasValue && req.FixedServiceFee.Value >= 0) pairs["fixed_service_fee"] = req.FixedServiceFee.Value.ToString(CultureInfo.InvariantCulture);
            if (req.SlaUrgentHours is > 0 and <= 168) pairs["sla_urgent_hours"] = req.SlaUrgentHours.Value.ToString(CultureInfo.InvariantCulture);
            if (req.SlaHighHours is > 0 and <= 336) pairs["sla_high_hours"] = req.SlaHighHours.Value.ToString(CultureInfo.InvariantCulture);
            if (req.SlaMediumHours is > 0 and <= 720) pairs["sla_medium_hours"] = req.SlaMediumHours.Value.ToString(CultureInfo.InvariantCulture);
            if (req.SlaLowHours is > 0 and <= 720) pairs["sla_low_hours"] = req.SlaLowHours.Value.ToString(CultureInfo.InvariantCulture);
            if (req.AllowSelfRegister.HasValue) pairs["allow_self_register"] = req.AllowSelfRegister.Value ? "true" : "false";
            if (req.ChatMaxImageMb is >= 1 and <= 25) pairs["chat_max_image_mb"] = req.ChatMaxImageMb.Value.ToString(CultureInfo.InvariantCulture);

            if (pairs.Count > 0)
            {
                var keys = pairs.Keys.ToList();
                var existing = await _db.SystemSettings
                    .Where(s => keys.Contains(s.SettingKey))
                    .ToDictionaryAsync(s => s.SettingKey, StringComparer.OrdinalIgnoreCase);
                var now = DateTime.UtcNow;
                foreach (var kvp in pairs)
                {
                    if (existing.TryGetValue(kvp.Key, out var row))
                    {
                        row.SettingValue = kvp.Value;
                        row.UpdatedAt = now;
                        row.UpdatedBy = updatedBy;
                    }
                    else
                    {
                        _db.SystemSettings.Add(new SystemSetting
                        {
                            SettingKey = kvp.Key,
                            SettingValue = kvp.Value,
                            UpdatedAt = now,
                            UpdatedBy = updatedBy
                        });
                    }
                }
            }

            await _db.SaveChangesAsync();
            return Ok(new { success = true, message = "Đã lưu toàn bộ cấu hình hệ thống xuống Supabase PostgreSQL." });
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi lưu cấu hình hệ thống xuống CSDL.");
            return StatusCode(500, new { success = false, message = $"Không thể lưu cấu hình xuống CSDL: {ex.GetBaseException().Message}" });
        }
    }

    /// <summary>Kiểm tra sức khỏe kết nối thực tế (PostgreSQL, Storage, SignalR, Gemini) — tuyệt đối không trả raw secret.</summary>
    [Authorize(Roles = "Admin,QuanLy")]
    [HttpGet("health-check")]
    public async Task<IActionResult> HealthCheck(CancellationToken ct)
    {
        var items = new List<object>();

        // 1. Supabase PostgreSQL
        {
            var sw = Stopwatch.StartNew();
            try
            {
                var canConnect = await _db.Database.CanConnectAsync(ct);
                sw.Stop();
                items.Add(new
                {
                    key = "postgres",
                    name = "Supabase PostgreSQL",
                    online = canConnect,
                    latencyMs = sw.ElapsedMilliseconds,
                    detail = canConnect ? "Kết nối CSDL ổn định" : "Không thể mở kết nối tới PostgreSQL"
                });
            }
            catch
            {
                sw.Stop();
                items.Add(new { key = "postgres", name = "Supabase PostgreSQL", online = false, latencyMs = sw.ElapsedMilliseconds, detail = "Lỗi truy vấn kết nối CSDL" });
            }
        }

        // 2. Supabase Storage
        {
            var sw = Stopwatch.StartNew();
            var supaUrl = (GeminiConfigHelper.FirstNonEmpty(
                _config["Supabase:Url"],
                Environment.GetEnvironmentVariable("SUPABASE_URL")) ?? string.Empty).TrimEnd('/');
            var hasKey = !string.IsNullOrWhiteSpace(GeminiConfigHelper.FirstNonEmpty(
                _config["Supabase:ServiceRoleKey"],
                Environment.GetEnvironmentVariable("SUPABASE_SERVICE_ROLE_KEY"),
                _config["Supabase:AnonKey"],
                Environment.GetEnvironmentVariable("SUPABASE_ANON_KEY")));
            if (string.IsNullOrWhiteSpace(supaUrl))
            {
                sw.Stop();
                items.Add(new { key = "storage", name = "Supabase Storage", online = false, latencyMs = 0L, detail = "Chưa cấu hình URL dịch vụ lưu trữ" });
            }
            else
            {
                try
                {
                    using var resp = await _http.GetAsync($"{supaUrl}/storage/v1/health", ct);
                    sw.Stop();
                    var ok = (int)resp.StatusCode < 500;
                    items.Add(new
                    {
                        key = "storage",
                        name = "Supabase Storage",
                        online = ok,
                        latencyMs = sw.ElapsedMilliseconds,
                        detail = ok
                            ? (hasKey ? "Dịch vụ Storage sẵn sàng (đã nạp khóa bảo mật)" : "Máy chủ Storage phản hồi (chưa nạp khóa ghi)")
                            : $"Máy chủ Storage trả mã HTTP {(int)resp.StatusCode}"
                    });
                }
                catch
                {
                    sw.Stop();
                    items.Add(new { key = "storage", name = "Supabase Storage", online = false, latencyMs = sw.ElapsedMilliseconds, detail = "Không thể kết nối tới Supabase Storage" });
                }
            }
        }

        // 3. SignalR Realtime Hub
        {
            var sw = Stopwatch.StartNew();
            var ready = _hubContext != null;
            sw.Stop();
            items.Add(new
            {
                key = "signalr",
                name = "SignalR Realtime Hub",
                online = ready,
                latencyMs = sw.ElapsedMilliseconds,
                detail = ready ? "Hub Realtime & WebRTC Signaling đang hoạt động" : "Chưa khởi tạo HubContext"
            });
        }

        // 4. Gemini Vision / AI API
        {
            var sw = Stopwatch.StartNew();
            var geminiKey = GeminiConfigHelper.ResolveApiKey(_config);
            if (string.IsNullOrWhiteSpace(geminiKey))
            {
                sw.Stop();
                items.Add(new { key = "gemini", name = "Gemini Vision / AI API", online = false, latencyMs = 0L, detail = "Chưa thiết lập biến môi trường AI trên máy chủ" });
            }
            else
            {
                var isVertexExpress = GeminiConfigHelper.IsVertexExpressKey(geminiKey);
                var probeUrl = GeminiConfigHelper.GetHealthProbeEndpoint(geminiKey);
                var model = GeminiConfigHelper.ResolvePrimaryModel(_config);
                var gatewayLabel = isVertexExpress ? "Vertex AI / Gemini" : "Gemini API";
                try
                {
                    using var reqMsg = new HttpRequestMessage(HttpMethod.Head, probeUrl);
                    using var resp = await _http.SendAsync(reqMsg, ct);
                    sw.Stop();
                    var ok = (int)resp.StatusCode < 500;
                    items.Add(new
                    {
                        key = "gemini",
                        name = "Gemini Vision / AI API",
                        online = ok,
                        latencyMs = sw.ElapsedMilliseconds,
                        detail = ok
                            ? $"Cổng {gatewayLabel} sẵn sàng (model {model}, đã cấu hình khóa bảo mật)"
                            : $"Máy chủ {gatewayLabel} trả mã HTTP {(int)resp.StatusCode}"
                    });
                }
                catch
                {
                    sw.Stop();
                    items.Add(new { key = "gemini", name = "Gemini Vision / AI API", online = false, latencyMs = sw.ElapsedMilliseconds, detail = $"Không thể kết nối tới máy chủ {gatewayLabel}" });
                }
            }
        }

        return Ok(new
        {
            success = true,
            checkedAtUtc = DateTime.UtcNow,
            services = items
        });
    }

    private async Task UpsertServiceTiersAsync(
        int serviceId,
        string serviceName,
        string unit,
        List<decimal> prices,
        (decimal From, decimal? To)[] defaultRanges)
    {
        if (!await _db.DichVus.AnyAsync(d => d.MaDichVu == serviceId))
        {
            _db.DichVus.Add(new DichVu
            {
                MaDichVu = serviceId,
                TenDichVu = serviceName,
                DonVi = unit,
                LoaiDichVu = "BacThang",
                DangHoatDong = true
            });
            await _db.SaveChangesAsync();
        }

        var existing = await _db.BacGia
            .Where(b => b.MaDichVu == serviceId)
            .OrderBy(b => b.ThuTuBac)
            .ToListAsync();

        for (int i = 0; i < prices.Count; i++)
        {
            var tierNum = i + 1;
            var price = Math.Max(0m, prices[i]);
            var row = existing.FirstOrDefault(b => b.ThuTuBac == tierNum);
            if (row != null)
            {
                row.DonGia = price;
            }
            else
            {
                var range = i < defaultRanges.Length
                    ? defaultRanges[i]
                    : (From: i * 50m + 1m, To: (decimal?)null);
                _db.BacGia.Add(new BacGium
                {
                    MaDichVu = serviceId,
                    ThuTuBac = tierNum,
                    SoLuongTu = range.From,
                    SoLuongDen = range.To,
                    DonGia = price,
                    HieuLucTu = new DateOnly(2026, 1, 1)
                });
            }
        }
    }
}

public class UpdateSystemConfigDto
{
    public string? BuildingName { get; set; }
    public string? BuildingAddress { get; set; }
    public string? Hotline { get; set; }
    public int? MeterClosingDay { get; set; }
    public string? BankBin { get; set; }
    public string? AccountNumber { get; set; }
    public string? AccountHolder { get; set; }
    public int DueDays { get; set; } = 10;
    public List<decimal>? ElectricPrices { get; set; }
    public List<decimal>? WaterPrices { get; set; }
    public decimal? FixedServiceFee { get; set; }
    public int? SlaUrgentHours { get; set; }
    public int? SlaHighHours { get; set; }
    public int? SlaMediumHours { get; set; }
    public int? SlaLowHours { get; set; }
    public bool? AllowSelfRegister { get; set; }
    public int? ChatMaxImageMb { get; set; }
}
