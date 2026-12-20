using System.Data;
using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Data;

namespace SmartStay.Web.Services;

public class MonthlyRevenuePointDto
{
    public string MonthLabel { get; set; } = string.Empty;
    public int Year { get; set; }
    public int Month { get; set; }
    public decimal CollectedVnd { get; set; }
    public decimal DebtVnd { get; set; }
    public double CollectedMillions => Math.Round((double)CollectedVnd / 1_000_000.0, 2);
    public double DebtMillions => Math.Round((double)DebtVnd / 1_000_000.0, 2);
}

public class DashboardUrgentTaskDto
{
    public string Category { get; set; } = string.Empty;
    public string BadgeClass { get; set; } = "bg-primary";
    public string Title { get; set; } = string.Empty;
    public string RoomCode { get; set; } = string.Empty;
    public string ContactInfo { get; set; } = string.Empty;
    public string DeadlineText { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public string ActionUrl { get; set; } = "/";
    public string ActionLabel { get; set; } = "Xem";
}

public class DashboardSummaryDto
{
    public string BuildingFilter { get; set; } = "all";
    public string BuildingLabel { get; set; } = "Tất cả tòa nhà";
    public int TotalRooms { get; set; }
    public int OccupiedRooms { get; set; }
    public int EmptyRooms { get; set; }
    public int MaintenanceRooms { get; set; }
    public int ReservedRooms { get; set; }
    public double OccupancyRate { get; set; }
    public decimal MonthlyRevenue { get; set; }
    public decimal TotalBilledThisMonth { get; set; }
    public int UncollectedInvoices { get; set; }
    public decimal UncollectedAmount { get; set; }
    public int PendingTickets { get; set; }
    public int RepairingTickets { get; set; }
    public int UrgentTickets { get; set; }
    public int ActiveContractsCount { get; set; }
    public int ExpiringContractsCount { get; set; }
    public int PendingBookingsCount { get; set; }
    public string LatestBillingMonthLabel { get; set; } = string.Empty;
    public string DueDateLabel { get; set; } = string.Empty;
    public string? BankSummary { get; set; }
    public List<MonthlyRevenuePointDto> SixMonthSeries { get; set; } = new();
    public List<DashboardUrgentTaskDto> UrgentTasks { get; set; } = new();
    public List<string> ActiveTicketSummaries { get; set; } = new();
    public List<string> UnpaidInvoiceSummaries { get; set; } = new();
    public DateTime GeneratedAtUtc { get; set; } = DateTime.UtcNow;
}

public interface IDashboardSummaryService
{
    Task<DashboardSummaryDto> GetSummaryAsync(string? building = "all", CancellationToken ct = default);
}

public class DashboardSummaryService : IDashboardSummaryService
{
    private readonly SmartStayDbContext _db;
    private readonly ILogger<DashboardSummaryService> _logger;

    public DashboardSummaryService(SmartStayDbContext db, ILogger<DashboardSummaryService> logger)
    {
        _db = db;
        _logger = logger;
    }

