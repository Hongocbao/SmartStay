import 'package:flutter/material.dart';
import '../../utils/provider_scope.dart';
import '../../theme/smartstay_theme.dart';
import '../../widgets/smartstay_ui.dart';
import '../../widgets/smartstay_charts.dart';
import '../../providers/admin_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/formatters.dart';
import 'admin_room_matrix_screen.dart';
import 'admin_kanban_screen.dart';
import 'admin_finance_screen.dart';
import 'admin_room_publishing_screen.dart';
import 'admin_contracts_screen.dart';
import 'admin_system_config_screen.dart';
import '../community/community_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  String _selectedBuilding = 'Tất cả tòa nhà';
  bool _isRefreshing = false;

  String get _buildingFilterKey {
    if (_selectedBuilding == 'Tòa nhà A') return 'A';
    if (_selectedBuilding == 'Tòa nhà B') return 'B';
    return 'all';
  }

  Future<void> _refreshDashboard() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final ok = await context.read<AdminProvider>().syncWithCloudSupabase(
            building: _buildingFilterKey,
          );
      if (!mounted) return;
      showSmartStayToast(
        context,
        ok
            ? 'Đã đồng bộ dữ liệu Realtime từ Supabase & Web Admin!'
            : 'Đang hiển thị dữ liệu cục bộ (Chưa kết nối được Cloud).',
        isSuccess: ok,
      );
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final auth = context.watch<AuthProvider>();
    final summary = admin.summary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = SmartStayColors.surfaceOf(context);
    final borderColor = SmartStayColors.borderOf(context);
    final textPrimary = SmartStayColors.inkOf(context);
    final accentColor = SmartStayColors.accentOf(context);

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      body: RefreshIndicator(
        color: accentColor,
        onRefresh: _refreshDashboard,
        child: _isRefreshing && admin.rooms.isEmpty
            ? const SingleChildScrollView(child: SmartStayDashboardSkeleton())
            : SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Compact operational header (no duplicate topbar/dark-mode toggle)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      runAlignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tổng quan vận hành',
                              style: SmartStayTypography.pageTitle(context),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${auth.currentRole} · ${auth.user?.fullName ?? ""}',
                              style: SmartStayTypography.meta(context),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const AdminSystemConfigScreen(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.tune_outlined, size: 17),
                              label: const Text('Cấu hình'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _isRefreshing ? null : _refreshDashboard,
                              icon: _isRefreshing
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.refresh_outlined, size: 17),
                              label: const Text('Làm mới'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // KPI Summary Cards (Flat 1px border, tabular-nums, no pastel icon boxes)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final kpiCards = [
                          _buildKpiCard(
                            title: 'Tỷ lệ lấp đầy',
                            value: '${summary.occupancyRate.toStringAsFixed(1)}%',
                            subtitle: '${summary.occupiedRooms}/${summary.totalRooms} phòng đang ở',
                            valueColor: textPrimary,
                          ),
                          _buildKpiCard(
                            title: 'Doanh thu ${admin.latestBillingMonthLabel}',
                            value: Formatters.formatCurrency(summary.monthlyRevenue),
                            subtitle: '${summary.occupiedRooms}/${summary.totalRooms} phòng hoạt động',
                            valueColor: textPrimary,
                          ),
                          _buildKpiCard(
                            title: 'Sự cố cần xử lý',
                            value: '${summary.pendingTickets} phiếu',
                            subtitle: 'Bảng Kanban kỹ thuật',
                            valueColor: summary.pendingTickets > 0
                                ? SmartStayColors.warning
                                : textPrimary,
                          ),
                          _buildKpiCard(
                            title: 'Công nợ chưa thu',
                            value: Formatters.formatCurrency(summary.uncollectedAmount),
                            subtitle: '${summary.uncollectedInvoices} hóa đơn chưa xong',
                            valueColor: summary.uncollectedAmount > 0
                                ? SmartStayColors.danger
                                : textPrimary,
                          ),
                        ];

                if (constraints.maxWidth >= 660) {
                  return Row(
                    children: [
                      for (var i = 0; i < kpiCards.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: kpiCards[i]),
                      ],
                    ],
                  );
                }

                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: kpiCards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: kpiCards[1]),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: kpiCards[2]),
                        const SizedBox(width: 12),
                        Expanded(child: kpiCards[3]),
                      ],
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 24),

            // Biểu đồ tương tác u098 (Xu hướng 3 tab) + u097 (Donut cơ cấu doanh thu 5 nhóm)
            Builder(
              builder: (_) {
                final statsList = admin.sixMonthStats.isNotEmpty
                    ? admin.sixMonthStats
                    : [
                        (
                          month: 'Hiện tại',
                          collected: summary.monthlyRevenue / 1000000.0,
                          debt: summary.uncollectedAmount / 1000000.0,
                        ),
                      ];
                final xLabels = statsList.map((s) => s.month).toList();
                final revValues = statsList.map((s) => s.collected).toList();
                final occValues = List<double>.filled(
                  statsList.length,
                  summary.occupancyRate,
                );
                final ticketValues = List<double>.filled(
                  statsList.length,
                  summary.pendingTickets.toDouble(),
                );

                double roomSum = 0;
                double elecSum = 0;
                double waterSum = 0;
                double serviceSum = 0;
                double debtSum = 0;
                for (final inv in admin.allInvoices) {
                  roomSum += inv.roomPrice;
                  elecSum += inv.electricPrice;
                  waterSum += inv.waterPrice;
                  serviceSum += inv.servicePrice;
                  if (inv.status != 'Đã thanh toán') {
                    debtSum += inv.remainingAmount;
                  }
                }
                if (roomSum == 0 &&
                    elecSum == 0 &&
                    waterSum == 0 &&
                    serviceSum == 0 &&
                    debtSum == 0) {
                  roomSum = summary.monthlyRevenue;
                  debtSum = summary.uncollectedAmount;
                }

                final buildingDropdown = Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? SmartStayColors.bgDark : SmartStayColors.bgLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: borderColor),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedBuilding,
                      isDense: true,
                      dropdownColor: surfaceColor,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Tất cả tòa nhà',
                          child: Text('Tất cả tòa nhà'),
                        ),
                        DropdownMenuItem(
                          value: 'Tòa nhà A',
                          child: Text('Tòa nhà A'),
                        ),
                        DropdownMenuItem(
                          value: 'Tòa nhà B',
                          child: Text('Tòa nhà B'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _selectedBuilding = v);
                        context.read<AdminProvider>().syncWithCloudSupabase(
                              building: _buildingFilterKey,
                            );
                      },
                    ),
                  ),
                );

                final u098Card = U098TrendSparklineCard(
                  trailingHeader: buildingDropdown,
                  metrics: [
                    U098TrendMetric(
                      tabLabel: 'Doanh thu',
                      title: 'Doanh thu 6 tháng gần nhất',
                      values: revValues,
                      xLabels: xLabels,
                      unitSuffix: ' tr',
                      decimals: 1,
                      subtitle: 'Hóa đơn thực thu • Dữ liệu từ Supabase',
                    ),
                    U098TrendMetric(
                      tabLabel: 'Tỷ lệ lấp đầy (%)',
                      title: 'Tỷ lệ lấp đầy phòng hiện tại',
                      values: occValues,
                      xLabels: xLabels,
                      unitSuffix: '%',
                      decimals: 1,
                      subtitle:
                          'Đang ở ${summary.occupiedRooms}/${summary.totalRooms} phòng',
                    ),
                    U098TrendMetric(
                      tabLabel: 'Sự cố xử lý',
                      title: 'Phiếu sự cố kỹ thuật đang mở',
                      values: ticketValues,
                      xLabels: xLabels,
                      unitSuffix: ' phiếu',
                      decimals: 0,
                      subtitle: '${summary.pendingTickets} phiếu sự cố cần theo dõi',
                    ),
                  ],
                );

                final u097Card = U097RevenueDonutCard(
                  slices: [
                    U097DonutSlice(
                      label: 'Tiền phòng',
                      amount: roomSum,
                      color: const Color(0xFF4F46E5),
                    ),
                    U097DonutSlice(
                      label: 'Tiền điện',
                      amount: elecSum,
                      color: const Color(0xFFF59E0B),
                    ),
                    U097DonutSlice(
                      label: 'Tiền nước',
                      amount: waterSum,
                      color: const Color(0xFF0EA5E9),
                    ),
                    U097DonutSlice(
                      label: 'Dịch vụ',
                      amount: serviceSum,
                      color: const Color(0xFF10B981),
                    ),
                    U097DonutSlice(
                      label: 'Công nợ',
                      amount: debtSum,
                      color: const Color(0xFFE11D48),
                    ),
                  ],
                );

                return LayoutBuilder(
                  builder: (ctx, c) {
                    if (c.maxWidth >= 860) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: u098Card),
                          const SizedBox(width: 14),
                          Expanded(flex: 5, child: u097Card),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        u098Card,
                        const SizedBox(height: 14),
                        u097Card,
                      ],
                    );
                  },
                );
              },
            ),

            const SizedBox(height: 24),

            // Sơ đồ phòng Mini Visual Status
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Phân bổ trạng thái phòng',
                          style: SmartStayTypography.sectionTitle(context),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const AdminRoomMatrixScreen()),
                          );
                        },
                        child: const Text('Xem sơ đồ'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      height: 16,
                      child: Row(
                        children: [
                          Expanded(
                            flex: summary.occupiedRooms > 0 ? summary.occupiedRooms : 1,
                            child: Container(color: const Color(0xFF2563EB)),
                          ),
                          Expanded(
                            flex: summary.emptyRooms > 0 ? summary.emptyRooms : 1,
                            child: Container(color: const Color(0xFF10B981)),
                          ),
                          Expanded(
                            flex: summary.reservedRooms > 0 ? summary.reservedRooms : 1,
                            child: Container(color: const Color(0xFFF59E0B)),
                          ),
                          Expanded(
                            flex: summary.maintenanceRooms > 0 ? summary.maintenanceRooms : 1,
                            child: Container(color: const Color(0xFFEF4444)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      _buildStatusLegend('Đang ở (${summary.occupiedRooms})', const Color(0xFF2563EB)),
                      _buildStatusLegend('Trống (${summary.emptyRooms})', const Color(0xFF10B981)),
                      _buildStatusLegend('Đã đặt (${summary.reservedRooms})', const Color(0xFFF59E0B)),
                      _buildStatusLegend('Bảo trì (${summary.maintenanceRooms})', const Color(0xFFEF4444)),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Modules Phân Hệ Quản Lý (Quick Access Grid)
            Text(
              'Phân hệ vận hành',
              style: SmartStayTypography.sectionTitle(context),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final crossAxisCount = width >= 840 ? 4 : (width >= 540 ? 3 : 2);
                return GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 102,
                  ),
                  children: [
                    _buildActionCard(
                      context,
                      title: 'Sơ đồ phòng',
                      desc: 'Ma trận phòng 5 tầng, check-in / check-out',
                      icon: Icons.grid_view_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminRoomMatrixScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Kanban sự cố',
                      desc: 'Phân công kỹ thuật và theo dõi bảo trì',
                      icon: Icons.handyman_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminKanbanScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Tài chính & VietQR',
                      desc: 'Đối soát chuyển khoản và hóa đơn bậc thang',
                      icon: Icons.qr_code_2_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminFinanceScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Đăng phòng & Video Tour',
                      desc: 'Quản lý tin cho thuê, ảnh và video thực tế',
                      icon: Icons.video_camera_front_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminRoomPublishingScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Hợp đồng & Cư dân',
                      desc: 'Quản lý hợp đồng thuê và hồ sơ cư dân',
                      icon: Icons.badge_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminContractsScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Thông báo & Sự kiện',
                      desc: 'Đăng thông báo nội quy và lịch tòa nhà',
                      icon: Icons.campaign_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const CommunityScreen()));
                      },
                    ),
                    _buildActionCard(
                      context,
                      title: 'Cấu hình hệ thống',
                      desc: 'Ngân hàng VietQR và đơn giá điện nước',
                      icon: Icons.tune_outlined,
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminSystemConfigScreen()));
                      },
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 24),

            // Nhiệm vụ cần Ban Quản lý xử lý ngay
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Nhiệm vụ cần xử lý ngay',
                          style: SmartStayTypography.sectionTitle(context),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: SmartStayColors.dangerSoft,
                          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusXs),
                        ),
                        child: Text(
                          '3 việc cấp bách',
                          style: SmartStayTypography.meta(
                            context,
                            color: SmartStayColors.danger,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  _buildUrgentTaskRow(
                    badge: 'Sự cố khẩn cấp',
                    badgeColor: const Color(0xFFDC2626),
                    title: 'SC-2026-089: Máy lạnh chảy nước dàn lạnh',
                    subtitle: 'P.305 • Hồ Ngọc Bảo (0901234567) • Hạn: Hôm nay 17:00',
                    actionLabel: 'Xem Kanban',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminKanbanScreen())),
                  ),
                  const Divider(height: 16),
                  _buildUrgentTaskRow(
                    badge: 'Đối soát VietQR',
                    badgeColor: const Color(0xFFD97706),
                    title: 'Biên lai chuyển khoản: 4.159.000 đ',
                    subtitle: 'P.305 • Hồ Ngọc Bảo • Chờ xác nhận 15 phút trước',
                    actionLabel: 'Duyệt ngay',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminFinanceScreen())),
                  ),
                  const Divider(height: 16),
                  _buildUrgentTaskRow(
                    badge: 'Sắp hết hạn HĐ',
                    badgeColor: const Color(0xFF2563EB),
                    title: 'Hợp đồng HD-2026-0303 sắp hết hạn thuê',
                    subtitle: 'P.303 • Còn 7 ngày • Cần gia hạn hoặc thanh lý',
                    actionLabel: 'Gia hạn',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AdminContractsScreen())),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: SmartStayTypography.label(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: SmartStayTypography.numeric(
              context,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: SmartStayTypography.meta(context, tabular: true),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusLegend(String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(text, style: SmartStayTypography.meta(context, tabular: true)),
      ],
    );
  }

  Widget _buildActionCard(
    BuildContext context, {
    required String title,
    required String desc,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final surfaceColor = SmartStayColors.surfaceOf(context);
    final borderColor = SmartStayColors.borderOf(context);
    final mutedColor = SmartStayColors.mutedInkOf(context);

    return Material(
      color: surfaceColor,
      borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Icon(icon, color: mutedColor, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SmartStayTypography.cardTitle(context),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 16, color: mutedColor),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                desc,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: SmartStayTypography.meta(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUrgentTaskRow({
    required String badge,
    required Color badgeColor,
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(SmartStaySpacing.radiusXs),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: badgeColor,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(title, style: SmartStayTypography.cardTitle(context)),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: SmartStayTypography.meta(context, tabular: true),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            minimumSize: const Size(0, 36),
          ),
          child: Text(actionLabel, style: const TextStyle(fontSize: 12.5)),
        ),
      ],
    );
  }
}
