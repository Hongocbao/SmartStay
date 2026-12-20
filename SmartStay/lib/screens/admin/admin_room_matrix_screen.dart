import 'package:flutter/material.dart';
import '../../theme/smartstay_theme.dart';
import '../../widgets/smartstay_ui.dart';
import '../../widgets/call_center_modal.dart';
import '../../utils/provider_scope.dart';
import '../../providers/admin_provider.dart';
import '../../providers/room_discovery_provider.dart';
import '../../providers/ticket_provider.dart';
import '../../models/admin_models.dart';
import '../../utils/formatters.dart';
import 'admin_finance_screen.dart';
import 'admin_kanban_screen.dart';
import 'widgets/admin_booking_approval_tab.dart';
import 'widgets/admin_room_media_editor_dialog.dart';

class AdminRoomMatrixScreen extends StatefulWidget {
  final bool readOnly;

  const AdminRoomMatrixScreen({super.key, this.readOnly = false});

  @override
  State<AdminRoomMatrixScreen> createState() => _AdminRoomMatrixScreenState();
}

class _AdminRoomMatrixScreenState extends State<AdminRoomMatrixScreen> {
  int _selectedFloor = 0; // 0 = Tất cả
  String _selectedStatus = 'Tất cả';

  String _resolveEffectiveRoomState(RoomItemModel room, AdminProvider admin) {
    if (room.status == 'Bảo trì' || room.status == 'Đang sửa chữa') {
      return 'Đang sửa chữa';
    }
    final hasOverdue = admin.allInvoices.any(
      (inv) =>
          inv.roomCode.toUpperCase() == room.roomCode.toUpperCase() &&
          !inv.isFullyPaid &&
          inv.dueDate.isBefore(DateTime.now()),
    );
    if (hasOverdue) return 'Quá hạn thanh toán';
    final expiringSoon = admin.contracts.any(
      (c) =>
          c.roomCode.toUpperCase() == room.roomCode.toUpperCase() &&
          c.endDate.difference(DateTime.now()).inDays <= 30 &&
          c.endDate.isAfter(DateTime.now().subtract(const Duration(days: 1))),
    );
    if (expiringSoon) return 'Sắp hết hạn HĐ';
    return room.status;
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final discovery = context.watch<RoomDiscoveryProvider>();
    final allRooms = admin.rooms;
    final pendingBookings = discovery.pendingRegistrationsCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? SmartStayColors.surfaceDark
        : SmartStayColors.surfaceLight;
    final borderColor = isDark
        ? SmartStayColors.borderDark
        : SmartStayColors.borderLight;

    final filteredRooms = allRooms.where((room) {
      final matchFloor = _selectedFloor == 0 || room.floor == _selectedFloor;
      final effState = _resolveEffectiveRoomState(room, admin);
      final matchStatus =
          _selectedStatus == 'Tất cả' ||
          effState == _selectedStatus ||
          room.status == _selectedStatus;
      return matchFloor && matchStatus;
    }).toList();

    final roomGridContent = Column(
      children: [
        // Floor Filter Bar
        Container(
          color: surfaceColor,
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFloorChip('Tất cả tầng', 0),
                const SizedBox(width: 8),
                _buildFloorChip('Tầng 1 (Studio)', 1),
                const SizedBox(width: 8),
                _buildFloorChip('Tầng 2 (Co-Living)', 2),
                const SizedBox(width: 8),
                _buildFloorChip('Tầng 3 (Co-Living)', 3),
                const SizedBox(width: 8),
                _buildFloorChip('Tầng 4 (Ban công)', 4),
                const SizedBox(width: 8),
                _buildFloorChip('Tầng 5 (Penthouse)', 5),
              ],
            ),
          ),
        ),

