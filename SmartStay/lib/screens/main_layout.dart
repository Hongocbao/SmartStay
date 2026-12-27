import 'dart:async';
import 'package:flutter/material.dart';
import '../services/system_config.dart';
import '../services/api_transport.dart' as transport;
import '../utils/provider_scope.dart';
import '../services/local_storage_service.dart';
import '../theme/smartstay_theme.dart';
import '../providers/auth_provider.dart';
import '../providers/admin_provider.dart';
import '../providers/ai_page_context_provider.dart';
import '../providers/invoice_provider.dart';
import '../providers/room_discovery_provider.dart';
import '../providers/social_chat_provider.dart';
import '../providers/ticket_provider.dart';
import '../providers/community_provider.dart';
import '../utils/formatters.dart';
import 'home/home_screen.dart';
import 'invoice/invoice_list_screen.dart';
import 'ticket/ticket_list_screen.dart';
import 'community/community_screen.dart';
import 'profile/profile_screen.dart';
import 'resident_services/resident_services_screen.dart';
import 'discovery/room_discovery_screen.dart';
import 'social/resident_social_screen.dart';
import 'ai_chat/ai_chat_screen.dart';
import '../widgets/account_avatar_menu.dart';
import '../widgets/ai_floating_bubble.dart';
import '../widgets/smartstay_app_download_dialog.dart';
import '../widgets/smartstay_page_guide.dart';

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

class _ScrollOverlayState {
  final double progress;
  final bool showBackToTop;

  const _ScrollOverlayState({
    this.progress = 0.0,
    this.showBackToTop = false,
  });
}

class _MainLayoutState extends State<MainLayout> {
  static const Set<int> _roomlessAllowedIndices = {7, 0, 3, 5, 6};

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ValueNotifier<_ScrollOverlayState> _scrollOverlayNotifier =
      ValueNotifier(const _ScrollOverlayState());
  int _currentIndex = 0;
  int _residentServiceTab = 1; // Mặc định mở tab AI Quét Công Tơ hoặc tab được chọn
  Timer? _realtimeSyncTimer;
  bool _isSyncing = false;
  bool? _lastKnownHasRoom;
  ScrollPosition? _activeScrollPosition;
  bool _isSidebarRail = false;
  static const String _kSidebarRailKey = 'smartstay_sidebar_rail_v1';

  @override
  void initState() {
    super.initState();
    _isSidebarRail = LocalStorageService.getString(_kSidebarRailKey) == '1';
    final initialAuth = context.read<AuthProvider>();
    _lastKnownHasRoom = initialAuth.hasAssignedRoom;
    _restoreInitialRoute(initialAuth);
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
    _scrollOverlayNotifier.dispose();
    super.dispose();
  }

  String _routeHashFor(AuthProvider auth, int index, int serviceTab) {
    if (auth.isAdmin) {
      return switch (index) {
        0 => '#/admin/tong-quan',
        1 => '#/admin/so-do-phong',
        2 => '#/admin/su-co',
        3 => '#/admin/khoa-iot',
        4 => '#/admin/tai-chinh',
        5 => '#/admin/hop-dong',
        6 => '#/admin/thong-bao',
        7 => '#/admin/cau-hinh',
        8 => '#/admin/tro-ly',
        9 => '#/admin/kham-pha',
        10 => '#/admin/dang-phong',
        _ => '#/admin/tong-quan',
      };
    }
    if (auth.isTechnician) {
      return switch (index) {
        0 => '#/kythuat/su-co',
        1 => '#/kythuat/thiet-bi',
        2 => '#/kythuat/thong-bao',
        3 => '#/kythuat/tro-ly',
        _ => '#/kythuat/su-co',
      };
    }
    return switch (index) {
      0 => '#/tong-quan',
      1 => '#/hoadon',
      2 => '#/tien-ich?tab=${serviceTab.clamp(0, 3)}',
      3 => '#/tro-ly',
      4 => '#/su-co',
      5 => '#/thong-bao',
      6 => '#/ho-so',
      7 => '#/kham-pha',
      8 => '#/nhan-tin',
      _ => '#/tong-quan',
    };
  }

  void _persistCurrentRoute(AuthProvider auth, int index, int serviceTab) {
    final hash = _routeHashFor(auth, index, serviceTab);
    transport.writeUrlHash(hash);
    LocalStorageService.writeSync(AuthProvider.persistedRouteKey, hash);
  }

