import 'package:flutter/material.dart';
import '../../theme/smartstay_theme.dart';
import '../../widgets/smartstay_ui.dart';
import '../../providers/admin_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/invoice_provider.dart';
import '../../providers/ticket_provider.dart';
import '../../providers/community_provider.dart';
import '../../utils/provider_scope.dart';
import '../../utils/formatters.dart';
import '../invoice/invoice_detail_screen.dart';
import '../ticket/ticket_detail_screen.dart';
import '../ticket/create_ticket_screen.dart';
import '../ai_chat/ai_chat_screen.dart';
import '../resident_services/resident_services_screen.dart';

class HomeScreen extends StatelessWidget {
  final Function(int)? onNavigateTab;

  const HomeScreen({super.key, this.onNavigateTab});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final invoiceProv = context.watch<InvoiceProvider>();
    final ticketProv = context.watch<TicketProvider>();
    final commProv = context.watch<CommunityProvider>();
    final adminProv = context.read<AdminProvider>();

    final user = auth.user;
    final profile = user?.residentProfile;
    final hasRoom = auth.hasAssignedRoom;
    final roomCode = auth.assignedRoomCode;
    final buildingName = (profile?.buildingName.trim().isNotEmpty == true)
        ? profile!.buildingName.trim()
        : '';
    final contract = hasRoom ? auth.contract : null;
    final unpaidInvoice = hasRoom ? invoiceProv.currentUnpaidInvoice : null;
    final activeTicket = hasRoom ? ticketProv.activeTicket : null;

    final surfaceColor = SmartStayColors.surfaceOf(context);
    final borderColor = SmartStayColors.borderOf(context);
    final inkColor = SmartStayColors.inkOf(context);
    final mutedColor = SmartStayColors.mutedInkOf(context);
    final accentColor = SmartStayColors.accentOf(context);

