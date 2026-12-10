using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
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
    Task<AiCopilotBootstrapDto?> GetBootstrapAsync(ClaimsPrincipal principal, CancellationToken ct = default);
    Task<AiCopilotChatResponseDto?> ChatAsync(ClaimsPrincipal principal, AiCopilotChatRequestDto req, CancellationToken ct = default);
    Task<AiCopilotActionConfirmResponseDto> ConfirmActionAsync(ClaimsPrincipal principal, string actionId, CancellationToken ct = default);
    Task<bool> ClearHistoryAsync(ClaimsPrincipal principal, CancellationToken ct = default);
}

public sealed class AiCopilotService : IAiCopilotService
{
    private static readonly HttpClient _geminiHttp = new() { Timeout = TimeSpan.FromSeconds(22) };
    private static readonly ConcurrentDictionary<string, StagedAiAction> _pendingActions = new(StringComparer.Ordinal);

    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;
    private readonly IDashboardSummaryService _dashboardSummary;
    private readonly IConfiguration _config;
    private readonly ILogger<AiCopilotService> _logger;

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

    public AiCopilotService(
        SmartStayDbContext db,
        IIncidentCallSecurityService security,
        IDashboardSummaryService dashboardSummary,
        IConfiguration config,
        ILogger<AiCopilotService> logger)
    {
        _db = db;
        _security = security;
        _dashboardSummary = dashboardSummary;
        _config = config;
        _logger = logger;
    }

    private static string RoleLabelOf(string role) => role switch
    {
        "Admin" => "Admin Hệ Thống",
        "QuanLy" => "Ban Quản Lý",
        "KyThuat" => "Kỹ Thuật Viên",
        _ => "Cư Dân"
    };

    private static string HistoryKey(UserScopeContext ctx) => $"{ctx.UserId}:{ctx.Role}";

    public static List<string> GetQuickChipsForRole(string role) => role switch
    {
        "Admin" => new()
        {
            "Báo cáo doanh thu & công nợ tháng này",
            "Kiểm tra cấu hình VietQR & ngân hàng",
            "Thống kê phòng trống & tỷ lệ lấp đầy",
            "Danh sách sự cố Kanban & gán kỹ thuật viên",
            "Phát thông báo nhắc đóng phí toàn tòa nhà"
        },
        "QuanLy" => new()
        {
            "Tra cứu công nợ hóa đơn chưa thu",
            "Kiểm tra cấu hình VietQR tòa nhà",
            "Danh sách sự cố Kanban & gán kỹ thuật viên",
            "Phát thông báo nhắc đóng phí toàn tòa nhà",
            "Thống kê phòng trống & hợp đồng sắp hết hạn"
        },
        "KyThuat" => new()
        {
            "Danh sách phiếu sự cố được giao cho tôi",
            "Lịch sử bảo trì các phòng đang mở sự cố",
            "Cập nhật phiếu sự cố sang Đang xử lý",
            "Báo cáo hoàn thành sửa chữa phiếu sự cố"
        },
        _ => new()
        {
            "Giải thích chi tiết hóa đơn điện nước tháng này",
            "Trạng thái các phiếu sự cố phòng tôi",
            "Thông tin hợp đồng thuê phòng của tôi",
            "Tạo phiếu báo sự cố mới cho phòng tôi"
        }
    };