  void _restoreInitialRoute(AuthProvider auth) {
    final rawHash = transport.readUrlHash().trim();
    final storedRoute =
        LocalStorageService.getString(AuthProvider.persistedRouteKey)?.trim() ??
        '';
    final candidate = rawHash.isNotEmpty ? rawHash : storedRoute;

    int? parsedIndex;
    int? parsedServiceTab;

    if (candidate.isNotEmpty) {
      final clean = candidate.startsWith('#') ? candidate.substring(1) : candidate;
      final uri = Uri.tryParse(clean);
      final path = (uri?.path ?? clean).toLowerCase();
      final tabParam = int.tryParse(uri?.queryParameters['tab'] ?? '');

      if (auth.isAdmin) {
        parsedIndex = switch (path) {
          '/admin/tong-quan' => 0,
          '/admin/so-do-phong' => 1,
          '/admin/su-co' => 2,
          '/admin/khoa-iot' => 3,
          '/admin/tai-chinh' => 4,
          '/admin/hop-dong' => 5,
          '/admin/thong-bao' => 6,
          '/admin/cau-hinh' => 7,
          '/admin/tro-ly' => 8,
          '/admin/kham-pha' => 9,
          '/admin/dang-phong' => 10,
          _ => null,
        };
      } else if (auth.isTechnician) {
        parsedIndex = switch (path) {
          '/kythuat/su-co' => 0,
          '/kythuat/thiet-bi' => 1,
          '/kythuat/thong-bao' => 2,
          '/kythuat/tro-ly' => 3,
          _ => null,
        };
      } else {
        parsedIndex = switch (path) {
          '/tong-quan' => 0,
          '/hoadon' => 1,
          '/tien-ich' => 2,
          '/tro-ly' => 3,
          '/su-co' => 4,
          '/thong-bao' => 5,
          '/ho-so' => 6,
          '/kham-pha' => 7,
          '/nhan-tin' => 8,
          _ => null,
        };
        if (parsedIndex == 2 && tabParam != null) {
          parsedServiceTab = tabParam.clamp(0, 3);
        }
      }
    }

    if (parsedIndex != null) {
      if (!auth.isStaff &&
          !auth.hasAssignedRoom &&
          !_roomlessAllowedIndices.contains(parsedIndex)) {
        _currentIndex = 7;
      } else {
        _currentIndex = parsedIndex;
        if (parsedServiceTab != null) {
          _residentServiceTab = parsedServiceTab;
        }
      }
    } else if (!auth.isStaff && !auth.hasAssignedRoom) {
      // Tài khoản CHUA_CO_PHONG mặc định mở ngay trang "Khám phá phòng" (index 7)
      _currentIndex = 7;
    }

    _persistCurrentRoute(auth, _currentIndex, _residentServiceTab);
  }

