import 'dart:async';
import 'package:flutter/material.dart';
import '../services/system_config.dart';
import '../utils/provider_scope.dart';
import '../theme/smartstay_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/admin_provider.dart';
import '../providers/invoice_provider.dart';
import '../providers/room_discovery_provider.dart';
import '../providers/social_chat_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/community_provider.dart';
import 'home/home_screen.dart';
import 'invoice/invoice_list_screen.dart';
import 'ticket/ticket_list_screen.dart';
import 'community/community_screen.dart';
import 'profile/profile_screen.dart';
import 'resident_services/resident_services_screen.dart';
import 'discovery/room_discovery_screen.dart';
import 'social/resident_social_screen.dart';
import 'ai_chat/ai_chat_screen.dart';
import '../widgets/ai_floating_bubble.dart';

// Admin screens
import 'admin/admin_dashboard_screen.dart';
import 'admin/admin_room_matrix_screen.dart';
import 'admin/admin_room_publishing_screen.dart';
import 'admin/admin_kanban_screen.dart';
import 'admin/admin_finance_screen.dart';
import 'admin/admin_iot_screen.dart';
import 'admin/admin_contracts_screen.dart';
import 'admin/admin_system_config_screen.dart';

class _SidebarMenuItem {
  final String title;
  final IconData icon;
  final int screenIndex;
  final int? residentServiceTab;