    private static string BuildGreeting(UserScopeContext ctx)
    {
        var roomLabel = string.IsNullOrWhiteSpace(ctx.ActiveRoomCode) ? "Chưa gán phòng" : ctx.ActiveRoomCode;
        return ctx.Role switch
        {
            "Admin" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Admin Hệ Thống]. Tôi kết nối trực tiếp Supabase để tra cứu doanh thu, công nợ, tỷ lệ lấp đầy, cấu hình VietQR, sự cố Kanban và hỗ trợ phát thông báo hoặc gán kỹ thuật viên (có bước xác nhận).",
            "QuanLy" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Ban Quản Lý]. Tôi hỗ trợ tra cứu công nợ, kiểm tra VietQR, theo dõi Kanban, gán kỹ thuật viên và phát thông báo cư dân (có xác nhận trước khi thực thi).",
            "KyThuat" => $"Xin chào {ctx.FullName}! Tôi là SmartStay AI Copilot [Kỹ Thuật Viên]. Tôi chỉ hiển thị phiếu sự cố kỹ thuật, mức độ ưu tiên và lịch sử bảo trì phòng liên quan; hỗ trợ cập nhật trạng thái & báo cáo tiến độ sửa chữa.",
            _ => $"Xin chào {ctx.FullName} ({roomLabel})! Tôi là SmartStay AI Concierge [Cư Dân]. Tôi chỉ truy xuất dữ liệu phòng của riêng bạn: giải thích hóa đơn điện nước bậc thang, hợp đồng, trạng thái phiếu sự cố và hỗ trợ tạo phiếu báo hỏng mới (có xác nhận)."
        };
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

            // Giữ tối đa 24 tin nhắn gần nhất mỗi cặp (UserId, Role) để DB gọn nhẹ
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

    public async Task<AiCopilotBootstrapDto?> GetBootstrapAsync(ClaimsPrincipal principal, CancellationToken ct = default)
    {
        var ctx = await _security.ResolveUserContextAsync(principal, ct);
        if (ctx == null) return null;

        return new AiCopilotBootstrapDto
        {
            UserId = ctx.UserId,
            Role = ctx.Role,
            RoleLabel = RoleLabelOf(ctx.Role),
            FullName = ctx.FullName,
            RoomCode = ctx.Role == "CuDan" ? (ctx.ActiveRoomCode ?? "Chưa gán phòng") : "Toàn khu",
            Greeting = BuildGreeting(ctx),
            QuickChips = GetQuickChipsForRole(ctx.Role),
            History = await GetRecentHistoryAsync(ctx, ct)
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
        var history = await GetRecentHistoryAsync(ctx, ct);

        await AppendHistoryAsync(ctx, "user", userMsg, ct);

        AiCopilotChatResponseDto response = ctx.Role switch
        {
            "Admin" or "QuanLy" => await HandleManagementChatAsync(ctx, userMsg, q, qNorm, history, req.ImageBase64, ct),
            "KyThuat" => await HandleTechnicianChatAsync(ctx, userMsg, q, qNorm, history, ct),
            _ => await HandleResidentChatAsync(ctx, userMsg, q, qNorm, history, req.ImageBase64, ct)
        };

        response.VaiTro = ctx.Role;
        response.RoleLabel = RoleLabelOf(ctx.Role);
        response.QuickChips = GetQuickChipsForRole(ctx.Role);
        response.ThoiGian = DateTime.UtcNow;

        await AppendHistoryAsync(ctx, "assistant", response.TraLoi, ct);
        return response;
    }

    // =========================================================================
    // 1. ADMIN & BAN QUẢN LÝ (Full KPI, Công nợ, VietQR, Kanban, Phát TB, Gán KTV)
    // =========================================================================
    private async Task<AiCopilotChatResponseDto> HandleManagementChatAsync(
        UserScopeContext ctx,
        string userMsg,
        string q,
        string qNorm,
        List<AiCopilotHistoryItemDto> history,
        string? imageBase64,
        CancellationToken ct)
    {
        var summary = await _dashboardSummary.GetSummaryAsync("all", ct);
        var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync(ct);

        var openTickets = await _db.PhieuSuCos.AsNoTracking()
            .Include(t => t.MaPhongNavigation)
            .Include(t => t.NguoiDuocGiaoNavigation)
            .Where(t => t.TrangThai != "Hoàn thành" && t.TrangThai != "Từ chối" && t.TrangThai != "Spam")
            .OrderByDescending(t => t.ThoiDiemTao)
            .Take(10)
            .ToListAsync(ct);

        var technicians = await _db.NguoiDungs.AsNoTracking()
            .Include(u => u.MaVaiTroNavigation)
            .Where(u => u.DangHoatDong && (u.MaVaiTroNavigation.TenVaiTro == "KyThuat" || u.MaVaiTroNavigation.TenVaiTro.Contains("Kỹ thuật")))
            .OrderBy(u => u.MaNguoiDung)
            .ToListAsync(ct);

        var cards = new List<AiCopilotCardDto>();
        AiCopilotPendingActionDto? pendingAction = null;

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
        // Tool 2 (Write - cần xác nhận): Gán kỹ thuật viên cho sự cố
        else if (MatchesAny(q, qNorm, "gan ky thuat", "phan cong ktv", "giao ktv", "gan ktv", "phan cong ky thuat", "giao phieu"))
        {
            var targetTicket = FindMentionedTicket(openTickets, userMsg) ?? openTickets.FirstOrDefault();
            var targetTech = FindMentionedTechnician(technicians, userMsg) ?? technicians.FirstOrDefault();
            if (targetTicket != null && targetTech != null)
            {
                pendingAction = StageAction(
                    ctx,
                    toolName: "assign_technician",
                    title: $"Xác nhận gán KTV cho phiếu {targetTicket.SoPhieuSuCo}",
                    description: $"Sự cố: {targetTicket.TieuDe} ({targetTicket.MaPhongNavigation?.KyHieuPhong ?? "N/A"})\nKỹ thuật viên phụ trách: {targetTech.HoTen}",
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

        // Read-only Cards (công nợ, VietQR, Kanban, KPI phòng)
        if (MatchesAny(q, qNorm, "cong no", "doanh thu", "danh thu", "tai chinh", "hoa don", "chua thu", "bao cao"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Chỉ số Tài chính ({summary.LatestBillingMonthLabel})",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Đã thu", Value = $"{summary.MonthlyRevenue:N0} đ", Tone = "success" },
                    new() { Label = "Công nợ", Value = $"{summary.UncollectedAmount:N0} đ", Tone = summary.UncollectedAmount > 0 ? "danger" : "success" },
                    new() { Label = "HĐ chờ thu", Value = $"{summary.UncollectedInvoices} phiếu", Tone = "warning" },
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
        else if (MatchesAny(q, qNorm, "vietqr", "ngan hang", "tai khoan", "cau hinh"))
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
        else if (MatchesAny(q, qNorm, "su co", "kanban", "ky thuat", "bao tri", "gan"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = $"Sự cố Kanban đang mở ({openTickets.Count})",
                Type = "table",
                Columns = new() { "Mã phiếu", "Phòng", "Ưu tiên", "Trạng thái", "KTV" },
                Rows = openTickets.Take(6).Select(t => new List<string>
                {
                    t.SoPhieuSuCo,
                    t.MaPhongNavigation?.KyHieuPhong ?? "-",
                    t.UuTien,
                    t.TrangThai,
                    t.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"
                }).ToList()
            });
        }
        else if (MatchesAny(q, qNorm, "phong", "lap day", "trong", "hop dong"))
        {
            cards.Add(new AiCopilotCardDto
            {
                Title = "Tổng quan Quỹ phòng & Hợp đồng",
                Type = "metrics",
                Metrics = new()
                {
                    new() { Label = "Đang ở", Value = $"{summary.OccupiedRooms}/{summary.TotalRooms} ({summary.OccupancyRate}%)", Tone = "primary" },
                    new() { Label = "Phòng trống", Value = $"{summary.EmptyRooms}", Tone = "success" },
                    new() { Label = "Bảo trì", Value = $"{summary.MaintenanceRooms}", Tone = "warning" },
                    new() { Label = "HĐ sắp hết hạn", Value = $"{summary.ExpiringContractsCount}", Tone = "danger" }
                }
            });
        }

        var bankInfo = !string.IsNullOrWhiteSpace(summary.BankSummary)
            ? summary.BankSummary
            : $"{cauHinh?.MaNganHang ?? "970422"} • STK: {cauHinh?.SoTaiKhoanNganHang ?? "Chưa cấu hình"}";

        var scopeData =
            $"- Tổng phòng: {summary.TotalRooms} (Đang ở: {summary.OccupiedRooms} - {summary.OccupancyRate}%, Trống: {summary.EmptyRooms}, Bảo trì: {summary.MaintenanceRooms}).\n" +
            $"- Doanh thu kỳ {summary.LatestBillingMonthLabel}: Đã thu {summary.MonthlyRevenue:N0} VNĐ / Tổng phát hành {summary.TotalBilledThisMonth:N0} VNĐ.\n" +
            $"- Công nợ chưa thu: {summary.UncollectedInvoices} hóa đơn ({summary.UncollectedAmount:N0} VNĐ): {(summary.UnpaidInvoiceSummaries.Count > 0 ? string.Join("; ", summary.UnpaidInvoiceSummaries) : "Không có")}.\n" +
            $"- VietQR / Ngân hàng: {bankInfo}, hạn thanh toán {cauHinh?.SoNgayHanThanhToan ?? 10} ngày.\n" +
            $"- Sự cố Kanban đang mở ({openTickets.Count}): {(openTickets.Count > 0 ? string.Join("; ", openTickets.Take(5).Select(t => $"{t.SoPhieuSuCo} ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} [{t.TrangThai}, KTV: {t.NguoiDuocGiaoNavigation?.HoTen ?? "Chưa gán"}]")) : "Không có")}.\n" +
            $"- Kỹ thuật viên sẵn sàng: {(technicians.Count > 0 ? string.Join(", ", technicians.Select(t => t.HoTen)) : "Chưa có")}.";

        var gemini = await TryCallGeminiAsync(ctx, scopeData, history, userMsg, imageBase64, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini)
            ? gemini
            : BuildManagementFallbackReply(ctx, summary, bankInfo, openTickets, pendingAction, q, qNorm);

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = "Toàn khu",
            Provider = !string.IsNullOrWhiteSpace(gemini) ? "Gemini 2.0 Flash + Supabase RAG" : "SmartStay Copilot + Supabase RAG",
            Cards = cards,
            PendingAction = pendingAction
        };
    }

    // =========================================================================
    // 2. KỸ THUẬT VIÊN (CHỈ sự cố được giao & lịch sử bảo trì; CHẶN tài chính/hợp đồng)
    // =========================================================================
    private async Task<AiCopilotChatResponseDto> HandleTechnicianChatAsync(
        UserScopeContext ctx,
        string userMsg,
        string q,
        string qNorm,
        List<AiCopilotHistoryItemDto> history,
        CancellationToken ct)
    {
        // Chặn tuyệt đối truy vấn tài chính / doanh thu / công nợ / hợp đồng
        if (MatchesAny(q, qNorm, "doanh thu", "danh thu", "cong no", "tien thue", "hop dong", "vietqr", "tai chinh", "so du", "ngan hang", "hoa don"))
        {
            return new AiCopilotChatResponseDto
            {
                TraLoi = "🔒 Quyền **Kỹ thuật viên** không được phép truy cập dữ liệu tài chính, doanh thu, công nợ hay hợp đồng thuê.\n" +
                         "Bạn có thể hỏi về **phiếu sự cố được giao**, **lịch sử bảo trì phòng liên quan**, hoặc yêu cầu **cập nhật trạng thái / báo cáo tiến độ sửa chữa**.",
                Phong = "Phạm vi Kỹ thuật",
                Provider = "SmartStay RBAC Guard"
            };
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

        // Write Tool (cần xác nhận): Cập nhật trạng thái phiếu sự cố / báo cáo tiến độ sửa chữa
        if (MatchesAny(q, qNorm, "cap nhat", "chuyen trang thai", "bat dau sua", "dang xu ly", "dang sua", "hoan thanh", "da sua xong", "bao cao tien do"))
        {
            var openTickets = myTickets.Where(t => t.TrangThai != "Hoàn thành" && t.TrangThai != "Từ chối" && t.TrangThai != "Spam").ToList();
            var target = FindMentionedTicket(openTickets, userMsg) ?? openTickets.FirstOrDefault();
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
                Columns = new() { "Mã phiếu", "Phòng", "Sự cố", "Ưu tiên", "Trạng thái" },
                Rows = myTickets.Take(6).Select(t => new List<string>
                {
                    t.SoPhieuSuCo,
                    t.MaPhongNavigation?.KyHieuPhong ?? "-",
                    t.TieuDe.Length > 28 ? t.TieuDe[..28] + "…" : t.TieuDe,
                    t.UuTien,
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
            $"- Phiếu sự cố được giao / chờ nhận ({myTickets.Count}): {(myTickets.Count > 0 ? string.Join("; ", myTickets.Take(6).Select(t => $"{t.SoPhieuSuCo} ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} [Ưu tiên: {t.UuTien}, Trạng thái: {t.TrangThai}]")) : "Hiện chưa có phiếu nào")}.\n" +
            $"- Lịch sử bảo trì gần đây: {(recentHistoryLogs.Count > 0 ? string.Join("; ", recentHistoryLogs.Take(5).Select(l => $"{l.MaPhieuSuCoNavigation.SoPhieuSuCo}: {l.TrangThaiMoi} ({l.GhiChu})")) : "Chưa có")}.\n" +
            "- LƯU Ý BẢO MẬT: Tuyệt đối không đề cập hay suy đoán số liệu doanh thu, công nợ, hợp đồng.";

        var gemini = await TryCallGeminiAsync(ctx, scopeData, history, userMsg, null, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini)
            ? gemini
            : (pendingAction != null
                ? $"🛠️ Đã chuẩn bị lệnh cập nhật tiến độ cho phiếu **{pendingAction.Params["ticketCode"]}**.\nVui lòng bấm **Xác nhận** bên dưới để lưu trực tiếp xuống hệ thống Kanban."
                : myTickets.Count > 0
                    ? $"🔧 Danh sách công việc Kỹ thuật viên ({ctx.FullName}):\n• Hiện có **{myTickets.Count} phiếu sự cố** trong phạm vi phụ trách (**{myTickets.Count(t => t.UuTien == "Khẩn cấp")} phiếu Khẩn cấp**).\n• Bạn có thể nhập ví dụ: *\"Cập nhật phiếu {myTickets[0].SoPhieuSuCo} sang Đang xử lý\"* hoặc *\"Báo cáo hoàn thành phiếu {myTickets[0].SoPhieuSuCo}\"*."
                    : $"🔧 Hiện tại bạn ({ctx.FullName}) không có phiếu sự cố tồn đọng nào.");

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = "Phạm vi Kỹ thuật",
            Provider = !string.IsNullOrWhiteSpace(gemini) ? "Gemini 2.0 Flash + Supabase RAG" : "SmartStay Copilot + Supabase RAG",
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
        List<AiCopilotHistoryItemDto> history,
        string? imageBase64,
        CancellationToken ct)
    {
        var roomCode = ctx.ActiveRoomCode ?? "Chưa gán phòng";

        // Chặn cư dân hỏi dữ liệu phòng khác (VD: nhắc tới mã phòng khác P.xxx không khớp phòng của mình)
        var roomMatch = Regex.Match(userMsg, @"\b[Pp]\.?\s*(\d{3,4})\b");
        if (roomMatch.Success && !string.IsNullOrWhiteSpace(ctx.ActiveRoomCode))
        {
            var mentionedNorm = "p." + roomMatch.Groups[1].Value;
            var myRoomNorm = ctx.ActiveRoomCode.Trim().ToLowerInvariant().Replace(" ", "");
            if (!myRoomNorm.EndsWith(roomMatch.Groups[1].Value, StringComparison.Ordinal))
            {
                return new AiCopilotChatResponseDto
                {
                    TraLoi = $"🔒 Vì lý do bảo mật quyền riêng tư, tôi chỉ được phép cung cấp thông tin cho phòng của bạn (**{roomCode}**), không thể tra cứu dữ liệu của phòng **{mentionedNorm.ToUpperInvariant()}**.",
                    Phong = roomCode,
                    Provider = "SmartStay RBAC Guard"
                };
            }
        }

        // Chặn cư dân hỏi doanh thu / công nợ toàn tòa nhà
        if (MatchesAny(q, qNorm, "doanh thu", "danh thu", "tong cong no", "toan toa nha", "ty le lap day"))
        {
            return new AiCopilotChatResponseDto
            {
                TraLoi = $"🔒 Tài khoản Cư dân không có quyền xem báo cáo doanh thu hoặc dữ liệu toàn tòa nhà.\nTôi có thể hỗ trợ bạn kiểm tra **hóa đơn điện nước phòng {roomCode}**, **hợp đồng thuê** hoặc **tạo phiếu báo sự cố mới**.",
                Phong = roomCode,
                Provider = "SmartStay RBAC Guard"
            };
        }

        HoaDon? latestInvoice = null;
        HopDong? activeContract = null;
        var myTickets = new List<PhieuSuCo>();
        var electricTiers = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 1).OrderBy(b => b.ThuTuBac).ToListAsync(ct);
        var waterTiers = await _db.BacGia.AsNoTracking().Where(b => b.MaDichVu == 2).OrderBy(b => b.ThuTuBac).ToListAsync(ct);

        if (ctx.ActiveRoomId.HasValue || ctx.ActiveCuDanId.HasValue)
        {
            latestInvoice = await _db.HoaDons.AsNoTracking()
                .Include(h => h.ChiTietHoaDons)
                .Include(h => h.MaHopDongNavigation)
                .Where(h => (ctx.ActiveRoomId.HasValue && h.MaHopDongNavigation.MaPhong == ctx.ActiveRoomId.Value) ||
                            (ctx.ActiveCuDanId.HasValue && h.MaHopDongNavigation.CuDanHopDong != null &&
                             h.MaHopDongNavigation.CuDanHopDong.MaCuDan == ctx.ActiveCuDanId.Value))
                .OrderByDescending(h => h.KyTinhTien).ThenByDescending(h => h.MaHoaDon)
                .FirstOrDefaultAsync(ct);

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

            myTickets = await _db.PhieuSuCos.AsNoTracking()
                .Where(t => (ctx.ActiveCuDanId.HasValue && t.MaCuDan == ctx.ActiveCuDanId.Value) ||
                            (ctx.ActiveRoomId.HasValue && t.MaPhong == ctx.ActiveRoomId.Value))
                .OrderByDescending(t => t.ThoiDiemTao)
                .Take(6)
                .ToListAsync(ct);
        }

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
        if (MatchesAny(q, qNorm, "hoa don", "tien dien", "tien nuoc", "bac thang", "giai thich", "thanh toan", "vietqr"))
        {
            if (latestInvoice != null)
            {
                decimal ItemTotal(ChiTietHoaDon i) => i.ThanhTien ?? (i.SoLuong * i.DonGia);
                var rentAmt = latestInvoice.ChiTietHoaDons.Where(i => i.LoaiKhoanThu.Equals("TienPhong", StringComparison.OrdinalIgnoreCase)).Sum(ItemTotal);
                var elecAmt = latestInvoice.ChiTietHoaDons.Where(i => i.LoaiKhoanThu.Equals("Dien", StringComparison.OrdinalIgnoreCase)).Sum(ItemTotal);
                var waterAmt = latestInvoice.ChiTietHoaDons.Where(i => i.LoaiKhoanThu.Equals("Nuoc", StringComparison.OrdinalIgnoreCase)).Sum(ItemTotal);
                var elecKwh = latestInvoice.ChiTietHoaDons.Where(i => i.LoaiKhoanThu.Equals("Dien", StringComparison.OrdinalIgnoreCase)).Sum(i => i.SoLuong);
                var waterM3 = latestInvoice.ChiTietHoaDons.Where(i => i.LoaiKhoanThu.Equals("Nuoc", StringComparison.OrdinalIgnoreCase)).Sum(i => i.SoLuong);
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
        else if (MatchesAny(q, qNorm, "trang thai", "cac phieu", "su co") && myTickets.Count > 0)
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
        var contractSummary = activeContract != null
            ? $"Hợp đồng {activeContract.SoHopDong}, trạng thái {activeContract.TrangThai}, hiệu lực {activeContract.NgayBatDau:dd/MM/yyyy} - {activeContract.NgayKetThuc:dd/MM/yyyy}, giá thuê {activeContract.TienThueHangThang:N0} đ/tháng."
            : "Chưa có hợp đồng lưu trú đang hiệu lực.";
        var electricTierSummary = electricTiers.Count > 0
            ? string.Join("; ", electricTiers.Select(t => $"Bậc {t.ThuTuBac}: {t.DonGia:N0}đ/kWh"))
            : "Theo biểu giá tòa nhà";
        var waterTierSummary = waterTiers.Count > 0
            ? string.Join("; ", waterTiers.Select(t => $"Bậc {t.ThuTuBac}: {t.DonGia:N0}đ/m³"))
            : "Theo biểu giá tòa nhà";

        var scopeData =
            $"- Cư dân: {ctx.FullName}, Phòng: {roomCode}.\n" +
            $"- {invoiceSummary}\n" +
            $"- {contractSummary}\n" +
            $"- Biểu giá điện: {electricTierSummary} | Nước: {waterTierSummary}.\n" +
            $"- Phiếu sự cố của phòng ({myTickets.Count}): {(myTickets.Count > 0 ? string.Join("; ", myTickets.Take(5).Select(t => $"{t.SoPhieuSuCo}: {t.TieuDe} [{t.TrangThai}]")) : "Chưa có")}.\n" +
            "- LƯU Ý BẢO MẬT: Chỉ trả lời về đúng phòng này, không tiết lộ bất kỳ dữ liệu phòng khác hoặc tài chính toàn tòa nhà.";

        var gemini = await TryCallGeminiAsync(ctx, scopeData, history, userMsg, imageBase64, pendingAction, ct);
        var reply = !string.IsNullOrWhiteSpace(gemini)
            ? gemini
            : BuildResidentFallbackReply(ctx, roomCode, invoiceSummary, contractSummary, electricTierSummary, waterTierSummary, myTickets, pendingAction, q, qNorm);

        return new AiCopilotChatResponseDto
        {
            TraLoi = reply,
            Phong = roomCode,
            Provider = !string.IsNullOrWhiteSpace(gemini) ? "Gemini 2.0 Flash + Supabase RAG" : "SmartStay Copilot + Supabase RAG",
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

                var msg = $"📢 Đã phát thông báo **\"{title}\"** tới phạm vi **{scope}** và lưu xuống Supabase!";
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

                var msg = $"✅ Đã gán kỹ thuật viên **{staged.Params.GetValueOrDefault("technicianName")}** cho phiếu **{staged.Params.GetValueOrDefault("ticketCode")}** và chuyển sang **Đang xử lý**.";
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

                var msg = $"🔧 Đã cập nhật phiếu **{staged.Params.GetValueOrDefault("ticketCode")}** sang trạng thái **{IncidentStatus.ToLegacyStatus(status)}** và ghi nhận lịch sử bảo trì.";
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

                var msg = $"🎫 Đã tạo thành công phiếu sự cố **{created.Data.TicketCode}** cho phòng **{created.Data.RoomCode}** (Mức độ: **{created.Data.Severity}**) và đồng bộ lên Bảng Kanban Kỹ thuật!";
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
    // HELPERS (Gemini Multi-turn + Fallback)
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

    private async Task<string?> TryCallGeminiAsync(
        UserScopeContext ctx,
        string scopeData,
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
        if (string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(userMsg)) return null;

        try
        {
            var historyBlock = history.Count > 0
                ? "\n[LỊCH SỬ HỘI THOẠI GẦN ĐÂY]:\n" + string.Join("\n", history.TakeLast(6).Select(h => $"{(h.Role == "user" ? "Người dùng" : "AI")}: {h.Content}"))
                : string.Empty;

            var actionHint = pendingAction != null
                ? $"\n[THAO TÁC CHỜ XÁC NHẬN]: Hệ thống đã chuẩn bị sẵn nút xác nhận cho thao tác '{pendingAction.Title}'. Hãy giải thích ngắn gọn và mời người dùng bấm nút Xác nhận bên dưới."
                : string.Empty;

            var prompt =
                $"Bạn là SmartStay AI Copilot phục vụ vai trò [{RoleLabelOf(ctx.Role)}]. " +
                "Chỉ trả lời ngắn gọn, rõ ràng bằng tiếng Việt dựa trên đúng DỮ LIỆU THỰC TẾ bên dưới. " +
                "Tuyệt đối tuân thủ phân quyền RBAC, không bịa số liệu.\n\n" +
                $"[DỮ LIỆU SUPABASE]:\n{scopeData}{historyBlock}{actionHint}\n\n" +
                $"Câu hỏi mới của {ctx.FullName} ({RoleLabelOf(ctx.Role)}): {userMsg}";

            var parts = new List<object> { new { text = prompt } };
            if (!string.IsNullOrWhiteSpace(imageBase64))
            {
                var raw = imageBase64.Trim();
                var mime = "image/jpeg";
                var m = Regex.Match(raw, @"^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$", RegexOptions.Singleline);
                if (m.Success) { mime = m.Groups[1].Value; raw = m.Groups[2].Value; }
                parts.Add(new { inline_data = new { mime_type = mime, data = raw } });
            }

            var payload = new
            {
                contents = new[] { new { parts = parts.ToArray() } },
                generationConfig = new { temperature = 0.25, maxOutputTokens = 650 }
            };

            var trimmedKey = apiKey.Trim();
            var endpoints = trimmedKey.StartsWith("AQ.", StringComparison.OrdinalIgnoreCase)
                ? new[]
                {
                    $"https://aiplatform.googleapis.com/v1/publishers/google/models/gemini-2.0-flash:generateContent?key={Uri.EscapeDataString(trimmedKey)}",
                    $"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key={Uri.EscapeDataString(trimmedKey)}"
                }
                : new[]
                {
                    $"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key={Uri.EscapeDataString(trimmedKey)}",
                    $"https://aiplatform.googleapis.com/v1/publishers/google/models/gemini-2.0-flash:generateContent?key={Uri.EscapeDataString(trimmedKey)}"
                };

            foreach (var endpoint in endpoints)
            {
                using var content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");
                using var resp = await _geminiHttp.PostAsync(endpoint, content, ct);
                if (resp.IsSuccessStatusCode)
                {
                    using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync(ct));
                    var text = doc.RootElement.GetProperty("candidates")[0].GetProperty("content").GetProperty("parts")[0].GetProperty("text").GetString()?.Trim();
                    if (!string.IsNullOrWhiteSpace(text)) return text;
                }
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Gemini AI call failed for role {Role}; falling back to deterministic RAG summary.", ctx.Role);
        }
        return null;
    }

    private static string BuildManagementFallbackReply(
        UserScopeContext ctx,
        DashboardSummaryDto summary,
        string bankInfo,
        List<PhieuSuCo> openTickets,
        AiCopilotPendingActionDto? pendingAction,
        string q,
        string qNorm)
    {
        if (pendingAction != null)
        {
            return $"⚡ AI Copilot [{RoleLabelOf(ctx.Role)}] đã chuẩn bị sẵn thao tác **{pendingAction.Title}**.\n{pendingAction.Description}\n👉 Vui lòng bấm **Xác nhận** bên dưới để thực thi trực tiếp xuống hệ thống.";
        }
        if (MatchesAny(q, qNorm, "vietqr", "ngan hang", "cau hinh"))
        {
            return $"🏦 Cấu hình VietQR hiện tại [{RoleLabelOf(ctx.Role)}]:\n• Kênh thanh toán: **{bankInfo}**.\n• Dữ liệu đồng bộ trực tiếp từ Supabase SmartStayDB.";
        }
        if (MatchesAny(q, qNorm, "su co", "kanban", "ky thuat"))
        {
            return $"🛠️ Hàng đợi Sự cố Kanban ({openTickets.Count} phiếu đang mở):\n" +
                   (openTickets.Count > 0
                       ? string.Join("\n", openTickets.Take(4).Select(t => $"• **{t.SoPhieuSuCo}** ({t.MaPhongNavigation?.KyHieuPhong}): {t.TieuDe} — *{t.TrangThai}*"))
                       : "• Hiện không có phiếu sự cố tồn đọng.") +
                   "\n💡 Bạn có thể gõ *\"Gán kỹ thuật viên cho phiếu SC-...\"* để AI chuẩn bị lệnh phân công.";
        }
        return $"📊 Tổng hợp Vận hành [{RoleLabelOf(ctx.Role)}]:\n" +
               $"• Lấp đầy: **{summary.OccupiedRooms}/{summary.TotalRooms} phòng ({summary.OccupancyRate}%)** • Trống: **{summary.EmptyRooms}**.\n" +
               $"• Đã thu kỳ {summary.LatestBillingMonthLabel}: **{summary.MonthlyRevenue:N0} VNĐ** • Công nợ chờ thu: **{summary.UncollectedAmount:N0} VNĐ** ({summary.UncollectedInvoices} hóa đơn).\n" +
               $"• Sự cố Kanban đang mở: **{openTickets.Count} phiếu**.";
    }

    private static string BuildResidentFallbackReply(
        UserScopeContext ctx,
        string roomCode,
        string invoiceSummary,
        string contractSummary,
        string electricTierSummary,
        string waterTierSummary,
        List<PhieuSuCo> myTickets,
        AiCopilotPendingActionDto? pendingAction,
        string q,
        string qNorm)
    {
        if (pendingAction != null)
        {
            return $"🛠️ Tôi đã soạn sẵn phiếu báo sự cố cho phòng **{roomCode}**.\n{pendingAction.Description}\n👉 Bấm **Xác nhận gửi phiếu sự cố** bên dưới để chuyển ngay sang Bảng Kanban Kỹ thuật.";
        }
        if (MatchesAny(q, qNorm, "hop dong", "tien coc", "gia han"))
        {
            return $"📄 Thông tin Hợp đồng phòng **{roomCode}** ({ctx.FullName}):\n• {contractSummary}";
        }
        if (MatchesAny(q, qNorm, "trang thai", "cac phieu", "su co"))
        {
            return myTickets.Count > 0
                ? $"📋 Trạng thái phiếu sự cố phòng **{roomCode}**:\n" + string.Join("\n", myTickets.Take(5).Select(t => $"• **{t.SoPhieuSuCo}**: {t.TieuDe} — **{t.TrangThai}**"))
                : $"📋 Phòng **{roomCode}** hiện chưa có phiếu sự cố nào.";
        }
        return $"🧾 Thông tin phòng **{roomCode}** ({ctx.FullName}):\n" +
               $"• {invoiceSummary}\n" +
               $"• Biểu giá Điện: {electricTierSummary} | Nước: {waterTierSummary}.\n" +
               $"• {contractSummary}";
    }
}
