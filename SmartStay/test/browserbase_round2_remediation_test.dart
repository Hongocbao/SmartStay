import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/ai_page_context_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/room_discovery_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/ai_chat/ai_chat_screen.dart';
import 'package:smartstay/screens/main_layout.dart';
import 'package:smartstay/screens/resident_services/resident_services_screen.dart';
import 'package:smartstay/services/api_service.dart';
import 'package:smartstay/services/api_transport.dart' as transport;
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/services/system_config.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';
import 'package:smartstay/utils/vietqr_emvco.dart';
import 'package:smartstay/widgets/vietqr_image_box.dart';

class _RebuildableServicesHost extends StatefulWidget {
  final int initialTab;
  const _RebuildableServicesHost({super.key, this.initialTab = 0});

  @override
  State<_RebuildableServicesHost> createState() =>
      _RebuildableServicesHostState();
}

class _RebuildableServicesHostState extends State<_RebuildableServicesHost> {
  int _rebuildCounter = 0;

  void triggerParentRebuild() {
    setState(() => _rebuildCounter++);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text('rebuild_$_rebuildCounter', style: const TextStyle(fontSize: 10)),
        Expanded(
          child: ResidentServicesScreen(initialTab: widget.initialTab),
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
    ApiService().authToken = null;
    ApiService().isConnectedToBackend = false;
  });

  UserModel makeUser({
    required int userId,
    required String username,
    required String fullName,
    required String role,
    required String backendRole,
    String? roomCode,
  }) {
    return UserModel(
      userId: userId,
      username: username,
      email: '$username@smartstay.vn',
      phone: '0901234567',
      fullName: fullName,
      role: role,
      backendRole: backendRole,
      roomCode: roomCode,
      residentProfile: backendRole == 'CuDan'
          ? ResidentProfile(
              residentId: userId,
              roomCode: roomCode ?? '',
              buildingName: roomCode != null ? 'Tòa nhà A' : '',
              floorNumber: roomCode != null ? 3 : 0,
              dateOfBirth: null,
              gender: 'Nam',
              idCardNumber: '079200000123',
              permanentAddress: 'TP.HCM',
              emergencyContactName: '',
              emergencyContactPhone: '',
            )
          : null,
    );
  }

