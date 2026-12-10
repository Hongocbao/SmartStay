import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/social_chat_models.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/room_discovery_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/discovery/room_discovery_screen.dart';
import 'package:smartstay/screens/main_layout.dart';
import 'package:smartstay/screens/social/resident_social_screen.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  UserModel makeResident({String? roomCode}) => UserModel(
        userId: 501,
        username: 'cudan501',
        email: 'cudan501@smartstay.vn',
        phone: '0911000501',
        fullName: 'Trần Văn Nam',
        role: 'Cư dân',
        backendRole: 'CuDan',
        roomCode: roomCode,
        residentProfile: ResidentProfile(
          residentId: 501,
          roomCode: roomCode ?? '',
          buildingName: roomCode != null ? 'Tòa nhà B' : '',
          floorNumber: roomCode != null ? 2 : 0,
          dateOfBirth: null,
          gender: '',
          idCardNumber: '079200000501',
          permanentAddress: '',
          emergencyContactName: '',
          emergencyContactPhone: '',
        ),
      );

  group('Room RBAC Sidebar & Auto-Unlock', () {
    testWidgets(
      'CHUA_CO_PHONG defaults to RoomDiscoveryScreen, shows only 5 allowed sidebar items, and auto-unlocks all 10 items once room is assigned',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider();
        final inv = InvoiceProvider();
        final tickets = TicketProvider();
        final comm = CommunityProvider();
        final ai = AiChatProvider();
        final admin = AdminProvider();
        final discovery = RoomDiscoveryProvider();
        final social = SocialChatProvider();
        final theme = ThemeController();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(tickets.dispose);
        addTearDown(comm.dispose);
        addTearDown(ai.dispose);
        addTearDown(admin.dispose);
        addTearDown(discovery.dispose);
        addTearDown(social.dispose);
        addTearDown(theme.dispose);

        auth.setSessionForTest(
          user: makeResident(roomCode: null),
          contract: null,
          roommates: const [],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeController>.value(value: theme),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<TicketProvider>.value(value: tickets),
              ChangeNotifierProvider<CommunityProvider>.value(value: comm),
              ChangeNotifierProvider<AiChatProvider>.value(value: ai),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
              ChangeNotifierProvider<RoomDiscoveryProvider>.value(
                value: discovery,
              ),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: const MaterialApp(home: MainLayout()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Default screen for CHUA_CO_PHONG is Khám Phá & Thuê Phòng
        expect(find.byType(RoomDiscoveryScreen), findsOneWidget);

        // 2. Sidebar contains ONLY the 5 allowed items (editorial-utility labels)
        expect(find.text('Khám phá & Thuê phòng'), findsAtLeastNWidgets(1));
        expect(find.text('Tổng quan'), findsOneWidget);
        expect(find.text('Trợ lý SmartStay'), findsAtLeastNWidgets(1));
        expect(find.text('Thông báo & Nội quy'), findsOneWidget);
        expect(find.text('Hồ sơ & Hợp đồng'), findsOneWidget);

        // 3. Locked resident-only items are completely hidden from Sidebar
        expect(find.text('Hóa đơn & VietQR'), findsNothing);
        expect(find.text('Chia tiền phòng'), findsNothing);
        expect(find.text('Ghi chỉ số điện nước'), findsNothing);
        expect(find.text('Báo sự cố'), findsNothing);
        expect(find.text('Bạn bè & Nhắn tin'), findsNothing);

        // 3b. Verify decorative DB/AI cliché chrome is completely removed
        expect(find.textContaining('Supabase Realtime'), findsNothing);
        expect(find.textContaining('Supabase PostgreSQL'), findsNothing);
        expect(find.text('Đột phá 2026'), findsNothing);

        // 4. Simulate Admin approving room P.202 on Supabase
        auth.setSessionForTest(
          user: makeResident(roomCode: 'P.202'),
          contract: null,
          roommates: const [],
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // 5. All 10 sidebar items are now automatically unlocked!
        expect(find.text('Hóa đơn & VietQR'), findsOneWidget);
        expect(find.text('Chia tiền phòng'), findsOneWidget);
        expect(find.text('Ghi chỉ số điện nước'), findsOneWidget);
        expect(find.text('Báo sự cố'), findsOneWidget);
        expect(find.text('Bạn bè & Nhắn tin'), findsOneWidget);

        // Clean unmount so periodic timers are disposed
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('ResidentSocialScreen Privacy & Roomless Guard', () {
    testWidgets(
      'CHUA_CO_PHONG resident sees locked empty state if directly navigating to ResidentSocialScreen',
      (WidgetTester tester) async {
        final auth = AuthProvider();
        final social = SocialChatProvider();
        addTearDown(auth.dispose);
        addTearDown(social.dispose);

        auth.setSessionForTest(
          user: makeResident(roomCode: null),
          contract: null,
          roommates: const [],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: const MaterialApp(home: ResidentSocialScreen()),
          ),
        );
        await tester.pump();

        expect(
          find.text('Tính năng dành cho cư dân chính thức'),
          findsOneWidget,
        );
        expect(find.text('Cư dân trong hệ thống'), findsNothing);
      },
    );

    testWidgets(
      'Official resident on Tìm & Lời mời tab sees exact-phone guidance empty state instead of auto-listed users',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider();
        final social = SocialChatProvider();
        addTearDown(auth.dispose);
        addTearDown(social.dispose);

        auth.setSessionForTest(
          user: makeResident(roomCode: 'P.202'),
          contract: null,
          roommates: const [],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: const MaterialApp(home: ResidentSocialScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Switch to "Tìm & Lời mời" tab (3rd tab)
        await tester.tap(find.text('Tìm & Lời mời'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Nhập chính xác số điện thoại của cư dân để tìm và gửi lời mời kết bạn',
          ),
          findsOneWidget,
        );
        expect(find.text('Cư dân trong hệ thống'), findsNothing);
        expect(find.text('Lời mời kết bạn đã nhận'), findsOneWidget);
        expect(find.text('Lời mời đã gửi'), findsOneWidget);
        expect(social.searchResults, isEmpty);
        expect(social.hasSearched, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Tìm & Lời mời tab shows badge count, incoming requests (Chấp nhận/Từ chối), and outgoing requests (Hủy lời mời) even with empty search at 375px in Dark Mode',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider();
        final social = SocialChatProvider();
        addTearDown(auth.dispose);
        addTearDown(social.dispose);

        auth.setSessionForTest(
          user: makeResident(roomCode: 'P.202'),
          contract: null,
          roommates: const [],
        );
        social.setSocialStateForTest(
          incomingRequests: const [
            FriendshipItem(
              friendshipId: 88,
              userId: 502,
              fullName: 'Lê Minh Khôi',
              phone: '090***8899',
              roomCode: '',
              status: 'pending',
            ),
          ],
          outgoingRequests: const [
            FriendshipItem(
              friendshipId: 89,
              userId: 503,
              fullName: 'Phạm Thu Hà',
              phone: '091***3344',
              roomCode: '',
              status: 'pending',
            ),
          ],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: MaterialApp(
              theme: SmartStayTheme.dark(),
              home: const ResidentSocialScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Tab header displays count badge "Tìm & Lời mời (1)"
        expect(find.text('Tìm & Lời mời (1)'), findsOneWidget);

        await tester.tap(find.text('Tìm & Lời mời (1)'));
        await tester.pumpAndSettle();

        // Both sections are visible immediately even when search is empty
        expect(find.text('Lời mời kết bạn đã nhận'), findsOneWidget);
        expect(find.text('Lê Minh Khôi'), findsOneWidget);
        expect(find.text('Chấp nhận'), findsOneWidget);
        expect(find.text('Từ chối'), findsOneWidget);

        expect(find.text('Lời mời đã gửi'), findsOneWidget);
        expect(find.text('Phạm Thu Hà'), findsOneWidget);
        expect(find.text('Hủy lời mời'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Sidebar shows pending friend-request badge on Bạn bè & Nhắn tin when incomingRequests > 0',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider();
        final inv = InvoiceProvider();
        final tickets = TicketProvider();
        final comm = CommunityProvider();
        final ai = AiChatProvider();
        final admin = AdminProvider();
        final discovery = RoomDiscoveryProvider();
        final social = SocialChatProvider();
        final theme = ThemeController();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(tickets.dispose);
        addTearDown(comm.dispose);
        addTearDown(ai.dispose);
        addTearDown(admin.dispose);
        addTearDown(discovery.dispose);
        addTearDown(social.dispose);
        addTearDown(theme.dispose);

        auth.setSessionForTest(
          user: makeResident(roomCode: 'P.202'),
          contract: null,
          roommates: const [],
        );
        social.setSocialStateForTest(
          incomingRequests: const [
            FriendshipItem(
              friendshipId: 91,
              userId: 504,
              fullName: 'Nguyễn Gia Huy',
              phone: '093***1122',
              roomCode: '',
              status: 'pending',
            ),
            FriendshipItem(
              friendshipId: 92,
              userId: 505,
              fullName: 'Trần Thảo Vy',
              phone: '094***5566',
              roomCode: '',
              status: 'pending',
            ),
          ],
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeController>.value(value: theme),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<TicketProvider>.value(value: tickets),
              ChangeNotifierProvider<CommunityProvider>.value(value: comm),
              ChangeNotifierProvider<AiChatProvider>.value(value: ai),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
              ChangeNotifierProvider<RoomDiscoveryProvider>.value(
                value: discovery,
              ),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: const MaterialApp(home: MainLayout()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final badge = find.byKey(const Key('sidebar_social_request_badge'));
        expect(badge, findsOneWidget);
        expect(
          find.descendant(of: badge, matching: find.text('2')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