  void _handleResidentServiceTabChanged(int tabIndex) {
    final clamped = tabIndex.clamp(0, 3);
    if (_residentServiceTab == clamped) return;
    final auth = context.read<AuthProvider>();
    setState(() {
      _residentServiceTab = clamped;
    });
    _persistCurrentRoute(auth, _currentIndex, _residentServiceTab);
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

      final canAccessInvoices = authProv.isAdmin || (!authProv.isTechnician && hasRoomNow);
      final canAccessTickets = authProv.isStaff || hasRoomNow;
      final canAccessSocial = !authProv.isStaff && hasRoomNow;
      await Future.wait([
        if (canAccessInvoices)
          invoiceProv.syncForUser(authProv.user)
        else
          Future<void>.sync(() => invoiceProv.setActiveRoom(null)),
        adminProv.syncWithCloudSupabase(
          includeAdminEndpoints: authProv.isAdmin,
          includeInvoices: canAccessInvoices,
        ),
        if (!authProv.isTechnician) SystemConfig().loadFromBackend(),
        if (!authProv.isTechnician)
          discoveryProv.syncAll(silent: true, emitToasts: true),
        if (canAccessSocial)
          socialProv.refreshAll(silent: true)
        else
          Future<void>.sync(socialProv.clear),
        if (canAccessTickets)
          ticketProv.syncTicketsFromCloud()
        else
          Future<void>.sync(ticketProv.clear),
        commProv.syncAnnouncementsFromCloud(
          currentUserId: authProv.user?.userId,
          isStaff: authProv.isAdmin,
        ),
      ]);

      if (!hadRoomBefore && hasRoomNow && !authProv.isStaff && mounted) {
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
    final targetIndex = (!auth.isStaff &&
            !auth.hasAssignedRoom &&
            !_roomlessAllowedIndices.contains(index))
        ? 7
        : index;
    final nextServiceTab = serviceTab ?? _residentServiceTab;
    _scrollOverlayNotifier.value = const _ScrollOverlayState();
    _activeScrollPosition = null;
    setState(() {
      _currentIndex = targetIndex;
      if (serviceTab != null) {
        _residentServiceTab = serviceTab;
      }
    });
    _persistCurrentRoute(auth, targetIndex, nextServiceTab);
  }

  List<_SidebarMenuItem> _getSidebarItems(
    bool isAdmin, {
    bool isTechnician = false,
    required bool hasRoom,
  }) {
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
          title: 'Khóa IoT',
          icon: Icons.lock_open_outlined,
          screenIndex: 3,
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
    } else if (isTechnician) {
      // Kỹ thuật viên (KyThuat): CHỈ thấy các mục bảo trì kỹ thuật, tuyệt đối không thấy Tài chính/Hợp đồng/Cấu hình
      return const [
        _SidebarMenuItem(
          title: 'Sự cố Kanban',
          icon: Icons.handyman_outlined,
          screenIndex: 0,
        ),
        _SidebarMenuItem(
          title: 'Thiết bị theo phòng',
          icon: Icons.grid_view_outlined,
          screenIndex: 1,
        ),
        _SidebarMenuItem(
          title: 'Thông báo & Nội quy',
          icon: Icons.campaign_outlined,
          screenIndex: 2,
        ),
        _SidebarMenuItem(
          title: 'Trợ lý SmartStay',
          icon: Icons.chat_bubble_outline_rounded,
          screenIndex: 3,
        ),
      ];
    } else if (!hasRoom) {
      // Tài khoản chưa có phòng: CHỈ hiển thị 5 mục được phép (Khám phá phòng làm mặc định)
      return const [
        _SidebarMenuItem(
          title: 'Khám phá phòng',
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
      // Cư dân chính thức đã được gán phòng (đưa trực tiếp Vé khách IoT & Chợ đồ cũ lên Sidebar)
      return const [
        _SidebarMenuItem(
          title: 'Tổng quan',
          icon: Icons.home_outlined,
          screenIndex: 0,
        ),
        _SidebarMenuItem(
          title: 'Khám phá phòng',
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
          title: 'Vé khách (IoT)',
          icon: Icons.qr_code_2_outlined,
          screenIndex: 2,
          residentServiceTab: 2,
        ),
        _SidebarMenuItem(
          title: 'Chợ đồ cũ SV',
          icon: Icons.storefront_outlined,
          screenIndex: 2,
          residentServiceTab: 3,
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

  String _getCurrentPageTitle(
    bool isAdmin,
    bool isTechnician,
    bool hasRoom,
    int safeIndex,
  ) {
    final items = _getSidebarItems(
      isAdmin,
      isTechnician: isTechnician,
      hasRoom: hasRoom,
    );
    for (final item in items) {
      if (item.screenIndex == safeIndex) {
        if (!isAdmin &&
            !isTechnician &&
            safeIndex == 2 &&
            item.residentServiceTab != null &&
            item.residentServiceTab != _residentServiceTab) {
          continue;
        }
        return item.title;
      }
    }
    return isTechnician ? 'Sự cố Kanban' : 'Tổng quan';
  }

  void _syncAiPageContext(AuthProvider auth, int safeIndex) {
    final pageCtx = context.maybeRead<AiPageContextProvider>();
    if (pageCtx == null) return;

    final isSocialPrivate = !auth.isStaff && safeIndex == 8;
    if (isSocialPrivate) {
      pageCtx.updateScreenContext(
        route: '/resident/social_chat',
        pageTitle: '',
        isPrivateScreen: true,
      );
      return;
    }

    final title = _getCurrentPageTitle(
      auth.isAdmin,
      auth.isTechnician,
      auth.hasAssignedRoom,
      safeIndex,
    );
    final adminProv = context.read<AdminProvider>();
    final invoiceProv = context.read<InvoiceProvider>();
    final ticketProv = context.read<TicketProvider>();
    final discoveryProv = context.read<RoomDiscoveryProvider>();

    if (auth.isTechnician) {
      final route = switch (safeIndex) {
        0 => '/SuCo/Kanban',
        1 => '/Phong/SoDo',
        2 => '/ThongBao/Index',
        3 => '/Admin/AiCopilot',
        _ => '/SuCo/Kanban',
      };
      final metrics = safeIndex == 0
          ? [
              AiVisibleMetric(
                label: 'Chờ xử lý',
                value:
                    '${ticketProv.tickets.where((t) => t.status == "Chờ xử lý").length}',
              ),
              AiVisibleMetric(
                label: 'Đang sửa',
                value:
                    '${ticketProv.tickets.where((t) => t.status == "Đang sửa" || t.status == "Đang xử lý").length}',
              ),
              AiVisibleMetric(
                label: 'Hoàn thành',
                value:
                    '${ticketProv.tickets.where((t) => t.status == "Hoàn thành").length}',
              ),
            ]
          : const <AiVisibleMetric>[];
      pageCtx.updateScreenContext(
        route: route,
        pageTitle: title,
        visibleMetrics: metrics,
      );
      return;
    }

    if (auth.isAdmin) {
      final summary = adminProv.summary;
      final route = switch (safeIndex) {
        0 => '/Home/Index',
        1 => '/Phong/SoDo',
        2 => '/SuCo/Kanban',
        3 => '/Admin/IoT',
        4 => '/HoaDon/Index',
        5 => '/HopDong/Index',
        6 => '/ThongBao/Index',
        7 => '/CauHinh/Index',
        8 => '/Admin/AiCopilot',
        9 => '/resident/discovery',
        10 => '/Phong/QuanLyDangPhong',
        _ => '/Home/Index',
      };
      final metrics = switch (safeIndex) {
        0 => [
            AiVisibleMetric(
              label: 'Tỷ lệ lấp đầy',
              value: '${summary.occupancyRate.toStringAsFixed(1)}% (${summary.occupiedRooms}/${summary.totalRooms})',
            ),
            AiVisibleMetric(
              label: 'Doanh thu kỳ',
              value: AppFormatters.currency(summary.monthlyRevenue),
            ),
            AiVisibleMetric(
              label: 'Công nợ chưa thu',
              value: '${AppFormatters.currency(summary.uncollectedAmount)} (${summary.uncollectedInvoices} HĐ)',
            ),
            AiVisibleMetric(
              label: 'Sự cố mở',
              value: '${ticketProv.tickets.where((t) => t.status != "Hoàn thành").length} phiếu',
            ),
          ],
        1 || 10 => [
            AiVisibleMetric(label: 'Phòng trống', value: '${summary.emptyRooms}'),
            AiVisibleMetric(label: 'Đang ở', value: '${summary.occupiedRooms}/${summary.totalRooms}'),
            AiVisibleMetric(label: 'Bảo trì', value: '${summary.maintenanceRooms}'),
            AiVisibleMetric(
              label: 'Phiếu ĐK chờ duyệt',
              value: '${discoveryProv.pendingRegistrationsCount} phiếu',
            ),
          ],
        2 => [
            AiVisibleMetric(
              label: 'Chờ xử lý',
              value: '${ticketProv.tickets.where((t) => t.status == "Chờ xử lý").length}',
            ),
            AiVisibleMetric(
              label: 'Đang sửa',
              value: '${ticketProv.tickets.where((t) => t.status == "Đang sửa" || t.status == "Đang xử lý").length}',
            ),
            AiVisibleMetric(
              label: 'Hoàn thành',
              value: '${ticketProv.tickets.where((t) => t.status == "Hoàn thành").length}',
            ),
          ],
        4 => [
            AiVisibleMetric(
              label: 'Doanh thu',
              value: AppFormatters.currency(summary.monthlyRevenue),
            ),
            AiVisibleMetric(
              label: 'Chưa thu',
              value: '${summary.uncollectedInvoices} hóa đơn (${AppFormatters.currency(summary.uncollectedAmount)})',
            ),
          ],
        _ => const <AiVisibleMetric>[],
      };

      pageCtx.updateScreenContext(
        route: route,
        pageTitle: title,
        visibleMetrics: metrics,
      );
      return;
    }

    // Cư dân (chỉ số liệu thuộc đúng phòng của chính cư dân hoặc phòng trống công khai ở Khám phá)
    final roomCode = auth.assignedRoomCode;
    final hasRoom = auth.hasAssignedRoom && roomCode != null && roomCode.isNotEmpty;
    final route = switch (safeIndex) {
      0 => '/resident/home',
      1 => '/resident/invoices',
      2 => _residentServiceTab == 0
          ? '/resident/services/split'
          : '/resident/services/meter',
      3 => '/CuDan/AiConcierge',
      4 => '/resident/tickets',
      5 => '/ThongBao/Index',
      6 => '/resident/profile',
      7 => '/resident/discovery',
      _ => '/resident/home',
    };
    final activeTab = safeIndex == 2
        ? switch (_residentServiceTab) {
            0 => 'Chia tiền phòng',
            1 => 'Ghi chỉ số điện nước',
            2 => 'Vé khách vãng lai (IoT)',
            _ => 'Chợ đồ cũ sinh viên',
          }
        : '';

    final unpaidInv = hasRoom ? invoiceProv.currentUnpaidInvoice : null;
    final openMyTickets = hasRoom
        ? ticketProv.tickets.where((t) => t.status != 'Hoàn thành').length
        : 0;
    final openDiscoveryCount = discoveryProv.listings
        .where((r) => r.status == 'Trống' && r.isOpenForRent)
        .length;

    final metrics = <AiVisibleMetric>[
      if (hasRoom) AiVisibleMetric(label: 'Phòng của bạn', value: roomCode),
      if (safeIndex == 1 && unpaidInv != null)
        AiVisibleMetric(
          label: 'Hóa đơn ${unpaidInv.invoiceCode}',
          value: '${AppFormatters.currency(unpaidInv.totalAmount)} (${unpaidInv.status})',
        ),
      if ((safeIndex == 0 || safeIndex == 4) && hasRoom)
        AiVisibleMetric(label: 'Sự cố đang mở', value: '$openMyTickets phiếu'),
      if (safeIndex == 7)
        AiVisibleMetric(label: 'Phòng trống mở thuê', value: '$openDiscoveryCount phòng'),
    ];

    pageCtx.updateScreenContext(
      route: route,
      pageTitle: title,
      activeTab: activeTab,
      selectedEntity: hasRoom
          ? AiSelectedEntity(type: 'room', code: roomCode, label: 'Phòng $roomCode')
          : null,
      visibleMetrics: metrics,
    );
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
    const sidebarActiveIcon = Color(0xFFA5B4FC);

    final items = _getSidebarItems(
      auth.isAdmin,
      isTechnician: auth.isTechnician,
      hasRoom: auth.hasAssignedRoom,
    );
    final pendingRegCount = auth.isAdmin
        ? context.watch<RoomDiscoveryProvider>().pendingRegistrationsCount
        : 0;
    final socialProv = (!auth.isStaff && auth.hasAssignedRoom)
        ? context.watch<SocialChatProvider>()
        : null;
    final socialBadgeCount = socialProv?.totalBadgeCount ?? 0;
    final bool isRail = !isDrawer && _isSidebarRail;
    final sectionTitle = auth.isAdmin
        ? 'Ban quản lý'
        : (auth.isTechnician
              ? 'Kỹ thuật & Bảo trì'
              : (auth.hasAssignedRoom
                    ? 'Cổng cư dân · ${auth.assignedRoomCode}'
                    : 'Cổng cư dân · Chưa có phòng'));
    final fullName = (auth.user?.fullName.trim().isNotEmpty == true)
        ? auth.user!.fullName.trim()
        : 'Người dùng SmartStay';
    final initials = fullName.split(' ').first.toUpperCase();

    int activeListIdx = 0;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.screenIndex == safeIndex &&
          (item.residentServiceTab == null ||
              item.residentServiceTab == _residentServiceTab)) {
        activeListIdx = i;
        break;
      }
    }

    const double itemHeight = 42.0;
    const double itemGap = 2.0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final sidebarSurface = AnimatedContainer(
      key: const Key('u417_sidebar_container'),
      duration: Duration(milliseconds: reduceMotion ? 1 : 520),
      curve: Curves.easeOutBack,
      width: isDrawer ? 256 : (isRail ? 68 : 240),
      decoration: const BoxDecoration(
        color: sidebarBg,
        border: Border(right: BorderSide(color: sidebarBorder, width: 1)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Brand Header (chứa nút thu gọn thanh bên nằm gọn bên trong để không bao giờ bị cắt nửa ở mép phải)
            Container(
              height: isRail && !isDrawer ? 76 : 60,
              padding: EdgeInsets.symmetric(horizontal: isRail ? 8 : 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: sidebarBorder, width: 1)),
              ),
              child: isRail && !isDrawer
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: const Color(0xFF4F46E5),
                            borderRadius: BorderRadius.circular(
                              SmartStaySpacing.radiusSm,
                            ),
                          ),
                          child: const Icon(
                            Icons.apartment_outlined,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Tooltip(
                          message: 'Mở rộng thanh bên',
                          child: Material(
                            color: const Color(0xFF1E293B),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: const BorderSide(color: Color(0xFF334155)),
                            ),
                            child: InkWell(
                              key: const Key('u417_sidebar_toggle'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                setState(() => _isSidebarRail = false);
                                LocalStorageService.setString(
                                  _kSidebarRailKey,
                                  '0',
                                );
                              },
                              child: const SizedBox(
                                width: 32,
                                height: 24,
                                child: Center(
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: Color(0xFFE2E8F0),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF4F46E5),
                            borderRadius: BorderRadius.circular(
                              SmartStaySpacing.radiusSm,
                            ),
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
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                        if (!isDrawer)
                          Tooltip(
                            message: 'Thu gọn thanh bên',
                            child: Material(
                              color: const Color(0xFF1E293B),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: const BorderSide(color: Color(0xFF334155)),
                              ),
                              child: InkWell(
                                key: const Key('u417_sidebar_toggle'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  setState(() => _isSidebarRail = true);
                                  LocalStorageService.setString(
                                    _kSidebarRailKey,
                                    '1',
                                  );
                                },
                                child: const SizedBox(
                                  width: 30,
                                  height: 30,
                                  child: Center(
                                    child: Icon(
                                      Icons.chevron_left_rounded,
                                      size: 17,
                                      color: Color(0xFFE2E8F0),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),

            // Section label (collapses smoothly in Rail mode)
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 240),
              crossFadeState:
                  isRail ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  sectionTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                    fontFeatures: SmartStayTypography.tabularFeatures,
                  ),
                ),
              ),
              secondChild: const SizedBox(height: 10),
            ),

            // Menu Items with sliding u417 active pill
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                child: Stack(
                  children: [
                    if (items.isNotEmpty)
                      AnimatedPositioned(
                        duration: Duration(milliseconds: reduceMotion ? 1 : 480),
                        curve: Curves.easeOutBack,
                        left: 0,
                        right: 0,
                        top: activeListIdx * (itemHeight + itemGap),
                        height: itemHeight,
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5).withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: const Color(0xFF818CF8).withValues(alpha: 0.30),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(items.length, (idx) {
                        final item = items[idx];
                        final bool isSelected = idx == activeListIdx;
                        final int badgeCount = auth.isAdmin && item.screenIndex == 10
                            ? pendingRegCount
                            : (!auth.isStaff && item.screenIndex == 8
                                  ? socialBadgeCount
                                  : 0);
                        final bool isSocialBadge = !auth.isStaff && item.screenIndex == 8;

                        final rowWidget = Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(11),
                            hoverColor: Colors.white.withValues(alpha: 0.05),
                            onTap: () {
                              _onTabSelected(
                                item.screenIndex,
                                serviceTab: item.residentServiceTab,
                              );
                              if (isDrawer && Navigator.canPop(context)) {
                                Navigator.pop(context);
                              }
                            },
                            child: SizedBox(
                              height: itemHeight,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.centerLeft,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isRail ? 0 : 12,
                                    ),
                                    child: Row(
                                      mainAxisAlignment: isRail
                                          ? MainAxisAlignment.center
                                          : MainAxisAlignment.start,
                                      children: [
                                        Icon(
                                          item.icon,
                                          size: 19,
                                          color: isSelected
                                              ? sidebarActiveIcon
                                              : sidebarMutedInk,
                                        ),
                                        if (!isRail) ...[
                                          const SizedBox(width: 12),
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
                                          if (badgeCount > 0)
                                            Semantics(
                                              label: isSocialBadge
                                                  ? '$badgeCount lời mời kết bạn và tin chưa đọc'
                                                  : '$badgeCount mục đang chờ',
                                              child: Container(
                                                key: isSocialBadge
                                                    ? const Key('sidebar_social_request_badge')
                                                    : null,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: SmartStayColors.danger,
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Text(
                                                  '$badgeCount',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.white,
                                                    fontFeatures:
                                                        SmartStayTypography.tabularFeatures,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (isRail && badgeCount > 0)
                                    Positioned(
                                      right: 4,
                                      top: 4,
                                      child: Semantics(
                                        label: isSocialBadge
                                            ? '$badgeCount lời mời kết bạn và tin chưa đọc'
                                            : '$badgeCount mục đang chờ',
                                        child: Container(
                                          key: isSocialBadge
                                              ? const Key('sidebar_social_request_badge')
                                              : null,
                                          constraints: const BoxConstraints(
                                            minWidth: 16,
                                            minHeight: 16,
                                          ),
                                          padding: const EdgeInsets.symmetric(horizontal: 4),
                                          decoration: BoxDecoration(
                                            color: SmartStayColors.danger,
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: sidebarBg,
                                              width: 1.5,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            '$badgeCount',
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                              fontFeatures:
                                                  SmartStayTypography.tabularFeatures,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );

                        return Padding(
                          padding: const EdgeInsets.only(bottom: itemGap),
                          child: isRail
                              ? Tooltip(
                                  message: item.title,
                                  preferBelow: false,
                                  child: rowWidget,
                                )
                              : rowWidget,
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ),

            // Account Footer
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: isRail ? 8 : 12,
                vertical: 10,
              ),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: sidebarBorder, width: 1)),
              ),
              child: isRail
                  ? Center(
                      child: Tooltip(
                        message: fullName,
                        child: UserAvatarWidget(
                          user: auth.user,
                          radius: 16,
                          fontSize: 11,
                          fallbackText: initials.length > 2
                              ? initials.substring(0, 2)
                              : initials,
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        UserAvatarWidget(
                          user: auth.user,
                          radius: 15,
                          fontSize: 11,
                          fallbackText: initials.length > 2
                              ? initials.substring(0, 2)
                              : initials,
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
                                    : (auth.isTechnician
                                          ? 'Kỹ thuật viên'
                                          : (auth.hasAssignedRoom
                                                ? 'Phòng ${auth.assignedRoomCode}'
                                                : 'Chưa có phòng')),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: sidebarMutedInk,
                                  fontFeatures:
                                      SmartStayTypography.tabularFeatures,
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

    return sidebarSurface;
  }

  void _openCurrentPageGuide(AuthProvider auth, int safeIndex) {
    final guide = SmartStayPageGuideCatalog.resolve(
      isAdmin: auth.isAdmin,
      isTechnician: auth.isTechnician,
      hasAssignedRoom: auth.hasAssignedRoom,
      screenIndex: safeIndex,
      residentServiceTab: _residentServiceTab,
      roomCode: auth.assignedRoomCode,
    );
    showSmartStayPageGuide(context, guide: guide);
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
        : (auth.isTechnician
              ? 'Kỹ thuật viên'
              : (auth.hasAssignedRoom
                    ? 'Cư dân · ${auth.assignedRoomCode}'
                    : 'Chưa có phòng'));
    final isCompact = MediaQuery.of(context).size.width < 600;
    final displayTitle = _getCurrentPageTitle(
      auth.isAdmin,
      auth.isTechnician,
      auth.hasAssignedRoom,
      safeIndex,
    );

    final isHiddenAiTopbar = (auth.isAdmin && safeIndex == 8) ||
        (auth.isTechnician && safeIndex == 3) ||
        (!auth.isStaff && (safeIndex == 3 || safeIndex == 8));
    final aiPageCtx = context.maybeWatch<AiPageContextProvider>();
    final isAiPanelOpen = aiPageCtx?.isPanelOpen ?? false;

    return Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 24),
      decoration: BoxDecoration(
        color: topbarBg,
        border: Border(bottom: BorderSide(color: topbarBorder, width: 1)),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            SizedBox(
              width: 40,
              height: 44,
              child: IconButton(
                padding: EdgeInsets.zero,
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                icon: Icon(Icons.menu_rounded, color: inkColor, size: 22),
                tooltip: 'Mở danh mục',
              ),
            ),
            SizedBox(width: isCompact ? 4 : 6),
          ],
          Expanded(
            child: Text(
              displayTitle,
              style: SmartStayTypography.pageTitle(context, compact: isCompact),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!isHiddenAiTopbar && aiPageCtx != null) ...[
            Semantics(
              button: true,
              label: isAiPanelOpen
                  ? 'Đóng ngăn Trợ lý AI Copilot'
                  : 'Mở ngăn Trợ lý AI Copilot',
              child: isCompact
                  ? SizedBox(
                      width: 40,
                      height: 38,
                      child: OutlinedButton(
                        key: const Key('topbar_ai_copilot_btn'),
                        onPressed: aiPageCtx.togglePanelOpen,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(40, 38),
                          padding: EdgeInsets.zero,
                          backgroundColor: isAiPanelOpen
                              ? SmartStayColors.accentSoftOf(context)
                              : Colors.transparent,
                          foregroundColor: isAiPanelOpen
                              ? SmartStayColors.accentOf(context)
                              : inkColor,
                          side: BorderSide(
                            color: isAiPanelOpen
                                ? SmartStayColors.accentOf(context)
                                : topbarBorder,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Icon(
                          Icons.view_sidebar_outlined,
                          size: 18,
                          color: isAiPanelOpen
                              ? SmartStayColors.accentOf(context)
                              : mutedColor,
                        ),
                      ),
                    )
                  : OutlinedButton.icon(
                      key: const Key('topbar_ai_copilot_btn'),
                      onPressed: aiPageCtx.togglePanelOpen,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(40, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: isAiPanelOpen
                            ? SmartStayColors.accentSoftOf(context)
                            : Colors.transparent,
                        foregroundColor: isAiPanelOpen
                            ? SmartStayColors.accentOf(context)
                            : inkColor,
                        side: BorderSide(
                          color: isAiPanelOpen
                              ? SmartStayColors.accentOf(context)
                              : topbarBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: Icon(
                        Icons.view_sidebar_outlined,
                        size: 17,
                        color: isAiPanelOpen
                            ? SmartStayColors.accentOf(context)
                            : mutedColor,
                      ),
                      label: const Text(
                        'AI Copilot',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
            SizedBox(width: isCompact ? 2 : 6),
          ],
          IconButton(
            key: const Key('topbar_page_guide_btn'),
            tooltip: 'Hướng dẫn sử dụng trang này',
            onPressed: () => _openCurrentPageGuide(auth, safeIndex),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isCompact ? 38 : 44,
              minHeight: 44,
            ),
            icon: ExcludeSemantics(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: SmartStayColors.accentSoftOf(context),
                  border: Border.all(
                    color: SmartStayColors.accentOf(context)
                        .withValues(alpha: 0.4),
                    width: 1.25,
                  ),
                ),
                child: Center(
                  child: Text(
                    '!',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: SmartStayColors.accentOf(context),
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Làm mới dữ liệu',
            onPressed: _isSyncing ? null : () => _triggerRealtimeSync(silent: false),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isCompact ? 36 : 40,
              minHeight: 44,
            ),
            icon: Icon(
              Icons.refresh_outlined,
              color: mutedColor,
              size: 20,
            ),
          ),
          if (!isCompact)
            IconButton(
              key: const Key('topbar_download_app_btn'),
              tooltip: 'Tải ứng dụng SmartStay (PC · Android · iOS)',
              onPressed: () => showSmartStayAppDownloadDialog(context),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
              icon: Icon(
                Icons.download_for_offline_outlined,
                color: mutedColor,
                size: 20,
              ),
            ),
          IconButton(
            tooltip: themeCtrl.isDark ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối',
            onPressed: themeCtrl.toggle,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: isCompact ? 36 : 40,
              minHeight: 44,
            ),
            icon: Icon(
              themeCtrl.isDark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              color: mutedColor,
              size: 20,
            ),
          ),
          SizedBox(width: isCompact ? 4 : 6),
          AccountAvatarMenu(
            user: auth.user,
            fullName: fullName,
            subtitle: roleLabel,
            fallbackInitials:
                initials.length > 2 ? initials.substring(0, 2) : initials,
            isDarkMode: themeCtrl.isDark,
            onOpenProfile: () => _onTabSelected(
              auth.isAdmin ? 5 : (auth.isTechnician ? 0 : 6),
            ),
            onToggleTheme: themeCtrl.toggle,
            onOpenAssistant: () => _onTabSelected(
              auth.isAdmin ? 8 : 3,
            ),
            onOpenGuide: () => _openCurrentPageGuide(auth, safeIndex),
            onDownloadApp: () => showSmartStayAppDownloadDialog(context),
            onLogout: auth.logout,
          ),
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
    } else if (auth.isTechnician) {
      screens = const [
        AdminKanbanScreen(),
        AdminRoomMatrixScreen(readOnly: true),
        CommunityScreen(),
        AiChatScreen(),
      ];
      navItems = const [
        BottomNavigationBarItem(
          icon: Icon(Icons.build_circle_outlined),
          activeIcon: Icon(Icons.build_circle_rounded),
          label: 'Kanban',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.grid_view_outlined),
          activeIcon: Icon(Icons.grid_view_rounded),
          label: 'Thiết bị',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.campaign_outlined),
          activeIcon: Icon(Icons.campaign_rounded),
          label: 'Thông báo',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.smart_toy_outlined),
          activeIcon: Icon(Icons.smart_toy_rounded),
          label: 'Trợ lý AI',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.menu_open_rounded),
          activeIcon: Icon(Icons.menu_open_rounded),
          label: 'Danh mục',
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
                onTabChanged: _handleResidentServiceTabChanged,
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

    final isRoomlessResident = !auth.isStaff && !auth.hasAssignedRoom;
    final rawSafeIndex = _currentIndex < screens.length ? _currentIndex : 0;
    final safeIndex = (isRoomlessResident &&
            !_roomlessAllowedIndices.contains(rawSafeIndex))
        ? 7
        : rawSafeIndex;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final isDesktopWide = screenWidth >= 1024;
    final aiPageCtx = context.maybeWatch<AiPageContextProvider>();
    final hideAiOverlay = (auth.isAdmin && safeIndex == 8) ||
        (auth.isTechnician && safeIndex == 3) ||
        (!auth.isStaff && (safeIndex == 3 || safeIndex == 8));
    final showDockedSidePanel = isDesktopWide &&
        !hideAiOverlay &&
        (aiPageCtx?.isPanelOpen ?? false) &&
        (aiPageCtx?.useDockedSidePanel ?? true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncAiPageContext(auth, safeIndex);
    });

    final List<int> mobileScreenMap = auth.isAdmin
        ? const [0, 1, 10, 2]
        : (auth.isTechnician
              ? const [0, 1, 2, 3]
              : (isRoomlessResident ? const [7, 0, 3, 6] : const [0, 7, 1, 2]));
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
        : (auth.isTechnician
              ? const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.build_circle_outlined),
                    activeIcon: Icon(Icons.build_circle_rounded),
                    label: 'Kanban',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.grid_view_outlined),
                    activeIcon: Icon(Icons.grid_view_rounded),
                    label: 'Thiết bị',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.campaign_outlined),
                    activeIcon: Icon(Icons.campaign_rounded),
                    label: 'Thông báo',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.smart_toy_outlined),
                    activeIcon: Icon(Icons.smart_toy_rounded),
                    label: 'Trợ lý AI',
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
                ]));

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
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification.metrics.axis == Axis.vertical &&
                                notification.depth == 0) {
                              final maxExt = notification.metrics.maxScrollExtent;
                              final px = notification.metrics.pixels;
                              final nextProgress = maxExt > 0
                                  ? (px / maxExt).clamp(0.0, 1.0)
                                  : 0.0;
                              final nextShow = px > 140;
                              final prev = _scrollOverlayNotifier.value;
                              if (nextShow != prev.showBackToTop ||
                                  (nextShow &&
                                      (nextProgress - prev.progress).abs() >
                                          0.04)) {
                                final pos = Scrollable.maybeOf(
                                  notification.context ?? context,
                                )?.position;
                                if (pos != null) _activeScrollPosition = pos;
                                // Cập nhật riêng ValueNotifier của nút nổi, KHÔNG setState toàn MainLayout khi cuộn
                                _scrollOverlayNotifier.value = _ScrollOverlayState(
                                  progress: nextProgress,
                                  showBackToTop: nextShow,
                                );
                              }
                            }
                            return false;
                          },
                          child: IndexedStack(
                            index: safeIndex,
                            children: screens,
                          ),
                        ),
                      ),
                      if (!hideAiOverlay)
                        Positioned.fill(
                          child: ValueListenableBuilder<_ScrollOverlayState>(
                            valueListenable: _scrollOverlayNotifier,
                            builder: (context, overlayState, _) {
                              return _DraggableAiOverlay(
                                isDesktopWide: isDesktopWide,
                                scrollProgress: overlayState.progress,
                                showBackToTop: overlayState.showBackToTop,
                                onBackToTop: () {
                                  final pos = _activeScrollPosition;
                                  if (pos != null && pos.hasPixels) {
                                    pos.animateTo(
                                      0,
                                      duration: const Duration(milliseconds: 480),
                                      curve: Curves.easeOutCubic,
                                    );
                                  }
                                },
                                onOpenFullScreen: () =>
                                    _onTabSelected(auth.isAdmin ? 8 : 3),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (showDockedSidePanel && aiPageCtx != null)
            SizedBox(
              key: const Key('flutter_ai_docked_sidepanel'),
              width: 372,
              child: AiCopilotPanel(
                isDockedSidePanel: true,
                canToggleDockMode: true,
                onClose: () => aiPageCtx.setPanelOpen(false),
                onToggleDockMode: () => aiPageCtx.setUseDockedSidePanel(false),
                onOpenFullScreen: () => _onTabSelected(auth.isAdmin ? 8 : 3),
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

/// Bao bọc nút nổi "Trợ lý SmartStay" cho phép kéo thả tự do trong khung màn hình
/// và tự động giới hạn tọa độ để không bao giờ bị trôi ra ngoài mép.
class _DraggableAiOverlay extends StatefulWidget {
  final VoidCallback onOpenFullScreen;
  final double scrollProgress;
  final bool showBackToTop;
  final VoidCallback? onBackToTop;
  final bool isDesktopWide;

  const _DraggableAiOverlay({
    required this.onOpenFullScreen,
    this.scrollProgress = 0.0,
    this.showBackToTop = false,
    this.onBackToTop,
    this.isDesktopWide = false,
  });

  @override
  State<_DraggableAiOverlay> createState() => _DraggableAiOverlayState();
}

class _DraggableAiOverlayState extends State<_DraggableAiOverlay> {
  double _right = 16;
  double _bottom = 16;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxRight = (constraints.maxWidth - 72).clamp(16.0, double.infinity);
        final maxBottom = (constraints.maxHeight - 72).clamp(16.0, double.infinity);
        final clampedRight = _right.clamp(8.0, maxRight);
        final clampedBottom = _bottom.clamp(8.0, maxBottom);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: clampedRight,
              bottom: clampedBottom,
              child: GestureDetector(
                key: const Key('draggable_ai_bubble'),
                onPanUpdate: (details) {
                  setState(() {
                    _right = (clampedRight - details.delta.dx).clamp(8.0, maxRight);
                    _bottom = (clampedBottom - details.delta.dy).clamp(8.0, maxBottom);
                  });
                },
                child: AiFloatingBubble(
                  onOpenFullScreen: widget.onOpenFullScreen,
                  scrollProgress: widget.scrollProgress,
                  showBackToTop: widget.showBackToTop,
                  onBackToTop: widget.onBackToTop,
                  isDesktopWide: widget.isDesktopWide,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