    public async Task<DashboardSummaryDto> GetSummaryAsync(string? building = "all", CancellationToken ct = default)
    {
        var filterKey = string.IsNullOrWhiteSpace(building) ? "all" : building.Trim();
        var toaNhas = await _db.ToaNhas.AsNoTracking().ToListAsync(ct);

        int? matchedBuildingId = null;
        var buildingLabel = "Tất cả tòa nhà";
        if (!filterKey.Equals("all", StringComparison.OrdinalIgnoreCase))
        {
            var matchedBuilding = toaNhas.FirstOrDefault(t =>
                t.MaToaNha.ToString().Equals(filterKey, StringComparison.OrdinalIgnoreCase)
                || t.TenToaNha.Equals(filterKey, StringComparison.OrdinalIgnoreCase)
                || t.TenToaNha.Equals($"Tòa nhà {filterKey}", StringComparison.OrdinalIgnoreCase)
                || t.TenToaNha.Equals($"Tòa {filterKey}", StringComparison.OrdinalIgnoreCase)
                || t.TenToaNha.EndsWith($" {filterKey}", StringComparison.OrdinalIgnoreCase));

            if (matchedBuilding == null && filterKey.Length > 1)
            {
                matchedBuilding = toaNhas.FirstOrDefault(t =>
                    t.TenToaNha.Contains(filterKey, StringComparison.OrdinalIgnoreCase));
            }

            if (matchedBuilding != null)
            {
                matchedBuildingId = matchedBuilding.MaToaNha;
                buildingLabel = matchedBuilding.TenToaNha;
            }
            else if (filterKey.Equals("A", StringComparison.OrdinalIgnoreCase) || filterKey.Equals("B", StringComparison.OrdinalIgnoreCase) || filterKey.Equals("C", StringComparison.OrdinalIgnoreCase))
            {
                buildingLabel = $"Tòa nhà {filterKey.ToUpperInvariant()}";
                matchedBuildingId = filterKey.Equals("A", StringComparison.OrdinalIgnoreCase) ? 1
                    : filterKey.Equals("B", StringComparison.OrdinalIgnoreCase) ? 2 : 3;
            }
        }

        var roomQuery = _db.Phongs.AsNoTracking().AsQueryable();
        if (matchedBuildingId.HasValue)
        {
            roomQuery = roomQuery.Where(p => p.MaToaNha == matchedBuildingId.Value);
        }

        var rooms = await roomQuery.ToListAsync(ct);
        var roomIds = rooms.Select(r => r.MaPhong).ToHashSet();
        var roomCodeById = rooms.ToDictionary(r => r.MaPhong, r => r.KyHieuPhong);

        var totalRooms = rooms.Count;
        var occupiedRooms = rooms.Count(r => string.Equals(r.TrangThai, "Đang ở", StringComparison.OrdinalIgnoreCase));
        var emptyRooms = rooms.Count(r => string.Equals(r.TrangThai, "Trống", StringComparison.OrdinalIgnoreCase));
        var maintenanceRooms = rooms.Count(r => string.Equals(r.TrangThai, "Bảo trì", StringComparison.OrdinalIgnoreCase));
        var reservedRooms = rooms.Count(r => string.Equals(r.TrangThai, "Đã đặt", StringComparison.OrdinalIgnoreCase));
        var occupancyRate = totalRooms > 0 ? Math.Round((occupiedRooms + reservedRooms) * 100.0 / totalRooms, 1) : 0.0;

        // Contracts (scoped to selected rooms — KHÔNG Include CuDanHopDong để tránh nhân đôi hợp đồng ở ghép)
        var contracts = (await _db.HopDongs
            .AsNoTracking()
            .Include(h => h.MaPhongNavigation)
            .Where(h => roomIds.Contains(h.MaPhong))
            .ToListAsync(ct))
            .GroupBy(h => h.MaHopDong)
            .Select(g => g.First())
            .ToList();

        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var activeContracts = contracts.Where(c => c.TrangThai == "Đang hiệu lực").ToList();
        var expiringContracts = activeContracts
            .Where(c => c.NgayKetThuc >= today && c.NgayKetThuc <= today.AddDays(30))
            .OrderBy(c => c.NgayKetThuc)
            .ToList();

        // Invoices + confirmed payments (KHÔNG Include CuDanHopDong để tránh nhân đôi doanh thu/công nợ phòng ở ghép)
        var invoices = (await _db.HoaDons
            .AsNoTracking()
            .AsSplitQuery()
            .Include(h => h.ThanhToans)
            .Include(h => h.MaHopDongNavigation)
                .ThenInclude(hd => hd.MaPhongNavigation)
            .Where(h => roomIds.Contains(h.MaHopDongNavigation.MaPhong))
            .OrderByDescending(h => h.KyTinhTien)
            .ThenByDescending(h => h.MaHoaDon)
            .ToListAsync(ct))
            .GroupBy(h => h.MaHoaDon)
            .Select(g => g.First())
            .GroupBy(h => (h.MaHopDong, h.KyTinhTien.Year, h.KyTinhTien.Month))
            .Select(g => g
                .OrderByDescending(x => string.Equals(x.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase))
                .ThenByDescending(x => x.MaHoaDon)
                .First())
            .OrderByDescending(h => h.KyTinhTien)
            .ThenByDescending(h => h.MaHoaDon)
            .ToList();

        // Lấy cư dân đại diện theo MaHopDong trong 1 truy vấn tách biệt
        var allContractIds = contracts.Select(c => c.MaHopDong)
            .Concat(invoices.Select(i => i.MaHopDong))
            .Distinct()
            .ToList();
        var primaryResidentByContract = allContractIds.Count == 0
            ? new Dictionary<int, string>()
            : (await (
                from ch in _db.CuDanHopDongs.AsNoTracking()
                join cd in _db.CuDans.AsNoTracking() on ch.MaCuDan equals cd.MaCuDan
                join nd in _db.NguoiDungs.AsNoTracking() on cd.MaNguoiDung equals nd.MaNguoiDung
                where allContractIds.Contains(ch.MaHopDong) && ch.NgayChuyenRa == null
                orderby ch.LaDaiDien descending, cd.MaCuDan ascending
                select new { ch.MaHopDong, nd.HoTen }
            ).ToListAsync(ct))
            .GroupBy(x => x.MaHopDong)
            .ToDictionary(g => g.Key, g => g.First().HoTen);

        var latestPeriod = invoices.Select(i => i.KyTinhTien).DefaultIfEmpty(new DateOnly(today.Year, today.Month, 1)).Max();
        var latestMonthInvoices = invoices.Where(i => i.KyTinhTien.Year == latestPeriod.Year && i.KyTinhTien.Month == latestPeriod.Month).ToList();

        static decimal ConfirmedPaid(Models.HoaDon inv)
        {
            var confirmedSum = inv.ThanhToans
                .Where(t => t.TrangThai == "Đã xác nhận" || t.TrangThai == "Confirmed")
                .Sum(t => t.SoTien);
            if (confirmedSum > 0) return Math.Min(inv.TongTien, confirmedSum);
            return string.Equals(inv.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase)
                ? inv.TongTien
                : 0m;
        }

        var monthlyRevenue = latestMonthInvoices.Sum(ConfirmedPaid);
        var totalBilledThisMonth = latestMonthInvoices.Sum(i => i.TongTien);

        var unpaidAll = invoices
            .Where(i => !string.Equals(i.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase))
            .Select(i => new { Inv = i, Remaining = Math.Max(0m, i.TongTien - ConfirmedPaid(i)) })
            .Where(x => x.Remaining > 0)
            .ToList();

        var uncollectedInvoices = unpaidAll.Count;
        var uncollectedAmount = unpaidAll.Sum(x => x.Remaining);
        var dueDateMax = latestMonthInvoices.Where(i => i.NgayDenHan.HasValue).Select(i => i.NgayDenHan!.Value).DefaultIfEmpty(today).Max();

        // 6-month revenue & debt series anchored at latest billing month (or current month)
        var series = new List<MonthlyRevenuePointDto>();
        for (int offset = -5; offset <= 0; offset++)
        {
            var d = new DateOnly(latestPeriod.Year, latestPeriod.Month, 1).AddMonths(offset);
            var monthInvs = invoices.Where(i => i.KyTinhTien.Year == d.Year && i.KyTinhTien.Month == d.Month).ToList();
            var collected = monthInvs.Sum(ConfirmedPaid);
            var debt = monthInvs
                .Where(i => !string.Equals(i.TrangThai, "Đã thanh toán", StringComparison.OrdinalIgnoreCase))
                .Sum(i => Math.Max(0m, i.TongTien - ConfirmedPaid(i)));
            series.Add(new MonthlyRevenuePointDto
            {
                MonthLabel = $"Tháng {d.Month}/{d.Year % 100:D2}",
                Year = d.Year,
                Month = d.Month,
                CollectedVnd = collected,
                DebtVnd = debt,
            });
        }

        // Open tickets (scoped to selected rooms)
        var openTickets = await _db.PhieuSuCos
            .AsNoTracking()
            .Include(t => t.MaPhongNavigation)
            .Include(t => t.MaCuDanNavigation)
                .ThenInclude(c => c.MaNguoiDungNavigation)
            .Where(t => roomIds.Contains(t.MaPhong)
                && t.TrangThai != "Hoàn thành"
                && t.TrangThai != "Đã hoàn thành"
                && t.TrangThai != "Từ chối")
            .OrderByDescending(t => t.ThoiDiemTao)
            .ToListAsync(ct);

        var pendingTickets = openTickets.Count;
        var repairingTickets = openTickets.Count(t => t.TrangThai.Contains("Đang", StringComparison.OrdinalIgnoreCase));
        var urgentTickets = openTickets.Count(t => t.UuTien.Contains("Khẩn", StringComparison.OrdinalIgnoreCase) || t.UuTien.Contains("Cao", StringComparison.OrdinalIgnoreCase));

        // Pending room bookings
        var pendingBookingsCount = 0;
        try
        {
            pendingBookingsCount = await _db.PhieuDangKyPhongs
                .AsNoTracking()
                .CountAsync(b => b.TrangThai == "ChoDuyet" && roomIds.Contains(b.MaPhong), ct);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không đọc được số lượng PhieuDangKyPhong chờ duyệt.");
        }

        // Org config for bank summary
        string? bankSummary = null;
        try
        {
            var cfg = await _db.CauHinhToChucs.AsNoTracking().FirstOrDefaultAsync(ct);
            if (cfg != null && !string.IsNullOrWhiteSpace(cfg.SoTaiKhoanNganHang))
            {
                bankSummary = $"{cfg.MaNganHang ?? "MBBank"} • STK: {cfg.SoTaiKhoanNganHang} • {cfg.TenChuTaiKhoan}";
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Không đọc được CauHinhToChuc.");
        }

        // Assemble Urgent Tasks & Text Summaries
        var urgentTasks = new List<DashboardUrgentTaskDto>();
        foreach (var sc in openTickets.Take(3))
        {
            var rCode = sc.MaPhongNavigation?.KyHieuPhong ?? (roomCodeById.TryGetValue(sc.MaPhong, out var rc) ? rc : "P.---");
            var residentName = sc.MaCuDanNavigation?.MaNguoiDungNavigation?.HoTen ?? "Cư dân";
            var phone = sc.MaCuDanNavigation?.MaNguoiDungNavigation?.SoDienThoai ?? "";
            urgentTasks.Add(new DashboardUrgentTaskDto
            {
                Category = sc.UuTien.Contains("Khẩn", StringComparison.OrdinalIgnoreCase) ? "Sự cố khẩn cấp" : $"Sự cố ({sc.UuTien})",
                BadgeClass = sc.UuTien.Contains("Khẩn", StringComparison.OrdinalIgnoreCase) ? "bg-danger text-white" : "bg-warning text-dark",
                Title = $"{sc.SoPhieuSuCo}: {sc.TieuDe}",
                RoomCode = rCode,
                ContactInfo = string.IsNullOrWhiteSpace(phone) ? residentName : $"{residentName} ({phone})",
                DeadlineText = sc.HanXuLy.HasValue ? sc.HanXuLy.Value.ToString("dd/MM HH:mm") : sc.ThoiDiemTao.ToString("dd/MM/yyyy"),
                Status = sc.TrangThai,
                ActionUrl = "/SuCo/Kanban",
                ActionLabel = "Xem Kanban",
            });
        }

        foreach (var item in unpaidAll.OrderByDescending(x => x.Inv.TrangThai == "Chờ đối soát").Take(3))
        {
            var inv = item.Inv;
            var rCode = inv.MaHopDongNavigation?.MaPhongNavigation?.KyHieuPhong ?? "P.---";
            var resName = primaryResidentByContract.TryGetValue(inv.MaHopDong, out var invResName) && !string.IsNullOrWhiteSpace(invResName)
                ? invResName
                : "Cư dân";
            var isPendingReview = string.Equals(inv.TrangThai, "Chờ đối soát", StringComparison.OrdinalIgnoreCase);
            urgentTasks.Add(new DashboardUrgentTaskDto
            {
                Category = isPendingReview ? "Đối soát VietQR" : "Công nợ hóa đơn",
                BadgeClass = isPendingReview ? "bg-warning text-dark" : "bg-danger-subtle text-danger",
                Title = $"{inv.SoHoaDon}: {item.Remaining:N0} đ",
                RoomCode = rCode,
                ContactInfo = resName,
                DeadlineText = inv.NgayDenHan?.ToString("dd/MM/yyyy") ?? "-",
                Status = inv.TrangThai,
                ActionUrl = "/HoaDon/Index",
                ActionLabel = isPendingReview ? "Duyệt ngay" : "Xem hóa đơn",
            });
        }

        foreach (var hd in expiringContracts.Take(2))
        {
            var rCode = hd.MaPhongNavigation?.KyHieuPhong ?? "P.---";
            var resName = primaryResidentByContract.TryGetValue(hd.MaHopDong, out var hdResName) && !string.IsNullOrWhiteSpace(hdResName)
                ? hdResName
                : "Cư dân";
            var daysLeft = Math.Max(0, hd.NgayKetThuc.DayNumber - today.DayNumber);
            urgentTasks.Add(new DashboardUrgentTaskDto
            {
                Category = "Hợp đồng",
                BadgeClass = "bg-info text-dark",
                Title = $"{hd.SoHopDong} sắp hết hạn",
                RoomCode = rCode,
                ContactInfo = resName,
                DeadlineText = $"Còn {daysLeft} ngày",
                Status = "Sắp hết hạn",
                ActionUrl = "/HopDong/Index",
                ActionLabel = "Gia hạn",
            });
        }

        var ticketSummaries = openTickets
            .Take(5)
            .Select(sc => $"{sc.SoPhieuSuCo} ({sc.TieuDe} - {sc.MaPhongNavigation?.KyHieuPhong ?? "P.---"}, {sc.UuTien}, {sc.TrangThai})")
            .ToList();

        var unpaidSummaries = unpaidAll
            .Take(5)
            .Select(x =>
            {
                var rCode = x.Inv.MaHopDongNavigation?.MaPhongNavigation?.KyHieuPhong ?? "P.---";
                return $"{x.Inv.SoHoaDon} ({rCode}): {x.Remaining:N0} đ ({x.Inv.TrangThai})";
            })
            .ToList();

        return new DashboardSummaryDto
        {
            BuildingFilter = filterKey,
            BuildingLabel = buildingLabel,
            TotalRooms = totalRooms,
            OccupiedRooms = occupiedRooms,
            EmptyRooms = emptyRooms,
            MaintenanceRooms = maintenanceRooms,
            ReservedRooms = reservedRooms,
            OccupancyRate = occupancyRate,
            MonthlyRevenue = monthlyRevenue,
            TotalBilledThisMonth = totalBilledThisMonth,
            UncollectedInvoices = uncollectedInvoices,
            UncollectedAmount = uncollectedAmount,
            PendingTickets = pendingTickets,
            RepairingTickets = repairingTickets,
            UrgentTickets = urgentTickets,
            ActiveContractsCount = activeContracts.Count,
            ExpiringContractsCount = expiringContracts.Count,
            PendingBookingsCount = pendingBookingsCount,
            LatestBillingMonthLabel = $"Tháng {latestPeriod.Month:D2}/{latestPeriod.Year}",
            DueDateLabel = dueDateMax.ToString("dd/MM/yyyy"),
            BankSummary = bankSummary,
            SixMonthSeries = series,
            UrgentTasks = urgentTasks,
            ActiveTicketSummaries = ticketSummaries,
            UnpaidInvoiceSummaries = unpaidSummaries,
            GeneratedAtUtc = DateTime.UtcNow,
        };
    }
}
