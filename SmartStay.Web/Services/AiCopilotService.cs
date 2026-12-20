using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using SmartStay.Web.Data;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;

namespace SmartStay.Web.Services;

public interface IAiCopilotService
{
    Task<AiCopilotBootstrapDto?> GetBootstrapAsync(
        ClaimsPrincipal principal,
        string? route = null,
        string? activeTab = null,
        CancellationToken ct = default);
    Task<AiCopilotChatResponseDto?> ChatAsync(ClaimsPrincipal principal, AiCopilotChatRequestDto req, CancellationToken ct = default);
    Task<AiCopilotActionConfirmResponseDto> ConfirmActionAsync(ClaimsPrincipal principal, string actionId, CancellationToken ct = default);
    Task<bool> ClearHistoryAsync(ClaimsPrincipal principal, CancellationToken ct = default);
}

public sealed class AiCopilotService : IAiCopilotService
{
    private static readonly HttpClient _defaultGeminiHttp = new() { Timeout = TimeSpan.FromSeconds(24) };
    private static readonly ConcurrentDictionary<string, StagedAiAction> _pendingActions = new(StringComparer.Ordinal);

    private static readonly Regex _sensitiveKeyRegex = new(
        @"(password|passwd|pwd|secret|token|apikey|api_key|bearer|jwt|authorization|cookie|credential|antiforgery|private_key|social_chat|socialchat)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex _secretValueRegex = new(
        @"(Bearer\s+[A-Za-z0-9\-._~+/]+=*|eyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}|AIza[0-9A-Za-z\-_]{20,}|AQ\.[0-9A-Za-z\-_.]{12,}|sb_secret_[0-9A-Za-z\-_]+)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex _mentionTokenRegex = new(
        @"@([A-Za-z0-9._\-\u00C0-\u1EF9]{2,32})",
        RegexOptions.Compiled);

    private static readonly Regex _roomCodeRegex = new(
        @"\b([A-Za-z]\.\d{2,4}|[Pp]\.?\s*\d{3,4})\b",
        RegexOptions.Compiled);

    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;
    private readonly IDashboardSummaryService _dashboardSummary;
    private readonly IConfiguration _config;
    private readonly ILogger<AiCopilotService> _logger;
    private readonly HttpClient _geminiHttp;

    private sealed class StagedAiAction
    {
        public string ActionId { get; init; } = string.Empty;
        public int OwnerUserId { get; init; }
        public string OwnerRole { get; init; } = "CuDan";
        public string ToolName { get; init; } = string.Empty;
        public string Title { get; init; } = string.Empty;
        public Dictionary<string, string> Params { get; init; } = new();
        public DateTime ExpiresAtUtc { get; init; }
        public bool Executed { get; set; }
    }

    public sealed class SanitizedPageContext
    {
        public bool SharePageContext { get; init; } = true;
        public string Mode { get; init; } = "auto"; // auto | deep | quick
        public string ModelHint { get; init; } = "auto"; // auto | flash | pro
        public string Route { get; init; } = string.Empty;
        public string PageTitle { get; init; } = string.Empty;
        public string ActiveTab { get; init; } = string.Empty;
        public Dictionary<string, string> ActiveFilters { get; init; } = new();
        public AiSelectedEntityDto? SelectedEntity { get; init; }
        public List<AiVisibleMetricDto> VisibleMetrics { get; init; } = new();
        public List<string> Mentions { get; init; } = new();
        public bool BlockedPrivateSource { get; init; }
    }

    private sealed class GeminiCallResult
    {
        public string? Text { get; init; }
        public string? UsedModel { get; init; }
        public bool QuotaOrUpstreamFallback { get; init; }
    }

    private sealed record RoomElectricUsage(string SoHoaDon, string RoomCode, decimal Kwh, decimal ElecAmount);

    public AiCopilotService(
        SmartStayDbContext db,
        IIncidentCallSecurityService security,
        IDashboardSummaryService dashboardSummary,
        IConfiguration config,
        ILogger<AiCopilotService> logger,
        HttpClient? httpClient = null)
    {
        _db = db;
        _security = security;
        _dashboardSummary = dashboardSummary;
        _config = config;
        _logger = logger;
        _geminiHttp = httpClient ?? _defaultGeminiHttp;
    }

    private static string RoleLabelOf(string role) => role switch
    {
        "Admin" => "Admin Hệ Thống",
        "QuanLy" => "Ban Quản Lý",
        "KyThuat" => "Kỹ Thuật Viên",
        _ => "Cư Dân"
    };

    public static List<string> GetQuickChipsForRole(string role) => GetQuickChipsForPage(role, null, null);

    public static List<string> GetQuickChipsForPage(string role, string? route, string? activeTab = null)
    {
        var normRoute = NormalizeRoute(route);
        var normTab = NormalizeVi(activeTab);

        if (role is "Admin" or "QuanLy")
        {
            if (normRoute.StartsWith("/suco/kanban") || normRoute.StartsWith("/admin/kanban"))
            {
                return new()
                {
                    "Sự cố nào sắp hoặc đã quá hạn SLA?",
                    "Đề xuất phân công KTV cho phiếu khẩn cấp",
                    "Tóm tắt tình hình sửa chữa theo tòa nhà"
                };
            }

            if (normRoute.StartsWith("/hoadon") || normRoute.StartsWith("/admin/finance"))
            {
                return new()
                {
                    "Liệt kê hóa đơn chưa thu/quá hạn",
                    "Giải thích phòng có tiền điện cao bất thường",
                    "Tóm tắt tiến độ đối soát VietQR"
                };
            }

            if (normRoute.StartsWith("/phong/sodo") ||
                normRoute.StartsWith("/phong/quanlydangphong") ||
                normRoute.StartsWith("/admin/rooms") ||
                normRoute.StartsWith("/admin/publishing"))
            {
                var isBookings = normTab.Contains("duyet") || normTab.Contains("booking") || normRoute.Contains("bookings");
                return new()
                {
                    "Thống kê phòng trống & giường ở ghép còn chỗ",
                    "Tóm tắt phiếu đăng ký đang chờ duyệt",
                    isBookings
                        ? "Ưu tiên duyệt các phiếu DKP đang chờ theo ngày vào ở"
                        : "Phân tích tỷ lệ lấp đầy & phòng đang bảo trì"
                };
            }

            if (normRoute.StartsWith("/hopdong") || normRoute.StartsWith("/admin/contracts"))
            {
                return new()
                {
                    "Liệt kê hợp đồng sắp hết hạn trong 30 ngày",
                    "Thống kê phòng đang thuê và tiền cọc hiện tại",
                    "Tóm tắt tình hình cư dân và công nợ đi kèm"
                };
            }

            if (normRoute.StartsWith("/cauhinh") || normRoute.StartsWith("/hethong") || normRoute.StartsWith("/admin/config"))
            {
                return new()
                {
                    "Kiểm tra cấu hình VietQR & tài khoản ngân hàng",
                    "Tóm tắt biểu giá điện nước bậc thang hiện hành",
                    "Kiểm tra hạn thanh toán & trạng thái vận hành"
                };
            }

            if (normRoute.StartsWith("/thongbao") || normRoute.StartsWith("/spampenalty"))
            {
                return new()
                {
                    "Phát thông báo nhắc đóng phí toàn tòa nhà",
                    "Tóm tắt các chỉ số công nợ cần nhắc cư dân",
                    "Tổng hợp sự cố khẩn cấp đang ảnh hưởng tòa nhà"
                };
            }

            // Default: /Home/Index (Tổng quan)
            return new()
            {
                "Phân tích danh sách sự cố cần xử lý gấp",
                "Tổng hợp các chỉ số vận hành chính",
                "Giải thích cơ cấu doanh thu & công nợ"
            };
        }

        if (role == "KyThuat")
        {
            return new()
            {
                "Sự cố nào được giao cho tôi sắp hoặc quá hạn SLA?",
                "Tóm tắt lịch sử bảo trì các phòng đang mở sự cố",
                "Cập nhật phiếu sự cố sang Đang xử lý"
            };
        }

        // Cư dân (Flutter & Web Portal)
        if (normRoute.StartsWith("/cudan/hoadon") || normRoute.StartsWith("/resident/invoices"))
        {
            return new()
            {
                "Giải thích chi tiết hóa đơn điện nước tháng này của phòng tôi",
                "So sánh tiền điện nước phòng tôi với biểu giá bậc thang",
                "Hướng dẫn thanh toán VietQR cho hóa đơn chưa thu"
            };
        }

        if (normRoute.StartsWith("/cudan/suco") || normRoute.StartsWith("/resident/tickets"))
        {
            return new()
            {
                "Trạng thái các phiếu sự cố phòng tôi hiện tại",
                "Tạo phiếu báo sự cố mới cho phòng tôi",
                "Phiếu sự cố phòng tôi dự kiến xử lý trong bao lâu?"
            };
        }

        if (normRoute.StartsWith("/cudan/aiocr") ||
            normRoute.StartsWith("/cudan/chiatien") ||
            normRoute.StartsWith("/resident/services"))
        {
            return new()
            {
                "Ước tính tiền điện nước bậc thang từ chỉ số gần nhất của tôi",
                "So sánh chỉ số điện nước phòng tôi với kỳ hóa đơn trước",
                "Gợi ý cách chia tiền phòng và điện nước cho phòng tôi"
            };
        }

        if (normRoute.StartsWith("/resident/discovery") || normRoute.StartsWith("/discovery"))
        {
            return new()
            {
                "Thống kê phòng trống & giường ở ghép đang mở thuê",
                "So sánh các mức giá phòng trống hiện có",
                "Hướng dẫn quy trình đăng ký thuê phòng & duyệt phiếu"
            };
        }

        return new()
        {
            "Giải thích chi tiết hóa đơn điện nước tháng này",
            "Trạng thái các phiếu sự cố phòng tôi",
            "Thông tin hợp đồng thuê phòng của tôi"
        };
    }