        // Status Filter Bar (5 trạng thái trực quan)
        Container(
          color: surfaceColor,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildStatusChip('Tất cả', null),
                const SizedBox(width: 8),
                _buildStatusChip('Trống', const Color(0xFF10B981)),
                const SizedBox(width: 8),
                _buildStatusChip('Đang ở', const Color(0xFF2563EB)),
                if (!widget.readOnly) ...[
                  const SizedBox(width: 8),
                  _buildStatusChip(
                    'Sắp hết hạn HĐ',
                    const Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusChip(
                    'Quá hạn thanh toán',
                    const Color(0xFF9333EA),
                  ),
                ],
                const SizedBox(width: 8),
                _buildStatusChip(
                  'Đang sửa chữa',
                  const Color(0xFFEF4444),
                ),
              ],
            ),
          ),
        ),

        Divider(height: 1, color: borderColor),

        // Rooms Grid
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              final ok = await admin.syncWithCloudSupabase(
                includeAdminEndpoints: !widget.readOnly,
                includeInvoices: !widget.readOnly,
              );
              if (!context.mounted) return;
              showSmartStayToast(
                context,
                ok
                    ? 'Đã cập nhật bản đồ phòng!'
                    : 'Không kết nối được Cloud.',
                isSuccess: ok,
              );
            },
            child: filteredRooms.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SmartStayEmptyState(
                        icon: Icons.apartment_rounded,
                        title: 'Không có phòng phù hợp',
                        subtitle:
                            'Thử chọn tầng khác hoặc đặt lại bộ lọc trạng thái phòng.',
                        actionLabel: 'Hiện tất cả',
                        onAction: () => setState(() {
                          _selectedFloor = 0;
                          _selectedStatus = 'Tất cả';
                        }),
                      ),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final crossAxisCount = width >= 1050
                          ? 5
                          : (width >= 740 ? 4 : (width >= 520 ? 3 : 2));
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: crossAxisCount,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              mainAxisExtent: 158,
                            ),
                        itemCount: filteredRooms.length,
                        itemBuilder: (context, index) {
                          final room = filteredRooms[index];
                          return _buildRoomCard(room, admin);
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );

    if (widget.readOnly) {
      return Scaffold(
        appBar: AppBar(
          title: const Text(
            'Thiết Bị & Trạng Thái Phòng (Chỉ xem)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          actions: [
            IconButton(
              tooltip: 'Đồng bộ trạng thái phòng',
              icon: Icon(
                Icons.sync_rounded,
                color: SmartStayColors.primary,
              ),
              onPressed: () async {
                final ok = await admin.syncWithCloudSupabase(
                  includeAdminEndpoints: false,
                  includeInvoices: false,
                );
                if (!context.mounted) return;
                showSmartStayToast(
                  context,
                  ok ? 'Đã đồng bộ trạng thái thiết bị phòng!' : 'Đang dùng dữ liệu cục bộ.',
                  isSuccess: ok,
                );
              },
            ),
          ],
        ),
        body: roomGridContent,
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Quản Lý Phòng, Media & Đăng Ký',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          actions: [
            IconButton(
              tooltip: 'Đồng bộ sơ đồ & đăng ký từ Cloud',
              icon: Icon(
                Icons.sync_rounded,
                color: SmartStayColors.primary,
              ),
              onPressed: () async {
                final results = await Future.wait([
                  admin.syncWithCloudSupabase(),
                  discovery.syncAll(silent: false, emitToasts: false),
                ]);
                final ok = results[0] || results[1];
                if (!context.mounted) return;
                showSmartStayToast(
                  context,
                  ok
                      ? 'Đã đồng bộ phòng, Media & phiếu đăng ký Real-time!'
                      : 'Đang dùng dữ liệu cục bộ.',
                  isSuccess: ok,
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ElevatedButton.icon(
                icon: const Icon(
                  Icons.add_home_work_rounded,
                  size: 16,
                  color: Colors.white,
                ),
                label: const Text(
                  'Thêm phòng',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: SmartStayColors.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _showAddRoomDialog(context, admin),
              ),
            ),
          ],
          bottom: TabBar(
            indicatorColor: SmartStayColors.primary,
            labelColor: SmartStayColors.primary,
            unselectedLabelColor: isDark
                ? SmartStayColors.textSecondaryDark
                : SmartStayColors.textSecondaryLight,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            tabs: [
              const Tab(
                icon: Icon(Icons.apartment_rounded, size: 18),
                text: 'Sơ đồ phòng & Media Tour',
              ),
              Tab(
                icon: Badge(
                  isLabelVisible: pendingBookings > 0,
                  label: Text('$pendingBookings'),
                  backgroundColor: SmartStayColors.danger,
                  child: const Icon(
                    Icons.assignment_turned_in_rounded,
                    size: 18,
                  ),
                ),
                text: 'Duyệt đăng ký phòng',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            roomGridContent,

            // TAB 2: Duyệt yêu cầu đăng ký phòng (PhieuDangKyPhong)
            const AdminBookingApprovalTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildFloorChip(String title, int floor) {
    final isSelected = _selectedFloor == floor;
    final isDark = SmartStayColors.isDark(context);
    return ChoiceChip(
      label: Text(title),
      selected: isSelected,
      selectedColor: isDark
          ? const Color(0xFF6366F1).withValues(alpha: 0.25)
          : SmartStayColors.accent,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
        color: isSelected
            ? (isDark ? const Color(0xFFE0E7FF) : Colors.white)
            : SmartStayColors.secondaryInkOf(context),
      ),
      backgroundColor: isDark
          ? SmartStayColors.surfaceDark
          : SmartStayColors.surfaceSubtleOf(context),
      side: BorderSide(
        color: isSelected
            ? (isDark
                  ? const Color(0xFF818CF8).withValues(alpha: 0.6)
                  : SmartStayColors.accent)
            : SmartStayColors.borderOf(context),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (val) {
        setState(() {
          _selectedFloor = floor;
        });
      },
    );
  }

  Widget _buildStatusChip(String title, Color? color) {
    final isSelected = _selectedStatus == title;
    final isDark = SmartStayColors.isDark(context);
    return ChoiceChip(
      avatar: color != null
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            )
          : null,
      label: Text(title),
      selected: isSelected,
      selectedColor: isDark
          ? const Color(0xFF6366F1).withValues(alpha: 0.25)
          : SmartStayColors.accent,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
        color: isSelected
            ? (isDark ? const Color(0xFFE0E7FF) : Colors.white)
            : SmartStayColors.secondaryInkOf(context),
      ),
      backgroundColor: isDark
          ? SmartStayColors.surfaceDark
          : SmartStayColors.surfaceSubtleOf(context),
      side: BorderSide(
        color: isSelected
            ? (isDark
                  ? const Color(0xFF818CF8).withValues(alpha: 0.6)
                  : SmartStayColors.accent)
            : SmartStayColors.borderOf(context),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (val) {
        setState(() {
          _selectedStatus = title;
        });
      },
    );
  }

  Widget _buildRoomCard(RoomItemModel room, AdminProvider admin) {
    final isDark = SmartStayColors.isDark(context);
    final effectiveState = _resolveEffectiveRoomState(room, admin);
    Color statusColor;
    Color statusBgColor;
    switch (effectiveState) {
      case 'Đang ở':
        statusColor = isDark ? const Color(0xFFC7D2FE) : const Color(0xFF1D4ED8);
        statusBgColor = isDark
            ? const Color(0xFF6366F1).withValues(alpha: 0.24)
            : const Color(0xFFDBEAFE);
        break;
      case 'Trống':
        statusColor = isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D);
        statusBgColor = isDark
            ? const Color(0xFF22C55E).withValues(alpha: 0.20)
            : const Color(0xFFDCFCE7);
        break;
      case 'Sắp hết hạn HĐ':
      case 'Đã đặt':
        statusColor = isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309);
        statusBgColor = isDark
            ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
            : const Color(0xFFFEF3C7);
        break;
      case 'Quá hạn thanh toán':
        statusColor = isDark ? const Color(0xFFE9D5FF) : const Color(0xFF7E22CE);
        statusBgColor = isDark
            ? const Color(0xFFA855F7).withValues(alpha: 0.24)
            : const Color(0xFFF3E8FF);
        break;
      default:
        statusColor = isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C);
        statusBgColor = isDark
            ? const Color(0xFFF43F5E).withValues(alpha: 0.22)
            : const Color(0xFFFFE4E6);
    }

    return Material(
      color: isDark
          ? SmartStayColors.surfaceDark
          : SmartStayColors.surfaceLight,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => widget.readOnly
            ? _showReadOnlyTechRoomSheet(context, room)
            : _showRoomDetailsModal(context, room, admin),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: effectiveState != 'Trống'
                  ? statusColor.withValues(alpha: 0.45)
                  : (isDark
                        ? SmartStayColors.borderDark
                        : SmartStayColors.borderLight),
              width: effectiveState != 'Trống' ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      room.roomCode,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: isDark
                            ? SmartStayColors.textPrimaryDark
                            : SmartStayColors.textPrimaryLight,
                      ),
                    ),
                  ),
                  if (!widget.readOnly)
                    PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    tooltip: 'Thao tác nhanh 1 chạm',
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 18,
                      color: isDark
                          ? SmartStayColors.textSecondaryDark
                          : SmartStayColors.textSecondaryLight,
                    ),
                    onSelected: (action) {
                      if (action == 'detail') {
                        _showRoomDetailsModal(context, room, admin);
                      } else if (action == 'media') {
                        showAdminRoomMediaEditorDialog(context, room: room);
                      } else if (action == 'call') {
                        _callResidentForRoom(context, room);
                      } else {
                        admin.updateRoomStatus(room.roomId, action);
                        showSmartStayToast(
                          context,
                          'Đã chuyển ${room.roomCode} sang "$action"',
                          isSuccess: true,
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'media',
                        child: Text('Sửa giá, Ảnh & Video Tour'),
                      ),
                      PopupMenuItem(
                        value: 'detail',
                        child: Text('Xem chi tiết phòng'),
                      ),
                      PopupMenuItem(
                        value: 'Đang ở',
                        child: Text('Đặt: Đang ở'),
                      ),
                      PopupMenuItem(
                        value: 'Trống',
                        child: Text('Đặt: Phòng trống'),
                      ),
                      PopupMenuItem(
                        value: 'Bảo trì',
                        child: Text('Đặt: Đang sửa chữa'),
                      ),
                      PopupMenuItem(
                        value: 'call',
                        child: Text('Gọi Video cư dân'),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark
                      ? statusColor.withValues(alpha: 0.2)
                      : statusBgColor,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  effectiveState,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                room.roomType,
                style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Divider(height: 10, color: SmartStayColors.dividerOf(context)),
              if (room.status == 'Đang ở' && room.residentName != null) ...[
                Row(
                  children: [
                    Icon(
                      Icons.person_rounded,
                      size: 14,
                      color: SmartStayColors.accentOf(context),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        room.residentName!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: SmartStayColors.inkOf(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (!widget.readOnly)
                  Text(
                    '${Formatters.formatCurrency(room.rentPrice)}/tháng',
                    style: TextStyle(
                      fontSize: 10,
                      color: SmartStayColors.mutedInkOf(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  Text(
                    'Tầng ${room.floor} · ${room.area.toStringAsFixed(0)} m²',
                    style: TextStyle(
                      fontSize: 10,
                      color: SmartStayColors.mutedInkOf(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ] else if (room.status == 'Trống') ...[
                const Text(
                  'Sẵn sàng đón khách mới',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF10B981),
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (!widget.readOnly)
                  Text(
                    'Giá: ${Formatters.formatCurrency(room.rentPrice)}',
                    style: TextStyle(
                      fontSize: 10,
                      color: SmartStayColors.mutedInkOf(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  Text(
                    'Tầng ${room.floor} · ${room.area.toStringAsFixed(0)} m²',
                    style: TextStyle(
                      fontSize: 10,
                      color: SmartStayColors.mutedInkOf(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ] else if (room.status == 'Đã đặt') ...[
                Text(
                  'Đã cọc: ${room.residentName ?? "Khách hẹn"}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFFF59E0B),
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  Formatters.formatCurrency(room.depositAmount),
                  style: TextStyle(
                    fontSize: 10,
                    color: SmartStayColors.mutedInkOf(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ] else ...[
                Text(
                  'Đang xử lý kỹ thuật',
                  style: TextStyle(
                    fontSize: 11,
                    color: SmartStayColors.dangerOf(context),
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Bảo trì định kỳ',
                  style: TextStyle(fontSize: 10, color: SmartStayColors.mutedInkOf(context)),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.bolt_rounded,
                        size: 12,
                        color: Color(0xFFF59E0B),
                      ),
                      Text(
                        '${room.lastElectricIndex}',
                        style: TextStyle(
                          fontSize: 10,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.water_drop_rounded,
                        size: 12,
                        color: SmartStayColors.infoOf(context),
                      ),
                      Text(
                        '${room.lastWaterIndex}',
                        style: TextStyle(
                          fontSize: 10,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(
                        room.smartLockBattery > 20
                            ? Icons.battery_charging_full_rounded
                            : Icons.battery_alert_rounded,
                        size: 13,
                        color: room.smartLockBattery > 20
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444),
                      ),
                      Text(
                        '${room.smartLockBattery}%',
                        style: TextStyle(
                          fontSize: 9,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _callResidentForRoom(
    BuildContext context,
    RoomItemModel room,
  ) async {
    final tickets = context.read<TicketProvider>();
    await tickets.syncTicketsFromCloud();
    if (!context.mounted) return;
    final activeIncidents = tickets.tickets
        .where(
          (ticket) =>
              ticket.roomCode.toLowerCase() == room.roomCode.toLowerCase() &&
              (ticket.status == 'Chờ xử lý' || ticket.status == 'Đang sửa'),
        )
        .toList();
    if (activeIncidents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Phòng ${room.roomCode} chưa có sự cố đang mở. Hãy tạo phiếu sự cố trước khi gọi.',
          ),
        ),
      );
      return;
    }
    final activeIncident = activeIncidents.first;
    showSmartStayCallModal(
      context,
      incidentId: activeIncident.ticketId,
      initialTargetRole: 'CuDan',
      initialTargetName:
          '${room.residentName ?? 'Cư dân'} (${room.roomCode}) · ${activeIncident.ticketCode}',
      initialVideo: true,
    );
  }

  void _showRoomDetailsModal(
    BuildContext context,
    RoomItemModel room,
    AdminProvider admin,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: SmartStayColors.surfaceOf(context),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Phòng ${room.roomCode} - ${room.roomType}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                      Text(
                        '${room.buildingName} • Tầng ${room.floor} • ${room.area}m²',
                        style: TextStyle(
                          fontSize: 12,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: SmartStayColors.infoSoftOf(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      room.status,
                      style: TextStyle(
                        color: SmartStayColors.accentOf(context),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),

              if (room.status == 'Đang ở') ...[
                _buildInfoRow('Cư dân thuê:', room.residentName ?? 'N/A'),
                _buildInfoRow('Số điện thoại:', room.residentPhone ?? 'N/A'),
                _buildInfoRow('Mã hợp đồng:', room.contractCode ?? 'N/A'),
                _buildInfoRow(
                  'Tiền cọc giữ chỗ:',
                  Formatters.formatCurrency(room.depositAmount),
                ),
                _buildInfoRow(
                  'Chỉ số điện kỳ gần nhất:',
                  '${room.lastElectricIndex} kWh',
                ),
                _buildInfoRow(
                  'Chỉ số nước kỳ gần nhất:',
                  '${room.lastWaterIndex} m³',
                ),
                _buildInfoRow(
                  'Pin khóa cửa thông minh:',
                  '${room.smartLockBattery}% (Đang kết nối WiFi 2.4GHz)',
                ),
              ] else if (room.status == 'Trống') ...[
                _buildInfoRow(
                  'Trạng thái:',
                  'Phòng trống, đã vệ sinh và kiểm tra trang thiết bị đầy đủ.',
                ),
                _buildInfoRow(
                  'Đơn giá niêm yết:',
                  '${Formatters.formatCurrency(room.rentPrice)} / tháng',
                ),
                _buildInfoRow('Sức chứa tối đa:', '${room.capacity} người'),
                _buildInfoRow(
                  'Chỉ số điện chốt giao:',
                  '${room.lastElectricIndex} kWh',
                ),
                _buildInfoRow(
                  'Chỉ số nước chốt giao:',
                  '${room.lastWaterIndex} m³',
                ),
              ],

              const SizedBox(height: 16),

              // Nút Quản lý Ảnh, Video Tour & Đăng tin cho thuê (Real-time Supabase)
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  icon: const Icon(
                    Icons.photo_camera_front_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                  label: const Text(
                    'Quản lý Giá, Ảnh & Video Tour (Supabase)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SmartStayColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    showAdminRoomMediaEditorDialog(context, room: room);
                  },
                ),
              ),
              const SizedBox(height: 10),

              // Action Buttons
              if (room.status == 'Trống') ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    icon: const Icon(
                      Icons.person_add_alt_1_rounded,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Làm Thủ Tục Nhận Phòng (Check-in)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showCheckInDialog(context, room, admin);
                    },
                  ),
                ),
              ] else if (room.status == 'Đang ở') ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(
                          Icons.electric_meter_rounded,
                          size: 16,
                        ),
                        label: const Text(
                          'Ghi Điện Nước',
                          style: TextStyle(fontSize: 12),
                        ),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showRecordMeterDialog(context, room, admin);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          Icons.lock_open_rounded,
                          size: 16,
                          color: SmartStayColors.infoOf(context),
                        ),
                        label: Text(
                          'Mở Khóa',
                          style: TextStyle(
                            fontSize: 12,
                            color: SmartStayColors.infoOf(context),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          admin.remoteUnlockRoom(room.roomCode);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Đã gửi lệnh mở khóa từ xa cho phòng ${room.roomCode}',
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(
                          Icons.logout_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'Trả Phòng',
                          style: TextStyle(fontSize: 12, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEF4444),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmCheckOutDialog(context, room, admin);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          Icons.receipt_long_rounded,
                          size: 15,
                          color: SmartStayColors.successOf(context),
                        ),
                        label: Text(
                          'Lập Hóa Đơn',
                          style: TextStyle(
                            fontSize: 12,
                            color: SmartStayColors.successOf(context),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const AdminFinanceScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: Icon(
                          Icons.build_circle_outlined,
                          size: 15,
                          color: SmartStayColors.warningOf(context),
                        ),
                        label: Text(
                          'Báo Sự Cố',
                          style: TextStyle(
                            fontSize: 12,
                            color: SmartStayColors.warningOf(context),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const AdminKanbanScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 12),
              // Đổi trạng thái trực tiếp
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Chuyển trạng thái nhanh:',
                    style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                  ),
                  DropdownButton<String>(
                    value: room.status,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(
                        value: 'Trống',
                        child: Text('Trống', style: TextStyle(fontSize: 12)),
                      ),
                      DropdownMenuItem(
                        value: 'Đang ở',
                        child: Text('Đang ở', style: TextStyle(fontSize: 12)),
                      ),
                      DropdownMenuItem(
                        value: 'Đã đặt',
                        child: Text('Đã đặt', style: TextStyle(fontSize: 12)),
                      ),
                      DropdownMenuItem(
                        value: 'Bảo trì',
                        child: Text('Bảo trì', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        admin.updateRoomStatus(room.roomId, val);
                        Navigator.pop(ctx);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: SmartStayColors.inkOf(context),
            ),
          ),
        ],
      ),
    );
  }

  void _showCheckInDialog(
    BuildContext context,
    RoomItemModel room,
    AdminProvider admin,
  ) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final depositCtrl = TextEditingController(
      text: (room.rentPrice * 2).toInt().toString(),
    );

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Thủ Tục Nhận Phòng ${room.roomCode}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Họ và tên cư dân',
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Số điện thoại',
                    prefixIcon: Icon(Icons.phone),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: depositCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tiền cọc (VNĐ)',
                    prefixIcon: Icon(Icons.attach_money),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
              ),
              onPressed: () {
                if (nameCtrl.text.isNotEmpty && phoneCtrl.text.isNotEmpty) {
                  final dep =
                      double.tryParse(depositCtrl.text) ?? (room.rentPrice * 2);
                  admin.checkInResident(
                    roomId: room.roomId,
                    residentName: nameCtrl.text,
                    residentPhone: phoneCtrl.text,
                    depositAmount: dep,
                  );
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Đã nhận phòng thành công cho cư dân ${nameCtrl.text}!',
                      ),
                    ),
                  );
                }
              },
              child: const Text(
                'Xác nhận Check-in',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showRecordMeterDialog(
    BuildContext context,
    RoomItemModel room,
    AdminProvider admin,
  ) {
    final elecCtrl = TextEditingController(
      text: (room.lastElectricIndex + 85).toString(),
    );
    final waterCtrl = TextEditingController(
      text: (room.lastWaterIndex + 6).toString(),
    );

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Ghi Chỉ Số Điện Nước - ${room.roomCode}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: elecCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Chỉ số điện mới (kWh)',
                  prefixIcon: Icon(Icons.bolt),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: waterCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Chỉ số nước mới (m³)',
                  prefixIcon: Icon(Icons.water_drop),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              onPressed: () {
                final e = int.tryParse(elecCtrl.text) ?? room.lastElectricIndex;
                final w = int.tryParse(waterCtrl.text) ?? room.lastWaterIndex;
                admin.recordMeters(room.roomId, e, w);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Đã ghi chỉ số mới cho phòng ${room.roomCode}!',
                    ),
                  ),
                );
              },
              child: const Text('Lưu Chỉ Số'),
            ),
          ],
        );
      },
    );
  }

  void _confirmCheckOutDialog(
    BuildContext context,
    RoomItemModel room,
    AdminProvider admin,
  ) {
    // Tính tổng nợ hóa đơn chưa thanh toán của phòng này
    final unpaidInvoices = admin.allInvoices
        .where((i) => i.roomCode == room.roomCode && !i.isFullyPaid)
        .toList();
    final totalUnpaidDebt = unpaidInvoices.fold<double>(
      0.0,
      (sum, i) => sum + i.remainingAmount,
    );

    final damageCostCtrl = TextEditingController(text: '0');
    final inspectorCtrl = TextEditingController(
      text: 'Nguyễn Hoàng Nam (QLVH)',
    );
    final noteCtrl = TextEditingController(
      text: 'Bàn giao đầy đủ 5 tài sản nguyên vẹn, thẻ từ và chìa khóa.',
    );

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setState) {
            final damageCost = double.tryParse(damageCostCtrl.text) ?? 0.0;
            final deposit = room.depositAmount;
            final refund = (deposit - totalUnpaidDebt - damageCost);
            final refundDisplay = refund > 0 ? refund : 0.0;

            return AlertDialog(
              title: Text('Biên Bản Thanh Lý & Trả Phòng - ${room.roomCode}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cư dân: ${room.residentName ?? "Cư dân"} • HĐ: ${room.contractCode ?? "Chưa rõ"}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Bảng chiết tính tài chính
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: SmartStayColors.surfaceSubtleOf(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: SmartStayColors.borderOf(context)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Tiền cọc ban đầu:',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              Text(
                                Formatters.formatCurrency(deposit),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Nợ hóa đơn chưa đóng:',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              Text(
                                '- ${Formatters.formatCurrency(totalUnpaidDebt)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: SmartStayColors.dangerOf(context),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Khấu trừ hư hao cơ sở vật chất:',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              Text(
                                '- ${Formatters.formatCurrency(damageCost)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: SmartStayColors.dangerOf(context),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Tiền cọc thực hoàn trả:',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                Formatters.formatCurrency(refundDisplay),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: SmartStayColors.successOf(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),
                    TextField(
                      controller: damageCostCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Chi phí khấu trừ đền bù tài sản (VNĐ)',
                        prefixIcon: Icon(Icons.handyman_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: inspectorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Người lập biên bản nghiệm thu',
                        prefixIcon: Icon(Icons.badge_rounded),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú hiện trạng bàn giao',
                        prefixIcon: Icon(Icons.notes_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                  onPressed: () {
                    final dCost = double.tryParse(damageCostCtrl.text) ?? 0.0;
                    final settlement = admin.checkOutResidentWithSettlement(
                      roomId: room.roomId,
                      propertyDamageDeduction: dCost,
                      unpaidDebt: totalUnpaidDebt,
                      inspectorName: inspectorCtrl.text,
                      note: noteCtrl.text,
                    );
                    Navigator.pop(dialogCtx);
                    if (settlement != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Đã hoàn tất thanh lý phòng ${room.roomCode}. Tiền cọc hoàn trả cư dân: ${Formatters.formatCurrency(settlement.finalRefundAmount)}',
                          ),
                          backgroundColor: const Color(0xFF10B981),
                        ),
                      );
                    }
                  },
                  child: const Text(
                    'Xác nhận Thanh lý & Check-out',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddRoomDialog(BuildContext context, AdminProvider admin) {
    final codeCtrl = TextEditingController(text: 'P.308');
    final areaCtrl = TextEditingController(text: '25');
    final priceCtrl = TextEditingController(text: '3500000');
    int selectedFloor = 3;
    String selectedType = 'Studio 1 giường Co-Living';

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.add_home_work_rounded, color: SmartStayColors.accentOf(context)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Thêm Căn Hộ / Phòng Mới',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Mã số phòng (VD: P.308)',
                        prefixIcon: Icon(Icons.meeting_room_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: selectedFloor,
                      decoration: const InputDecoration(
                        labelText: 'Tầng',
                        prefixIcon: Icon(Icons.layers_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 1,
                          child: Text('Tầng 1 (Studio)'),
                        ),
                        DropdownMenuItem(
                          value: 2,
                          child: Text('Tầng 2 (Co-Living)'),
                        ),
                        DropdownMenuItem(
                          value: 3,
                          child: Text('Tầng 3 (Co-Living)'),
                        ),
                        DropdownMenuItem(
                          value: 4,
                          child: Text('Tầng 4 (Ban công)'),
                        ),
                        DropdownMenuItem(
                          value: 5,
                          child: Text('Tầng 5 (Penthouse)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedFloor = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedType,
                      decoration: const InputDecoration(
                        labelText: 'Loại phòng',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Studio 1 giường Co-Living',
                          child: Text('Studio 1 giường Co-Living'),
                        ),
                        DropdownMenuItem(
                          value: 'Studio Ban công View Thoáng',
                          child: Text('Studio Ban công View Thoáng'),
                        ),
                        DropdownMenuItem(
                          value: 'Deluxe 2 giường tầng',
                          child: Text('Deluxe 2 giường tầng'),
                        ),
                        DropdownMenuItem(
                          value: 'Sky View Penthouse',
                          child: Text('Sky View Penthouse'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedType = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: areaCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Diện tích (m²)',
                        prefixIcon: Icon(Icons.square_foot_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Giá thuê hàng tháng (VNĐ)',
                        prefixIcon: Icon(Icons.payments_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(
                    Icons.add_circle_outline,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Lưu Phòng Mới',
                    style: TextStyle(color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                  ),
                  onPressed: () {
                    final newRoom = admin.addNewRoom(
                      roomCode: codeCtrl.text,
                      buildingName: 'Tòa nhà A',
                      floor: selectedFloor,
                      roomType: selectedType,
                      area: double.tryParse(areaCtrl.text) ?? 25.0,
                      capacity: selectedType.contains('2') ? 2 : 1,
                      rentPrice:
                          double.tryParse(priceCtrl.text.replaceAll('.', '')) ??
                          3500000,
                    );
                    context.read<RoomDiscoveryProvider>().saveRoomListing(
                      roomId: newRoom.roomId,
                      roomCode: newRoom.roomCode,
                      title: 'Căn hộ ${newRoom.roomCode} • ${newRoom.roomType}',
                      roomType: newRoom.roomType,
                      floor: newRoom.floor,
                      area: newRoom.area,
                      capacity: newRoom.capacity,
                      rentPrice: newRoom.rentPrice,
                      status: 'Trống',
                      description:
                          'Phòng mới bổ sung chuẩn SmartStay, đầy đủ tiện nghi & khóa thông minh IoT.',
                      amenities: const [
                        'Khóa vân tay IoT',
                        'Máy lạnh Inverter',
                        'Wi-Fi 6 tốc độ cao',
                      ],
                      isOpenForRent: true,
                      imageUrls: const [
                        'https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80',
                      ],
                      videoTourUrl: null,
                    );
                    Navigator.pop(dialogCtx);
                    showSmartStayToast(
                      context,
                      'Đã thêm ${newRoom.roomCode} lên sơ đồ & mở cho thuê Real-time trên Supabase!',
                      isSuccess: true,
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showReadOnlyTechRoomSheet(BuildContext context, RoomItemModel room) {
    final tickets = context
        .read<TicketProvider>()
        .tickets
        .where((t) => t.roomCode.toUpperCase() == room.roomCode.toUpperCase())
        .toList();
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.handyman_outlined, color: SmartStayColors.accentOf(ctx)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Thiết bị & Bảo trì — ${room.roomCode}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: SmartStayColors.inkOf(ctx),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Loại phòng: ${room.roomType} · Tầng ${room.floor} · ${room.area.toStringAsFixed(0)} m² · Trạng thái: ${room.status}',
              style: TextStyle(
                fontSize: 13,
                color: SmartStayColors.secondaryInkOf(ctx),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tickets.isEmpty
                  ? 'Hiện không có phiếu sự cố kỹ thuật nào tại phòng ${room.roomCode}.'
                  : 'Có ${tickets.length} phiếu sự cố liên quan tại ${room.roomCode}:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: SmartStayColors.inkOf(ctx),
              ),
            ),
            if (tickets.isNotEmpty) ...[
              const SizedBox(height: 8),
              ...tickets.take(4).map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '• [${t.status}] ${t.ticketCode}: ${t.title}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SmartStayColors.secondaryInkOf(ctx),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Chế độ Kỹ thuật viên (chỉ xem thông tin kỹ thuật — ẩn dữ liệu tài chính/giá thuê).',
              style: TextStyle(
                fontSize: 11.5,
                color: SmartStayColors.mutedInkOf(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
