import 'package:flutter/material.dart';
import '../../models/room_discovery_models.dart';
import '../../providers/room_discovery_provider.dart';
import '../../theme/smartstay_theme.dart';
import '../../utils/formatters.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/smartstay_ui.dart';
import '../../widgets/smartstay_video_player_dialog.dart';
import 'widgets/admin_booking_approval_tab.dart';
import 'widgets/admin_room_media_editor_dialog.dart';

/// Màn hình chuyên biệt cho Admin / Ban Quản Lý:
/// 1) Quản lý Tin Đăng Phòng, Ảnh nhiều tấm, Quay/Upload Video Tour & Toggle Mở cho thuê / Ghim Nổi Bật.
/// 2) Duyệt Phiếu Đăng Ký Thuê / Xin Chuyển Phòng (`PhieuDangKyPhong`).
/// Đồng bộ 100% Real-time với màn hình "Khám Phá & Thuê Phòng" của Cư dân.
class AdminRoomPublishingScreen extends StatefulWidget {
  const AdminRoomPublishingScreen({super.key});

  @override
  State<AdminRoomPublishingScreen> createState() =>
      _AdminRoomPublishingScreenState();
}

class _AdminRoomPublishingScreenState extends State<AdminRoomPublishingScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  int _selectedFloor = 0;
  String _quickFilter = 'Tất cả'; // Tất cả | Đang mở thuê | Nổi bật | Có Video Tour

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<RoomDiscoveryListing> _filterListings(List<RoomDiscoveryListing> source) {
    final q = _searchQuery.trim().toLowerCase();
    return source.where((r) {
      if (_selectedFloor > 0 && r.floor != _selectedFloor) return false;
      if (_quickFilter == 'Đang mở thuê' && !(r.isOpenForRent && r.status == 'Trống')) {
        return false;
      }
      if (_quickFilter == 'Nổi bật' && !r.isFeatured) return false;
      if (_quickFilter == 'Có Video Tour' && !r.hasVideoTour) return false;
      if (q.isNotEmpty) {
        final hay =
            '${r.roomCode} ${r.title} ${r.roomType} ${r.amenities.join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final discovery = context.watch<RoomDiscoveryProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? SmartStayColors.bgDark : SmartStayColors.bgLight;
    final surfaceColor =
        isDark ? SmartStayColors.surfaceDark : SmartStayColors.surfaceLight;
    final borderColor =
        isDark ? SmartStayColors.borderDark : SmartStayColors.borderLight;
    final textPrimary =
        isDark ? SmartStayColors.textPrimaryDark : SmartStayColors.textPrimaryLight;
    final textSecondary =
        isDark ? SmartStayColors.textSecondaryDark : SmartStayColors.textSecondaryLight;

    final allRooms = discovery.listings;
    final filtered = _filterListings(allRooms);
    final openCount =
        allRooms.where((r) => r.isOpenForRent && r.status == 'Trống').length;
    final featuredCount = allRooms.where((r) => r.isFeatured).length;
    final pendingBookings = discovery.pendingRegistrationsCount;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          title: const Text(
            'Quản Lý Đăng Phòng & Tour',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          actions: [
            IconButton(
              tooltip: 'Đồng bộ Real-time',
              icon: const Icon(Icons.sync_rounded, color: SmartStayColors.primary),
              onPressed: () async {
                final ok =
                    await discovery.syncAll(silent: false, emitToasts: false);
                if (!context.mounted) return;
                showSmartStayToast(
                  context,
                  ok
                      ? 'Đã đồng bộ dữ liệu phòng, Video Tour & đăng ký từ Supabase!'
                      : 'Không kết nối được máy chủ.',
                  isSuccess: ok,
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ElevatedButton.icon(
                onPressed: () => showAdminRoomMediaEditorDialog(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: SmartStayColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                label: const Text(
                  'Đăng phòng',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
          bottom: TabBar(
            indicatorColor: SmartStayColors.primary,
            labelColor: SmartStayColors.primary,
            unselectedLabelColor: textSecondary,
            labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            tabs: [
              const Tab(
                icon: Icon(Icons.video_camera_front_rounded, size: 18),
                text: 'Tin Đăng & Video Tour',
              ),
              Tab(
                icon: Badge(
                  isLabelVisible: pendingBookings > 0,
                  label: Text('$pendingBookings'),
                  backgroundColor: SmartStayColors.danger,
                  child: const Icon(Icons.assignment_turned_in_rounded, size: 18),
                ),
                text: 'Duyệt Đăng Ký Thuê',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            Column(
              children: [
                // KPI Row
                Container(
                  color: surfaceColor,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _kpiMini(
                              'Tổng phòng',
                              '${allRooms.length}',
                              SmartStayColors.primary,
                              isDark,
                              borderColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _kpiMini(
                              'Mở thuê',
                              '$openCount',
                              SmartStayColors.success,
                              isDark,
                              borderColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _kpiMini(
                              'Nổi bật',
                              '$featuredCount',
                              SmartStayColors.warning,
                              isDark,
                              borderColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _kpiMini(
                              'Chờ duyệt',
                              '$pendingBookings',
                              SmartStayColors.danger,
                              isDark,
                              borderColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText: 'Tìm mã phòng (P.301), tiện ích...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          isDense: true,
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _filterChip('Tất cả', isDark),
                            const SizedBox(width: 6),
                            _filterChip('Đang mở thuê', isDark),
                            const SizedBox(width: 6),
                            _filterChip('Nổi bật', isDark),
                            const SizedBox(width: 6),
                            _filterChip('Có Video Tour', isDark),
                            const SizedBox(width: 10),
                            DropdownButton<int>(
                              value: _selectedFloor,
                              underline: const SizedBox.shrink(),
                              dropdownColor: surfaceColor,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                              items: const [
                                DropdownMenuItem(value: 0, child: Text('Tất cả tầng')),
                                DropdownMenuItem(value: 1, child: Text('Tầng 1')),
                                DropdownMenuItem(value: 2, child: Text('Tầng 2')),
                                DropdownMenuItem(value: 3, child: Text('Tầng 3')),
                                DropdownMenuItem(value: 4, child: Text('Tầng 4')),
                                DropdownMenuItem(value: 5, child: Text('Tầng 5')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedFloor = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),

                // Listing Grid / Cards
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () =>
                        discovery.syncAll(silent: false, emitToasts: false),
                    child: filtered.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SmartStayEmptyState(
                                icon: Icons.video_camera_front_outlined,
                                title: 'Không có phòng phù hợp',
                                subtitle:
                                    'Thử đổi bộ lọc hoặc bấm "Đăng phòng" để thêm phòng mới.',
                                actionLabel: 'Hiện tất cả',
                                onAction: () => setState(() {
                                  _selectedFloor = 0;
                                  _quickFilter = 'Tất cả';
                                  _searchQuery = '';
                                  _searchCtrl.clear();
                                }),
                              ),
                            ],
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final w = constraints.maxWidth;
                              final cols = w >= 1040 ? 3 : (w >= 660 ? 2 : 1);
                              return GridView.builder(
                                padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 14,
                                  mainAxisExtent: 396,
                                ),
                                itemCount: filtered.length,
                                itemBuilder: (_, idx) => _buildPublishCard(
                                  context,
                                  filtered[idx],
                                  discovery,
                                  isDark,
                                  surfaceColor,
                                  borderColor,
                                  textPrimary,
                                  textSecondary,
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),

            // Tab 2: Duyệt đăng ký phòng
            const AdminBookingApprovalTab(),
          ],
        ),
      ),
    );
  }

  Widget _kpiMini(
    String label,
    String val,
    Color color,
    bool isDark,
    Color borderColor,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            val,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: color,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: isDark
                  ? SmartStayColors.textSecondaryDark
                  : SmartStayColors.textSecondaryLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, bool isDark) {
    final selected = _quickFilter == label;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: SmartStayColors.primary,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.bold : FontWeight.w500,
        color: selected
            ? Colors.white
            : (isDark
                ? SmartStayColors.textPrimaryDark
                : SmartStayColors.textPrimaryLight),
      ),
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      side: BorderSide.none,
      onSelected: (_) => setState(() => _quickFilter = label),
    );
  }

  Widget _buildPublishCard(
    BuildContext context,
    RoomDiscoveryListing room,
    RoomDiscoveryProvider discovery,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    final statusColor = room.status == 'Trống'
        ? SmartStayColors.success
        : (room.status == 'Đã đặt'
            ? SmartStayColors.warning
            : SmartStayColors.info);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 138,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  room.coverImageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    color: borderColor,
                    child: const Icon(Icons.apartment_rounded, size: 40),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          room.roomCode,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          room.status,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (room.isFeatured)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: SmartStayColors.warning,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        '★ Nổi bật',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                if (room.hasVideoTour)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: ElevatedButton.icon(
                      onPressed: () => showSmartStayVideoPlayerDialog(
                        context,
                        title: '${room.roomCode} • ${room.title}',
                        videoUrl: room.videoTourUrl!,
                        headerPrefix: 'Video Tour phòng',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SmartStayColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label: const Text('Video Tour', style: TextStyle(fontSize: 11)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${Formatters.formatCurrency(room.rentPrice)}/th',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SmartStayColors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'T.${room.floor} • ${room.area.toStringAsFixed(0)}m² • ${room.imageUrls.length} ảnh',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Mở cho thuê',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: textPrimary, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Switch.adaptive(
                        value: room.isOpenForRent,
                        activeTrackColor: SmartStayColors.success,
                        onChanged: (val) async {
                          await discovery.quickToggleRoom(
                            room: room,
                            isOpenForRent: val,
                          );
                          if (!context.mounted) return;
                          showSmartStayToast(
                            context,
                            val
                                ? 'Đã mở cho thuê ${room.roomCode} & đồng bộ Real-time!'
                                : 'Đã tạm ẩn ${room.roomCode} khỏi danh sách mở thuê.',
                            isSuccess: true,
                          );
                        },
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Ghim Phòng Nổi Bật',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: textPrimary, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Switch.adaptive(
                        value: room.isFeatured,
                        activeTrackColor: SmartStayColors.warning,
                        onChanged: (val) async {
                          await discovery.quickToggleRoom(
                            room: room,
                            isFeatured: val,
                          );
                          if (!context.mounted) return;
                          showSmartStayToast(
                            context,
                            val
                                ? 'Đã ghim ${room.roomCode} vào Phòng Nổi Bật!'
                                : 'Đã bỏ ghim nổi bật ${room.roomCode}.',
                            isSuccess: true,
                          );
                        },
                      ),
                    ],
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => showAdminRoomMediaEditorDialog(
                        context,
                        initialListing: room,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text(
                        'Sửa Tin, Nhiều Ảnh & Video Tour',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
