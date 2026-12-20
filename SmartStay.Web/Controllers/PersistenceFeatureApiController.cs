using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Claims;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

public sealed class SplitBillMemberDto
{
    public string Name { get; set; } = string.Empty;
    public string RoleBadge { get; set; } = "Thành viên";
    public string Mssv { get; set; } = string.Empty;
    public string Code { get; set; } = string.Empty;
    public bool IsPaid { get; set; }
    public int StayDays { get; set; } = 30;
    public double CustomRatio { get; set; } = 0.33;
    public decimal? ShareAmount { get; set; }
    public string? VietQrPayload { get; set; }
}

public sealed class SaveSplitBillRequestDto
{
    public string? RoomCode { get; set; }
    public string? BillingPeriod { get; set; }
    public string? InvoiceCode { get; set; }
    public string? SplitMethod { get; set; } // equal | days | custom
    public decimal TotalAmount { get; set; }
    public decimal FixedCost { get; set; }
    public decimal UtilityCost { get; set; }
    public List<SplitBillMemberDto>? Members { get; set; }
}

public sealed class CreateAnnouncementDto
{
    public string? Title { get; set; }
    public string? Content { get; set; }
    public string? Scope { get; set; }
    public bool IsImportant { get; set; }
    public DateTime? ScheduledAt { get; set; }
}

public sealed class CreateCommunityEventDto
{
    public string? Title { get; set; }
    public string? Description { get; set; }
    public string? Location { get; set; }
    public DateTime? StartTime { get; set; }
    public DateTime? EndTime { get; set; }
    public DateTime? RegistrationDeadline { get; set; }
    public int MaxParticipants { get; set; } = 60;
}

public sealed class CreateGuestPassDto
{
    public string? RoomCode { get; set; }
    public string? GuestName { get; set; }
    public string? GuestPhone { get; set; }
    public string? DurationLabel { get; set; }
    public bool SingleUse { get; set; }
}

public sealed class IotUnlockRequestDto
{
    public string? RoomCode { get; set; }
    public string? Method { get; set; }
    public string? Note { get; set; }
}

/// <summary>
/// Các endpoint REST lưu trữ bền vững vào Supabase PostgreSQL cho:
/// - Chia tiền phòng ở ghép (room_split_bills)
/// - Bảng tin thông báo & Sự kiện cộng đồng + RSVP (ThongBao, community_events, community_event_rsvps)
/// - Vé khách vãng lai (guest_passes)
/// - Nhật ký mở khóa IoT từ xa (iot_access_logs)
/// </summary>
[Authorize]
[ApiController]
public sealed class PersistenceFeatureApiController : ControllerBase
{
    private static readonly JsonSerializerOptions _jsonOpts = new(JsonSerializerDefaults.Web);

    private readonly SmartStayDbContext _db;
    private readonly IIncidentCallSecurityService _security;
    private readonly IHubContext<SmartStayHub>? _hub;

    public PersistenceFeatureApiController(
        SmartStayDbContext db,
        IIncidentCallSecurityService security,
        IHubContext<SmartStayHub>? hub = null)
    {
        _db = db;
        _security = security;
        _hub = hub;
    }

    private static string? NormalizeRoomCode(string? raw)
    {
        var trimmed = raw?.Trim();
        if (string.IsNullOrWhiteSpace(trimmed)
            || trimmed.Equals("CHUA_CO_PHONG", StringComparison.OrdinalIgnoreCase)
            || trimmed == "P.---")
        {
            return null;
        }
        return trimmed;
    }

    private async Task<(int UserId, string Role, string FullName, string? RoomCode, int? RoomId)?> ResolveActorAsync(CancellationToken ct)
    {
        var scope = await _security.ResolveUserContextAsync(User, ct);
        if (scope != null)
        {
            return (
                scope.UserId,
                scope.Role,
                string.IsNullOrWhiteSpace(scope.FullName) ? "SmartStay User" : scope.FullName,
                NormalizeRoomCode(scope.ActiveRoomCode),
                scope.ActiveRoomId
            );
        }

        var rawId = User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (int.TryParse(rawId, out var uid) && uid > 0)
        {
            var role = User.FindFirst(ClaimTypes.Role)?.Value ?? "CuDan";
            var name = User.FindFirst("FullName")?.Value ?? User.Identity?.Name ?? "SmartStay User";
            var room = NormalizeRoomCode(User.FindFirst("RoomCode")?.Value);
            return (uid, role, name, room, null);
        }

        return null;
    }

    // =========================================================================
    // 1. CHIA TIỀN PHÒNG Ở GHÉP (room_split_bills)
    // =========================================================================

    [HttpGet("api/split-bills/current")]
    public async Task<IActionResult> GetCurrentSplitBill(
        [FromQuery] string? roomCode = null,
        [FromQuery] string? period = null,
        CancellationToken ct = default)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var effectiveRoom = actor.Value.Role is "Admin" or "QuanLy"
            ? (NormalizeRoomCode(roomCode) ?? actor.Value.RoomCode)
            : actor.Value.RoomCode;
        var rawPeriod = (period ?? string.Empty).Trim();
        var wantsLatestPeriod = string.IsNullOrWhiteSpace(rawPeriod)
            || rawPeriod.Equals("latest", StringComparison.OrdinalIgnoreCase)
            || rawPeriod.Equals("current", StringComparison.OrdinalIgnoreCase);
        var billingPeriod = wantsLatestPeriod
            ? DateTime.UtcNow.ToString("yyyy-MM")
            : rawPeriod;