  const _SidebarMenuItem({
    required this.title,
    required this.icon,
    required this.screenIndex,
    this.residentServiceTab,
  });
}

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  static const Set<int> _roomlessAllowedIndices = {7, 0, 3, 5, 6};

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  int _currentIndex = 0;
  int _residentServiceTab = 1; // Mặc định mở tab AI Quét Công Tơ hoặc tab được chọn
  Timer? _realtimeSyncTimer;
  bool _isSyncing = false;
  bool? _lastKnownHasRoom;

  @override
  void initState() {
    super.initState();
    final initialAuth = context.read<AuthProvider>();
    _lastKnownHasRoom = initialAuth.hasAssignedRoom;
    // Tài khoản CHUA_CO_PHONG mặc định mở ngay trang "Khám Phá & Thuê Phòng" (index 7)
    if (!initialAuth.isAdmin && !initialAuth.hasAssignedRoom) {
      _currentIndex = 7;
    }
    // Đồng bộ thời gian thực mỗi 30 giây giữa Web Admin, Web App và Mobile App (tối ưu CPU Render Free)
    _realtimeSyncTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _triggerRealtimeSync(silent: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _triggerRealtimeSync(silent: true);
    });
  }

  @override
  void dispose() {
    _realtimeSyncTimer?.cancel();
    super.dispose();
  }

  Future<void> _triggerRealtimeSync({bool silent = false}) async {
    if (!mounted || _isSyncing) return;
    _isSyncing = true;
    try {
      final authProv = context.read<AuthProvider>();
      final adminProv = context.read<AdminProvider>();
      final invoiceProv = context.read<InvoiceProvider>();
      final discoveryProv = context.read<RoomDiscoveryProvider>();
      final socialProv = context.read<SocialChatProvider>();
      final ticketProv = context.read<TicketProvider>();
      final commProv = context.read<CommunityProvider>();

      final hadRoomBefore = _lastKnownHasRoom ?? authProv.hasAssignedRoom;
      // Luôn làm mới hồ sơ + hợp đồng + phòng từ server trước để nhận diện ngay khi Admin duyệt phòng
      await authProv.refreshProfileFromServer();
      final hasRoomNow = authProv.hasAssignedRoom;
      _lastKnownHasRoom = hasRoomNow;

      final canAccessResidentRoomFeatures = authProv.isAdmin || hasRoomNow;
      await Future.wait([
        if (canAccessResidentRoomFeatures)
          invoiceProv.syncForUser(authProv.user)
        else
          Future<void>.sync(() => invoiceProv.setActiveRoom(null)),
        adminProv.syncWithCloudSupabase(includeAdminEndpoints: authProv.isAdmin),
        SystemConfig().loadFromBackend(),
        discoveryProv.syncAll(silent: true, emitToasts: true),
        if (canAccessResidentRoomFeatures)
          socialProv.refreshAll(silent: true)
        else
          Future<void>.sync(socialProv.clear),
        if (canAccessResidentRoomFeatures)
          ticketProv.syncTicketsFromCloud()
        else
          Future<void>.sync(ticketProv.clear),
        commProv.syncAnnouncementsFromCloud(),
      ]);

      if (!hadRoomBefore && hasRoomNow && !authProv.isAdmin && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Phòng ${authProv.assignedRoomCode} đã được phê duyệt. Toàn bộ tính năng cư dân đã mở khóa.',
              ),
              backgroundColor: SmartStayColors.success,
              duration: const Duration(seconds: 4),
            ),
          );
      } else if (!silent && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Đã làm mới dữ liệu mới nhất.'),
              backgroundColor: SmartStayColors.success,
              duration: Duration(seconds: 2),
            ),
          );
      }
    } finally {
      _isSyncing = false;
    }
  }

  void _onTabSelected(int index, {int? serviceTab}) {
    final auth = context.read<AuthProvider>();
    final targetIndex = (!auth.isAdmin &&
            !auth.hasAssignedRoom &&
            !_roomlessAllowedIndices.contains(index))
        ? 7
        : index;
    setState(() {
      _currentIndex = targetIndex;
      if (serviceTab != null) {
        _residentServiceTab = serviceTab;
      }
    });
  }

  List<_SidebarMenuItem> _getSidebarItems(bool isAdmin, {required bool hasRoom}) {
    if (isAdmin) {
      return const [
        _SidebarMenuItem(
          title: 'Tổng quan điều hành',
          icon: Icons.dashboard_outlined,
          screenIndex: 0,
        ),
        _SidebarMenuItem(
          title: 'Sơ đồ phòng & Duyệt ĐK',
          icon: Icons.grid_view_outlined,
          screenIndex: 1,
        ),
        _SidebarMenuItem(
          title: 'Đăng phòng & Video Tour',
          icon: Icons.video_camera_front_outlined,
          screenIndex: 10,
        ),
        _SidebarMenuItem(
          title: 'Khám phá phòng trống',
          icon: Icons.travel_explore_outlined,
          screenIndex: 9,
        ),
        _SidebarMenuItem(
          title: 'Sự cố Kanban',
          icon: Icons.handyman_outlined,
          screenIndex: 2,
        ),
        _SidebarMenuItem(
          title: 'Tài chính & VietQR',
          icon: Icons.receipt_long_outlined,
          screenIndex: 4,
        ),
        _SidebarMenuItem(
          title: 'Hợp đồng & Cư dân',
          icon: Icons.badge_outlined,
          screenIndex: 5,
        ),
        _SidebarMenuItem(
          title: 'Thông báo & Sự kiện',
          icon: Icons.campaign_outlined,
          screenIndex: 6,
        ),
        _SidebarMenuItem(
          title: 'Cấu hình hệ thống',
          icon: Icons.tune_outlined,
          screenIndex: 7,
        ),
        _SidebarMenuItem(
          title: 'Trợ lý SmartStay',
          icon: Icons.chat_bubble_outline_rounded,
          screenIndex: 8,
        ),
      ];
    } else if (!hasRoom) {
      // Tài khoản chưa có phòng: CHỈ hiển thị 5 mục được phép (Khám phá & Thuê phòng làm mặc định)
      return const [
        _SidebarMenuItem(
          title: 'Khám phá & Thuê phòng',
          icon: Icons.travel_explore_outlined,
          screenIndex: 7,
        ),
        _SidebarMenuItem(
          title: 'Tổng quan',
          icon: Icons.home_outlined,
          screenIndex: 0,
        ),
        _SidebarMenuItem(
          title: 'Trợ lý SmartStay',
          icon: Icons.chat_bubble_outline_rounded,
          screenIndex: 3,
        ),
        _SidebarMenuItem(
          title: 'Thông báo & Nội quy',
          icon: Icons.campaign_outlined,
          screenIndex: 5,
        ),
        _SidebarMenuItem(
          title: 'Hồ sơ & Hợp đồng',
          icon: Icons.person_outline_rounded,
          screenIndex: 6,
        ),
      ];
    } else {
      // Cư dân chính thức đã được gán phòng (đủ 10 mục)
      return const [
        _SidebarMenuItem(
          title: 'Tổng quan',
          icon: Icons.home_outlined,
          screenIndex: 0,
        ),
        _SidebarMenuItem(
          title: 'Khám phá & Thuê phòng',
          icon: Icons.travel_explore_outlined,
          screenIndex: 7,
        ),
        _SidebarMenuItem(
          title: 'Bạn bè & Nhắn tin',
          icon: Icons.forum_outlined,
          screenIndex: 8,
        ),
        _SidebarMenuItem(
          title: 'Hóa đơn & VietQR',
          icon: Icons.receipt_long_outlined,
          screenIndex: 1,
        ),
        _SidebarMenuItem(
          title: 'Chia tiền phòng',
          icon: Icons.pie_chart_outline_rounded,
          screenIndex: 2,
          residentServiceTab: 0,
        ),
        _SidebarMenuItem(
          title: 'Ghi chỉ số điện nước',
          icon: Icons.speed_outlined,
          screenIndex: 2,
          residentServiceTab: 1,
        ),
        _SidebarMenuItem(
          title: 'Trợ lý SmartStay',
          icon: Icons.chat_bubble_outline_rounded,
          screenIndex: 3,
        ),
        _SidebarMenuItem(
          title: 'Báo sự cố',
          icon: Icons.handyman_outlined,
          screenIndex: 4,
        ),
        _SidebarMenuItem(
          title: 'Thông báo & Nội quy',
          icon: Icons.campaign_outlined,
          screenIndex: 5,
        ),
        _SidebarMenuItem(
          title: 'Hồ sơ & Hợp đồng',
          icon: Icons.person_outline_rounded,
          screenIndex: 6,
        ),
      ];
    }
  }

  String _getCurrentPageTitle(bool isAdmin, bool hasRoom, int safeIndex) {
    final items = _getSidebarItems(isAdmin, hasRoom: hasRoom);
    for (final item in items) {
      if (item.screenIndex == safeIndex) {
        if (!isAdmin &&
            safeIndex == 2 &&
            item.residentServiceTab != null &&
            item.residentServiceTab != _residentServiceTab) {
          continue;
        }
        return item.title;
      }
    }
    return 'Tổng quan';
  }

  Widget _buildEditorialSidebar(
    BuildContext context,
    AuthProvider auth,
    int safeIndex, {
    bool isDrawer = false,
  }) {
    // Deep Slate Sidebar (#0F172A) tạo điểm tựa thị giác sang trọng & hết chói ở cả Light và Dark Mode
    const sidebarBg = SmartStayColors.sidebarLight;
    const sidebarBorder = Color(0xFF1E293B);
    const sidebarTitleInk = Color(0xFFF8FAFC);
    const sidebarItemInk = Color(0xFFCBD5E1);
    const sidebarMutedInk = Color(0xFF94A3B8);
    const sidebarActiveBg = Color(0xFF1E293B);
    const sidebarActiveAccent = Color(0xFF6366F1);
    const sidebarActiveIcon = Color(0xFFA5B4FC);

    final items = _getSidebarItems(auth.isAdmin, hasRoom: auth.hasAssignedRoom);
    final pendingRegCount = auth.isAdmin
        ? context.watch<RoomDiscoveryProvider>().pendingRegistrationsCount
        : 0;
    final incomingSocialCount = (!auth.isAdmin && auth.hasAssignedRoom)
        ? context.watch<SocialChatProvider>().incomingRequestCount
        : 0;
    final sectionTitle = auth.isAdmin
        ? 'Ban quản lý'
        : (auth.hasAssignedRoom
              ? 'Cổng cư dân · ${auth.assignedRoomCode}'
              : 'Cổng cư dân · Chưa có phòng');
    final fullName = (auth.user?.fullName.trim().isNotEmpty == true)
        ? auth.user!.fullName.trim()
        : 'Người dùng SmartStay';
    final initials = fullName.split(' ').first.toUpperCase();

    return Container(
      width: 256,
      decoration: const BoxDecoration(
        color: sidebarBg,
        border: Border(right: BorderSide(color: sidebarBorder, width: 1)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Flat Brand Header (no gradient, no glow)
            Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: sidebarBorder, width: 1)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5),
                      borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
                    ),
                    child: const Icon(
                      Icons.apartment_outlined,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SmartStay',
                          style: TextStyle(
                            color: sidebarTitleInk,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            height: 1.15,
                          ),
                        ),
                        Text(
                          'Quản lý lưu trú',
                          style: TextStyle(
                            color: sidebarMutedInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Sentence-case section label (no ALL-CAPS tracking)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                sectionTitle,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                  fontFeatures: SmartStayTypography.tabularFeatures,
                ),
              ),
            ),

            // Menu Items (monochrome outline icons, flat active indicator)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                itemCount: items.length,
                itemBuilder: (context, idx) {
                  final item = items[idx];
                  final bool isSelected = item.screenIndex == safeIndex &&
                      (item.residentServiceTab == null ||
                          item.residentServiceTab == _residentServiceTab);

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
                        hoverColor: sidebarActiveBg,
                        onTap: () {
                          _onTabSelected(
                            item.screenIndex,
                            serviceTab: item.residentServiceTab,
                          );
                          if (isDrawer && Navigator.canPop(context)) {
                            Navigator.pop(context);
                          }
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 42),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? sidebarActiveBg : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              SmartStaySpacing.radiusSm,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 3,
                                height: 18,
                                margin: const EdgeInsets.only(right: 10),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? sidebarActiveAccent
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              Icon(
                                item.icon,
                                size: 19,
                                color: isSelected
                                    ? sidebarActiveIcon
                                    : sidebarMutedInk,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : sidebarItemInk,
                                    fontSize: 13.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (auth.isAdmin &&
                                  item.screenIndex == 10 &&
                                  pendingRegCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: SmartStayColors.dangerSoftDark,
                                    borderRadius: BorderRadius.circular(
                                      SmartStaySpacing.radiusXs,
                                    ),
                                  ),
                                  child: Text(
                                    '$pendingRegCount',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: SmartStayColors.dangerDark,
                                      fontFeatures:
                                          SmartStayTypography.tabularFeatures,
                                    ),
                                  ),
                                ),
                              if (!auth.isAdmin &&
                                  item.screenIndex == 8 &&
                                  incomingSocialCount > 0)
                                Semantics(
                                  label: '$incomingSocialCount lời mời kết bạn đang chờ',
                                  child: Container(
                                    key: const Key('sidebar_social_request_badge'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: SmartStayColors.danger,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '$incomingSocialCount',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        fontFeatures:
                                            SmartStayTypography.tabularFeatures,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Account Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: sidebarBorder, width: 1)),
              ),
              child: Row(
                children: [
                  UserAvatarWidget(
                    user: auth.user,
                    radius: 15,
                    fontSize: 11,
                    fallbackText:
                        initials.length > 2 ? initials.substring(0, 2) : initials,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: sidebarTitleInk,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          auth.isAdmin
                              ? 'Quản trị viên'
                              : (auth.hasAssignedRoom
                                    ? 'Phòng ${auth.assignedRoomCode}'
                                    : 'Chưa có phòng'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: sidebarMutedInk,
                            fontFeatures: SmartStayTypography.tabularFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đăng xuất',
                    onPressed: auth.logout,
                    icon: const Icon(
                      Icons.logout_outlined,
                      size: 18,
                      color: sidebarMutedInk,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWebTopbar(
    BuildContext context,
    AuthProvider auth,
    int safeIndex,
    bool isDesktop,
  ) {
    final themeCtrl = context.watch<ThemeController>();
    final topbarBg = SmartStayColors.topbarOf(context);
    final topbarBorder = SmartStayColors.borderOf(context);
    final inkColor = SmartStayColors.inkOf(context);
    final mutedColor = SmartStayColors.mutedInkOf(context);

    final fullName = (auth.user?.fullName.trim().isNotEmpty == true)
        ? auth.user!.fullName.trim()
        : 'Người dùng SmartStay';
    final initials = fullName.split(' ').first.toUpperCase();
    final roleLabel = auth.isAdmin
        ? 'Quản trị viên'
        : (auth.hasAssignedRoom
              ? 'Cư dân · ${auth.assignedRoomCode}'
              : 'Chưa có phòng');
    final isCompact = MediaQuery.of(context).size.width < 600;
    final displayTitle = _getCurrentPageTitle(
      auth.isAdmin,
      auth.hasAssignedRoom,
      safeIndex,
    );

    return Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 24),
      decoration: BoxDecoration(
        color: topbarBg,
        border: Border(bottom: BorderSide(color: topbarBorder, width: 1)),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                padding: EdgeInsets.zero,
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                icon: Icon(Icons.menu_rounded, color: inkColor, size: 22),
                tooltip: 'Mở danh mục',
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              displayTitle,
              style: SmartStayTypography.pageTitle(context, compact: isCompact),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Làm mới dữ liệu',
            onPressed: _isSyncing ? null : () => _triggerRealtimeSync(silent: false),
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: Icon(
              Icons.refresh_outlined,
              color: mutedColor,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: themeCtrl.isDark ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối',
            onPressed: themeCtrl.toggle,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: Icon(
              themeCtrl.isDark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              color: mutedColor,
              size: 20,
            ),
          ),
          if (!isCompact) ...[
            const SizedBox(width: 8),
            Container(width: 1, height: 22, color: topbarBorder),
            const SizedBox(width: 12),
            UserAvatarWidget(
              user: auth.user,
              radius: 15,
              fontSize: 11,
              fallbackText:
                  initials.length > 2 ? initials.substring(0, 2) : initials,
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: inkColor,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    roleLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SmartStayTypography.meta(context, tabular: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: auth.logout,
              style: TextButton.styleFrom(
                foregroundColor: mutedColor,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.logout_outlined, size: 17),
              label: const Text('Đăng xuất', style: TextStyle(fontSize: 13)),
            ),
          ] else ...[
            const SizedBox(width: 4),
            UserAvatarWidget(
              user: auth.user,
              radius: 14,
              fontSize: 10,
              fallbackText:
                  initials.length > 2 ? initials.substring(0, 2) : initials,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    List<Widget> screens;
    List<BottomNavigationBarItem> navItems;

    if (auth.isAdmin) {
      screens = const [
        AdminDashboardScreen(),
        AdminRoomMatrixScreen(),
        AdminKanbanScreen(),
        AdminIotScreen(),
        AdminFinanceScreen(),
        AdminContractsScreen(),
        CommunityScreen(),
        AdminSystemConfigScreen(),
        AiChatScreen(),
        RoomDiscoveryScreen(),
        AdminRoomPublishingScreen(),
      ];
      navItems = const [
        BottomNavigationBarItem(
          icon: Icon(Icons.dashboard_outlined),
          activeIcon: Icon(Icons.dashboard_rounded),
          label: 'Điều hành',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.grid_view_outlined),
          activeIcon: Icon(Icons.grid_view_rounded),
          label: 'Sơ đồ phòng',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.build_circle_outlined),
          activeIcon: Icon(Icons.build_circle_rounded),
          label: 'Bảo trì KT',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.lock_open_outlined),
          activeIcon: Icon(Icons.lock_open_rounded),
          label: 'Khóa IoT',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.receipt_long_outlined),
          activeIcon: Icon(Icons.receipt_long_rounded),
          label: 'Tài chính',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.assignment_ind_outlined),
          activeIcon: Icon(Icons.assignment_ind_rounded),
          label: 'Hợp đồng',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.campaign_outlined),
          activeIcon: Icon(Icons.campaign_rounded),
          label: 'Thông báo',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.tune_outlined),
          activeIcon: Icon(Icons.tune_rounded),
          label: 'Cấu hình',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.smart_toy_outlined),
          activeIcon: Icon(Icons.smart_toy_rounded),
          label: 'Trợ lý AI',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.travel_explore_outlined),
          activeIcon: Icon(Icons.travel_explore_rounded),
          label: 'Khám phá',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.video_camera_front_outlined),
          activeIcon: Icon(Icons.video_camera_front_rounded),
          label: 'Đăng phòng',
        ),
      ];
    } else {
      final isRoomless = !auth.hasAssignedRoom;
      screens = [
        HomeScreen(onNavigateTab: (idx) => _onTabSelected(idx)),
        isRoomless
            ? const SizedBox.shrink()
            : InvoiceListScreen(onNavigateTab: (idx) => _onTabSelected(idx)),
        isRoomless
            ? const SizedBox.shrink()
            : ResidentServicesScreen(
                initialTab: _residentServiceTab,
                onNavigateTab: (idx) => _onTabSelected(idx),
              ),
        const AiChatScreen(),
        isRoomless
            ? const SizedBox.shrink()
            : TicketListScreen(onNavigateTab: (idx) => _onTabSelected(idx)),
        const CommunityScreen(),
        ProfileScreen(onNavigateTab: (idx) => _onTabSelected(idx)),
        const RoomDiscoveryScreen(),
        isRoomless ? const SizedBox.shrink() : const ResidentSocialScreen(),
      ];
      navItems = const [
        BottomNavigationBarItem(
          icon: Icon(Icons.home_outlined),
          activeIcon: Icon(Icons.home_rounded),
          label: 'Trang chủ',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.receipt_long_outlined),
          activeIcon: Icon(Icons.receipt_long_rounded),
          label: 'Hóa đơn',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.apps_outlined),
          activeIcon: Icon(Icons.apps_rounded),
          label: 'Tiện ích Đột phá',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.smart_toy_outlined),
          activeIcon: Icon(Icons.smart_toy_rounded),
          label: 'Trợ lý AI',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.build_circle_outlined),
          activeIcon: Icon(Icons.build_circle_rounded),
          label: 'Sự cố',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.newspaper_outlined),
          activeIcon: Icon(Icons.newspaper_rounded),
          label: 'Bảng tin',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.person_outline_rounded),
          activeIcon: Icon(Icons.person_rounded),
          label: 'Cá nhân',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.travel_explore_outlined),
          activeIcon: Icon(Icons.travel_explore_rounded),
          label: 'Khám phá',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.video_camera_front_outlined),
          activeIcon: Icon(Icons.video_camera_front_rounded),
          label: 'Đăng phòng',
        ),
      ];
    }

    final isRoomlessResident = !auth.isAdmin && !auth.hasAssignedRoom;
    final rawSafeIndex = _currentIndex < screens.length ? _currentIndex : 0;
    final safeIndex = (isRoomlessResident &&
            !_roomlessAllowedIndices.contains(rawSafeIndex))
        ? 7
        : rawSafeIndex;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;

    final List<int> mobileScreenMap = auth.isAdmin
        ? const [0, 1, 10, 2]
        : (isRoomlessResident ? const [7, 0, 3, 6] : const [0, 7, 1, 2]);
    final List<BottomNavigationBarItem> mobileNavItems = auth.isAdmin
        ? const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'Điều hành',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.grid_view_outlined),
              activeIcon: Icon(Icons.grid_view_rounded),
              label: 'Phòng',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.video_camera_front_outlined),
              activeIcon: Icon(Icons.video_camera_front_rounded),
              label: 'Đăng phòng',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.build_circle_outlined),
              activeIcon: Icon(Icons.build_circle_rounded),
              label: 'Kanban',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.menu_open_rounded),
              activeIcon: Icon(Icons.menu_open_rounded),
              label: 'Danh mục',
            ),
          ]
        : (isRoomlessResident
            ? const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.travel_explore_outlined),
                  activeIcon: Icon(Icons.travel_explore_rounded),
                  label: 'Thuê phòng',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.home_outlined),
                  activeIcon: Icon(Icons.home_rounded),
                  label: 'Tổng quan',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.smart_toy_outlined),
                  activeIcon: Icon(Icons.smart_toy_rounded),
                  label: 'Trợ lý AI',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.person_outline_rounded),
                  activeIcon: Icon(Icons.person_rounded),
                  label: 'Hồ sơ',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.menu_open_rounded),
                  activeIcon: Icon(Icons.menu_open_rounded),
                  label: 'Danh mục',
                ),
              ]
            : const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.home_outlined),
                  activeIcon: Icon(Icons.home_rounded),
                  label: 'Trang chủ',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.travel_explore_outlined),
                  activeIcon: Icon(Icons.travel_explore_rounded),
                  label: 'Thuê phòng',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.receipt_long_outlined),
                  activeIcon: Icon(Icons.receipt_long_rounded),
                  label: 'Hóa đơn',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.apps_outlined),
                  activeIcon: Icon(Icons.apps_rounded),
                  label: 'Tiện ích',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.menu_open_rounded),
                  activeIcon: Icon(Icons.menu_open_rounded),
                  label: 'Danh mục',
                ),
              ]);

    final mappedMobileIdx = mobileScreenMap.indexOf(safeIndex);
    final mobileNavCurrentIdx = mappedMobileIdx != -1 ? mappedMobileIdx : 4;
    assert(navItems.length >= mobileNavItems.length);

    return Scaffold(
      key: _scaffoldKey,
      drawer: isDesktop
          ? null
          : Drawer(
              backgroundColor: SmartStayColors.sidebarOf(context),
              child: _buildEditorialSidebar(
                context,
                auth,
                safeIndex,
                isDrawer: true,
              ),
            ),
      body: Row(
        children: [
          if (isDesktop) _buildEditorialSidebar(context, auth, safeIndex),
          Expanded(
            child: Column(
              children: [
                _buildWebTopbar(context, auth, safeIndex, isDesktop),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: IndexedStack(
                          index: safeIndex,
                          children: screens,
                        ),
                      ),
                      if (!((auth.isAdmin && safeIndex == 8) ||
                          (!auth.isAdmin && safeIndex == 3)))
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: AiFloatingBubble(
                            onOpenFullScreen: () =>
                                _onTabSelected(auth.isAdmin ? 8 : 3),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: isDesktop
          ? null
          : Container(
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                border: Border(
                  top: BorderSide(
                    color: SmartStayColors.borderOf(context),
                    width: 1,
                  ),
                ),
              ),
              child: SafeArea(
                child: BottomNavigationBar(
                  currentIndex: mobileNavCurrentIdx,
                  onTap: (idx) {
                    if (idx == 4) {
                      _scaffoldKey.currentState?.openDrawer();
                    } else {
                      _onTabSelected(mobileScreenMap[idx]);
                    }
                  },
                  type: BottomNavigationBarType.fixed,
                  backgroundColor: SmartStayColors.surfaceOf(context),
                  selectedItemColor: SmartStayColors.accentOf(context),
                  unselectedItemColor: SmartStayColors.mutedInkOf(context),
                  selectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 11.5,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 11.5,
                  ),
                  elevation: 0,
                  items: mobileNavItems,
                ),
              ),
            ),
    );
  }
}