    final roomSubtitle = hasRoom
        ? (buildingName.isNotEmpty
              ? 'Phòng $roomCode · $buildingName'
              : 'Phòng $roomCode')
        : 'Chưa có phòng lưu trú';

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      body: SafeArea(
        child: RefreshIndicator(
          color: accentColor,
          onRefresh: () async {
            await auth.refreshProfileFromServer();
            if (auth.hasAssignedRoom) {
              await invoiceProv.syncForUser(auth.user);
              await ticketProv.syncTicketsFromCloud();
            }
            commProv.syncAnnouncementsFromCloud(
              currentUserId: auth.user?.userId,
              isStaff: auth.isAdmin,
            );
            final synced = await adminProv.syncWithCloudSupabase(
              includeAdminEndpoints: auth.isAdmin,
              includeInvoices: auth.isAdmin || auth.hasAssignedRoom,
            );
            if (context.mounted) {
              final refreshedRoom = auth.assignedRoomCode;
              showSmartStayToast(
                context,
                synced
                    ? (refreshedRoom != null
                          ? 'Đã cập nhật dữ liệu phòng $refreshedRoom.'
                          : 'Đã cập nhật trạng thái tài khoản.')
                    : 'Đã làm mới dữ liệu cục bộ.',
                isSuccess: synced,
              );
            }
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Compact editorial greeting (no duplicate topbar / dark toggle / waving icon)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Xin chào, ${user?.fullName ?? "Cư dân"}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: SmartStayTypography.pageTitle(context),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                roomSubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: SmartStayTypography.label(context),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        _buildStatusPill(
                          context,
                          label: hasRoom ? 'Đang lưu trú' : 'Chưa gán phòng',
                          textColor: hasRoom
                              ? SmartStayColors.successOf(context)
                              : SmartStayColors.warningOf(context),
                          bgColor: hasRoom
                              ? SmartStayColors.successSoftOf(context)
                              : SmartStayColors.warningSoftOf(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Primary Focus Card: either Roomless Empty State OR Active Unpaid Invoice
                    // (Strictly flat surface, 1px hairline border, 3px left accent, max ONE solid Primary CTA)
                    if (!hasRoom) ...[
                      _buildAccentFlatCard(
                        context,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Bạn chưa có phòng lưu trú',
                                    style: SmartStayTypography.sectionTitle(
                                      context,
                                    ),
                                  ),
                                ),
                                _buildStatusPill(
                                  context,
                                  label: 'Chờ đăng ký',
                                  textColor: SmartStayColors.warningOf(context),
                                  bgColor: SmartStayColors.warningSoftOf(context),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: Text(
                                'Xem danh sách phòng trống, video thực tế và gửi yêu cầu thuê phòng. Hợp đồng, hóa đơn VietQR và các tiện ích phòng sẽ mở khóa ngay khi Ban quản lý duyệt.',
                                style: SmartStayTypography.body(
                                  context,
                                  color: SmartStayColors.secondaryInkOf(context),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => onNavigateTab?.call(7),
                                  icon: const Icon(
                                    Icons.travel_explore_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Khám Phá & Thuê Phòng'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => onNavigateTab?.call(6),
                                  icon: const Icon(
                                    Icons.person_outline_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Cập nhật hồ sơ'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                    ] else if (unpaidInvoice != null) ...[
                      _buildAccentFlatCard(
                        context,
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final isWide = box.maxWidth >= 560;
                            final isDark = SmartStayColors.isDark(context);
                            final isOverdue = unpaidInvoice.dueDate.isBefore(
                              DateTime.now(),
                            );
                            final badgeColor = isOverdue
                                ? SmartStayColors.dangerOf(context)
                                : SmartStayColors.warningOf(context);
                            final badgeBg = isOverdue
                                ? SmartStayColors.dangerSoftOf(context)
                                : SmartStayColors.warningSoftOf(context);

                            final infoBlock = Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? SmartStayColors.accent.withValues(
                                            alpha: 0.2,
                                          )
                                        : SmartStayColors.accentSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.receipt_long_rounded,
                                    color: SmartStayColors.accentOf(context),
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            'Hóa đơn tháng ${AppFormatters.monthYear(unpaidInvoice.billingMonth)}',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: SmartStayColors
                                                  .secondaryInkOf(context),
                                            ),
                                          ),
                                          _buildStatusPill(
                                            context,
                                            label: isOverdue
                                                ? 'Quá hạn'
                                                : 'Chờ thanh toán',
                                            textColor: badgeColor,
                                            bgColor: badgeBg,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        AppFormatters.currency(
                                          unpaidInvoice.remainingAmount,
                                        ),
                                        style: SmartStayTypography.kpi(
                                          context,
                                          compact: !isWide,
                                          color: SmartStayColors.inkOf(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Hạn thanh toán: ${AppFormatters.date(unpaidInvoice.dueDate)}',
                                        style: SmartStayTypography.meta(
                                          context,
                                          tabular: true,
                                          color: SmartStayColors.mutedInkOf(
                                            context,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );

                            final primaryAction = ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: SmartStayColors.accent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                elevation: 0,
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => InvoiceDetailScreen(
                                      invoiceId: unpaidInvoice.invoiceId,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.qr_code_2_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                              label: const Text(
                                'Thanh toán VietQR',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            );

                            if (isWide) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(child: infoBlock),
                                  const SizedBox(width: 20),
                                  primaryAction,
                                ],
                              );
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                infoBlock,
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  child: primaryAction,
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],

                    // 4 Flat KPI Tiles (Sentence case 13px labels, tabular-nums, zero emojis)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isCompactGrid = constraints.maxWidth < 600;
                        final crossAxisCount = constraints.maxWidth >= 720 ? 4 : 2;
                        return GridView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            mainAxisExtent: 112,
                          ),
                          children: [
                            _buildResidentKpiCard(
                              context,
                              title: isCompactGrid ? 'Hóa đơn' : 'Hóa đơn hiện tại',
                              statusLabel: !hasRoom
                                  ? 'Chưa có'
                                  : (unpaidInvoice != null
                                        ? 'Chờ đóng'
                                        : 'Đã xong'),
                              statusColor: !hasRoom
                                  ? mutedColor
                                  : (unpaidInvoice != null
                                        ? SmartStayColors.warningOf(context)
                                        : SmartStayColors.successOf(context)),
                              value: !hasRoom
                                  ? 'Chưa có'
                                  : (unpaidInvoice != null
                                        ? AppFormatters.currency(
                                            unpaidInvoice.remainingAmount,
                                          )
                                        : '0 đ'),
                              subtitle: !hasRoom
                                  ? 'Mở sau khi nhận phòng'
                                  : (unpaidInvoice != null
                                        ? 'Hạn: ${AppFormatters.date(unpaidInvoice.dueDate)}'
                                        : 'Không có công nợ'),
                              valueColor: !hasRoom
                                  ? mutedColor
                                  : (unpaidInvoice != null
                                        ? SmartStayColors.dangerOf(context)
                                        : inkColor),
                              onTap: () => onNavigateTab?.call(hasRoom ? 1 : 7),
                            ),
                            _buildResidentKpiCard(
                              context,
                              title: isCompactGrid ? 'Hợp đồng' : 'Hợp đồng thuê',
                              statusLabel: contract != null
                                  ? 'Hiệu lực'
                                  : 'Chưa có',
                              statusColor: contract != null
                                  ? SmartStayColors.successOf(context)
                                  : mutedColor,
                              value: contract?.contractCode ?? 'Chưa có',
                              subtitle: contract != null
                                  ? 'Hạn: ${AppFormatters.date(contract.endDate)}'
                                  : 'Chưa có hợp đồng',
                              valueColor: contract != null ? inkColor : mutedColor,
                              onTap: () => onNavigateTab?.call(6),
                            ),
                            if (hasRoom)
                              _buildResidentKpiCard(
                                context,
                                title: isCompactGrid ? 'Công tơ' : 'Chỉ số điện nước',
                                statusLabel: 'Tự kiểm tra',
                                statusColor: accentColor,
                                value: 'Ghi công tơ',
                                subtitle: 'Chụp đồng hồ & dự toán',
                                valueColor: inkColor,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => ResidentServicesScreen(
                                      initialTab: 1,
                                      onNavigateTab: onNavigateTab,
                                    ),
                                  ),
                                ),
                              )
                            else
                              _buildResidentKpiCard(
                                context,
                                title: isCompactGrid ? 'Phòng trống' : 'Phòng đang mở thuê',
                                statusLabel: 'Sẵn sàng',
                                statusColor: accentColor,
                                value: 'Xem danh sách',
                                subtitle: 'Ảnh thực tế & Video tour',
                                valueColor: accentColor,
                                onTap: () => onNavigateTab?.call(7),
                              ),
                            _buildResidentKpiCard(
                              context,
                              title: isCompactGrid ? 'Sự cố' : 'Sự cố phòng',
                              statusLabel: !hasRoom
                                  ? 'Chưa mở'
                                  : (activeTicket != null
                                        ? 'Đang xử lý'
                                        : 'Ổn định'),
                              statusColor: !hasRoom
                                  ? mutedColor
                                  : (activeTicket != null
                                        ? SmartStayColors.warningOf(context)
                                        : SmartStayColors.successOf(context)),
                              value: !hasRoom
                                  ? 'Chưa có'
                                  : (activeTicket != null
                                        ? activeTicket.title
                                        : 'Không có'),
                              subtitle: !hasRoom
                                  ? 'Mở sau khi có phòng'
                                  : (activeTicket?.technicianName != null
                                        ? 'KTV ${activeTicket!.technicianName}'
                                        : 'Báo hỏng thiết bị'),
                              valueColor: !hasRoom ? mutedColor : inkColor,
                              onTap: () => onNavigateTab?.call(hasRoom ? 4 : 7),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 24),

                    // Active Ticket Progress (only when resident has an active ticket)
                    if (activeTicket != null) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Tiến độ xử lý sự cố',
                              style: SmartStayTypography.sectionTitle(context),
                            ),
                          ),
                          TextButton(
                            onPressed: () => onNavigateTab?.call(4),
                            child: const Text('Xem tất cả'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(
                          SmartStaySpacing.radiusMd,
                        ),
                        child: InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    TicketDetailScreen(ticket: activeTicket),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(
                            SmartStaySpacing.radiusMd,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                SmartStaySpacing.radiusMd,
                              ),
                              border: Border.all(color: borderColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _buildStatusPill(
                                      context,
                                      label: activeTicket.priority,
                                      textColor: AppFormatters.priorityColor(
                                        activeTicket.priority,
                                      ),
                                      bgColor: AppFormatters.priorityColor(
                                        activeTicket.priority,
                                      ).withValues(alpha: 0.12),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        activeTicket.ticketCode,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: SmartStayTypography.meta(
                                          context,
                                          tabular: true,
                                        ),
                                      ),
                                    ),
                                    _buildStatusPill(
                                      context,
                                      label: activeTicket.status,
                                      textColor:
                                          AppFormatters.ticketStatusColor(
                                            activeTicket.status,
                                          ),
                                      bgColor: AppFormatters.ticketStatusColor(
                                        activeTicket.status,
                                      ).withValues(alpha: 0.12),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  activeTicket.title,
                                  style: SmartStayTypography.cardTitle(context),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    _buildStepIndicator(
                                      context,
                                      step: 1,
                                      title: 'Chờ xử lý',
                                      isPassed: activeTicket.statusStep >= 0,
                                      isActive: activeTicket.statusStep == 0,
                                    ),
                                    _buildStepConnector(
                                      context,
                                      isPassed: activeTicket.statusStep >= 1,
                                    ),
                                    _buildStepIndicator(
                                      context,
                                      step: 2,
                                      title: 'Đang sửa',
                                      isPassed: activeTicket.statusStep >= 1,
                                      isActive: activeTicket.statusStep == 1,
                                    ),
                                    _buildStepConnector(
                                      context,
                                      isPassed: activeTicket.statusStep >= 2,
                                    ),
                                    _buildStepIndicator(
                                      context,
                                      step: 3,
                                      title: 'Hoàn thành',
                                      isPassed: activeTicket.statusStep >= 2,
                                      isActive: activeTicket.statusStep == 2,
                                    ),
                                  ],
                                ),
                                if (activeTicket.technicianName != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    'Kỹ thuật phụ trách: ${activeTicket.technicianName}',
                                    style: SmartStayTypography.meta(context),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // Two-column responsive split on wide screens, stacked on mobile:
                    // Left: Tiện ích phòng (single flat list card with hairline dividers)
                    // Right: Bảng tin tòa nhà (single flat list card with hairline dividers)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final utilitiesSection = _buildUtilitiesSection(
                          context,
                          hasRoom: hasRoom,
                          surfaceColor: surfaceColor,
                          borderColor: borderColor,
                        );
                        final announcementsSection = _buildAnnouncementsSection(
                          context,
                          commProv: commProv,
                          surfaceColor: surfaceColor,
                          borderColor: borderColor,
                        );

                        if (constraints.maxWidth >= 820) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 6, child: utilitiesSection),
                              const SizedBox(width: 20),
                              Expanded(flex: 5, child: announcementsSection),
                            ],
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            utilitiesSection,
                            const SizedBox(height: 24),
                            announcementsSection,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 24),

                    // Contact & Emergency Support (single flat card, hairline vertical/horizontal divider — zero nested colored cards)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: BorderRadius.circular(
                          SmartStaySpacing.radiusMd,
                        ),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Liên hệ Ban quản lý & Khẩn cấp',
                            style: SmartStayTypography.cardTitle(context),
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (context, box) {
                              final item1 = _buildContactItem(
                                context,
                                icon: Icons.phone_outlined,
                                label: 'Ban quản lý tòa nhà',
                                phone: '1900 8899 (Nhánh 1)',
                              );
                              final item2 = _buildContactItem(
                                context,
                                icon: Icons.shield_outlined,
                                label: 'Bảo vệ & Kỹ thuật 24/7',
                                phone: '0909 999 888',
                                isUrgent: true,
                              );
                              if (box.maxWidth >= 460) {
                                return IntrinsicHeight(
                                  child: Row(
                                    children: [
                                      Expanded(child: item1),
                                      VerticalDivider(
                                        width: 24,
                                        thickness: 1,
                                        color: borderColor,
                                      ),
                                      Expanded(child: item2),
                                    ],
                                  ),
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  item1,
                                  Divider(height: 20, color: borderColor),
                                  item2,
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 64),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccentFlatCard(BuildContext context, {required Widget child}) {
    final surfaceColor = SmartStayColors.surfaceOf(context);
    final borderColor = SmartStayColors.borderOf(context);
    final accentColor = SmartStayColors.accentOf(context);

    // Không dùng IntrinsicHeight vì bên trong có thể chứa LayoutBuilder (gây sập layout trên Flutter Web).
    return ClipRRect(
      borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
          border: Border.all(color: borderColor),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(21, 18, 18, 18),
              child: child,
            ),
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              width: 3.5,
              child: DecoratedBox(
                decoration: BoxDecoration(color: accentColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill(
    BuildContext context, {
    required String label,
    required Color textColor,
    required Color bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(SmartStaySpacing.radiusXs),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textColor,
        ),
      ),
    );
  }

  Widget _buildUtilitiesSection(
    BuildContext context, {
    required bool hasRoom,
    required Color surfaceColor,
    required Color borderColor,
  }) {
    final rows = <Widget>[
      if (hasRoom) ...[
        _buildUtilityRow(
          context,
          icon: Icons.handyman_outlined,
          title: 'Báo hỏng thiết bị & sự cố',
          subtitle: 'Gửi phiếu sửa chữa kèm ảnh trực tiếp cho kỹ thuật viên',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CreateTicketScreen()),
          ),
        ),
        _buildUtilityRow(
          context,
          icon: Icons.pie_chart_outline_rounded,
          title: 'Chia tiền phòng ở ghép',
          subtitle: 'Tính tiền phòng, điện nước theo người và tạo mã VietQR riêng',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ResidentServicesScreen(
                initialTab: 0,
                onNavigateTab: onNavigateTab,
              ),
            ),
          ),
        ),
        _buildUtilityRow(
          context,
          icon: Icons.speed_outlined,
          title: 'Ghi chỉ số điện nước cá nhân',
          subtitle: 'Đọc số công tơ từ ảnh chụp và ước tính tiền điện nước bậc thang',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ResidentServicesScreen(
                initialTab: 1,
                onNavigateTab: onNavigateTab,
              ),
            ),
          ),
        ),
      ] else ...[
        _buildUtilityRow(
          context,
          icon: Icons.travel_explore_outlined,
          title: 'Xem phòng trống & Video tour',
          subtitle: 'Khám phá phòng đang mở cho thuê và gửi yêu cầu đặt phòng',
          onTap: () => onNavigateTab?.call(7),
        ),
        _buildUtilityRow(
          context,
          icon: Icons.person_outline_rounded,
          title: 'Hồ sơ & Hợp đồng',
          subtitle: 'Cập nhật CCCD, địa chỉ và thông tin liên hệ khẩn cấp',
          onTap: () => onNavigateTab?.call(6),
        ),
      ],
      _buildUtilityRow(
        context,
        icon: Icons.chat_bubble_outline_rounded,
        title: 'Trợ lý SmartStay',
        subtitle: 'Tra cứu biểu giá điện nước, công nợ, nội quy và hỗ trợ sự cố',
        onTap: () {
          if (onNavigateTab != null) {
            onNavigateTab!.call(3);
          } else {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AiChatScreen()),
            );
          }
        },
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tiện ích phòng', style: SmartStayTypography.sectionTitle(context)),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
            border: Border.all(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: borderColor),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUtilityRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final mutedColor = SmartStayColors.mutedInkOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: mutedColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: SmartStayTypography.cardTitle(context)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: SmartStayTypography.meta(context),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 18, color: mutedColor),
          ],
        ),
      ),
    );
  }

  Widget _buildAnnouncementsSection(
    BuildContext context, {
    required CommunityProvider commProv,
    required Color surfaceColor,
    required Color borderColor,
  }) {
    final auth = context.read<AuthProvider>();
    final items = commProv
        .announcementsForUser(
          currentUserId: auth.user?.userId,
          isStaff: auth.isAdmin,
        )
        .take(3)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Bảng tin tòa nhà',
                overflow: TextOverflow.ellipsis,
                style: SmartStayTypography.sectionTitle(context),
              ),
            ),
            TextButton(
              onPressed: () => onNavigateTab?.call(5),
              child: const Text('Xem thêm'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
            border: Border.all(color: borderColor),
          ),
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Chưa có thông báo mới từ Ban quản lý.',
                    style: SmartStayTypography.label(context),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Divider(height: 1, thickness: 1, color: borderColor),
                      InkWell(
                        onTap: () => onNavigateTab?.call(5),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      items[i].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: SmartStayTypography.cardTitle(
                                        context,
                                      ),
                                    ),
                                  ),
                                  if (items[i].isImportant) ...[
                                    const SizedBox(width: 8),
                                    _buildStatusPill(
                                      context,
                                      label: 'Quan trọng',
                                      textColor: SmartStayColors.dangerOf(context),
                                      bgColor: SmartStayColors.dangerSoftOf(context),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                items[i].content,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: SmartStayTypography.meta(
                                  context,
                                  color: SmartStayColors.secondaryInkOf(context),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                AppFormatters.dateTime(items[i].createdAt),
                                style: SmartStayTypography.meta(
                                  context,
                                  tabular: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildContactItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String phone,
    bool isUrgent = false,
  }) {
    final mutedColor = SmartStayColors.mutedInkOf(context);
    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: isUrgent ? SmartStayColors.dangerOf(context) : mutedColor,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: SmartStayTypography.meta(context)),
              const SizedBox(height: 2),
              Text(
                phone,
                style: SmartStayTypography.numeric(
                  context,
                  fontSize: 14,
                  color: isUrgent
                      ? SmartStayColors.dangerOf(context)
                      : SmartStayColors.inkOf(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResidentKpiCard(
    BuildContext context, {
    required String title,
    required String statusLabel,
    required Color statusColor,
    required String value,
    required String subtitle,
    required Color valueColor,
    required VoidCallback onTap,
  }) {
    final surfaceColor = SmartStayColors.surfaceOf(context);
    final borderColor = SmartStayColors.borderOf(context);

    return Material(
      color: surfaceColor,
      borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SmartStayTypography.label(context),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SmartStayTypography.numeric(
                  context,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SmartStayTypography.meta(context, tabular: true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepIndicator(
    BuildContext context, {
    required int step,
    required String title,
    required bool isPassed,
    required bool isActive,
  }) {
    final accentColor = SmartStayColors.accentOf(context);
    final color = isActive
        ? accentColor
        : (isPassed ? SmartStayColors.success : SmartStayColors.borderStrong);

    return Expanded(
      child: Column(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: color,
            child: isPassed && !isActive
                ? const Icon(Icons.check, size: 14, color: Colors.white)
                : Text(
                    step.toString(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
              color: isActive ? accentColor : SmartStayColors.mutedInkOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepConnector(BuildContext context, {required bool isPassed}) {
    return Container(
      width: 24,
      height: 1.5,
      color: isPassed
          ? SmartStayColors.success
          : SmartStayColors.borderOf(context),
    );
  }
}