        if (string.IsNullOrWhiteSpace(effectiveRoom))
        {
            return StatusCode(403, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                hasRoom = false,
                message = "Tính năng Chia Tiền Phòng Ở Ghép chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
            });
        }

        // 1. Lấy danh sách thành viên thực tế đang ở cùng phòng (CuDanHopDong đang hiệu lực, chưa chuyển ra)
        var roomEntity = await _db.Phongs.AsNoTracking()
            .FirstOrDefaultAsync(p => p.KyHieuPhong == effectiveRoom, ct);

        var coTenants = roomEntity == null
            ? new List<(int UserId, string FullName, string Username, bool IsRepresentative)>()
            : (await (
                from cdhd in _db.CuDanHopDongs.AsNoTracking()
                join hd in _db.HopDongs.AsNoTracking() on cdhd.MaHopDong equals hd.MaHopDong
                join cd in _db.CuDans.AsNoTracking() on cdhd.MaCuDan equals cd.MaCuDan
                join u in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals u.MaNguoiDung
                where hd.MaPhong == roomEntity.MaPhong
                      && hd.TrangThai == "Đang hiệu lực"
                      && cdhd.NgayChuyenRa == null
                orderby cdhd.LaDaiDien descending, cd.MaCuDan ascending
                select new
                {
                    u.MaNguoiDung,
                    u.HoTen,
                    u.TenDangNhap,
                    cdhd.LaDaiDien
                }
            ).ToListAsync(ct))
            .GroupBy(x => x.MaNguoiDung)
            .Select(g => g.First())
            .Select(x => (UserId: x.MaNguoiDung, FullName: x.HoTen, Username: x.TenDangNhap, IsRepresentative: x.LaDaiDien))
            .ToList();

        // 2. Lấy hóa đơn gốc thực tế của phòng (dùng AsSplitQuery, KHÔNG Include CuDanHopDong để tránh nhân đôi)
        HoaDon? latestInvoice = null;
        if (roomEntity != null)
        {
            var roomInvoices = await _db.HoaDons.AsNoTracking()
                .AsSplitQuery()
                .Include(h => h.ChiTietHoaDons)
                .Include(h => h.ThanhToans)
                .Include(h => h.MaHopDongNavigation)
                .Where(h => h.MaHopDongNavigation.MaPhong == roomEntity.MaPhong)
                .OrderByDescending(h => h.KyTinhTien)
                .ThenByDescending(h => h.MaHoaDon)
                .Take(12)
                .ToListAsync(ct);

            var dedupInvoices = roomInvoices
                .GroupBy(h => h.MaHoaDon)
                .Select(g => g.First())
                .ToList();

            if (!wantsLatestPeriod)
            {
                latestInvoice = dedupInvoices.FirstOrDefault(h => h.KyTinhTien.ToString("yyyy-MM") == billingPeriod);
            }
            latestInvoice ??= dedupInvoices.FirstOrDefault();
        }

        var effectivePeriod = latestInvoice != null
            ? latestInvoice.KyTinhTien.ToString("yyyy-MM")
            : billingPeriod;

        var bill = await _db.RoomSplitBills.AsNoTracking()
            .FirstOrDefaultAsync(x => x.RoomCode == effectiveRoom && x.BillingPeriod == effectivePeriod, ct)
            ?? (!wantsLatestPeriod
                ? await _db.RoomSplitBills.AsNoTracking()
                    .FirstOrDefaultAsync(x => x.RoomCode == effectiveRoom && x.BillingPeriod == billingPeriod, ct)
                : null)
            ?? await _db.RoomSplitBills.AsNoTracking()
                .Where(x => x.RoomCode == effectiveRoom)
                .OrderByDescending(x => x.BillingPeriod)
                .ThenByDescending(x => x.UpdatedAt)
                .FirstOrDefaultAsync(ct);

        if (bill == null && coTenants.Count == 0 && latestInvoice == null)
        {
            return Ok(new
            {
                success = true,
                hasRoom = true,
                exists = false,
                roomCode = effectiveRoom,
                billingPeriod = effectivePeriod,
                data = (object?)null
            });
        }

        List<SplitBillMemberDto> savedMembers;
        try
        {
            savedMembers = bill != null
                ? (JsonSerializer.Deserialize<List<SplitBillMemberDto>>(bill.MembersJson, _jsonOpts) ?? new())
                : new();
        }
        catch
        {
            savedMembers = new();
        }

        // Tính tổng tiền & trạng thái thanh toán thật từ HoaDon (khử trùng ChiTietHoaDon & ThanhToan)
        decimal resolvedTotal = bill?.TotalAmount ?? 0m;
        decimal resolvedFixed = bill?.FixedCost ?? 0m;
        decimal resolvedUtility = bill?.UtilityCost ?? 0m;
        string resolvedInvoiceCode = bill?.InvoiceCode ?? $"HĐ-{effectivePeriod}-{effectiveRoom.Replace(".", "")}";
        string invoiceStatus = "Chưa phát hành";
        decimal confirmedPaid = 0m;
        bool isInvoicePaid = false;

        if (latestInvoice != null)
        {
            var dedupItems = InvoiceItemDeduplicator.Deduplicate(latestInvoice.ChiTietHoaDons);
            decimal CalcItem(ChiTietHoaDon i) => InvoiceItemDeduplicator.CalcItemTotal(i);

            var roomAndSvc = dedupItems
                .Where(i => i.LoaiKhoanThu.Equals("TienPhong", StringComparison.OrdinalIgnoreCase)
                         || i.LoaiKhoanThu.Equals("DichVu", StringComparison.OrdinalIgnoreCase)
                         || i.LoaiKhoanThu.Equals("SuCo", StringComparison.OrdinalIgnoreCase))
                .Sum(CalcItem);
            var util = dedupItems
                .Where(i => i.LoaiKhoanThu.Equals("Dien", StringComparison.OrdinalIgnoreCase)
                         || i.LoaiKhoanThu.Equals("Nuoc", StringComparison.OrdinalIgnoreCase))
                .Sum(CalcItem);

            resolvedTotal = latestInvoice.TongTien;
            resolvedFixed = roomAndSvc > 0 ? roomAndSvc : (latestInvoice.MaHopDongNavigation?.TienThueHangThang ?? latestInvoice.TongTien);
            resolvedUtility = util;
            resolvedInvoiceCode = latestInvoice.SoHoaDon;
            invoiceStatus = latestInvoice.TrangThai;

            var dedupPayments = latestInvoice.ThanhToans
                .GroupBy(t => t.MaThanhToan)
                .Select(g => g.First())
                .ToList();
            confirmedPaid = dedupPayments
                .Where(t => t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed")
                .Sum(t => t.SoTien);
            isInvoicePaid = string.Equals(latestInvoice.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase)
                || (latestInvoice.TongTien > 0 && confirmedPaid >= latestInvoice.TongTien);
            if (isInvoicePaid && confirmedPaid < latestInvoice.TongTien)
            {
                confirmedPaid = latestInvoice.TongTien;
            }
        }

        // Kiểm tra xem bản ghi RoomSplitBill cũ có khớp đúng hóa đơn/kỳ hiện tại không
        var savedMatchesCurrentInvoice = bill != null && (
            latestInvoice == null
            || string.Equals(bill.InvoiceCode, latestInvoice.SoHoaDon, StringComparison.OrdinalIgnoreCase)
            || string.Equals(bill.BillingPeriod, effectivePeriod, StringComparison.OrdinalIgnoreCase));

        // Nếu hóa đơn thực tế CHƯA thanh toán và chưa có khoản thu xác nhận nào,
        // chặn lỗi hiển thị nhầm "Đã thu 100%" do bản ghi RoomSplitBill cũ/lệch kỳ
        var staleAllPaidOnUnpaidInvoice = latestInvoice != null
            && !isInvoicePaid
            && confirmedPaid <= 0m
            && (!savedMatchesCurrentInvoice
                || (savedMembers.Count > 0 && savedMembers.All(m => m.IsPaid)));

        List<SplitBillMemberDto> members;
        if (coTenants.Count > 0)
        {
            var equalRatio = Math.Round(1.0 / coTenants.Count, 4);
            var savedRatioSum = 0.0;
            members = new List<SplitBillMemberDto>(coTenants.Count);
            for (var i = 0; i < coTenants.Count; i++)
            {
                var t = coTenants[i];
                var cleanCode = System.Text.RegularExpressions.Regex.Replace(t.Username ?? $"TV{i + 1}", @"[^a-zA-Z0-9]", "").ToUpperInvariant();
                if (cleanCode.Length > 8) cleanCode = cleanCode[^8..];
                if (string.IsNullOrEmpty(cleanCode)) cleanCode = $"TV{i + 1}";

                var matchedSaved = savedMatchesCurrentInvoice
                    ? savedMembers.FirstOrDefault(m =>
                        (!string.IsNullOrWhiteSpace(m.Mssv) && string.Equals(m.Mssv.Trim(), t.Username, StringComparison.OrdinalIgnoreCase))
                        || (!string.IsNullOrWhiteSpace(m.Name) && string.Equals(m.Name.Trim(), t.FullName, StringComparison.OrdinalIgnoreCase)))
                    : null;

                var memberPaid = isInvoicePaid
                    || (!staleAllPaidOnUnpaidInvoice && (matchedSaved?.IsPaid ?? false));
                var ratio = matchedSaved != null && matchedSaved.CustomRatio > 0 && savedMembers.Count == coTenants.Count
                    ? matchedSaved.CustomRatio
                    : equalRatio;
                savedRatioSum += ratio;

                members.Add(new SplitBillMemberDto
                {
                    Name = t.FullName,
                    RoleBadge = t.IsRepresentative ? "Đại diện phòng" : $"Thành viên {i + 1}",
                    Mssv = t.Username ?? string.Empty,
                    Code = !string.IsNullOrWhiteSpace(matchedSaved?.Code) ? matchedSaved!.Code : cleanCode,
                    IsPaid = memberPaid,
                    StayDays = matchedSaved != null && matchedSaved.StayDays > 0 ? matchedSaved.StayDays : 30,
                    CustomRatio = ratio
                });
            }

            if (savedRatioSum <= 0 || Math.Abs(savedRatioSum - 1.0) > 0.05)
            {
                foreach (var m in members) m.CustomRatio = equalRatio;
            }
        }
        else
        {
            members = savedMembers;
            if (staleAllPaidOnUnpaidInvoice)
            {
                foreach (var m in members) m.IsPaid = false;
            }
            else if (isInvoicePaid)
            {
                foreach (var m in members) m.IsPaid = true;
            }
        }

        double paidPercent;
        if (latestInvoice != null && resolvedTotal > 0m)
        {
            if (isInvoicePaid)
            {
                paidPercent = 100.0;
            }
            else if (confirmedPaid > 0m)
            {
                paidPercent = Math.Round((double)(Math.Min(resolvedTotal, confirmedPaid) / resolvedTotal * 100m), 1);
            }
            else
            {
                paidPercent = members.Count > 0
                    ? Math.Round(members.Count(m => m.IsPaid) * 100.0 / members.Count, 1)
                    : 0.0;
            }
        }
        else
        {
            paidPercent = members.Count > 0
                ? Math.Round(members.Count(m => m.IsPaid) * 100.0 / members.Count, 1)
                : 0.0;
        }

        var cauHinh = await _db.CauHinhToChucs.AsNoTracking().OrderBy(c => c.MaToChuc).FirstOrDefaultAsync(ct);
        var bankBin = string.IsNullOrWhiteSpace(cauHinh?.MaNganHang) ? "970422" : cauHinh!.MaNganHang!;
        var bankAccount = string.IsNullOrWhiteSpace(cauHinh?.SoTaiKhoanNganHang) ? "VA-SMARTSTAY-8899" : cauHinh!.SoTaiKhoanNganHang!;
        var bankHolder = string.IsNullOrWhiteSpace(cauHinh?.TenChuTaiKhoan) ? "QUY NOI KHU SMARTSTAY (SANDBOX)" : cauHinh!.TenChuTaiKhoan!;
        var compactRoom = effectiveRoom.Replace(".", "", StringComparison.Ordinal).Trim();

        var totalRatio = members.Sum(m => m.CustomRatio > 0 ? m.CustomRatio : 0.0);
        if (totalRatio <= 0 && members.Count > 0) totalRatio = members.Count;

        foreach (var m in members)
        {
            var effectiveRatio = totalRatio > 0
                ? (m.CustomRatio > 0 ? m.CustomRatio / totalRatio : 1.0 / members.Count)
                : 0.0;
            var share = Math.Round(resolvedTotal * (decimal)effectiveRatio, 0, MidpointRounding.AwayFromZero);
            m.ShareAmount = share;
            var memberRef = $"{resolvedInvoiceCode} {compactRoom} {m.Code}".Trim();
            m.VietQrPayload = VietQrPayloadGenerator.BuildEmvCoPayload(bankBin, bankAccount, share, memberRef);
        }

        var roomRemaining = Math.Max(0m, resolvedTotal - Math.Min(resolvedTotal, confirmedPaid));
        var roomVietQrPayload = VietQrPayloadGenerator.BuildEmvCoPayload(
            bankBin,
            bankAccount,
            roomRemaining > 0 ? roomRemaining : resolvedTotal,
            $"{resolvedInvoiceCode} {effectiveRoom}");

        return Ok(new
        {
            success = true,
            hasRoom = true,
            exists = true,
            data = new
            {
                id = bill?.Id ?? 0,
                roomCode = effectiveRoom,
                billingPeriod = effectivePeriod,
                invoiceCode = resolvedInvoiceCode,
                invoiceStatus,
                splitMethod = bill?.SplitMethod ?? "equal",
                totalAmount = resolvedTotal,
                fixedCost = resolvedFixed,
                utilityCost = resolvedUtility,
                paidAmount = Math.Min(resolvedTotal, confirmedPaid),
                paidPercent,
                memberCount = members.Count,
                members,
                vietQrPayload = roomVietQrPayload,
                bankConfig = new
                {
                    bankBin = VietQrPayloadGenerator.NormalizeBankBin(bankBin),
                    accountNumber = bankAccount,
                    accountHolder = bankHolder
                },
                updatedAt = bill?.UpdatedAt ?? DateTime.UtcNow
            }
        });
    }

    [HttpPost("api/split-bills/current")]
    public async Task<IActionResult> SaveCurrentSplitBill([FromBody] SaveSplitBillRequestDto req, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var effectiveRoom = actor.Value.Role is "Admin" or "QuanLy"
            ? (NormalizeRoomCode(req.RoomCode) ?? actor.Value.RoomCode)
            : actor.Value.RoomCode;

        if (string.IsNullOrWhiteSpace(effectiveRoom))
        {
            return StatusCode(403, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                message = "Bạn chưa có phòng lưu trú hợp lệ. Vui lòng đăng ký thuê phòng và chờ Ban Quản Lý phê duyệt."
            });
        }

        var period = string.IsNullOrWhiteSpace(req.BillingPeriod)
            ? DateTime.UtcNow.ToString("yyyy-MM")
            : req.BillingPeriod.Trim();
        var method = (req.SplitMethod ?? "equal").Trim().ToLowerInvariant();
        if (method is not ("equal" or "days" or "custom")) method = "equal";

        var members = req.Members ?? new List<SplitBillMemberDto>();
        var membersJson = JsonSerializer.Serialize(members, _jsonOpts);

        var entity = await _db.RoomSplitBills
            .FirstOrDefaultAsync(x => x.RoomCode == effectiveRoom && x.BillingPeriod == period, ct);

        if (entity == null)
        {
            entity = new RoomSplitBill
            {
                RoomCode = effectiveRoom,
                BillingPeriod = period,
                InvoiceCode = string.IsNullOrWhiteSpace(req.InvoiceCode) ? $"HĐ-{period}-{effectiveRoom.Replace(".", "")}" : req.InvoiceCode.Trim(),
                SplitMethod = method,
                TotalAmount = req.TotalAmount,
                FixedCost = req.FixedCost,
                UtilityCost = req.UtilityCost,
                MembersJson = membersJson,
                UpdatedByUserId = actor.Value.UserId,
                UpdatedAt = DateTime.UtcNow
            };
            _db.RoomSplitBills.Add(entity);
        }
        else
        {
            if (!string.IsNullOrWhiteSpace(req.InvoiceCode)) entity.InvoiceCode = req.InvoiceCode.Trim();
            entity.SplitMethod = method;
            entity.TotalAmount = req.TotalAmount;
            entity.FixedCost = req.FixedCost;
            entity.UtilityCost = req.UtilityCost;
            entity.MembersJson = membersJson;
            entity.UpdatedByUserId = actor.Value.UserId;
            entity.UpdatedAt = DateTime.UtcNow;
        }

        await _db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            message = "Đã lưu bảng chia tiền phòng xuống Supabase PostgreSQL.",
            data = new
            {
                id = entity.Id,
                roomCode = entity.RoomCode,
                billingPeriod = entity.BillingPeriod,
                invoiceCode = entity.InvoiceCode,
                splitMethod = entity.SplitMethod,
                totalAmount = entity.TotalAmount,
                fixedCost = entity.FixedCost,
                utilityCost = entity.UtilityCost,
                members,
                updatedAt = entity.UpdatedAt
            }
        });
    }

    // =========================================================================
    // 2. BẢNG TIN THÔNG BÁO & SỰ KIỆN CỘNG ĐỒNG + RSVP
    // =========================================================================

    [HttpGet("api/community/announcements")]
    public async Task<IActionResult> GetAnnouncements(CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        var isAdminOrManager = actor?.Role is "Admin" or "QuanLy";
        var currentUserId = actor?.UserId ?? -1;

        var query = _db.ThongBaos.AsNoTracking().AsQueryable();
        if (!isAdminOrManager)
        {
            // Lọc CỨNG cho role CuDan (và người dùng thường):
            // - Bản tin có PhamViNhan = 'CaNhan' / 'Cá nhân' CHỈ hiển thị cho đúng MaNguoiNhan == currentUserId.
            // - Mọi bản tin có MaNguoiNhan chỉ định riêng tuyệt đối không trả cho tài khoản khác.
            query = query.Where(t =>
                (!t.MaNguoiNhan.HasValue || t.MaNguoiNhan.Value == currentUserId)
                && (t.PhamViNhan == null
                    || (t.PhamViNhan.ToLower() != "canhan" && t.PhamViNhan.ToLower() != "cá nhân")
                    || (t.MaNguoiNhan.HasValue && t.MaNguoiNhan.Value == currentUserId)));
        }

        var list = await query
            .OrderByDescending(t => t.ThoiDiemCongBo ?? t.ThoiDiemTao)
            .ThenByDescending(t => t.MaThongBao)
            .Take(50)
            .ToListAsync(ct);

        if (!isAdminOrManager)
        {
            // Phòng thủ lớp 2 sau khi tải về: chặn tuyệt đối mọi biến thể chuỗi CaNhan không thuộc currentUserId
            list = list.Where(t =>
            {
                if (t.MaNguoiNhan.HasValue && t.MaNguoiNhan.Value != currentUserId) return false;
                var scope = (t.PhamViNhan ?? string.Empty).Trim();
                var isPersonalScope = scope.Equals("CaNhan", StringComparison.OrdinalIgnoreCase)
                                      || scope.Equals("Cá nhân", StringComparison.OrdinalIgnoreCase)
                                      || scope.Contains("CaNhan", StringComparison.OrdinalIgnoreCase)
                                      || scope.Contains("Cá nhân", StringComparison.OrdinalIgnoreCase);
                return !isPersonalScope || (t.MaNguoiNhan.HasValue && t.MaNguoiNhan.Value == currentUserId);
            }).ToList();
        }

        return Ok(new
        {
            success = true,
            items = list.Select(t => new
            {
                id = t.MaThongBao,
                title = t.TieuDe,
                content = t.NoiDung,
                scope = t.PhamViNhan,
                recipientUserId = t.MaNguoiNhan,
                isImportant = t.TieuDe.Contains("Khẩn", StringComparison.OrdinalIgnoreCase)
                              || t.TieuDe.Contains("Quan trọng", StringComparison.OrdinalIgnoreCase)
                              || t.TieuDe.Contains("PCCC", StringComparison.OrdinalIgnoreCase)
                              || t.NoiDung.Contains("khẩn", StringComparison.OrdinalIgnoreCase),
                createdAt = t.ThoiDiemCongBo ?? t.ThoiDiemTao,
                scheduledAt = t.LichGui
            })
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("api/community/announcements")]
    public async Task<IActionResult> CreateAnnouncement([FromBody] CreateAnnouncementDto req, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });
        if (string.IsNullOrWhiteSpace(req.Title) || string.IsNullOrWhiteSpace(req.Content))
            return BadRequest(new { success = false, message = "Tiêu đề và nội dung thông báo là bắt buộc." });

        var now = DateTime.UtcNow;
        var title = req.Title.Trim();
        if (req.IsImportant && !title.Contains("Khẩn", StringComparison.OrdinalIgnoreCase) && !title.Contains("Quan trọng", StringComparison.OrdinalIgnoreCase))
        {
            title = $"[Quan trọng] {title}";
        }

        var entity = new ThongBao
        {
            TieuDe = title.Length > 200 ? title[..200] : title,
            NoiDung = req.Content.Trim(),
            PhamViNhan = string.IsNullOrWhiteSpace(req.Scope) ? "Toàn tòa nhà" : req.Scope.Trim(),
            NguoiTao = actor.Value.UserId,
            LichGui = req.ScheduledAt,
            ThoiDiemCongBo = now,
            ThoiDiemTao = now
        };
        _db.ThongBaos.Add(entity);
        await _db.SaveChangesAsync(ct);

        if (_hub != null)
        {
            await _hub.Clients.All.SendAsync("NoticePublished", new
            {
                id = entity.MaThongBao,
                title = entity.TieuDe,
                content = entity.NoiDung,
                scope = entity.PhamViNhan,
                isImportant = req.IsImportant,
                createdAt = now
            }, ct);
        }

        return Ok(new
        {
            success = true,
            item = new
            {
                id = entity.MaThongBao,
                title = entity.TieuDe,
                content = entity.NoiDung,
                scope = entity.PhamViNhan,
                isImportant = req.IsImportant,
                createdAt = now,
                scheduledAt = entity.LichGui
            }
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpDelete("api/community/announcements/{id:int}")]
    public async Task<IActionResult> DeleteAnnouncement(int id, CancellationToken ct)
    {
        var entity = await _db.ThongBaos.FirstOrDefaultAsync(t => t.MaThongBao == id, ct);
        if (entity == null)
            return NotFound(new { success = false, message = "Không tìm thấy thông báo cần xóa." });

        _db.ThongBaos.Remove(entity);
        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, deletedId = id });
    }

    [HttpGet("api/community/events")]
    public async Task<IActionResult> GetEvents(CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var events = await _db.CommunityEvents.AsNoTracking()
            .OrderByDescending(e => e.StartTime)
            .Take(30)
            .ToListAsync(ct);

        var eventIds = events.Select(e => e.Id).ToList();
        var rsvps = eventIds.Count == 0
            ? new List<CommunityEventRsvp>()
            : await _db.CommunityEventRsvps.AsNoTracking()
                .Where(r => eventIds.Contains(r.EventId))
                .ToListAsync(ct);

        var countMap = rsvps.GroupBy(r => r.EventId).ToDictionary(g => g.Key, g => g.Count());
        var mySet = rsvps.Where(r => r.UserId == actor.Value.UserId).Select(r => r.EventId).ToHashSet();

        return Ok(new
        {
            success = true,
            items = events.Select(e => new
            {
                id = e.Id,
                title = e.Title,
                description = e.Description,
                location = e.Location,
                startTime = e.StartTime,
                endTime = e.EndTime,
                registrationDeadline = e.RegistrationDeadline,
                maxParticipants = e.MaxParticipants,
                currentParticipants = countMap.GetValueOrDefault(e.Id, 0),
                isRegistered = mySet.Contains(e.Id)
            })
        });
    }

    [Authorize(Roles = "Admin,QuanLy")]
    [HttpPost("api/community/events")]
    public async Task<IActionResult> CreateEvent([FromBody] CreateCommunityEventDto req, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });
        if (string.IsNullOrWhiteSpace(req.Title))
            return BadRequest(new { success = false, message = "Tên sự kiện là bắt buộc." });

        var start = req.StartTime ?? DateTime.UtcNow.AddDays(5);
        var ev = new CommunityEvent
        {
            Title = req.Title.Trim(),
            Description = (req.Description ?? string.Empty).Trim(),
            Location = string.IsNullOrWhiteSpace(req.Location) ? "Sảnh chung SmartStay" : req.Location.Trim(),
            StartTime = start,
            EndTime = req.EndTime ?? start.AddHours(3),
            RegistrationDeadline = req.RegistrationDeadline ?? start.AddHours(-6),
            MaxParticipants = Math.Clamp(req.MaxParticipants <= 0 ? 60 : req.MaxParticipants, 2, 1000),
            CreatedByUserId = actor.Value.UserId,
            CreatedAt = DateTime.UtcNow
        };
        _db.CommunityEvents.Add(ev);
        await _db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            item = new
            {
                id = ev.Id,
                title = ev.Title,
                description = ev.Description,
                location = ev.Location,
                startTime = ev.StartTime,
                endTime = ev.EndTime,
                registrationDeadline = ev.RegistrationDeadline,
                maxParticipants = ev.MaxParticipants,
                currentParticipants = 0,
                isRegistered = false
            }
        });
    }

    [HttpPost("api/community/events/{eventId:long}/toggle-rsvp")]
    public async Task<IActionResult> ToggleEventRsvp(long eventId, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var ev = await _db.CommunityEvents.AsNoTracking().FirstOrDefaultAsync(e => e.Id == eventId, ct);
        if (ev == null)
            return NotFound(new { success = false, message = "Sự kiện không tồn tại." });

        var existing = await _db.CommunityEventRsvps
            .FirstOrDefaultAsync(r => r.EventId == eventId && r.UserId == actor.Value.UserId, ct);

        bool registered;
        if (existing != null)
        {
            _db.CommunityEventRsvps.Remove(existing);
            registered = false;
        }
        else
        {
            var curCount = await _db.CommunityEventRsvps.CountAsync(r => r.EventId == eventId, ct);
            if (curCount >= ev.MaxParticipants)
                return BadRequest(new { success = false, message = "Sự kiện đã đủ số lượng người đăng ký." });

            _db.CommunityEventRsvps.Add(new CommunityEventRsvp
            {
                EventId = eventId,
                UserId = actor.Value.UserId,
                RegisteredAt = DateTime.UtcNow
            });
            registered = true;
        }

        await _db.SaveChangesAsync(ct);
        var updatedCount = await _db.CommunityEventRsvps.CountAsync(r => r.EventId == eventId, ct);

        return Ok(new
        {
            success = true,
            eventId,
            isRegistered = registered,
            currentParticipants = updatedCount
        });
    }

    // =========================================================================
    // 3. VÉ KHÁCH VÃNG LAI (guest_passes)
    // =========================================================================

    [HttpGet("api/guest-passes")]
    public async Task<IActionResult> GetGuestPasses(CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var query = _db.GuestPasses.AsNoTracking().Where(g => g.Status == "Active");
        if (actor.Value.Role is not ("Admin" or "QuanLy"))
        {
            if (string.IsNullOrWhiteSpace(actor.Value.RoomCode))
            {
                return StatusCode(403, new
                {
                    success = false,
                    errorCode = "NO_ACTIVE_ROOM",
                    message = "Tính năng Vé Khách Vãng Lai chỉ dành cho cư dân đã có phòng lưu trú hợp lệ."
                });
            }
            query = query.Where(g => g.UserId == actor.Value.UserId);
        }

        var items = await query
            .OrderByDescending(g => g.CreatedAt)
            .Take(30)
            .ToListAsync(ct);

        return Ok(new
        {
            success = true,
            items = items.Select(g => new
            {
                id = g.Id,
                passCode = g.PassCode,
                roomCode = g.RoomCode,
                guestName = g.GuestName,
                guestPhone = g.GuestPhone,
                pinCode = g.PinCode,
                durationLabel = g.DurationLabel,
                singleUse = g.SingleUse,
                status = g.Status,
                createdAt = g.CreatedAt
            })
        });
    }

    [HttpPost("api/guest-passes")]
    public async Task<IActionResult> CreateGuestPass([FromBody] CreateGuestPassDto req, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });
        if (string.IsNullOrWhiteSpace(req.GuestName))
            return BadRequest(new { success = false, message = "Vui lòng nhập họ tên khách ghé thăm." });

        var duration = string.IsNullOrWhiteSpace(req.DurationLabel) ? "2 giờ" : req.DurationLabel.Trim();
        var singleUse = req.SingleUse || duration.Contains("1 lần", StringComparison.OrdinalIgnoreCase);
        var passCode = $"GP-{DateTime.UtcNow:yyMMddHHmmss}-{Random.Shared.Next(100, 999)}";
        var pinCode = $"#{Random.Shared.Next(1000, 9999)}";
        var roomCode = actor.Value.Role is "Admin" or "QuanLy"
            ? (NormalizeRoomCode(req.RoomCode) ?? actor.Value.RoomCode)
            : actor.Value.RoomCode;
        if (string.IsNullOrWhiteSpace(roomCode))
        {
            return StatusCode(403, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                message = "Bạn chưa có phòng lưu trú hợp lệ để cấp mã khách vãng lai."
            });
        }

        var entity = new GuestPassRecord
        {
            PassCode = passCode,
            UserId = actor.Value.UserId,
            RoomCode = roomCode,
            GuestName = req.GuestName.Trim(),
            GuestPhone = (req.GuestPhone ?? string.Empty).Trim(),
            PinCode = pinCode,
            DurationLabel = duration,
            SingleUse = singleUse,
            Status = "Active",
            CreatedAt = DateTime.UtcNow
        };
        _db.GuestPasses.Add(entity);
        await _db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            item = new
            {
                id = entity.Id,
                passCode = entity.PassCode,
                roomCode = entity.RoomCode,
                guestName = entity.GuestName,
                guestPhone = entity.GuestPhone,
                pinCode = entity.PinCode,
                durationLabel = entity.DurationLabel,
                singleUse = entity.SingleUse,
                status = entity.Status,
                createdAt = entity.CreatedAt
            }
        });
    }

    [HttpDelete("api/guest-passes/{passCode}")]
    public async Task<IActionResult> RevokeGuestPass(string passCode, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var entity = await _db.GuestPasses.FirstOrDefaultAsync(g => g.PassCode == passCode, ct);
        if (entity == null)
            return NotFound(new { success = false, message = "Không tìm thấy vé khách cần hủy." });
        if (actor.Value.Role is not ("Admin" or "QuanLy") && entity.UserId != actor.Value.UserId)
            return Forbid();

        entity.Status = "Revoked";
        entity.RevokedAt = DateTime.UtcNow;
        await _db.SaveChangesAsync(ct);

        return Ok(new { success = true, passCode, status = entity.Status });
    }

    [HttpPost("api/guest-passes/{passCode}/use")]
    public async Task<IActionResult> UseGuestPass(string passCode, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var entity = await _db.GuestPasses.FirstOrDefaultAsync(g => g.PassCode == passCode, ct);
        if (entity == null || entity.Status != "Active")
            return NotFound(new { success = false, message = "Vé khách không tồn tại hoặc đã bị thu hồi." });
        if (actor.Value.Role is not ("Admin" or "QuanLy") && entity.UserId != actor.Value.UserId)
            return Forbid();

        if (entity.SingleUse)
        {
            entity.Status = "Used";
            entity.UsedAt = DateTime.UtcNow;
        }

        _db.IotAccessLogs.Add(new IotAccessLog
        {
            RoomCode = entity.RoomCode,
            UserId = actor.Value.UserId,
            ActorName = $"{entity.GuestName} (Khách {entity.RoomCode})",
            Method = $"Quét QR Vé khách ({entity.PinCode})",
            IsSuccess = true,
            Note = entity.SingleUse ? "Vé 1 lần — đã tự thu hồi sau khi qua cổng." : "Vé khách qua cổng Sảnh A.",
            CreatedAt = DateTime.UtcNow
        });

        await _db.SaveChangesAsync(ct);
        return Ok(new { success = true, passCode, singleUse = entity.SingleUse, status = entity.Status });
    }

    // =========================================================================
    // 4. NHẬT KÝ MỞ KHÓA THÔNG MINH IOT TỪ XA (iot_access_logs)
    // =========================================================================

    [HttpGet("api/iot/access-logs")]
    public async Task<IActionResult> GetIotAccessLogs([FromQuery] string? roomCode = null, CancellationToken ct = default)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var query = _db.IotAccessLogs.AsNoTracking().AsQueryable();
        if (actor.Value.Role == "CuDan")
        {
            if (!string.IsNullOrWhiteSpace(actor.Value.RoomCode))
            {
                var myRoom = actor.Value.RoomCode;
                query = query.Where(x => x.UserId == actor.Value.UserId || x.RoomCode == myRoom);
            }
            else
            {
                query = query.Where(x => x.UserId == actor.Value.UserId);
            }
        }
        else if (!string.IsNullOrWhiteSpace(roomCode))
        {
            var rc = roomCode.Trim();
            query = query.Where(x => x.RoomCode == rc);
        }

        var items = await query
            .OrderByDescending(x => x.CreatedAt)
            .Take(50)
            .ToListAsync(ct);

        return Ok(new
        {
            success = true,
            items = items.Select(x => new
            {
                id = x.Id,
                roomCode = x.RoomCode,
                actorName = x.ActorName,
                method = x.Method,
                isSuccess = x.IsSuccess,
                note = x.Note,
                createdAt = x.CreatedAt
            })
        });
    }

    [HttpPost("api/iot/unlock")]
    public async Task<IActionResult> UnlockDoor([FromBody] IotUnlockRequestDto req, CancellationToken ct)
    {
        var actor = await ResolveActorAsync(ct);
        if (actor == null) return Unauthorized(new { success = false, message = "Chưa đăng nhập." });

        var roomCode = actor.Value.Role is "Admin" or "QuanLy" or "KyThuat"
            ? (NormalizeRoomCode(req.RoomCode) ?? actor.Value.RoomCode)
            : actor.Value.RoomCode;
        if (string.IsNullOrWhiteSpace(roomCode))
        {
            return StatusCode(403, new
            {
                success = false,
                errorCode = "NO_ACTIVE_ROOM",
                message = "Bạn chưa có phòng lưu trú hợp lệ để điều khiển khóa thông minh IoT."
            });
        }

        var log = new IotAccessLog
        {
            RoomCode = roomCode,
            UserId = actor.Value.UserId,
            ActorName = $"{actor.Value.FullName} ({actor.Value.Role})",
            Method = string.IsNullOrWhiteSpace(req.Method) ? "Mở khóa từ xa IoT (MQTT)" : req.Method.Trim(),
            IsSuccess = true,
            Note = string.IsNullOrWhiteSpace(req.Note) ? "Mở chốt cửa từ xa 5 giây và tự động khóa lại." : req.Note.Trim(),
            CreatedAt = DateTime.UtcNow
        };
        _db.IotAccessLogs.Add(log);
        await _db.SaveChangesAsync(ct);

        return Ok(new
        {
            success = true,
            message = $"Đã gửi xung mở khóa từ xa tới phòng {roomCode} & ghi nhật ký lên Supabase.",
            item = new
            {
                id = log.Id,
                roomCode = log.RoomCode,
                actorName = log.ActorName,
                method = log.Method,
                isSuccess = log.IsSuccess,
                note = log.Note,
                createdAt = log.CreatedAt
            }
        });
    }
}