  group('(a) ResidentServicesScreen does not jump tabs on parent rebuild', () {
    testWidgets(
      'Stays on tapped tab (Vé khách) when parent rebuilds with unchanged initialTab',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider(autoRestoreSession: false)
          ..setSessionForTest(
            user: makeUser(
              userId: 501,
              username: '2380600133',
              fullName: 'Hồ Ngọc Bảo',
              role: 'Cư dân',
              backendRole: 'CuDan',
              roomCode: 'P.305',
            ),
          );
        final inv = InvoiceProvider();
        final admin = AdminProvider();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(admin.dispose);

        final hostKey = GlobalKey<_RebuildableServicesHostState>();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
            ],
            child: MaterialApp(
              theme: SmartStayTheme.light(),
              home: Scaffold(
                body: _RebuildableServicesHost(key: hostKey, initialTab: 0),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Bấm sang tab 2: Vé khách (IoT)
        await tester.tap(find.text('Vé khách'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Digital Guest Pass'), findsOneWidget);

        // Giả lập parent rebuild nhiều lần (như khi cuộn / auto-sync) với initialTab vẫn = 0
        hostKey.currentState!.triggerParentRebuild();
        await tester.pumpAndSettle();
        hostKey.currentState!.triggerParentRebuild();
        await tester.pumpAndSettle();

        // Tab KHÔNG bị nhảy ngược về Chia tiền
        expect(find.text('rebuild_2'), findsOneWidget);
        expect(find.textContaining('Digital Guest Pass'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('(b) AuthProvider session persistence across F5 reload', () {
    test('Persists token & user when rememberMe=true, restores on fresh boot after F5, and clears on logout', () async {
      final firstAuth = AuthProvider(autoRestoreSession: false);
      addTearDown(firstAuth.dispose);

      firstAuth.setSessionForTest(
        user: makeUser(
          userId: 501,
          username: '2380600133',
          fullName: 'Hồ Ngọc Bảo',
          role: 'Cư dân',
          backendRole: 'CuDan',
          roomCode: 'P.305',
        ),
        token: 'jwt-test-session-token-p305',
        rememberMe: true,
      );
      expect(firstAuth.isAuthenticated, isTrue);
      expect(firstAuth.token, 'jwt-test-session-token-p305');
      expect(
        LocalStorageService.getString(AuthProvider.persistedSessionKey),
        isNotNull,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Giả lập F5 trên trình duyệt: xóa toàn bộ RAM, chỉ giữ SharedPreferences/localStorage
      LocalStorageService.resetForTest();
      await LocalStorageService.init();
      ApiService().authToken = null;

      final rebootedAuth = AuthProvider(autoRestoreSession: true);
      addTearDown(rebootedAuth.dispose);

      expect(rebootedAuth.isAuthenticated, isTrue);
      expect(rebootedAuth.user?.username, '2380600133');
      expect(rebootedAuth.assignedRoomCode, 'P.305');
      expect(rebootedAuth.token, 'jwt-test-session-token-p305');
      expect(ApiService().authToken, 'jwt-test-session-token-p305');

      // Đăng xuất -> xóa sạch phiên đã lưu và URL hash
      await rebootedAuth.logout();
      expect(rebootedAuth.isAuthenticated, isFalse);
      expect(
        LocalStorageService.getString(AuthProvider.persistedSessionKey),
        isNull,
      );

      LocalStorageService.resetForTest();
      await LocalStorageService.init();
      final afterLogoutAuth = AuthProvider(autoRestoreSession: true);
      addTearDown(afterLogoutAuth.dispose);
      expect(afterLogoutAuth.isAuthenticated, isFalse);
    });

    test('Does not persist session when rememberMe=false', () async {
      final auth = AuthProvider(autoRestoreSession: false);
      addTearDown(auth.dispose);

      auth.setSessionForTest(
        user: makeUser(
          userId: 501,
          username: '2380600133',
          fullName: 'Hồ Ngọc Bảo',
          role: 'Cư dân',
          backendRole: 'CuDan',
          roomCode: 'P.305',
        ),
        token: 'ephemeral-token',
        rememberMe: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        LocalStorageService.getString(AuthProvider.persistedSessionKey),
        isNull,
      );

      LocalStorageService.resetForTest();
      await LocalStorageService.init();
      final rebooted = AuthProvider(autoRestoreSession: true);
      addTearDown(rebooted.dispose);
      expect(rebooted.isAuthenticated, isFalse);
    });
  });

  group('(c) RBAC kythuat separation & Sidebar coverage', () {
    test('kythuat has isTechnician=true, isAdmin=false, isStaff=true (strict separation from Admin/QuanLy)', () {
      final auth = AuthProvider(autoRestoreSession: false);
      addTearDown(auth.dispose);

      auth.setSessionForTest(
        user: makeUser(
          userId: 3,
          username: 'kythuat',
          fullName: 'Kỹ Thuật Viên SmartStay',
          role: 'Kỹ thuật viên',
          backendRole: 'KyThuat',
        ),
      );
      expect(auth.isTechnician, isTrue);
      expect(auth.isAdmin, isFalse);
      expect(auth.isStaff, isTrue);
      expect(auth.isResident, isFalse);
      expect(auth.effectiveAiRoleMode, 'technician');

      // Kiểm chứng lại: Admin & QuanLy vẫn giữ isAdmin=true, isTechnician=false
      auth.setSessionForTest(
        user: makeUser(
          userId: 2,
          username: 'quanly',
          fullName: 'Ban Quản Lý',
          role: 'Quản lý vận hành',
          backendRole: 'QuanLy',
        ),
      );
      expect(auth.isAdmin, isTrue);
      expect(auth.isTechnician, isFalse);
      expect(auth.effectiveAiRoleMode, 'manager');
    });

    testWidgets(
      'MainLayout renders ONLY technician sidebar items for kythuat (no Finance/Contracts/Config)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider(autoRestoreSession: false)
          ..setSessionForTest(
            user: makeUser(
              userId: 3,
              username: 'kythuat',
              fullName: 'Kỹ Thuật Viên SmartStay',
              role: 'Kỹ thuật viên',
              backendRole: 'KyThuat',
            ),
          );
        final inv = InvoiceProvider();
        final tickets = TicketProvider();
        final comm = CommunityProvider();
        final ai = AiChatProvider();
        final aiCtx = AiPageContextProvider();
        final admin = AdminProvider();
        final discovery = RoomDiscoveryProvider();
        final social = SocialChatProvider();
        final theme = ThemeController();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(tickets.dispose);
        addTearDown(comm.dispose);
        addTearDown(ai.dispose);
        addTearDown(aiCtx.dispose);
        addTearDown(admin.dispose);
        addTearDown(discovery.dispose);
        addTearDown(social.dispose);
        addTearDown(theme.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeController>.value(value: theme),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<TicketProvider>.value(value: tickets),
              ChangeNotifierProvider<CommunityProvider>.value(value: comm),
              ChangeNotifierProvider<AiChatProvider>.value(value: ai),
              ChangeNotifierProvider<AiPageContextProvider>.value(value: aiCtx),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
              ChangeNotifierProvider<RoomDiscoveryProvider>.value(value: discovery),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: MaterialApp(
              theme: SmartStayTheme.light(),
              home: const MainLayout(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 4 mục dành cho Kỹ thuật viên
        expect(find.text('Sự cố Kanban'), findsWidgets);
        expect(find.text('Thiết bị theo phòng'), findsOneWidget);
        expect(find.text('Thông báo & Nội quy'), findsOneWidget);
        expect(find.text('Trợ lý SmartStay'), findsOneWidget);

        // TUYỆT ĐỐI KHÔNG hiển thị mục Quản trị / Tài chính / Hợp đồng / Cấu hình
        expect(find.text('Tài chính & VietQR'), findsNothing);
        expect(find.text('Hợp đồng & Cư dân'), findsNothing);
        expect(find.text('Cấu hình hệ thống'), findsNothing);
        expect(find.text('Đăng phòng & Video Tour'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Resident sidebar exposes Vé khách (IoT) & Chợ đồ cũ SV and restores route from URL hash',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Giả lập F5 khi đang đứng ở #/tien-ich?tab=3 (Chợ đồ cũ SV)
        transport.writeUrlHash('#/tien-ich?tab=3');

        final auth = AuthProvider(autoRestoreSession: false)
          ..setSessionForTest(
            user: makeUser(
              userId: 501,
              username: '2380600133',
              fullName: 'Hồ Ngọc Bảo',
              role: 'Cư dân',
              backendRole: 'CuDan',
              roomCode: 'P.305',
            ),
          );
        final inv = InvoiceProvider();
        final tickets = TicketProvider();
        final comm = CommunityProvider();
        final ai = AiChatProvider();
        final aiCtx = AiPageContextProvider();
        final admin = AdminProvider();
        final discovery = RoomDiscoveryProvider();
        final social = SocialChatProvider();
        final theme = ThemeController();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(tickets.dispose);
        addTearDown(comm.dispose);
        addTearDown(ai.dispose);
        addTearDown(aiCtx.dispose);
        addTearDown(admin.dispose);
        addTearDown(discovery.dispose);
        addTearDown(social.dispose);
        addTearDown(theme.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeController>.value(value: theme),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<TicketProvider>.value(value: tickets),
              ChangeNotifierProvider<CommunityProvider>.value(value: comm),
              ChangeNotifierProvider<AiChatProvider>.value(value: ai),
              ChangeNotifierProvider<AiPageContextProvider>.value(value: aiCtx),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
              ChangeNotifierProvider<RoomDiscoveryProvider>.value(value: discovery),
              ChangeNotifierProvider<SocialChatProvider>.value(value: social),
            ],
            child: MaterialApp(
              theme: SmartStayTheme.light(),
              home: const MainLayout(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Khám phá phòng'), findsOneWidget);
        expect(find.text('Vé khách (IoT)'), findsOneWidget);
        expect(find.text('Chợ đồ cũ SV'), findsWidgets);
        // Xác nhận F5 giữ đúng màn Chợ đồ cũ SV từ URL hash
        expect(transport.readUrlHash(), '#/tien-ich?tab=3');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('(d) Split-bill latest period, EMVCo VietQR & Real AI status badge', () {
    test('ApiService.buildCurrentSplitBillEndpoint does NOT hardcode 2026-10', () {
      final endpoint = ApiService.buildCurrentSplitBillEndpoint(
        roomCode: 'P.305',
      );
      expect(endpoint, '/split-bills/current?roomCode=P.305');
      expect(endpoint, isNot(contains('2026-10')));

      final withExplicitPeriod = ApiService.buildCurrentSplitBillEndpoint(
        roomCode: 'P.305',
        period: '2026-12',
      );
      expect(withExplicitPeriod, '/split-bills/current?period=2026-12&roomCode=P.305');
    });

    testWidgets('VietQrEmvCo builds valid CRC-16/CCITT-FALSE payload & VietQrImageBox draws QrImageView', (
      tester,
    ) async {
      final payload = SystemConfig().buildVietQrPayload(
        amount: 4159000,
        content: 'HD-202612-P305 P305',
      );
      expect(payload.startsWith('000201'), isTrue);
      expect(VietQrEmvCo.isValidEmvCoPayload(payload), isTrue);

      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.light(),
          home: Scaffold(
            body: Center(
              child: VietQrImageBox(
                imageUrl: SystemConfig().vietQrUrl(
                  amount: 4159000,
                  content: 'HD-202612-P305 P305',
                ),
                qrPayload: 'HD-202612-P305|4159000',
                emvPayload: payload,
                size: 180,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('vietqr_emvco_qr')), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('AiChatScreen does not hardcode Gemini 1.5 Pro badge', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider(autoRestoreSession: false)
        ..setSessionForTest(
          user: makeUser(
            userId: 501,
            username: '2380600133',
            fullName: 'Hồ Ngọc Bảo',
            role: 'Cư dân',
            backendRole: 'CuDan',
            roomCode: 'P.305',
          ),
        );
      final ai = AiChatProvider();
      final aiCtx = AiPageContextProvider();
      addTearDown(auth.dispose);
      addTearDown(ai.dispose);
      addTearDown(aiCtx.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<AiChatProvider>.value(value: ai),
            ChangeNotifierProvider<AiPageContextProvider>.value(value: aiCtx),
          ],
          child: MaterialApp(
            theme: SmartStayTheme.light(),
            home: const AiChatScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('ai_llm_status_badge')), findsOneWidget);
      expect(find.textContaining('Gemini 1.5 Pro'), findsNothing);
      expect(find.text('Chế độ RAG dự phòng'), findsOneWidget);
    });
  });
}