    private static string BuildGreeting(UserScopeContext ctx)
    {
        var roomLabel = string.IsNullOrWhiteSpace(ctx.ActiveRoomCode) ? "Chưa gán phòng" : ctx.ActiveRoomCode;
        return ctx.Role switch
        {
            "Admin" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Admin Hệ Thống]. Tôi tự động nhận biết trang bạn đang mở và đối chiếu trực tiếp dữ liệu Supabase về doanh thu, công nợ, VietQR, SLA sự cố Kanban, quỹ phòng và phiếu đăng ký.",
            "QuanLy" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Ban Quản Lý]. Tôi theo dõi ngữ cảnh trang hiện tại và hỗ trợ tra cứu công nợ, VietQR, điều phối KTV Kanban, duyệt phòng và phát thông báo (có bước xác nhận).",
            "KyThuat" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Kỹ Thuật Viên]. Tôi theo dõi phiếu sự cố kỹ thuật, cảnh báo hạn SLA, lịch sử bảo trì phòng liên quan và hỗ trợ cập nhật tiến độ sửa chữa (có xác nhận).",
            _ => $"Xin chào {ctx.FullName} ({roomLabel})! Tôi là SmartStay AI Concierge [Cư Dân]. Tôi chỉ truy xuất dữ liệu thuộc phòng của riêng bạn: giải thích hóa đơn điện nước bậc thang, hợp đồng, ghi chỉ số, trạng thái sự cố và hỗ trợ tạo phiếu báo hỏng mới."
        };
    }

    private static string NormalizeRoute(string? route)
    {
        if (string.IsNullOrWhiteSpace(route)) return string.Empty;
        var clean = route.Trim();
        var qIdx = clean.IndexOf('?');
        if (qIdx >= 0)
        {
            var query = clean[(qIdx + 1)..];
            clean = clean[..qIdx];
            if (query.Contains("tab=bookings", StringComparison.OrdinalIgnoreCase))
                return (clean.TrimEnd('/').ToLowerInvariant() + "/bookings");
        }
        return clean.TrimEnd('/').ToLowerInvariant();
    }

    private static string NormalizeMode(string? mode)
    {
        var m = (mode ?? string.Empty).Trim().ToLowerInvariant();
        return m switch
        {
            "deep" or "phan_tich_sau" or "analysis" => "deep",
            "quick" or "summary" or "tom_tat" or "fast" => "quick",
            _ => "auto"
        };
    }

    private static string NormalizeModelHint(string? model)
    {
        var m = (model ?? string.Empty).Trim().ToLowerInvariant();
        return m switch
        {
            "pro" or "gemini-2.5-pro" or "gemini-1.5-pro" => "pro",
            "flash" or "gemini-2.0-flash" or "gemini-2.5-flash" => "flash",
            _ => "auto"
        };
    }

    private static string CleanText(string? value, int maxLen)
    {
        if (string.IsNullOrWhiteSpace(value)) return string.Empty;
        var cleaned = Regex.Replace(value.Trim(), @"\s+", " ");
        cleaned = _secretValueRegex.Replace(cleaned, "[REDACTED]");
        if (cleaned.Length > maxLen)
            cleaned = cleaned[..maxLen] + "…";
        return cleaned;
    }

    private static bool IsForbiddenSensitiveText(string? keyOrText)
    {
        if (string.IsNullOrWhiteSpace(keyOrText)) return false;
        return _sensitiveKeyRegex.IsMatch(keyOrText);
    }

    public static SanitizedPageContext SanitizePageContext(
        AiCopilotChatRequestDto req,
        string userMsg,
        UserScopeContext ctx)
    {
        var raw = req.PageContext;
        var share = raw?.SharePageContext ?? req.SharePageContext ?? true;
        var mode = NormalizeMode(raw?.Mode ?? req.Mode);
        var modelHint = NormalizeModelHint(raw?.Model);

        // Thu thập mentions từ cả payload lẫn nội dung gõ @... trong câu hỏi
        var mentionSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        void AddMention(string? token)
        {
            if (string.IsNullOrWhiteSpace(token) || mentionSet.Count >= 8) return;
            var cleaned = CleanText(token, 36).TrimStart('@');
            if (string.IsNullOrWhiteSpace(cleaned) || IsForbiddenSensitiveText(cleaned)) return;
            mentionSet.Add("@" + cleaned);
        }

        if (raw?.Mentions != null)
        {
            foreach (var m in raw.Mentions) AddMention(m);
        }
        if (req.Mentions != null)
        {
            foreach (var m in req.Mentions) AddMention(m);
        }
        foreach (Match m in _mentionTokenRegex.Matches(userMsg ?? string.Empty))
        {
            AddMention(m.Groups[1].Value);
        }

        var rawRoute = CleanText(raw?.Route, 120);
        var blockedPrivate = IsForbiddenSensitiveText(rawRoute)
            || rawRoute.Contains("/social", StringComparison.OrdinalIgnoreCase)
            || rawRoute.Contains("nhan-tin", StringComparison.OrdinalIgnoreCase);

        if (!share || blockedPrivate)
        {
            return new SanitizedPageContext
            {
                SharePageContext = false,
                Mode = mode,
                ModelHint = modelHint,
                Mentions = FilterMentionsByRole(mentionSet.ToList(), ctx),
                BlockedPrivateSource = blockedPrivate
            };
        }

        var filters = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (raw?.ActiveFilters != null)
        {
            foreach (var kv in raw.ActiveFilters.Take(8))
            {
                var k = CleanText(kv.Key, 40);
                var v = CleanText(kv.Value, 80);
                if (string.IsNullOrWhiteSpace(k) || string.IsNullOrWhiteSpace(v)) continue;
                if (IsForbiddenSensitiveText(k) || IsForbiddenSensitiveText(v)) continue;
                filters[k] = v;
            }
        }

        AiSelectedEntityDto? entity = null;
        if (raw?.SelectedEntity != null)
        {
            var eType = CleanText(raw.SelectedEntity.Type, 24).ToLowerInvariant();
            var eCode = CleanText(raw.SelectedEntity.Code, 40);
            var eLabel = CleanText(raw.SelectedEntity.Label, 100);
            if (!IsForbiddenSensitiveText(eType) &&
                !IsForbiddenSensitiveText(eCode) &&
                !IsForbiddenSensitiveText(eLabel) &&
                (!string.IsNullOrWhiteSpace(eCode) || !string.IsNullOrWhiteSpace(eLabel)))
            {
                entity = new AiSelectedEntityDto
                {
                    Type = eType,
                    Code = eCode,
                    Label = eLabel
                };
            }
        }

        // RBAC-guard selectedEntity for non-admin roles
        if (ctx.Role == "CuDan" && entity != null)
        {
            if (entity.Type == "booking" || entity.Code?.StartsWith("DKP-", StringComparison.OrdinalIgnoreCase) == true)
            {
                entity = null;
            }
            else if (entity.Type == "room" &&
                     !string.IsNullOrWhiteSpace(entity.Code) &&
                     !string.IsNullOrWhiteSpace(ctx.ActiveRoomCode) &&
                     !IsSameRoom(entity.Code, ctx.ActiveRoomCode))
            {
                // Chỉ cho phép giữ entity phòng khác nếu đang ở màn hình Khám phá phòng công khai
                if (!rawRoute.Contains("discovery", StringComparison.OrdinalIgnoreCase))
                    entity = null;
            }
        }
        else if (ctx.Role == "KyThuat" && entity != null)
        {
            if (entity.Type is "invoice" or "contract" or "booking" ||
                entity.Code?.StartsWith("HD-", StringComparison.OrdinalIgnoreCase) == true ||
                entity.Code?.StartsWith("DKP-", StringComparison.OrdinalIgnoreCase) == true)
            {
                entity = null;
            }
        }

        var metrics = new List<AiVisibleMetricDto>();
        if (raw?.VisibleMetrics != null)
        {
            foreach (var item in raw.VisibleMetrics.Take(8))
            {
                if (item == null) continue;
                var label = CleanText(item.Label, 60);
                var val = CleanText(item.Value, 80);
                if (string.IsNullOrWhiteSpace(label) || string.IsNullOrWhiteSpace(val)) continue;
                if (IsForbiddenSensitiveText(label) || IsForbiddenSensitiveText(val)) continue;
                // Kỹ thuật không nhận số liệu tài chính từ UI
                if (ctx.Role == "KyThuat" && MatchesAny(label.ToLowerInvariant(), NormalizeVi(label), "doanh thu", "cong no", "hoa don", "vietqr", "tien thue"))
                    continue;
                metrics.Add(new AiVisibleMetricDto { Label = label, Value = val });
            }
        }

        return new SanitizedPageContext
        {
            SharePageContext = true,
            Mode = mode,
            ModelHint = modelHint,
            Route = rawRoute,
            PageTitle = CleanText(raw?.PageTitle, 90),
            ActiveTab = CleanText(raw?.ActiveTab, 60),
            ActiveFilters = filters,
            SelectedEntity = entity,
            VisibleMetrics = metrics,
            Mentions = FilterMentionsByRole(mentionSet.ToList(), ctx),
            BlockedPrivateSource = false
        };
    }

    private static List<string> FilterMentionsByRole(List<string> mentions, UserScopeContext ctx)
    {
        if (mentions.Count == 0) return mentions;
        if (ctx.Role is "Admin" or "QuanLy") return mentions;

        var safe = new List<string>();
        foreach (var m in mentions)
        {
            var norm = NormalizeVi(m);
            if (ctx.Role == "KyThuat")
            {
                if (norm.Contains("hoadon") || norm.Contains("cauhinh") || norm.Contains("vietqr") || norm.Contains("doanhthu") || norm.Contains("hopdong"))
                    continue;
                safe.Add(m);
            }
            else
            {
                // Cư dân không được gắn thẻ cấu hình/tài chính toàn khu hoặc DKP nội bộ
                if (norm.Contains("cauhinh") || norm.Contains("doanhthu") || norm.Contains("congno") || norm.Contains("dkp-"))
                    continue;
                safe.Add(m);
            }
        }
        return safe;
    }

    private static bool IsSameRoom(string? candidate, string? myRoom)
    {
        if (string.IsNullOrWhiteSpace(candidate) || string.IsNullOrWhiteSpace(myRoom)) return false;
        var a = candidate.Trim().ToLowerInvariant().Replace(" ", "").Replace(".", "");
        var b = myRoom.Trim().ToLowerInvariant().Replace(" ", "").Replace(".", "");
        if (a == b) return true;
        var digitsA = Regex.Match(a, @"\d{2,4}$").Value;
        var digitsB = Regex.Match(b, @"\d{2,4}$").Value;
        return !string.IsNullOrEmpty(digitsA) && digitsA == digitsB && (a.StartsWith('p') || b.StartsWith('p') || a[0] == b[0]);
    }

    private static string NormalizeVi(string? input)
    {
        if (string.IsNullOrWhiteSpace(input)) return string.Empty;
        var formD = input.Trim().ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(formD.Length);
        foreach (var ch in formD)
        {
            var cat = CharUnicodeInfo.GetUnicodeCategory(ch);
            if (cat != UnicodeCategory.NonSpacingMark)
                sb.Append(ch == 'đ' ? 'd' : ch);
        }
        return sb.ToString().Normalize(NormalizationForm.FormC);
    }

    private static bool MatchesAny(string rawLower, string norm, params string[] keywords)
    {
        foreach (var kw in keywords)
        {
            if (rawLower.Contains(kw, StringComparison.OrdinalIgnoreCase) ||
                norm.Contains(NormalizeVi(kw), StringComparison.OrdinalIgnoreCase))
                return true;
        }
        return false;
    }

    private static string BuildPageContextPromptBlock(SanitizedPageContext pageCtx)
    {
        var sb = new StringBuilder();
        if (pageCtx.SharePageContext &&
            (!string.IsNullOrWhiteSpace(pageCtx.Route) ||
             !string.IsNullOrWhiteSpace(pageCtx.PageTitle) ||
             pageCtx.SelectedEntity != null ||
             pageCtx.VisibleMetrics.Count > 0))
        {
            sb.AppendLine("[NGỮ CẢNH TRANG NGƯỜI DÙNG ĐANG MỞ (TỪ GIAO DIỆN - CHỈ DÙNG ĐỂ ĐỊNH HƯỚNG, KHÔNG DÙNG ĐỂ CẤP QUYỀN/TÍNH TIỀN)]:");
            if (!string.IsNullOrWhiteSpace(pageCtx.Route))
                sb.AppendLine($"- Route: {pageCtx.Route}");
            if (!string.IsNullOrWhiteSpace(pageCtx.PageTitle))
                sb.AppendLine($"- Tiêu đề trang: {pageCtx.PageTitle}");
            if (!string.IsNullOrWhiteSpace(pageCtx.ActiveTab))
                sb.AppendLine($"- Tab đang chọn: {pageCtx.ActiveTab}");
            if (pageCtx.ActiveFilters.Count > 0)
                sb.AppendLine($"- Bộ lọc đang bật: {string.Join(", ", pageCtx.ActiveFilters.Select(kv => $"{kv.Key}={kv.Value}"))}");
            if (pageCtx.SelectedEntity != null)
                sb.AppendLine($"- Đối tượng đang mở/chọn: [{pageCtx.SelectedEntity.Type}] {pageCtx.SelectedEntity.Code} {pageCtx.SelectedEntity.Label}".Trim());
            if (pageCtx.VisibleMetrics.Count > 0)
                sb.AppendLine($"- Tóm tắt chỉ số hiển thị trên UI (tham khảo, luôn đối chiếu DB): {string.Join("; ", pageCtx.VisibleMetrics.Select(m => $"{m.Label}: {m.Value}"))}");
        }

        if (pageCtx.Mentions.Count > 0)
        {
            sb.AppendLine($"- Thẻ ngữ cảnh người dùng gắn (@mentions): {string.Join(", ", pageCtx.Mentions)}");
        }

        return sb.ToString().Trim();
    }

    private static DateTime ComputeSlaDeadlineUtc(PhieuSuCo t)
    {
        if (t.HanXuLy.HasValue)
            return DateTime.SpecifyKind(t.HanXuLy.Value, DateTimeKind.Utc);
        var created = DateTime.SpecifyKind(t.ThoiDiemTao, DateTimeKind.Utc);
        var u = NormalizeVi(t.UuTien);
        var hours = u.Contains("khan") || u.Contains("critical")
            ? 4
            : u.Contains("cao") || u.Contains("urgent")
                ? 12
                : u.Contains("thap") || u.Contains("low")
                    ? 48
                    : 24;
        return created.AddHours(hours);
    }

    private static string FormatSlaStatus(PhieuSuCo t, DateTime nowUtc)
    {
        var deadline = ComputeSlaDeadlineUtc(t);
        var diff = deadline - nowUtc;
        if (diff.TotalMinutes < 0)
        {
            var overdueHours = Math.Max(1, (int)Math.Ceiling(Math.Abs(diff.TotalHours)));
            return $"Quá hạn SLA {overdueHours}h";
        }
        if (diff.TotalHours <= 3)
        {
            var mins = Math.Max(1, (int)Math.Ceiling(diff.TotalMinutes));
            return $"Sắp quá hạn ({mins} phút)";
        }
        return $"Còn {(int)Math.Floor(diff.TotalHours)}h";
    }

    private async Task<List<AiCopilotHistoryItemDto>> GetRecentHistoryAsync(UserScopeContext ctx, CancellationToken ct)
    {
        try
        {
            var rows = await _db.AiCopilotMessages.AsNoTracking()
                .Where(m => m.UserId == ctx.UserId && m.Role == ctx.Role)
                .OrderByDescending(m => m.CreatedAt)
                .ThenByDescending(m => m.Id)
                .Take(16)
                .ToListAsync(ct);

            rows.Reverse();
            return rows.Select(m => new AiCopilotHistoryItemDto
            {
                Role = m.Sender,
                Content = m.Content,
                TimestampUtc = m.CreatedAt
            }).ToList();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Could not load AI Copilot history from database for user {UserId}.", ctx.UserId);
            return new List<AiCopilotHistoryItemDto>();
        }
    }

    private async Task AppendHistoryAsync(UserScopeContext ctx, string sender, string content, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(content)) return;
        try
        {
            _db.AiCopilotMessages.Add(new AiCopilotMessage
            {
                UserId = ctx.UserId,
                Role = ctx.Role,
                Sender = sender,
                Content = content,
                CreatedAt = DateTime.UtcNow
            });
            await _db.SaveChangesAsync(ct);

            var excess = await _db.AiCopilotMessages
                .Where(m => m.UserId == ctx.UserId && m.Role == ctx.Role)
                .OrderByDescending(m => m.CreatedAt)
                .ThenByDescending(m => m.Id)
                .Skip(24)
                .ToListAsync(ct);
            if (excess.Count > 0)
            {
                _db.AiCopilotMessages.RemoveRange(excess);
                await _db.SaveChangesAsync(ct);
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Could not persist AI Copilot message for user {UserId}.", ctx.UserId);
        }
    }

    private static void PruneExpiredActions()
    {
        var now = DateTime.UtcNow;
        foreach (var kv in _pendingActions)
        {
            if (kv.Value.ExpiresAtUtc < now || kv.Value.Executed)
                _pendingActions.TryRemove(kv.Key, out _);
        }
    }

    private static AiCopilotPendingActionDto StageAction(
        UserScopeContext ctx,
        string toolName,
        string title,
        string description,
        string confirmLabel,
        Dictionary<string, string> parameters)
    {
        PruneExpiredActions();
        var actionId = $"act_{Guid.NewGuid():N}"[..20];
        var staged = new StagedAiAction
        {
            ActionId = actionId,
            OwnerUserId = ctx.UserId,
            OwnerRole = ctx.Role,
            ToolName = toolName,
            Title = title,
            Params = parameters,
            ExpiresAtUtc = DateTime.UtcNow.AddMinutes(10)
        };
        _pendingActions[actionId] = staged;
        return new AiCopilotPendingActionDto
        {
            ActionId = actionId,
            ToolName = toolName,
            Title = title,
            Description = description,
            ConfirmLabel = confirmLabel,
            Params = parameters
        };
    }

    public async Task<AiCopilotBootstrapDto?> GetBootstrapAsync(
        ClaimsPrincipal principal,
        string? route = null,
        string? activeTab = null,
        CancellationToken ct = default)
    {
        var ctx = await _security.ResolveUserContextAsync(principal, ct);
        if (ctx == null) return null;

        var configuredKey = _config["GEMINI_API_KEY"]
                            ?? _config["Gemini:ApiKey"]
                            ?? Environment.GetEnvironmentVariable("GEMINI_API_KEY")
                            ?? Environment.GetEnvironmentVariable("GOOGLE_API_KEY");
        var llmOnline = !string.IsNullOrWhiteSpace(configuredKey)
                        && !configuredKey.StartsWith("YOUR_", StringComparison.OrdinalIgnoreCase);
        var llmModel = llmOnline
            ? ((_config["GEMINI_MODEL"]
                ?? _config["Gemini:Model"]
                ?? Environment.GetEnvironmentVariable("GEMINI_MODEL")
                ?? "gemini-2.5-flash").Trim())
            : string.Empty;

        return new AiCopilotBootstrapDto
        {
            UserId = ctx.UserId,
            Role = ctx.Role,
            RoleLabel = RoleLabelOf(ctx.Role),
            FullName = ctx.FullName,
            RoomCode = ctx.Role == "CuDan" ? (ctx.ActiveRoomCode ?? "Chưa gán phòng") : "Toàn khu",
            Greeting = BuildGreeting(ctx),
            QuickChips = GetQuickChipsForPage(ctx.Role, route, activeTab),
            History = await GetRecentHistoryAsync(ctx, ct),
            LlmOnline = llmOnline,
            LlmModel = llmModel
        };
    }

    public async Task<bool> ClearHistoryAsync(ClaimsPrincipal principal, CancellationToken ct = default)
    {
        var ctx = await _security.ResolveUserContextAsync(principal, ct);
        if (ctx == null) return false;
        var rows = await _db.AiCopilotMessages
            .Where(m => m.UserId == ctx.UserId && m.Role == ctx.Role)
            .ToListAsync(ct);
        if (rows.Count > 0)
        {
            _db.AiCopilotMessages.RemoveRange(rows);
            await _db.SaveChangesAsync(ct);
        }
        return true;
    }

    public async Task<AiCopilotChatResponseDto?> ChatAsync(ClaimsPrincipal principal, AiCopilotChatRequestDto req, CancellationToken ct = default)
    {
        var ctx = await _security.ResolveUserContextAsync(principal, ct);
        if (ctx == null) return null;

        var userMsg = (req.TinNhan ?? string.Empty).Trim();
        var q = userMsg.ToLowerInvariant();
        var qNorm = NormalizeVi(userMsg);
        var pageCtx = SanitizePageContext(req, userMsg, ctx);
        var history = await GetRecentHistoryAsync(ctx, ct);

        await AppendHistoryAsync(ctx, "user", userMsg, ct);

        AiCopilotChatResponseDto response = ctx.Role switch
        {
            "Admin" or "QuanLy" => await HandleManagementChatAsync(ctx, userMsg, q, qNorm, pageCtx, history, req.ImageBase64, ct),
            "KyThuat" => await HandleTechnicianChatAsync(ctx, userMsg, q, qNorm, pageCtx, history, ct),
            _ => await HandleResidentChatAsync(ctx, userMsg, q, qNorm, pageCtx, history, req.ImageBase64, ct)
        };

        response.VaiTro = ctx.Role;
        response.RoleLabel = RoleLabelOf(ctx.Role);
        response.AppliedMode = pageCtx.Mode;
        response.SharedPageTitle = pageCtx.SharePageContext && !string.IsNullOrWhiteSpace(pageCtx.PageTitle)
            ? pageCtx.PageTitle
            : null;
        response.QuickChips = GetQuickChipsForPage(
            ctx.Role,
            pageCtx.SharePageContext ? pageCtx.Route : null,
            pageCtx.SharePageContext ? pageCtx.ActiveTab : null);
        response.ThoiGian = DateTime.UtcNow;

        await AppendHistoryAsync(ctx, "assistant", response.TraLoi, ct);
        return response;
    }

    // =========================================================================
    // 1. ADMIN & BAN QUẢN LÝ (KPI, Công nợ, Điện cao, VietQR, Kanban SLA, Phòng/Giường, DKP)
    // =========================================================================
    private async Task<AiCopilotChatResponseDto> HandleManagementChatAsync(
        UserScopeContext ctx,
        string userMsg,
        string q,
        string qNorm,
        SanitizedPageContext pageCtx,
        List<AiCopilotHistoryItemDto> history,
        string? imageBase64,
        CancellationToken ct)
    {
        var nowUtc = DateTime.UtcNow;
        var today = DateOnly.FromDateTime(nowUtc);

        var buildingFilter = ResolveBuildingFilter(pageCtx, q, qNorm);
        var summary = await _dashboardSummary.GetSummaryAsync(buildingFilter, ct);
        var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync(ct);

        var openTickets = await _db.PhieuSuCos.AsNoTracking()
            .Include(t => t.MaPhongNavigation).ThenInclude(p => p.MaToaNhaNavigation)
            .Include(t => t.NguoiDuocGiaoNavigation)
            .Where(t => t.TrangThai != "Hoàn thành" && t.TrangThai != "Từ chối" && t.TrangThai != "Spam")
            .OrderByDescending(t => t.UuTien == "Khẩn cấp")
            .ThenByDescending(t => t.ThoiDiemTao)
            .Take(20)
            .ToListAsync(ct);

        var technicians = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .Where(u => u.DangHoatDong && (u.MaVaiTroNavigation.TenVaiTro == "KyThuat" || u.MaVaiTroNavigation.TenVaiTro.Contains("Kỹ thuật")))
            .OrderBy(u => u.MaNguoiDung)
            .ToListAsync(ct);

        var techWorkload = technicians.ToDictionary(
            t => t.MaNguoiDung,
            t => openTickets.Count(inc => inc.NguoiDuocGiao == t.MaNguoiDung));

        var slaOverdueTickets = openTickets.Where(t => ComputeSlaDeadlineUtc(t) < nowUtc).ToList();
        var slaSoonTickets = openTickets.Where(t =>
        {
            var dl = ComputeSlaDeadlineUtc(t);
            return dl >= nowUtc && (dl - nowUtc).TotalHours <= 3;
        }).ToList();

        var recentInvoices = await _db.HoaDons.AsNoTracking()
            .Include(h => h.ChiTietHoaDons)
            .Include(h => h.MaHopDongNavigation).ThenInclude(hd => hd.MaPhongNavigation)
            .OrderByDescending(h => h.KyTinhTien)
            .ThenByDescending(h => h.MaHoaDon)
            .Take(50)
            .ToListAsync(ct);

        var unpaidInvoices = recentInvoices.Where(h => h.TrangThai != "Đã thanh toán").ToList();
        var overdueInvoices = unpaidInvoices.Where(h => (h.NgayDenHan ?? h.KyTinhTien.AddDays(10)) < today).ToList();
        var pendingVietQrInvoices = recentInvoices.Where(h => h.TrangThai == "Chờ đối soát").ToList();

        // Phân tích phòng có tiêu thụ điện cao bất thường từ dữ liệu DB gốc (khử trùng ChiTietHoaDon)
        var elecUsages = recentInvoices
            .Select(h =>
            {
                var dedupItems = InvoiceItemDeduplicator.Deduplicate(h.ChiTietHoaDons);
                return new RoomElectricUsage(
                    h.SoHoaDon,
                    h.MaHopDongNavigation?.MaPhongNavigation?.KyHieuPhong ?? "N/A",
                    dedupItems
                        .Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("dien"))
                        .Sum(i => i.SoLuong),
                    dedupItems
                        .Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("dien"))
                        .Sum(InvoiceItemDeduplicator.CalcItemTotal));
            })
            .Where(x => x.Kwh > 0)
            .OrderByDescending(x => x.Kwh)
            .ToList();
        var avgKwh = elecUsages.Count > 0 ? elecUsages.Average(x => x.Kwh) : 0m;
        var highElecRooms = elecUsages
            .Where(x => x.Kwh >= Math.Max(150m, avgKwh * 1.25m))
            .Take(5)
            .ToList();
        if (highElecRooms.Count == 0 && elecUsages.Count > 0)
            highElecRooms = elecUsages.Take(3).ToList();

        // Quỹ phòng trống, giường ở ghép & phiếu đăng ký chờ duyệt DKP-...
        var allRooms = await _db.Phongs.AsNoTracking()
            .Include(p => p.Giuongs)
            .Include(p => p.MaToaNhaNavigation)
            .OrderBy(p => p.SoTang).ThenBy(p => p.KyHieuPhong)
            .ToListAsync(ct);
        var emptyRooms = allRooms.Where(p => p.TrangThai == "Trống").ToList();
        var availableSharedBeds = allRooms
            .SelectMany(p => p.Giuongs.Where(g => g.TrangThai == "Trống").Select(g => new { p.KyHieuPhong, g.KyHieuGiuong, g.GiaThueThang }))
            .ToList();
        var pendingBookings = await _db.PhieuDangKyPhongs.AsNoTracking()
            .Where(b => b.TrangThai == "ChoDuyet")
            .OrderBy(b => b.NgayDuKienVaoO)
            .ThenByDescending(b => b.TaoLuc)
            .Take(10)
            .ToListAsync(ct);

        // Truy xuất đối tượng chi tiết nếu người dùng đang mở modal / gắn @mention
        var mentionedRoomCodes = ExtractMentionedRoomCodes(pageCtx, userMsg);
        var existingRoomSet = allRooms
            .Select(r => r.KyHieuPhong.Trim().ToUpperInvariant())
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        var missingMentionedRooms = mentionedRoomCodes
            .Where(rc => !existingRoomSet.Contains(rc))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        var matchedMentionedRooms = mentionedRoomCodes
            .Where(rc => existingRoomSet.Contains(rc))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        // Nếu prompt nhắc tới @P.xxx (hoặc mã phòng cụ thể) mà KHÔNG tồn tại trong DB (VD: @P.999),
        // báo rõ không tìm thấy thay vì trả tổng quan chung hoặc để LLM suy đoán.
        if (missingMentionedRooms.Count > 0 && matchedMentionedRooms.Count == 0)
        {
            var missingLabel = string.Join(", ", missingMentionedRooms);
            var sampleCodes = allRooms.Take(5).Select(r => r.KyHieuPhong).ToList();
            var sampleHint = sampleCodes.Count > 0
                ? $" Các mã phòng hợp lệ hiện có (ví dụ): **{string.Join(", ", sampleCodes)}**."
                : string.Empty;
            return new AiCopilotChatResponseDto
            {
                TraLoi = $"Không tìm thấy phòng **{missingLabel}** trong hệ thống SmartStay.{sampleHint}\nVui lòng kiểm tra lại mã phòng trên Sơ đồ phòng trước khi tra cứu.",
                Phong = summary.BuildingLabel,
                Provider = "SmartStay Copilot + Supabase RAG",
                FallbackUsed = true
            };
        }

        var entityDetailText = await ResolveTargetedManagementEntitySummaryAsync(pageCtx, userMsg, ct);
        if (missingMentionedRooms.Count > 0)
        {
            var missingNote = $"Không tìm thấy phòng {string.Join(", ", missingMentionedRooms)} trong hệ thống (tuyệt đối không bịa dữ liệu).";
            entityDetailText = string.IsNullOrWhiteSpace(entityDetailText) ? missingNote : $"{entityDetailText} | {missingNote}";
        }

        var cards = new List<AiCopilotCardDto>();
        AiCopilotPendingActionDto? pendingAction = null;

        var normRoute = NormalizeRoute(pageCtx.Route);
        var hasMention = (string tag) => pageCtx.Mentions.Any(m => NormalizeVi(m).Contains(NormalizeVi(tag)));

        // Tool 1 (Write - cần xác nhận): Phát thông báo
        if (MatchesAny(q, qNorm, "phat thong bao", "gui thong bao", "thong bao nhac", "nhac dong phi", "thong bao pccc"))
        {
            var isPccc = MatchesAny(q, qNorm, "pccc", "phong chay", "chay no");
            var colonIdx = userMsg.IndexOf(':');
            var customBody = colonIdx >= 0 && colonIdx + 1 < userMsg.Length
                ? userMsg[(colonIdx + 1)..].Trim()
                : string.Empty;

            var title = !string.IsNullOrWhiteSpace(customBody)
                ? (customBody.Length > 80 ? customBody[..80] + "..." : customBody)
                : (isPccc
                    ? "Kiểm tra hệ thống PCCC & an toàn căn hộ"
                    : "Nhắc lịch thanh toán hóa đơn dịch vụ kỳ hiện tại");
            var content = !string.IsNullOrWhiteSpace(customBody)
                ? customBody
                : (isPccc
                    ? "Ban Quản Lý kính đề nghị Quý cư dân phối hợp kiểm tra thiết bị điện và lối thoát hiểm PCCC định kỳ."
                    : "Ban Quản Lý kính đề nghị Quý cư dân kiểm tra chỉ số điện nước và hoàn tất thanh toán qua mã VietQR trên ứng dụng SmartStay trước ngày 05.");
            pendingAction = StageAction(
                ctx,
                toolName: "broadcast_notice",
                title: "Xác nhận phát thông báo toàn tòa nhà",
                description: $"Tiêu đề: {title}\nPhạm vi: Toàn tòa nhà (Khẩn cấp)",
                confirmLabel: "Xác nhận phát thông báo",
                parameters: new Dictionary<string, string>
                {
                    ["title"] = title,
                    ["content"] = content,
                    ["scope"] = "Toàn tòa nhà"
                });
        }
        // Tool 2 (Write - cần xác nhận): Gán kỹ thuật viên cho sự cố (nhận diện thêm từ selectedEntity / @SC-...)
        else if (MatchesAny(q, qNorm, "gan ky thuat", "phan cong ktv", "giao ktv", "gan ktv", "phan cong ky thuat", "giao phieu"))
        {
            var searchText = userMsg + " " + (pageCtx.SelectedEntity?.Code ?? "") + " " + string.Join(" ", pageCtx.Mentions);
            var targetTicket = FindMentionedTicket(openTickets, searchText)
                ?? openTickets.FirstOrDefault(t => t.NguoiDuocGiao == null)
                ?? openTickets.FirstOrDefault();
            var targetTech = FindMentionedTechnician(technicians, userMsg)
                ?? technicians.OrderBy(t => techWorkload.GetValueOrDefault(t.MaNguoiDung, 0)).FirstOrDefault();
            if (targetTicket != null && targetTech != null)
            {
                pendingAction = StageAction(
                    ctx,
                    toolName: "assign_technician",
                    title: $"Xác nhận gán KTV cho phiếu {targetTicket.SoPhieuSuCo}",
                    description: $"Sự cố: {targetTicket.TieuDe} ({targetTicket.MaPhongNavigation?.KyHieuPhong ?? "N/A"})\nKỹ thuật viên đề xuất: {targetTech.HoTen} (đang giữ {techWorkload.GetValueOrDefault(targetTech.MaNguoiDung, 0)} phiếu)",
                    confirmLabel: "Xác nhận gán KTV",
                    parameters: new Dictionary<string, string>
                    {
                        ["incidentId"] = targetTicket.MaPhieuSuCo.ToString(),
                        ["ticketCode"] = targetTicket.SoPhieuSuCo,
                        ["technicianId"] = targetTech.MaNguoiDung.ToString(),
                        ["technicianName"] = targetTech.HoTen
                    });
            }
        }

        // Read-only Cards chọn thông minh theo câu hỏi, @mentions và route hiện tại
        if (MatchesAny(q, qNorm, "tien dien cao", "dien cao", "bat thuong", "tieu thu dien"))
        {
            if (highElecRooms.Count > 0)
            {
                cards.Add(new AiCopilotCardDto
                {
                    Title = $"Phòng tiêu thụ điện cao (TB: {avgKwh:0.#} kWh)",
                    Type = "table",
                    Columns = new() { "Phòng", "Hóa đơn", "Điện (kWh)", "Tiền điện" },
                    Rows = highElecRooms.Select(x => new List<string>
                    {
                        x.RoomCode,
                        x.SoHoaDon,
                        $"{x.Kwh:0.#} kWh",
                        $"{x.ElecAmount:N0} đ"
                    }).ToList()
                });
            }
        }
        else if (MatchesAny(q, qNorm, "doi soat", "cho doi soat"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = "Tiến độ Đối soát VietQR",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Chờ đối soát", Value = $"{pendingVietQrInvoices.Count} phiếu", Tone = pendingVietQrInvoices.Count > 0 ? "warning" : "success" },
                    new() { Label = "Chưa thu", Value = $"{unpaidInvoices.Count} phiếu", Tone = unpaidInvoices.Count > 0 ? "danger" : "success" },
                    new() { Label = "Quá hạn", Value = $"{overdueInvoices.Count} phiếu", Tone = overdueInvoices.Count > 0 ? "danger" : "success" },
                    new() { Label = "Đã thu kỳ này", Value = $"{summary.MonthlyRevenue:N0} đ", Tone = "success" }
                }
            });
        }
        else if (MatchesAny(q, qNorm, "cong no", "doanh thu", "danh thu", "tai chinh", "hoa don", "chua thu", "qua han", "bao cao", "co cau") || hasMention("hoadon"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Chỉ số Tài chính ({summary.LatestBillingMonthLabel} · {summary.BuildingLabel})",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Đã thu", Value = $"{summary.MonthlyRevenue:N0} đ", Tone = "success" },
                    new() { Label = "Công nợ", Value = $"{summary.UncollectedAmount:N0} đ", Tone = summary.UncollectedAmount > 0 ? "danger" : "success" },
                    new() { Label = "HĐ chờ thu / quá hạn", Value = $"{summary.UncollectedInvoices} ({overdueInvoices.Count} quá hạn)", Tone = "warning" },
                    new() { Label = "Lấp đầy", Value = $"{summary.OccupiedRooms}/{summary.TotalRooms} ({summary.OccupancyRate}%)", Tone = "primary" }
                }
            });
            if (summary.UnpaidInvoiceSummaries.Count > 0)
            {
                cards.Add(new AiCopilotCardDto
                {
                    Title = "Chi tiết hóa đơn công nợ",
                    Type = "list",
                    Items = summary.UnpaidInvoiceSummaries.Take(6).ToList()
                });
            }
        }
        else if (MatchesAny(q, qNorm, "vietqr", "ngan hang", "tai khoan", "cau hinh") || hasMention("cauhinh"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = "Cấu hình Thanh toán VietQR",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Ngân hàng (BIN)", Value = cauHinh?.MaNganHang ?? "970422", Tone = "primary" },
                    new() { Label = "Số tài khoản", Value = cauHinh?.SoTaiKhoanNganHang ?? "Chưa cấu hình", Tone = "neutral" },
                    new() { Label = "Chủ tài khoản", Value = cauHinh?.TenChuTaiKhoan ?? "SMARTSTAY", Tone = "neutral" },
                    new() { Label = "Hạn thanh toán", Value = $"{cauHinh?.SoNgayHanThanhToan ?? 10} ngày", Tone = "success" }
                }
            });
        }
        else if (MatchesAny(q, qNorm, "su co", "kanban", "ky thuat", "bao tri", "sla", "khan cap", "sua chua", "gan") || hasMention("suco") || normRoute.StartsWith("/suco"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Sự cố Kanban & SLA ({openTickets.Count} mở · {slaOverdueTickets.Count} quá hạn)",
                Type = "table",
                Columns = new() { "Mã phiếu", "Phòng", "Ưu tiên", "SLA", "KTV" },
                Rows = openTickets.Take(6).Select(t => new List<string>
                {
                    t.SoPhieuSuCo,
                    t.MaPhongNavigation?.KyHieuPhong ?? "-",
                    t.UuTien,
                    FormatSlaStatus(t, nowUtc),
                    t.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"
                }).ToList()
            });
        }
        else if (MatchesAny(q, qNorm, "phong", "lap day", "trong", "giuong", "o ghep", "dang ky", "cho duyet", "dkp", "hop dong") || hasMention("phong") || hasMention("dkp"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = "Quỹ phòng, Giường ở ghép & Phiếu đăng ký",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Đang ở", Value = $"{summary.OccupiedRooms}/{summary.TotalRooms} ({summary.OccupancyRate}%)", Tone = "primary" },
                    new() { Label = "Phòng trống", Value = $"{emptyRooms.Count}", Tone = "success" },
                    new() { Label = "Giường ở ghép trống", Value = $"{availableSharedBeds.Count}", Tone = "primary" },
                    new() { Label = "Phiếu ĐK chờ duyệt", Value = $"{pendingBookings.Count}", Tone = pendingBookings.Count > 0 ? "warning" : "success" }
                }
            });
            if (pendingBookings.Count > 0 && MatchesAny(q, qNorm, "dang ky", "cho duyet", "dkp"))
            {
                cards.Add(new AiCopilotCardDto
                {
                    Title = $"Phiếu đăng ký chờ duyệt ({pendingBookings.Count})",
                    Type = "table",
                    Columns = new() { "Mã phiếu", "Phòng", "Người ĐK", "Vào ở" },
                    Rows = pendingBookings.Take(6).Select(b => new List<string>
                    {
                        b.MaPhieu,
                        b.KyHieuPhong,
                        b.HoTen,
                        b.NgayDuKienVaoO.ToString("dd/MM/yyyy")
                    }).ToList()
                });
            }
        }

        var bankInfo = !string.IsNullOrWhiteSpace(summary.BankSummary)
            ? summary.BankSummary
            : $"{cauHinh?.MaNganHang ?? "970422"} • STK: {cauHinh?.SoTaiKhoanNganHang ?? "Chưa cấu hình"}";

        var ticketsByBuilding = openTickets
            .GroupBy(t => t.MaPhongNavigation?.MaToaNhaNavigation?.TenToaNha ?? "Chưa phân tòa")
            .Select(g => $"{g.Key}: {g.Count()} phiếu ({g.Count(x => x.UuTien == "Khẩn cấp")} khẩn cấp)");

        var techLoadSummary = technicians.Count > 0
            ? string.Join(", ", technicians.Select(t => $"{t.HoTen} ({techWorkload.GetValueOrDefault(t.MaNguoiDung, 0)} phiếu đang mở)"))
            : "Chưa có";

        var scopeBuilder = new StringBuilder();
        scopeBuilder.AppendLine($"- Phạm vi lọc tòa nhà: {summary.BuildingLabel}.");
        scopeBuilder.AppendLine($"- Tổng phòng: {summary.TotalRooms} (Đang ở: {summary.OccupiedRooms} - {summary.OccupancyRate}%, Trống: {summary.EmptyRooms}, Bảo trì: {summary.MaintenanceRooms}, Đã đặt: {summary.ReservedRooms}).");
        scopeBuilder.AppendLine($"- Danh sách phòng trống ({emptyRooms.Count}): {(emptyRooms.Count > 0 ? string.Join(", ", emptyRooms.Take(10).Select(r => $"{r.KyHieuPhong} ({r.GiaThue:N0}đ)")) : "Không có")}.");
        scopeBuilder.AppendLine($"- Giường ở ghép còn trống ({availableSharedBeds.Count}): {(availableSharedBeds.Count > 0 ? string.Join(", ", availableSharedBeds.Take(8).Select(g => $"{g.KyHieuPhong}-{g.KyHieuGiuong} ({g.GiaThueThang:N0}đ)")) : "Không có")}.");
        scopeBuilder.AppendLine($"- Phiếu đăng ký phòng chờ duyệt ({pendingBookings.Count}): {(pendingBookings.Count > 0 ? string.Join("; ", pendingBookings.Take(6).Select(b => $"{b.MaPhieu} ({b.KyHieuPhong}): {b.HoTen}, dự kiến {b.NgayDuKienVaoO:dd/MM/yyyy}")) : "Không có")}.");
        scopeBuilder.AppendLine($"- Doanh thu kỳ {summary.LatestBillingMonthLabel}: Đã thu {summary.MonthlyRevenue:N0} VNĐ / Tổng phát hành {summary.TotalBilledThisMonth:N0} VNĐ.");
        scopeBuilder.AppendLine($"- Công nợ chưa thu: {summary.UncollectedInvoices} hóa đơn ({summary.UncollectedAmount:N0} VNĐ), quá hạn: {overdueInvoices.Count}, chờ đối soát VietQR: {pendingVietQrInvoices.Count}. Chi tiết: {(summary.UnpaidInvoiceSummaries.Count > 0 ? string.Join("; ", summary.UnpaidInvoiceSummaries) : "Không có")}.");
        scopeBuilder.AppendLine($"- Phòng tiêu thụ điện cao nhất (TB {avgKwh:0.#} kWh): {(highElecRooms.Count > 0 ? string.Join("; ", highElecRooms.Select(x => $"{x.RoomCode} ({x.SoHoaDon}): {x.Kwh:0.#} kWh = {x.ElecAmount:N0}đ")) : "Chưa có dữ liệu kWh")}.");
        scopeBuilder.AppendLine($"- VietQR / Ngân hàng: {bankInfo}, hạn thanh toán {cauHinh?.SoNgayHanThanhToan ?? 10} ngày.");
        scopeBuilder.AppendLine($"- Sự cố Kanban đang mở ({openTickets.Count} | Quá hạn SLA: {slaOverdueTickets.Count} | Sắp quá hạn <=3h: {slaSoonTickets.Count}) theo tòa: {(openTickets.Count > 0 ? string.Join(", ", ticketsByBuilding) : "Không có")}.");
        scopeBuilder.AppendLine($"- Chi tiết sự cố đang mở: {(openTickets.Count > 0 ? string.Join("; ", openTickets.Take(8).Select(t => $"{t.SoPhieuSuCo} ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} [{t.UuTien}, {t.TrangThai}, {FormatSlaStatus(t, nowUtc)}, KTV: {t.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"}]")) : "Không có")}.");
        scopeBuilder.AppendLine($"- Kỹ thuật viên & tải việc hiện tại: {techLoadSummary}.");
        scopeBuilder.AppendLine($"- Hợp đồng đang hiệu lực: {summary.ActiveContractsCount}, sắp hết hạn: {summary.ExpiringContractsCount}.");
        if (!string.IsNullOrWhiteSpace(entityDetailText))
            scopeBuilder.AppendLine($"- Chi tiết đối tượng đang chọn / gắn thẻ từ DB: {entityDetailText}");

        var gemini = await TryCallGeminiAsync(ctx, scopeBuilder.ToString(), pageCtx, history, userMsg, imageBase64, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini.Text)
            ? gemini.Text!
            : BuildManagementFallbackReply(
                ctx, summary, bankInfo, openTickets, slaOverdueTickets, slaSoonTickets,
                technicians, techWorkload, overdueInvoices, pendingVietQrInvoices,
                highElecRooms, avgKwh, emptyRooms, availableSharedBeds.Count, pendingBookings,
                pendingAction, pageCtx, q, qNorm, nowUtc);
        if (string.IsNullOrWhiteSpace(gemini.Text) && missingMentionedRooms.Count > 0)
        {
            reply = $"Lưu ý: Không tìm thấy phòng **{string.Join(", ", missingMentionedRooms)}** trong hệ thống SmartStay.\n\n{reply}";
        }

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = summary.BuildingLabel,
            Provider = !string.IsNullOrWhiteSpace(gemini.Text)
                ? $"{gemini.UsedModel ?? "Gemini API"} + Supabase RAG"
                : "SmartStay Copilot + Supabase RAG",
            FallbackUsed = string.IsNullOrWhiteSpace(gemini.Text),
            Cards = cards,
            PendingAction = pendingAction
        };
    }

    private static string ResolveBuildingFilter(SanitizedPageContext pageCtx, string q, string qNorm)
    {
        if (pageCtx.SharePageContext && pageCtx.ActiveFilters.TryGetValue("building", out var bVal) && !string.IsNullOrWhiteSpace(bVal))
        {
            var bn = NormalizeVi(bVal);
            if (bn == "a" || bn.Contains("toa nha a") || bn.Contains("toa a")) return "A";
            if (bn == "b" || bn.Contains("toa nha b") || bn.Contains("toa b")) return "B";
        }
        if (MatchesAny(q, qNorm, "toa nha a", "toa a")) return "A";
        if (MatchesAny(q, qNorm, "toa nha b", "toa b")) return "B";
        return "all";
    }

    private static List<string> ExtractMentionedRoomCodes(SanitizedPageContext pageCtx, string userMsg)
    {
        var results = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        void TryAdd(string rawToken)
        {
            var cleaned = rawToken.Trim().TrimStart('@').Replace(" ", "").ToUpperInvariant();
            if (string.IsNullOrWhiteSpace(cleaned)) return;
            // Loại trừ mã phiếu sự cố/hóa đơn/đăng ký
            if (cleaned.StartsWith("SC-", StringComparison.Ordinal)
                || cleaned.StartsWith("HD-", StringComparison.Ordinal)
                || cleaned.StartsWith("DKP-", StringComparison.Ordinal))
                return;

            // Chuẩn hóa P305 -> P.305, giữ nguyên P.999 / B.501 / C.305 / A.101 / P.BB9
            if (Regex.IsMatch(cleaned, @"^P\d{3,4}$"))
            {
                cleaned = "P." + cleaned[1..];
            }

            if (Regex.IsMatch(cleaned, @"^[A-Z]\.\d{2,4}$") || Regex.IsMatch(cleaned, @"^P\.[A-Z0-9]{2,5}$"))
            {
                if (seen.Add(cleaned)) results.Add(cleaned);
            }
        }

        foreach (var mention in pageCtx.Mentions)
        {
            TryAdd(mention);
        }

        foreach (Match m in _mentionTokenRegex.Matches(userMsg ?? string.Empty))
        {
            TryAdd(m.Groups[1].Value);
        }

        foreach (Match m in _roomCodeRegex.Matches(userMsg ?? string.Empty))
        {
            TryAdd(m.Value);
        }

        return results;
    }

    private async Task<string> ResolveTargetedManagementEntitySummaryAsync(
        SanitizedPageContext pageCtx,
        string userMsg,
        CancellationToken ct)
    {
        var details = new List<string>();
        var combined = $"{userMsg} {pageCtx.SelectedEntity?.Code} {string.Join(" ", pageCtx.Mentions)}";

        var scMatch = Regex.Match(combined, @"\bSC-[A-Za-z0-9-]+\b", RegexOptions.IgnoreCase);
        if (scMatch.Success)
        {
            var code = scMatch.Value.ToUpperInvariant();
            var inc = await _db.PhieuSuCos.AsNoTracking()
                .Include(p => p.MaPhongNavigation)
                .Include(p => p.NguoiDuocGiaoNavigation)
                .FirstOrDefaultAsync(p => p.SoPhieuSuCo == code, ct);
            if (inc != null)
            {
                details.Add($"Phiếu {inc.SoPhieuSuCo} (Phòng {inc.MaPhongNavigation?.KyHieuPhong}): {inc.TieuDe}, ưu tiên {inc.UuTien}, trạng thái {inc.TrangThai}, {FormatSlaStatus(inc, DateTime.UtcNow)}, KTV: {inc.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"}.");
            }
        }

        var hdMatch = Regex.Match(combined, @"\bHD-[A-Za-z0-9-]+\b", RegexOptions.IgnoreCase);
        if (hdMatch.Success)
        {
            var code = hdMatch.Value.ToUpperInvariant();
            var inv = await _db.HoaDons.AsNoTracking()
                .Include(h => h.ChiTietHoaDons)
                .Include(h => h.MaHopDongNavigation).ThenInclude(hd => hd.MaPhongNavigation)
                .FirstOrDefaultAsync(h => h.SoHoaDon == code, ct);
            if (inv != null)
            {
                details.Add($"Hóa đơn {inv.SoHoaDon} (Phòng {inv.MaHopDongNavigation?.MaPhongNavigation?.KyHieuPhong}): Kỳ {inv.KyTinhTien:MM/yyyy}, Tổng {inv.TongTien:N0}đ, Trạng thái {inv.TrangThai}, Hạn {(inv.NgayDenHan ?? inv.KyTinhTien.AddDays(10)):dd/MM/yyyy}.");
            }
        }

        var dkpMatch = Regex.Match(combined, @"\bDKP-[A-Za-z0-9-]+\b", RegexOptions.IgnoreCase);
        if (dkpMatch.Success)
        {
            var code = dkpMatch.Value.ToUpperInvariant();
            var bk = await _db.PhieuDangKyPhongs.AsNoTracking()
                .FirstOrDefaultAsync(b => b.MaPhieu == code, ct);
            if (bk != null)
            {
                details.Add($"Phiếu ĐK {bk.MaPhieu} (Phòng {bk.KyHieuPhong}): {bk.HoTen}, loại {bk.LoaiYeuCau}, trạng thái {bk.TrangThai}, dự kiến vào {bk.NgayDuKienVaoO:dd/MM/yyyy}.");
            }
        }

        var roomMatch = _roomCodeRegex.Match(combined);
        if (roomMatch.Success)
        {
            var token = roomMatch.Value.Trim().Replace(" ", "").ToUpperInvariant();
            if (Regex.IsMatch(token, @"^P\d{3,4}$")) token = "P." + token[1..];
            var room = await _db.Phongs.AsNoTracking()
                .Include(p => p.Giuongs)
                .Include(p => p.MaToaNhaNavigation)
                .FirstOrDefaultAsync(p => p.KyHieuPhong.ToUpper() == token, ct);
            if (room != null)
            {
                var freeBeds = room.Giuongs.Count(g => g.TrangThai == "Trống");
                details.Add($"Phòng {room.KyHieuPhong} ({room.MaToaNhaNavigation?.TenToaNha}, tầng {room.SoTang}): trạng thái {room.TrangThai}, giá {room.GiaThue:N0}đ, sức chứa {room.SucChua}, giường trống: {freeBeds}.");
            }
        }

        return string.Join(" | ", details);
    }

    // =========================================================================
    // 2. KỸ THUẬT VIÊN (CHỈ sự cố được giao & lịch sử bảo trì; CHẶN tài chính/hợp đồng)
    // =========================================================================
    private async Task<AiCopilotChatResponseDto> HandleTechnicianChatAsync(
        UserScopeContext ctx,
        string userMsg,
        string q,
        string qNorm,
        SanitizedPageContext pageCtx,
        List<AiCopilotHistoryItemDto> history,
        CancellationToken ct)
    {
        var nowUtc = DateTime.UtcNow;

        // Chặn tuyệt đối truy vấn tài chính / doanh thu / công nợ / hợp đồng
        if (MatchesAny(q, qNorm, "doanh thu", "danh thu", "cong no", "tien thue", "hop dong", "vietqr", "tai chinh", "so du", "ngan hang", "hoa don"))
        {
            return new AiCopilotChatResponseDto
            {
                TraLoi = "Quyền **Kỹ thuật viên** không được phép truy cập dữ liệu tài chính, doanh thu, công nợ hay hợp đồng thuê.\n" +
                         "Bạn có thể hỏi về **phiếu sự cố được giao**, **cảnh báo hạn SLA**, **lịch sử bảo trì phòng liên quan**, hoặc yêu cầu **cập nhật trạng thái sửa chữa**.",
                Phong = "Phạm vi Kỹ thuật",
                Provider = "SmartStay RBAC Guard"
            };
        }

        // Kiểm tra nếu KTV gắn thẻ @P.xxx không tồn tại trong hệ thống
        var techMentionedRooms = ExtractMentionedRoomCodes(pageCtx, userMsg);
        if (techMentionedRooms.Count > 0)
        {
            var knownRoomCodes = await _db.Phongs.AsNoTracking()
                .Select(p => p.KyHieuPhong.ToUpper())
                .ToListAsync(ct);
            var missingTechRooms = techMentionedRooms
                .Where(rc => !knownRoomCodes.Contains(rc, StringComparer.OrdinalIgnoreCase))
                .ToList();
            if (missingTechRooms.Count == techMentionedRooms.Count)
            {
                return new AiCopilotChatResponseDto
                {
                    TraLoi = $"Không tìm thấy phòng **{string.Join(", ", missingTechRooms)}** trong hệ thống SmartStay.",
                    Phong = "Phạm vi Kỹ thuật",
                    Provider = "SmartStay Copilot + Supabase RAG",
                    FallbackUsed = true
                };
            }
        }

        var ticketQuery = _db.PhieuSuCos.AsNoTracking()
            .Include(t => t.MaPhongNavigation)
            .Include(t => t.MaDanhMucNavigation)
            .Where(t => t.NguoiDuocGiao == ctx.UserId ||
                        (t.NguoiDuocGiao == null &&
                         (t.TrangThai == "Chờ xử lý" || t.TrangThai == "Đang xử lý" || t.TrangThai == "Open" || t.TrangThai == "InProgress") &&
                         (!ctx.ManagedBuildingId.HasValue || t.MaPhongNavigation.MaToaNha == ctx.ManagedBuildingId.Value)));

        var myTickets = await ticketQuery
            .OrderByDescending(t => t.UuTien == "Khẩn cấp")
            .ThenByDescending(t => t.ThoiDiemTao)
            .Take(12)
            .ToListAsync(ct);

        var relatedRoomIds = myTickets.Select(t => t.MaPhong).Distinct().ToList();
        var recentHistoryLogs = relatedRoomIds.Count > 0
            ? await _db.LichSuSuCos.AsNoTracking()
                .Include(l => l.MaPhieuSuCoNavigation).ThenInclude(p => p.MaPhongNavigation)
                .Where(l => relatedRoomIds.Contains(l.MaPhieuSuCoNavigation.MaPhong))
                .OrderByDescending(l => l.ThoiDiemThayDoi)
                .Take(8)
                .ToListAsync(ct)
            : new List<LichSuSuCo>();

        var cards = new List<AiCopilotCardDto>();
        AiCopilotPendingActionDto? pendingAction = null;

        // Write Tool (cần xác nhận): Cập nhật trạng thái phiếu sự cố (hỗ trợ lấy mã phiếu từ selectedEntity)
        if (MatchesAny(q, qNorm, "cap nhat", "chuyen trang thai", "bat dau sua", "dang xu ly", "dang sua", "hoan thanh", "da sua xong", "bao cao tien do"))
        {
            var openTickets = myTickets.Where(t => t.TrangThai != "Hoàn thành" && t.TrangThai != "Từ chối" && t.TrangThai != "Spam").ToList();
            var searchText = userMsg + " " + (pageCtx.SelectedEntity?.Code ?? "") + " " + string.Join(" ", pageCtx.Mentions);
            var target = FindMentionedTicket(openTickets, searchText) ?? openTickets.FirstOrDefault();
            if (target != null)
            {
                var nextStatus = MatchesAny(q, qNorm, "hoan thanh", "da sua xong", "nghiem thu", "xong")
                    ? IncidentStatus.Resolved
                    : IncidentStatus.InProgress;
                var nextLabel = nextStatus == IncidentStatus.Resolved ? "Hoàn thành" : "Đang xử lý";
                pendingAction = StageAction(
                    ctx,
                    toolName: "update_incident_status",
                    title: $"Xác nhận cập nhật phiếu {target.SoPhieuSuCo} → {nextLabel}",
                    description: $"Phòng: {target.MaPhongNavigation?.KyHieuPhong ?? "N/A"} — {target.TieuDe}\nGhi chú tiến độ: {userMsg}",
                    confirmLabel: $"Chuyển sang {nextLabel}",
                    parameters: new Dictionary<string, string>
                    {
                        ["incidentId"] = target.MaPhieuSuCo.ToString(),
                        ["ticketCode"] = target.SoPhieuSuCo,
                        ["status"] = nextStatus,
                        ["note"] = userMsg.Length > 250 ? userMsg[..250] : userMsg
                    });
            }
        }

        if (myTickets.Count > 0)
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Phiếu sự cố kỹ thuật phụ trách ({myTickets.Count})",
                Type = "table",
                Columns = new() { "Mã phiếu", "Phòng", "Sự cố", "SLA", "Trạng thái" },
                Rows = myTickets.Take(6).Select(t => new List<string>
                {
                    t.SoPhieuSuCo,
                    t.MaPhongNavigation?.KyHieuPhong ?? "-",
                    t.TieuDe.Length > 24 ? t.TieuDe[..24] + "…" : t.TieuDe,
                    FormatSlaStatus(t, nowUtc),
                    t.TrangThai
                }).ToList()
            });
        }

        if (MatchesAny(q, qNorm, "lich su", "bao tri", "tien do") && recentHistoryLogs.Count > 0)
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = "Lịch sử bảo trì gần đây của các phòng liên quan",
                Type = "list",
                Items = recentHistoryLogs.Take(5)
                    .Select(l => $"[{l.ThoiDiemThayDoi:dd/MM HH:mm}] {l.MaPhieuSuCoNavigation.SoPhieuSuCo} ({l.MaPhieuSuCoNavigation.MaPhongNavigation?.KyHieuPhong}): {l.TrangThaiMoi} — {l.GhiChu ?? "Cập nhật"}")
                    .ToList()
            });
        }

        var scopeData =
            $"- Kỹ thuật viên: {ctx.FullName}.\n" +
            $"- Phiếu sự cố được giao / chờ nhận ({myTickets.Count}): {(myTickets.Count > 0 ? string.Join("; ", myTickets.Take(8).Select(t => $"{t.SoPhieuSuCo} ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} [Ưu tiên: {t.UuTien}, {FormatSlaStatus(t, nowUtc)}, Trạng thái: {t.TrangThai}]")) : "Hiện chưa có phiếu nào")}.\n" +
            $"- Lịch sử bảo trì gần đây: {(recentHistoryLogs.Count > 0 ? string.Join("; ", recentHistoryLogs.Take(5).Select(l => $"{l.MaPhieuSuCoNavigation.SoPhieuSuCo}: {l.TrangThaiMoi} ({l.GhiChu})")) : "Chưa có")}.\n" +
            "- LƯU Ý BẢO MẬT: Tuyệt đối không đề cập hay suy đoán số liệu doanh thu, công nợ, hợp đồng.";

        var gemini = await TryCallGeminiAsync(ctx, scopeData, pageCtx, history, userMsg, null, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini.Text)
            ? gemini.Text!
            : (pendingAction != null
                ? $"Đã chuẩn bị lệnh cập nhật tiến độ cho phiếu **{pendingAction.Params["ticketCode"]}**.\nVui lòng bấm **Xác nhận** bên dưới để lưu trực tiếp xuống hệ thống Kanban."
                : myTickets.Count > 0
                    ? $"Danh sách công việc Kỹ thuật viên ({ctx.FullName}):\n• Hiện có **{myTickets.Count} phiếu sự cố** trong phạm vi phụ trách (**{myTickets.Count(t => ComputeSlaDeadlineUtc(t) < nowUtc)} quá hạn SLA**, **{myTickets.Count(t => t.UuTien == "Khẩn cấp")} Khẩn cấp**).\n" +
                      string.Join("\n", myTickets.Take(pageCtx.Mode == "quick" ? 3 : 5).Select(t => $"• **{t.SoPhieuSuCo}** ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} — {FormatSlaStatus(t, nowUtc)} [{t.TrangThai}]"))
                    : $"Hiện tại bạn ({ctx.FullName}) không có phiếu sự cố tồn đọng nào.");

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = "Phạm vi Kỹ thuật",
            Provider = !string.IsNullOrWhiteSpace(gemini.Text)
                ? $"{gemini.UsedModel ?? "Gemini API"} + Supabase RAG"
                : "SmartStay Copilot + Supabase RAG",
            FallbackUsed = string.IsNullOrWhiteSpace(gemini.Text),
            Cards = cards,
            PendingAction = pendingAction
        };
    }

    // =========================================================================
    // 3. CƯ DÂN (CHỈ dữ liệu phòng của chính mình; CHẶN phòng khác & doanh thu)
    // =========================================================================
    private async Task<AiCopilotChatResponseDto> HandleResidentChatAsync(
        UserScopeContext ctx,
        string userMsg,
        string q,
        string qNorm,
        SanitizedPageContext pageCtx,
        List<AiCopilotHistoryItemDto> history,
        string? imageBase64,
        CancellationToken ct)
    {
        var roomCode = ctx.ActiveRoomCode ?? "Chưa gán phòng";
        var normRoute = NormalizeRoute(pageCtx.Route);
        var isDiscoveryContext = normRoute.Contains("discovery") || MatchesAny(q, qNorm, "kham pha", "phong trong", "dang ky thue", "o ghep dang mo");

        // Chặn cư dân hỏi doanh thu / công nợ toàn tòa nhà
        if (MatchesAny(q, qNorm, "doanh thu", "danh thu", "tong cong no", "toan toa nha", "ty le lap day"))
        {
            return new AiCopilotChatResponseDto
            {
                TraLoi = $"Tài khoản Cư dân không có quyền xem báo cáo doanh thu hoặc dữ liệu toàn tòa nhà.\nTôi có thể hỗ trợ bạn kiểm tra **hóa đơn điện nước phòng {roomCode}**, **hợp đồng thuê** hoặc **tạo phiếu báo sự cố mới**.",
                Phong = roomCode,
                Provider = "SmartStay RBAC Guard"
            };
        }

        // Chặn cư dân hỏi dữ liệu riêng tư của phòng khác (kể cả qua @P.xxx hoặc câu hỏi)
        var roomCheckInput = userMsg + " " + string.Join(" ", pageCtx.Mentions);
        var roomMatch = _roomCodeRegex.Match(roomCheckInput);
        if (roomMatch.Success && !isDiscoveryContext && !string.IsNullOrWhiteSpace(ctx.ActiveRoomCode))
        {
            var mentionedRaw = roomMatch.Value.Trim().ToUpperInvariant();
            if (!IsSameRoom(mentionedRaw, ctx.ActiveRoomCode))
            {
                return new AiCopilotChatResponseDto
                {
                    TraLoi = $"Vì lý do bảo mật quyền riêng tư, tôi chỉ được phép cung cấp thông tin cho phòng của bạn (**{roomCode}**), không thể tra cứu dữ liệu của phòng **{mentionedRaw}**.",
                    Phong = roomCode,
                    Provider = "SmartStay RBAC Guard"
                };
            }
        }

        var residentInvoices = new List<HoaDon>();
        HopDong? activeContract = null;
        var myTickets = new List<PhieuSuCo>();
        var myMeterLogs = new List<PersonalMeterLog>();
        var electricTiers = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 1).OrderBy(b => b.ThuTuBac).ToListAsync(ct);
        var waterTiers = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 2).OrderBy(b => b.ThuTuBac).ToListAsync(ct);

        if (ctx.ActiveRoomId.HasValue)
        {
            residentInvoices = (await _db.HoaDons.AsNoTracking()
                .AsSplitQuery()
                .Include(h => h.ChiTietHoaDons)
                .Include(h => h.MaHopDongNavigation)
                .Where(h => h.MaHopDongNavigation.MaPhong == ctx.ActiveRoomId.Value)
                .OrderByDescending(h => h.KyTinhTien).ThenByDescending(h => h.MaHoaDon)
                .Take(6)
                .ToListAsync(ct))
                .GroupBy(h => h.MaHoaDon)
                .Select(g => g.First())
                .Take(3)
                .ToList();

            if (ctx.ActiveCuDanId.HasValue)
            {
                activeContract = await _db.CuDanHopDongs.AsNoTracking()
                    .Where(c => c.MaCuDan == ctx.ActiveCuDanId.Value && c.NgayChuyenRa == null)
                    .Include(c => c.MaHopDongNavigation)
                    .OrderByDescending(c => c.MaHopDongNavigation.TrangThai == "Đang hiệu lực")
                    .ThenByDescending(c => c.MaHopDong)
                    .Select(c => c.MaHopDongNavigation)
                    .FirstOrDefaultAsync(ct);
            }

            // Lọc cứng theo đúng MaPhong đang thuê của cư dân (tránh lộ phiếu phòng bảo trì khác như P.306/C.306)
            myTickets = await _db.PhieuSuCos.AsNoTracking()
                .Where(t => t.MaPhong == ctx.ActiveRoomId.Value)
                .OrderByDescending(t => t.ThoiDiemTao)
                .Take(6)
                .ToListAsync(ct);

            myMeterLogs = await _db.PersonalMeterLogs.AsNoTracking()
                .Where(m => m.UserId == ctx.UserId)
                .OrderByDescending(m => m.CreatedAt)
                .Take(3)
                .ToListAsync(ct);
        }

        // Chỉ truy xuất phòng trống CÔNG KHAI (không chứa thông tin cư dân khác) khi đang ở Khám phá phòng
        var publicEmptyRooms = isDiscoveryContext
            ? await _db.Phongs.AsNoTracking()
                .Include(p => p.Giuongs)
                .Where(p => p.TrangThai == "Trống")
                .OrderBy(p => p.GiaThue)
                .Take(8)
                .ToListAsync(ct)
            : new List<Phong>();

        // Ưu tiên chọn hóa đơn mà cư dân đang mở trong selectedEntity (chỉ trong danh sách residentInvoices của chính mình!)
        var latestInvoice = (!string.IsNullOrWhiteSpace(pageCtx.SelectedEntity?.Code)
            ? residentInvoices.FirstOrDefault(h => h.SoHoaDon.Equals(pageCtx.SelectedEntity.Code, StringComparison.OrdinalIgnoreCase))
            : null) ?? residentInvoices.FirstOrDefault();

        var cards = new List<AiCopilotCardDto>();
        AiCopilotPendingActionDto? pendingAction = null;

        // Write Tool (cần xác nhận): Tạo phiếu báo sự cố mới cho chính phòng của cư dân
        if (MatchesAny(q, qNorm, "tao phieu", "bao su co", "bao hong", "ri nuoc", "voi sen", "chap dien", "may lanh hong", "sua gap", "vo ong")
            && !MatchesAny(q, qNorm, "trang thai", "cac phieu", "danh sach phieu"))
        {
            if (ctx.ActiveRoomId.HasValue && ctx.ActiveCuDanId.HasValue)
            {
                var severity = MatchesAny(q, qNorm, "chap", "chay", "ri nuoc", "vo ong", "khan")
                    ? IncidentSeverity.Critical
                    : IncidentSeverity.Urgent;
                var cleanTitle = userMsg.Length > 100 ? userMsg[..100] : userMsg;
                if (MatchesAny(q, qNorm, "tao phieu bao su co moi") && userMsg.Length < 45)
                    cleanTitle = $"Yêu cầu kiểm tra & sửa chữa thiết bị phòng {roomCode}";

                pendingAction = StageAction(
                    ctx,
                    toolName: "create_incident",
                    title: $"Xác nhận tạo phiếu sự cố cho phòng {roomCode}",
                    description: $"Nội dung: {cleanTitle}\nMức độ ưu tiên đề xuất: {IncidentSeverity.ToLegacyPriority(severity)}",
                    confirmLabel: "Xác nhận gửi phiếu sự cố",
                    parameters: new Dictionary<string, string>
                    {
                        ["title"] = cleanTitle,
                        ["description"] = $"[Khởi tạo qua AI Concierge - Phòng {roomCode}] {userMsg}",
                        ["severity"] = severity,
                        ["roomCode"] = roomCode
                    });
            }
        }

        // Read-only Cards cho Cư dân
        if (isDiscoveryContext && publicEmptyRooms.Count > 0)
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Phòng trống đang mở thuê ({publicEmptyRooms.Count})",
                Type = "table",
                Columns = new() { "Phòng", "Tầng", "Giá thuê/tháng", "Sức chứa" },
                Rows = publicEmptyRooms.Take(6).Select(p => new List<string>
                {
                    p.KyHieuPhong,
                    $"Tầng {p.SoTang}",
                    $"{p.GiaThue:N0} đ",
                    $"{p.SucChua} người"
                }).ToList()
            });
        }
        else if (MatchesAny(q, qNorm, "hoa don", "tien dien", "tien nuoc", "bac thang", "giai thich", "thanh toan", "vietqr", "chi so"))
        {
            if (latestInvoice != null)
            {
                var dedupItems = InvoiceItemDeduplicator.Deduplicate(latestInvoice.ChiTietHoaDons);
                decimal ItemTotal(ChiTietHoaDon i) => InvoiceItemDeduplicator.CalcItemTotal(i);
                var rentAmt = dedupItems.Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("phong")).Sum(ItemTotal);
                var elecAmt = dedupItems.Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("dien")).Sum(ItemTotal);
                var waterAmt = dedupItems.Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("nuoc")).Sum(ItemTotal);
                var elecKwh = dedupItems.Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("dien")).Sum(i => i.SoLuong);
                var waterM3 = dedupItems.Where(i => NormalizeVi(i.LoaiKhoanThu).Contains("nuoc")).Sum(i => i.SoLuong);
                cards.Add(new AiCopilotCardDto
                {
                    Title = $"Chi tiết Hóa đơn {latestInvoice.SoHoaDon} (Kỳ {latestInvoice.KyTinhTien:MM/yyyy})",
                    Type = "metrics",
                    Metrics = new()
                    {
                        new() { Label = "Tiền phòng", Value = $"{rentAmt:N0} đ", Tone = "neutral" },
                        new() { Label = $"Điện ({elecKwh:0.##} kWh)", Value = $"{elecAmt:N0} đ", Tone = "warning" },
                        new() { Label = $"Nước ({waterM3:0.##} m³)", Value = $"{waterAmt:N0} đ", Tone = "primary" },
                        new() { Label = "Tổng cộng", Value = $"{latestInvoice.TongTien:N0} đ", Tone = latestInvoice.TrangThai == "Đã thanh toán" ? "success" : "danger" }
                    }
                });
            }
        }
        else if (MatchesAny(q, qNorm, "hop dong", "tien coc", "gia han", "thoi han") && activeContract != null)
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Hợp đồng {activeContract.SoHopDong} ({roomCode})",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Trạng thái", Value = activeContract.TrangThai, Tone = "success" },
                    new() { Label = "Tiền thuê/tháng", Value = $"{activeContract.TienThueHangThang:N0} đ", Tone = "primary" },
                    new() { Label = "Tiền cọc", Value = $"{activeContract.TienDatCoc:N0} đ", Tone = "neutral" },
                    new() { Label = "Hiệu lực đến", Value = activeContract.NgayKetThuc.ToString("dd/MM/yyyy"), Tone = "warning" }
                }
            });
        }
        else if (MatchesAny(q, qNorm, "trang thai", "cac phieu", "su co", "sla") && myTickets.Count > 0)
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Phiếu sự cố phòng {roomCode}",
                Type = "table",
                Columns = new() { "Mã phiếu", "Tiêu đề", "Ưu tiên", "Trạng thái" },
                Rows = myTickets.Take(5).Select(t => new List<string>
                {
                    t.SoPhieuSuCo,
                    t.TieuDe.Length > 28 ? t.TieuDe[..28] + "…" : t.TieuDe,
                    t.UuTien,
                    t.TrangThai
                }).ToList()
            });
        }

        var invoiceSummary = latestInvoice != null
            ? $"Hóa đơn {latestInvoice.SoHoaDon} (Kỳ {latestInvoice.KyTinhTien:MM/yyyy}, trạng thái: {latestInvoice.TrangThai}, tổng: {latestInvoice.TongTien:N0} VNĐ)"
            : $"Phòng {roomCode} chưa có hóa đơn.";
        var prevInvoiceSummary = residentInvoices.Count > 1
            ? $"Kỳ trước {residentInvoices[1].SoHoaDon} ({residentInvoices[1].KyTinhTien:MM/yyyy}): {residentInvoices[1].TongTien:N0} VNĐ ({residentInvoices[1].TrangThai})."
            : string.Empty;
        var contractSummary = activeContract != null
            ? $"Hợp đồng {activeContract.SoHopDong}, trạng thái {activeContract.TrangThai}, hiệu lực {activeContract.NgayBatDau:dd/MM/yyyy} - {activeContract.NgayKetThuc:dd/MM/yyyy}, giá thuê {activeContract.TienThueHangThang:N0} đ/tháng."
            : "Chưa có hợp đồng lưu trú đang hiệu lực.";
        var electricTierSummary = electricTiers.Count > 0
            ? string.Join("; ", electricTiers.Select(t => $"Bậc {t.ThuTuBac}: {t.DonGia:N0}đ/kWh"))
            : "Theo biểu giá tòa nhà";
        var waterTierSummary = waterTiers.Count > 0
            ? string.Join("; ", waterTiers.Select(t => $"Bậc {t.ThuTuBac}: {t.DonGia:N0}đ/m³"))
            : "Theo biểu giá tòa nhà";
        var meterSummary = myMeterLogs.Count > 0
            ? string.Join("; ", myMeterLogs.Select(m => $"[{m.CreatedAt:dd/MM}] Điện +{m.ElectricUsed:0.#} kWh, Nước +{m.WaterUsed:0.#} m³, tạm tính {m.EstimatedCost:N0}đ"))
            : "Chưa có sổ tự ghi chỉ số gần đây";

        var scopeBuilder = new StringBuilder();
        scopeBuilder.AppendLine($"- Cư dân: {ctx.FullName}, Phòng: {roomCode}.");
        scopeBuilder.AppendLine($"- {invoiceSummary}");
        if (!string.IsNullOrWhiteSpace(prevInvoiceSummary))
            scopeBuilder.AppendLine($"- {prevInvoiceSummary}");
        scopeBuilder.AppendLine($"- {contractSummary}");
        scopeBuilder.AppendLine($"- Biểu giá điện: {electricTierSummary} | Nước: {waterTierSummary}.");
        scopeBuilder.AppendLine($"- Sổ ghi chỉ số cá nhân của cư dân: {meterSummary}.");
        scopeBuilder.AppendLine($"- Phiếu sự cố của phòng ({myTickets.Count}): {(myTickets.Count > 0 ? string.Join("; ", myTickets.Take(5).Select(t => $"{t.SoPhieuSuCo}: {t.TieuDe} [{t.TrangThai}]")) : "Chưa có")}.");
        if (publicEmptyRooms.Count > 0)
            scopeBuilder.AppendLine($"- Phòng trống công khai đang mở thuê: {string.Join("; ", publicEmptyRooms.Select(p => $"{p.KyHieuPhong} (Tầng {p.SoTang}, {p.GiaThue:N0}đ/tháng, sức chứa {p.SucChua})"))}.");
        scopeBuilder.AppendLine("- LƯU Ý BẢO MẬT: Chỉ trả lời về đúng phòng này (và danh sách phòng trống công khai nếu ở mục Khám phá phòng), không tiết lộ bất kỳ dữ liệu riêng tư của phòng khác hoặc tài chính toàn tòa nhà.");

        var gemini = await TryCallGeminiAsync(ctx, scopeBuilder.ToString(), pageCtx, history, userMsg, imageBase64, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini.Text)
            ? gemini.Text!
            : BuildResidentFallbackReply(
                ctx, roomCode, invoiceSummary, contractSummary, electricTierSummary, waterTierSummary,
                meterSummary, myTickets, publicEmptyRooms, pendingAction, pageCtx, q, qNorm);

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = roomCode,
            Provider = !string.IsNullOrWhiteSpace(gemini.Text)
                ? $"{gemini.UsedModel ?? "Gemini API"} + Supabase RAG"
                : "SmartStay Copilot + Supabase RAG",
            FallbackUsed = string.IsNullOrWhiteSpace(gemini.Text),
            Cards = cards,
            PendingAction = pendingAction
        };
    }

    // =========================================================================
    // 4. XÁC NHẬN & THỰC THI TOOL GHI DỮ LIỆU (RBAC + DB PERSISTENCE)
    // =========================================================================
    public async Task<AiCopilotActionConfirmResponseDto> ConfirmActionAsync(ClaimsPrincipal principal, string actionId, CancellationToken ct = default)
    {
        var ctx = await _security.ResolveUserContextAsync(principal, ct);
        if (ctx == null)
        {
            return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Phiên đăng nhập không hợp lệ." };
        }

        if (!_pendingActions.TryGetValue(actionId, out var staged) || staged.ExpiresAtUtc < DateTime.UtcNow)
        {
            return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Yêu cầu xác nhận đã hết hạn hoặc không tồn tại." };
        }

        if (staged.OwnerUserId != ctx.UserId || !string.Equals(staged.OwnerRole, ctx.Role, StringComparison.Ordinal))
        {
            return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Bạn không có quyền xác nhận thao tác của tài khoản khác." };
        }

        if (staged.Executed)
        {
            return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Thao tác này đã được thực thi trước đó." };
        }

        staged.Executed = true;

        switch (staged.ToolName)
        {
            case "broadcast_notice":
            {
                if (ctx.Role is not ("Admin" or "QuanLy"))
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Chỉ Admin hoặc Quản lý mới được phát thông báo." };

                var title = staged.Params.GetValueOrDefault("title", "Thông báo từ Ban Quản Lý");
                var content = staged.Params.GetValueOrDefault("content", title);
                var scope = staged.Params.GetValueOrDefault("scope", "Toàn tòa nhà");
                var now = DateTime.UtcNow;
                _db.ThongBaos.Add(new ThongBao
                {
                    TieuDe = title.Length > 200 ? title[..200] : title,
                    NoiDung = content,
                    PhamViNhan = scope,
                    NguoiTao = ctx.UserId,
                    ThoiDiemCongBo = now,
                    ThoiDiemTao = now
                });
                await _db.SaveChangesAsync(ct);

                var msg = $"Đã phát thông báo **\"{title}\"** tới phạm vi **{scope}** và lưu xuống Supabase.";
                await AppendHistoryAsync(ctx, "assistant", msg, ct);
                return new AiCopilotActionConfirmResponseDto
                {
                    Success = true,
                    ToolName = staged.ToolName,
                    Message = "Đã phát thông báo thành công.",
                    TraLoi = msg
                };
            }

            case "assign_technician":
            {
                if (ctx.Role is not ("Admin" or "QuanLy"))
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Chỉ Admin hoặc Quản lý mới được gán kỹ thuật viên." };

                if (!int.TryParse(staged.Params.GetValueOrDefault("incidentId"), out var incId) ||
                    !int.TryParse(staged.Params.GetValueOrDefault("technicianId"), out var techId))
                {
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Thiếu thông tin sự cố hoặc kỹ thuật viên." };
                }

                var update = await _security.UpdateIncidentStatusAsync(
                    ctx,
                    incId,
                    new UpdateIncidentStatusRequestDto
                    {
                        Status = IncidentStatus.InProgress,
                        AssignedTechnicianId = techId,
                        Reason = $"AI Copilot gán KTV {staged.Params.GetValueOrDefault("technicianName")} theo xác nhận của {ctx.FullName}"
                    },
                    ipAddress: null,
                    ct: ct);

                if (!update.Success)
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = update.Message };

                var msg = $"Đã gán kỹ thuật viên **{staged.Params.GetValueOrDefault("technicianName")}** cho phiếu **{staged.Params.GetValueOrDefault("ticketCode")}** và chuyển sang **Đang xử lý**.";
                await AppendHistoryAsync(ctx, "assistant", msg, ct);
                return new AiCopilotActionConfirmResponseDto
                {
                    Success = true,
                    ToolName = staged.ToolName,
                    Message = update.Message,
                    TraLoi = msg
                };
            }

            case "update_incident_status":
            {
                if (ctx.Role is not ("KyThuat" or "QuanLy" or "Admin"))
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Chỉ Kỹ thuật viên/Quản lý mới được cập nhật tiến độ sửa chữa." };

                if (!int.TryParse(staged.Params.GetValueOrDefault("incidentId"), out var incId))
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Mã phiếu sự cố không hợp lệ." };

                var status = staged.Params.GetValueOrDefault("status", IncidentStatus.InProgress);
                var note = staged.Params.GetValueOrDefault("note", $"Cập nhật bởi {ctx.FullName}");
                var update = await _security.UpdateIncidentStatusAsync(
                    ctx,
                    incId,
                    new UpdateIncidentStatusRequestDto
                    {
                        Status = status,
                        AssignedTechnicianId = ctx.Role == "KyThuat" ? ctx.UserId : null,
                        Reason = note
                    },
                    ipAddress: null,
                    ct: ct);

                if (!update.Success)
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = update.Message };

                var msg = $"Đã cập nhật phiếu **{staged.Params.GetValueOrDefault("ticketCode")}** sang trạng thái **{IncidentStatus.ToLegacyStatus(status)}** và ghi nhận lịch sử bảo trì.";
                await AppendHistoryAsync(ctx, "assistant", msg, ct);
                return new AiCopilotActionConfirmResponseDto
                {
                    Success = true,
                    ToolName = staged.ToolName,
                    Message = update.Message,
                    TraLoi = msg
                };
            }

            case "create_incident":
            {
                var created = await _security.CreateIncidentAsync(
                    ctx,
                    new CreateIncidentRequestDto
                    {
                        Title = staged.Params.GetValueOrDefault("title", "Báo cáo sự cố từ AI"),
                        Description = staged.Params.GetValueOrDefault("description", "Báo cáo sự cố từ AI Concierge"),
                        Severity = staged.Params.GetValueOrDefault("severity", IncidentSeverity.Urgent)
                    },
                    ipAddress: null,
                    ct: ct);

                if (!created.Success || created.Data == null)
                    return new AiCopilotActionConfirmResponseDto { Success = false, Message = created.Message };

                var msg = $"Đã tạo thành công phiếu sự cố **{created.Data.TicketCode}** cho phòng **{created.Data.RoomCode}** (Mức độ: **{created.Data.Severity}**) và đồng bộ lên Bảng Kanban Kỹ thuật.";
                await AppendHistoryAsync(ctx, "assistant", msg, ct);
                return new AiCopilotActionConfirmResponseDto
                {
                    Success = true,
                    ToolName = staged.ToolName,
                    Message = created.Message,
                    TraLoi = msg
                };
            }

            default:
                return new AiCopilotActionConfirmResponseDto { Success = false, Message = "Tool không được hỗ trợ." };
        }
    }

    // =========================================================================
    // HELPERS (Gemini Direct API Multi-Model + Quota Fallback + Deterministic RAG)
    // =========================================================================
    private static PhieuSuCo? FindMentionedTicket(List<PhieuSuCo> tickets, string text)
    {
        foreach (var t in tickets)
        {
            if (!string.IsNullOrWhiteSpace(t.SoPhieuSuCo) &&
                text.Contains(t.SoPhieuSuCo, StringComparison.OrdinalIgnoreCase))
                return t;
            var room = t.MaPhongNavigation?.KyHieuPhong;
            if (!string.IsNullOrWhiteSpace(room) &&
                text.Contains(room, StringComparison.OrdinalIgnoreCase))
                return t;
        }
        return null;
    }

    private static NguoiDung? FindMentionedTechnician(List<NguoiDung> techs, string text)
    {
        var norm = NormalizeVi(text);
        foreach (var t in techs)
        {
            if (norm.Contains(NormalizeVi(t.HoTen), StringComparison.OrdinalIgnoreCase) ||
                norm.Contains(NormalizeVi(t.TenDangNhap), StringComparison.OrdinalIgnoreCase))
                return t;
        }
        return null;
    }

    private List<string> ResolveGeminiModelChain(SanitizedPageContext pageCtx)
    {
        var configuredPrimary = _config["GEMINI_MODEL"]
                                ?? _config["Gemini:Model"]
                                ?? Environment.GetEnvironmentVariable("GEMINI_MODEL");
        var configuredDeep = _config["GEMINI_DEEP_MODEL"]
                             ?? _config["Gemini:DeepModel"]
                             ?? Environment.GetEnvironmentVariable("GEMINI_DEEP_MODEL");

        var chain = new List<string>();
        void AddUnique(string? model)
        {
            var m = (model ?? string.Empty).Trim();
            if (!string.IsNullOrWhiteSpace(m) && !chain.Contains(m, StringComparer.OrdinalIgnoreCase))
                chain.Add(m);
        }

        if (pageCtx.Mode == "deep" || pageCtx.ModelHint == "pro")
        {
            AddUnique(configuredDeep);
            AddUnique("gemini-2.5-flash");
            AddUnique("gemini-2.0-flash");
            AddUnique("gemini-2.0-flash-lite");
        }
        else if (pageCtx.Mode == "quick" || pageCtx.ModelHint == "flash")
        {
            AddUnique(configuredPrimary);
            AddUnique("gemini-2.0-flash-lite");
            AddUnique("gemini-2.0-flash");
            AddUnique("gemini-2.5-flash");
        }
        else
        {
            AddUnique(configuredPrimary);
            AddUnique("gemini-2.0-flash");
            AddUnique("gemini-2.5-flash");
            AddUnique("gemini-2.0-flash-lite");
        }

        return chain;
    }

    private static string BuildModeInstruction(string mode) => mode switch
    {
        "deep" => "CHẾ ĐỘ PHÂN TÍCH SÂU: Trả lời có cấu trúc rõ ràng gồm 3 phần ngắn gọn: (1) Hiện trạng & số liệu đối chiếu Supabase, (2) Điểm bất thường / rủi ro SLA hoặc công nợ, (3) Đề xuất hành động ưu tiên cụ thể.",
        "quick" => "CHẾ ĐỘ CHỈ TÓM TẮT NHANH: Trả lời siêu gọn trong 3-5 gạch đầu dòng trực diện nhất, ưu tiên số liệu cốt lõi, không giải thích dài dòng.",
        _ => "CHẾ ĐỘ TỰ ĐỘNG: Trả lời súc tích, sát ngữ cảnh trang người dùng đang mở; tự cân bằng giữa giải đáp trực tiếp, phân tích ngắn gọn và gợi ý hành động hợp lý."
    };

    private async Task<GeminiCallResult> TryCallGeminiAsync(
        UserScopeContext ctx,
        string scopeData,
        SanitizedPageContext pageCtx,
        List<AiCopilotHistoryItemDto> history,
        string userMsg,
        string? imageBase64,
        AiCopilotPendingActionDto? pendingAction,
        CancellationToken ct)
    {
        var apiKey = _config["GEMINI_API_KEY"]
                     ?? _config["Gemini:ApiKey"]
                     ?? Environment.GetEnvironmentVariable("GEMINI_API_KEY")
                     ?? Environment.GetEnvironmentVariable("GOOGLE_API_KEY");
        if (string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(userMsg))
            return new GeminiCallResult { QuotaOrUpstreamFallback = false };

        try
        {
            var pageContextBlock = BuildPageContextPromptBlock(pageCtx);
            var historyBlock = history.Count > 0
                ? "\n[LỊCH SỬ HỘI THOẠI GẦN ĐÂY]:\n" + string.Join("\n", history.TakeLast(6).Select(h => $"{(h.Role == "user" ? "Người dùng" : "AI")}: {h.Content}"))
                : string.Empty;
            var actionHint = pendingAction != null
                ? $"\n[THAO TÁC CHỜ XÁC NHẬN]: Hệ thống đã chuẩn bị sẵn thẻ xác nhận cho thao tác '{pendingAction.Title}'. Hãy giải thích ngắn gọn và mời người dùng bấm nút Xác nhận bên dưới."
                : string.Empty;

            var systemPrompt =
                $"Bạn là SmartStay AI Copilot phục vụ vai trò [{RoleLabelOf(ctx.Role)}]. " +
                "Trả lời bằng tiếng Việt rõ ràng, chuyên nghiệp, tuyệt đối tuân thủ phân quyền RBAC và không bịa số liệu.\n" +
                BuildModeInstruction(pageCtx.Mode) + "\n" +
                "QUY TẮC BẢO MẬT NGHIÊM NGẶT:\n" +
                "1) Dữ liệu [DỮ LIỆU GỐC SUPABASE] là nguồn sự thật duy nhất để tính tiền, đối soát công nợ, đánh giá SLA và cấp quyền.\n" +
                "2) Nếu có [NGỮ CẢNH TRANG NGƯỜI DÙNG ĐANG MỞ], chỉ dùng visibleMetrics để hiểu màn hình người dùng đang xem; KHÔNG BAO GIỜ tin visibleMetrics để tính tiền, xác nhận thanh toán hay cấp quyền.\n" +
                "3) Mọi thao tác ghi dữ liệu đều phải đi qua bước xác nhận (confirmation) của hệ thống.\n\n" +
                (string.IsNullOrWhiteSpace(pageContextBlock) ? string.Empty : pageContextBlock + "\n\n") +
                $"[DỮ LIỆU GỐC SUPABASE]:\n{scopeData}";

            var userPrompt = $"{historyBlock}{actionHint}\n\nCâu hỏi của {ctx.FullName} ({RoleLabelOf(ctx.Role)}): {userMsg}".Trim();

            var parts = new List<object> { new { text = userPrompt } };
            if (!string.IsNullOrWhiteSpace(imageBase64))
            {
                var raw = imageBase64.Trim();
                var mime = "image/jpeg";
                var m = Regex.Match(raw, @"^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$", RegexOptions.Singleline);
                if (m.Success) { mime = m.Groups[1].Value; raw = m.Groups[2].Value; }
                parts.Add(new { inline_data = new { mime_type = mime, data = raw } });
            }

            var maxTokens = pageCtx.Mode switch
            {
                "deep" => 1150,
                "quick" => 420,
                _ => 760
            };
            var temperature = pageCtx.Mode == "quick" ? 0.15 : 0.25;

            var payload = new
            {
                systemInstruction = new { parts = new[] { new { text = systemPrompt } } },
                contents = new[] { new { parts = parts.ToArray() } },
                generationConfig = new { temperature, maxOutputTokens = maxTokens }
            };
            var payloadJson = JsonSerializer.Serialize(payload);

            var trimmedKey = apiKey.Trim();
            var isVertexExpressKey = trimmedKey.StartsWith("AQ.", StringComparison.OrdinalIgnoreCase);
            var models = ResolveGeminiModelChain(pageCtx);
            var hadQuotaOrError = false;

            foreach (var model in models)
            {
                var endpoint = isVertexExpressKey
                    ? $"https://aiplatform.googleapis.com/v1/publishers/google/models/{model}:generateContent?key={Uri.EscapeDataString(trimmedKey)}"
                    : $"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={Uri.EscapeDataString(trimmedKey)}";

                try
                {
                    using var content = new StringContent(payloadJson, Encoding.UTF8, "application/json");
                    using var resp = await _geminiHttp.PostAsync(endpoint, content, ct);
                    if (resp.IsSuccessStatusCode)
                    {
                        using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync(ct));
                        if (doc.RootElement.TryGetProperty("candidates", out var cands) &&
                            cands.GetArrayLength() > 0 &&
                            cands[0].TryGetProperty("content", out var cObj) &&
                            cObj.TryGetProperty("parts", out var pArr) &&
                            pArr.GetArrayLength() > 0 &&
                            pArr[0].TryGetProperty("text", out var tEl))
                        {
                            var text = tEl.GetString()?.Trim();
                            if (!string.IsNullOrWhiteSpace(text))
                            {
                                return new GeminiCallResult
                                {
                                    Text = text,
                                    UsedModel = model,
                                    QuotaOrUpstreamFallback = hadQuotaOrError
                                };
                            }
                        }
                    }
                    else
                    {
                        hadQuotaOrError = true;
                        _logger.LogWarning(
                            "Gemini model {Model} returned HTTP {Status} for role {Role}; trying fallback model.",
                            model,
                            (int)resp.StatusCode,
                            ctx.Role);
                        // Nếu lỗi 401/403 (key sai) thì dừng sớm thay vì thử thêm nhiều model
                        if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                            break;
                    }
                }
                catch (TaskCanceledException ex) when (!ct.IsCancellationRequested)
                {
                    hadQuotaOrError = true;
                    _logger.LogWarning(ex, "Gemini model {Model} timed out; trying fallback.", model);
                }
                catch (Exception ex)
                {
                    hadQuotaOrError = true;
                    _logger.LogWarning(ex, "Gemini model {Model} request failed; trying fallback.", model);
                }
            }

            return new GeminiCallResult { QuotaOrUpstreamFallback = hadQuotaOrError };
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Gemini AI call failed for role {Role}; falling back to deterministic RAG summary.", ctx.Role);
            return new GeminiCallResult { QuotaOrUpstreamFallback = true };
        }
    }

    private static string BuildManagementFallbackReply(
        UserScopeContext ctx,
        DashboardSummaryDto summary,
        string bankInfo,
        List<PhieuSuCo> openTickets,
        List<PhieuSuCo> slaOverdueTickets,
        List<PhieuSuCo> slaSoonTickets,
        List<NguoiDung> technicians,
        Dictionary<int, int> techWorkload,
        List<HoaDon> overdueInvoices,
        List<HoaDon> pendingVietQrInvoices,
        List<RoomElectricUsage> highElecRooms,
        decimal avgKwh,
        List<Phong> emptyRooms,
        int availableSharedBedsCount,
        List<PhieuDangKyPhong> pendingBookings,
        AiCopilotPendingActionDto? pendingAction,
        SanitizedPageContext pageCtx,
        string q,
        string qNorm,
        DateTime nowUtc)
    {
        var isQuick = pageCtx.Mode == "quick";
        var isDeep = pageCtx.Mode == "deep";
        var pagePrefix = pageCtx.SharePageContext && !string.IsNullOrWhiteSpace(pageCtx.PageTitle)
            ? $" (Ngữ cảnh: {pageCtx.PageTitle})"
            : string.Empty;

        if (pendingAction != null)
        {
            return $"AI Copilot [{RoleLabelOf(ctx.Role)}] đã chuẩn bị sẵn thao tác **{pendingAction.Title}**.\n{pendingAction.Description}\nVui lòng bấm **Xác nhận** bên dưới để thực thi trực tiếp xuống hệ thống.";
        }

        if (MatchesAny(q, qNorm, "tien dien cao", "dien cao", "bat thuong"))
        {
            var list = highElecRooms.Take(isQuick ? 3 : 5).ToList();
            if (list.Count == 0)
                return $"Hiện chưa ghi nhận hóa đơn có sản lượng điện (kWh) bất thường trong kỳ gần nhất{pagePrefix}.";
            var lines = list.Select(x => $"• **{x.RoomCode}** ({x.SoHoaDon}): **{x.Kwh:0.#} kWh** ({x.ElecAmount:N0} VNĐ)");
            var deepTip = isDeep
                ? "\n• **Đề xuất**: Kiểm tra lịch sử công tơ OCR, đối chiếu thiết bị tiêu thụ lớn (máy lạnh/nóng lạnh) và gửi giải thích bậc thang cho cư dân."
                : string.Empty;
            return $"Phân tích tiêu thụ điện cao bất thường (Trung bình kỳ: **{avgKwh:0.#} kWh**){pagePrefix}:\n" + string.Join("\n", lines) + deepTip;
        }

        if (MatchesAny(q, qNorm, "doi soat", "cho doi soat"))
        {
            return $"Tiến độ đối soát VietQR{pagePrefix}:\n" +
                   $"• Hóa đơn đang **Chờ đối soát**: **{pendingVietQrInvoices.Count} phiếu**.\n" +
                   $"• Hóa đơn chưa thu: **{summary.UncollectedInvoices} phiếu** (tổng công nợ **{summary.UncollectedAmount:N0} VNĐ**, quá hạn: **{overdueInvoices.Count}**).\n" +
                   $"• Tài khoản thụ hưởng: **{bankInfo}**.";
        }

        if (MatchesAny(q, qNorm, "vietqr", "ngan hang", "cau hinh"))
        {
            return $"Cấu hình VietQR hiện tại [{RoleLabelOf(ctx.Role)}]{pagePrefix}:\n• Kênh thanh toán: **{bankInfo}**.\n• Dữ liệu đối chiếu trực tiếp từ Supabase SmartStayDB.";
        }

        if (MatchesAny(q, qNorm, "sla", "qua han", "su co", "kanban", "ky thuat", "sua chua", "khan cap"))
        {
            var sb = new StringBuilder();
            sb.AppendLine($"Phân tích Sự cố Kanban & SLA{pagePrefix}:");
            sb.AppendLine($"• Tổng đang mở: **{openTickets.Count} phiếu** | Quá hạn SLA: **{slaOverdueTickets.Count}** | Sắp quá hạn (≤3h): **{slaSoonTickets.Count}**.");
            foreach (var t in openTickets.Take(isQuick ? 3 : 5))
            {
                sb.AppendLine($"• **{t.SoPhieuSuCo}** ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} — *{t.UuTien}* · **{FormatSlaStatus(t, nowUtc)}** (KTV: {t.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"})");
            }
            if (!isQuick && technicians.Count > 0)
            {
                var bestTech = technicians.OrderBy(t => techWorkload.GetValueOrDefault(t.MaNguoiDung, 0)).First();
                sb.AppendLine($"• Đề xuất điều phối: Ưu tiên gán **{bestTech.HoTen}** (hiện giữ {techWorkload.GetValueOrDefault(bestTech.MaNguoiDung, 0)} phiếu). Gõ *\"Gán KTV {bestTech.HoTen} cho phiếu SC-...\"* để xác nhận.");
            }
            return sb.ToString().Trim();
        }

        if (MatchesAny(q, qNorm, "phong trong", "giuong", "o ghep", "dang ky", "cho duyet", "dkp"))
        {
            var sb = new StringBuilder();
            sb.AppendLine($"Thống kê Quỹ phòng & Phiếu đăng ký{pagePrefix}:");
            sb.AppendLine($"• Phòng trống: **{emptyRooms.Count}/{summary.TotalRooms}** | Giường ở ghép còn chỗ: **{availableSharedBedsCount}** | Lấp đầy: **{summary.OccupancyRate}%**.");
            sb.AppendLine($"• Phiếu đăng ký đang chờ duyệt (`DKP`): **{pendingBookings.Count} phiếu**.");
            if (!isQuick && pendingBookings.Count > 0)
            {
                foreach (var b in pendingBookings.Take(4))
                    sb.AppendLine($"• **{b.MaPhieu}** ({b.KyHieuPhong}): {b.HoTen} — dự kiến vào ở {b.NgayDuKienVaoO:dd/MM/yyyy}");
            }
            return sb.ToString().Trim();
        }

        var summaryReply = $"Tổng hợp Vận hành [{RoleLabelOf(ctx.Role)}]{pagePrefix}:\n" +
                           $"• Lấp đầy: **{summary.OccupiedRooms}/{summary.TotalRooms} phòng ({summary.OccupancyRate}%)** · Trống: **{summary.EmptyRooms}** · Bảo trì: **{summary.MaintenanceRooms}**.\n" +
                           $"• Đã thu kỳ {summary.LatestBillingMonthLabel}: **{summary.MonthlyRevenue:N0} VNĐ** · Công nợ chờ thu: **{summary.UncollectedAmount:N0} VNĐ** ({summary.UncollectedInvoices} hóa đơn, {overdueInvoices.Count} quá hạn).\n" +
                           $"• Sự cố Kanban đang mở: **{openTickets.Count} phiếu** ({slaOverdueTickets.Count} quá hạn SLA) · Phiếu ĐK chờ duyệt: **{pendingBookings.Count}**.";
        if (isDeep)
        {
            summaryReply += "\n• **Khuyến nghị ưu tiên**: (1) Xử lý các phiếu quá hạn/khẩn cấp trên Kanban, (2) Đối soát các hóa đơn Chờ đối soát VietQR & gửi nhắc phí cho hóa đơn quá hạn, (3) Phê duyệt sớm các phiếu đăng ký phòng chờ duyệt để tăng tỷ lệ lấp đầy.";
        }
        return summaryReply;
    }

    private static string BuildResidentFallbackReply(
        UserScopeContext ctx,
        string roomCode,
        string invoiceSummary,
        string contractSummary,
        string electricTierSummary,
        string waterTierSummary,
        string meterSummary,
        List<PhieuSuCo> myTickets,
        List<Phong> publicEmptyRooms,
        AiCopilotPendingActionDto? pendingAction,
        SanitizedPageContext pageCtx,
        string q,
        string qNorm)
    {
        if (pendingAction != null)
        {
            return $"Tôi đã soạn sẵn phiếu báo sự cố cho phòng **{roomCode}**.\n{pendingAction.Description}\nBấm **Xác nhận gửi phiếu sự cố** bên dưới để chuyển ngay sang Bảng Kanban Kỹ thuật.";
        }

        if (publicEmptyRooms.Count > 0 && MatchesAny(q, qNorm, "kham pha", "phong trong", "dang ky thue", "o ghep", "muc gia"))
        {
            var rows = publicEmptyRooms.Take(pageCtx.Mode == "quick" ? 3 : 5)
                .Select(p => $"• **{p.KyHieuPhong}** (Tầng {p.SoTang}): **{p.GiaThue:N0} VNĐ/tháng** · sức chứa {p.SucChua} người");
            return $"Các phòng trống đang mở thuê trên SmartStay:\n" + string.Join("\n", rows) +
                   "\n• Bạn có thể bấm trực tiếp vào thẻ phòng để xem ảnh/Video Tour và gửi phiếu đăng ký thuê.";
        }

        if (MatchesAny(q, qNorm, "hop dong", "tien coc", "gia han"))
        {
            return $"Thông tin Hợp đồng phòng **{roomCode}** ({ctx.FullName}):\n• {contractSummary}";
        }

        if (MatchesAny(q, qNorm, "trang thai", "cac phieu", "su co", "sla"))
        {
            return myTickets.Count > 0
                ? $"Trạng thái phiếu sự cố phòng **{roomCode}**:\n" + string.Join("\n", myTickets.Take(5).Select(t => $"• **{t.SoPhieuSuCo}**: {t.TieuDe} — **{t.TrangThai}**"))
                : $"Phòng **{roomCode}** hiện chưa có phiếu sự cố nào.";
        }

        if (MatchesAny(q, qNorm, "chi so", "chia tien", "uoc tinh"))
        {
            return $"Theo dõi điện nước phòng **{roomCode}**:\n" +
                   $"• Sổ ghi cá nhân gần nhất: {meterSummary}.\n" +
                   $"• Biểu giá Điện: {electricTierSummary} | Nước: {waterTierSummary}.\n" +
                   $"• {invoiceSummary}";
        }

        return $"Thông tin phòng **{roomCode}** ({ctx.FullName}):\n" +
               $"• {invoiceSummary}\n" +
               $"• Biểu giá Điện: {electricTierSummary} | Nước: {waterTierSummary}.\n" +
               $"• {contractSummary}";
    }
}
