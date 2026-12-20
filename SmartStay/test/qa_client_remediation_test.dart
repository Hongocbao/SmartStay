import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/announcement_model.dart';
import 'package:smartstay/models/invoice_model.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/room_discovery_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/main_layout.dart';
import 'package:smartstay/screens/resident_services/resident_services_screen.dart';
import 'package:smartstay/screens/social/resident_social_screen.dart';
import 'package:smartstay/services/invoice_data_service.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/services/system_config.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';
import 'package:smartstay/widgets/ai_message_rich_blocks.dart';
import 'package:smartstay/widgets/u443_payment_method_selector.dart';
import 'package:smartstay/widgets/vietqr_image_box.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  UserModel makeResident({int userId = 501, String? roomCode = 'P.305'}) {
    return UserModel(
      userId: userId,
      username: 'cudan$userId',
      email: 'cudan$userId@smartstay.vn',
      phone: '0911000501',
      fullName: 'Hồ Ngọc Bảo',
      role: 'Cư dân',
      backendRole: 'CuDan',
      roomCode: roomCode,
      residentProfile: ResidentProfile(
        residentId: userId,
        roomCode: roomCode ?? '',
        buildingName: roomCode != null ? 'Tòa nhà A' : '',
        floorNumber: roomCode != null ? 3 : 0,
        dateOfBirth: null,
        gender: 'Nam',
        idCardNumber: '079200000501',
        permanentAddress: 'TP.HCM',
        emergencyContactName: '',
        emergencyContactPhone: '',
      ),
    );
  }

  group('VietQR Proxy & Local Fallback', () {
    test('SystemConfig.vietQrUrl routes through /vietqr/image and never img.vietqr.io', () {
      final config = SystemConfig();
      final url = config.vietQrUrl(
        amount: 4159000,
        content: 'TT HD-202612-P305',
      );
      expect(url, contains('/vietqr/image'));
      expect(url.toLowerCase(), isNot(contains('img.vietqr.io')));

      final rewritten = config.resolveProxyQrUrl(
        'https://img.vietqr.io/image/MB-0389999888-compact2.png?amount=1000',
        amount: 4159000,
        content: 'TT HD-202612-P305',
      );
      expect(rewritten, contains('/vietqr/image'));
      expect(rewritten.toLowerCase(), isNot(contains('img.vietqr.io')));
    });

    testWidgets('VietQrImageBox renders local CustomPainter fallback when URL is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.light(),
          home: const Scaffold(
            body: Center(
              child: VietQrImageBox(
                imageUrl: '',
                qrPayload: 'SMARTSTAY_FALLBACK_P305',
                size: 160,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('vietqr_local_fallback')), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
    });
  });

  group('Room Code Normalization & Privacy / Dedup Defenses', () {
    test('RoomDiscoveryProvider.normalizeRoomCode never produces P.B.501 or P.C.401', () {
      expect(RoomDiscoveryProvider.normalizeRoomCode('B.501'), 'B.501');
      expect(RoomDiscoveryProvider.normalizeRoomCode('P.B.501'), 'B.501');
      expect(RoomDiscoveryProvider.normalizeRoomCode('p.c.401'), 'C.401');
      expect(RoomDiscoveryProvider.normalizeRoomCode('P.305'), 'P.305');
      expect(RoomDiscoveryProvider.normalizeRoomCode('305'), 'P.305');
    });

    test('CommunityProvider.filterAnnouncementsForUser isolates CaNhan notices per currentUserId', () {
      final now = DateTime(2026, 12, 20, 10, 0);
      final raw = [
        AnnouncementModel(
          announcementId: 1,
          title: 'Thông báo chung toàn tòa nhà',
          content: 'Lịch bảo trì thang máy',
          scope: 'Toàn tòa nhà',
          createdAt: now,
        ),
        AnnouncementModel(
          announcementId: 2,
          title: 'Thông báo riêng của 501',
          content: 'Hóa đơn P.305',
          scope: 'CaNhan',
          recipientUserId: 501,
          createdAt: now,
        ),
        AnnouncementModel(
          announcementId: 3,
          title: 'Thông báo DKP của tài khoản khác',
          content: 'Không được lộ sang 501',
          scope: 'CaNhan',
          recipientUserId: 999,
          createdAt: now,
        ),
        AnnouncementModel(
          announcementId: 4,
          title: 'Thông báo cá nhân thiếu recipientUserId',
          content: 'Cũng phải chặn đối với cư dân',
          scope: 'Cá nhân',
          recipientUserId: null,
          createdAt: now,
        ),
        // Bản ghi trùng announcementId = 2
        AnnouncementModel(
          announcementId: 2,
          title: 'Thông báo riêng của 501 (trùng)',
          content: 'Hóa đơn P.305',
          scope: 'CaNhan',
          recipientUserId: 501,
          createdAt: now,
        ),
      ];

      final forResident501 = CommunityProvider.filterAnnouncementsForUser(
        raw,
        currentUserId: 501,
        isStaff: false,
      );
      expect(forResident501.map((e) => e.announcementId).toList(), [1, 2]);

      final forStaff = CommunityProvider.filterAnnouncementsForUser(
        raw,
        currentUserId: 1,
        isStaff: true,
      );
      expect(forStaff.map((e) => e.announcementId).toList(), [1, 2, 3, 4]);
    });

    test('InvoiceDataService.deduplicateInvoices removes duplicate bills and duplicate items', () {
      final month = DateTime(2026, 12, 1);
      final due = DateTime(2026, 12, 15);
      final dupItems = [
        InvoiceItemModel(
          itemId: 11,
          itemType: 'TienPhong',
          description: 'Tiền phòng P.305',
          quantity: 1,
          unitPrice: 3800000,
          amount: 3800000,
        ),
        InvoiceItemModel(
          itemId: 11,
          itemType: 'TienPhong',
          description: 'Tiền phòng P.305',
          quantity: 1,
          unitPrice: 3800000,
          amount: 3800000,
        ),
      ];
      final invA = InvoiceModel(
        invoiceId: 101,
        invoiceCode: 'HD-202612-P305',
        roomCode: 'P.305',
        billingMonth: month,
        issueDate: month,
        dueDate: due,
        roomPrice: 3800000,
        electricPrice: 259000,
        waterPrice: 100000,
        servicePrice: 0,
        totalAmount: 4159000,
        qrContent: 'HD-202612-P305',
        urlVietQr: '',
        status: 'Chờ thanh toán',
        items: dupItems,
      );
      final invDupPeriod = invA.copyWith(invoiceId: 102);

      final result = InvoiceDataService.deduplicateInvoices([invA, invDupPeriod]);
      expect(result.length, 1);
      expect(result.first.items.length, 1);
      expect(result.first.totalAmount, 4159000);
    });
  });

  group('AI Markdown Bold Rendering', () {
    testWidgets('AiMarkdownText renders bold **...** via RichText without leaking literal asterisks', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.light(),
          home: const Scaffold(
            body: AiMarkdownText(
              text: 'Hóa đơn **P.305** tổng **4.159.000 đ** mã `HD-202612-P305`.',
              style: TextStyle(fontSize: 13.5, color: Colors.black),
            ),
          ),
        ),
      );
      await tester.pump();

      final selectable = tester.widget<SelectableText>(find.byType(SelectableText));
      final rootSpan = selectable.textSpan!;
      final plainText = rootSpan.toPlainText();
      expect(plainText, 'Hóa đơn P.305 tổng 4.159.000 đ mã HD-202612-P305.');
      expect(plainText, isNot(contains('**')));
      expect(plainText, isNot(contains('`')));

      final boldSpans = (rootSpan.children ?? const <InlineSpan>[])
          .whereType<TextSpan>()
          .where((s) => s.style?.fontWeight == FontWeight.w700)
          .map((s) => s.text)
          .toList();
      expect(boldSpans, containsAll(['P.305', '4.159.000 đ']));
    });
  });

  group('U443 Payment Method Selector Highlight Layering', () {
    testWidgets('Border ring has transparent fill and zero boxShadow while halo renders underneath', (
      tester,
    ) async {
      for (final theme in [SmartStayTheme.light(), SmartStayTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: U443PaymentMethodSelector(
                  selected: SmartStayPaymentMethod.vietqr,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ringBox = tester.widget<DecoratedBox>(
          find.descendant(
            of: find.byKey(const Key('u443_border_ring')),
            matching: find.byType(DecoratedBox),
          ),
        );
        final ringDecoration = ringBox.decoration as BoxDecoration;
        expect(ringDecoration.color, Colors.transparent);
        expect(ringDecoration.boxShadow, isNull);
        expect(find.byKey(const Key('u443_halo_underlay')), findsOneWidget);

        // Đảm bảo Stack đặt underlay (index 0) trước Column (index 1) và border ring (index 2)
        final stack = tester.widget<Stack>(
          find.descendant(
            of: find.byType(U443PaymentMethodSelector),
            matching: find.byType(Stack),
          ).first,
        );
        expect(stack.children.length, 3);
        expect(stack.children[1], isA<Column>());
      }
    });
  });

  group('ResidentServicesScreen 4 Tabs & ReadOnly Previous Meter', () {
    testWidgets(
      'Restores all 4 tabs (Chia Tiền, AI Quét Công Tơ, Vé Khách IoT, Chợ Đồ Cũ SV), locks old meter fields, and warns immediately on reverse meter reading',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider()
          ..setSessionForTest(
            user: makeResident(roomCode: 'P.305'),
            contract: null,
            roommates: const [],
          );
        final inv = InvoiceProvider();
        final admin = AdminProvider();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(admin.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
              ChangeNotifierProvider<AdminProvider>.value(value: admin),
            ],
            child: MaterialApp(
              theme: SmartStayTheme.light(),
              home: const Scaffold(
                body: ResidentServicesScreen(initialTab: 1),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Cả 4 tab đều được gắn trên TabBar (nhãn gọn chuẩn mobile 390x844)
        expect(find.text('Chia tiền'), findsOneWidget);
        expect(find.text('Quét công tơ'), findsOneWidget);
        expect(find.text('Vé khách'), findsOneWidget);
        expect(find.text('Chợ đồ cũ'), findsOneWidget);

        // 2. Trên tab AI Quét Công Tơ: cuộn xuống vùng nhập chỉ số và kiểm tra 2 ô kỳ trước bị khóa readOnly = true
        final elecOldFinder = find.byKey(const Key('meter_electric_old_field'));
        final waterOldFinder = find.byKey(const Key('meter_water_old_field'));
        final verticalScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        await tester.scrollUntilVisible(
          elecOldFinder,
          300,
          scrollable: verticalScrollable.first,
        );
        expect(tester.widget<TextField>(elecOldFinder).readOnly, isTrue);
        await tester.scrollUntilVisible(
          waterOldFinder,
          200,
          scrollable: verticalScrollable.first,
        );
        expect(tester.widget<TextField>(waterOldFinder).readOnly, isTrue);

        // 3. Nhập chỉ số điện mới NHỎ HƠN chỉ số cũ -> cảnh báo đỏ hiện ngay lập tức
        final elecNewFinder = find.byKey(const Key('meter_electric_new_field'));
        await tester.ensureVisible(elecNewFinder);
        await tester.enterText(elecNewFinder, '100');
        await tester.pump();
        expect(find.byKey(const Key('meter_reverse_warning')), findsOneWidget);

        // 4. Chuyển sang 2 tab khôi phục (Vé khách & Chợ đồ cũ) không lỗi overflow
        final guestTab = find.text('Vé khách');
        await tester.ensureVisible(guestTab);
        await tester.tap(guestTab);
        await tester.pumpAndSettle();
        expect(find.textContaining('Digital Guest Pass'), findsOneWidget);

        final marketTab = find.text('Chợ đồ cũ');
        await tester.ensureVisible(marketTab);
        await tester.tap(marketTab);
        await tester.pumpAndSettle();
        expect(find.textContaining('Eco-Marketplace'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('ResidentSocialScreen Call History Tab & Sidebar Collapse Toggle Bounds', () {
    testWidgets('ResidentSocialScreen exposes Cuộc gọi tab for call history', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(roomCode: 'P.305'),
          contract: null,
          roommates: const [],
        );
      final social = SocialChatProvider()..setSocialStateForTest(rooms: const []);
      addTearDown(auth.dispose);
      addTearDown(social.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<SocialChatProvider>.value(value: social),
          ],
          child: MaterialApp(
            theme: SmartStayTheme.light(),
            home: const ResidentSocialScreen(),
          ),
        ),
      );
      await tester.pump();

      final callTab = find.byKey(const Key('social_call_history_tab'));
      expect(callTab, findsOneWidget);
      await tester.tap(callTab);
      await tester.pumpAndSettle();
      expect(find.text('Chưa có lịch sử cuộc gọi'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Desktop sidebar collapse toggle sits fully inside sidebar bounds without right-edge clipping', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider()
        ..setSessionForTest(
          user: makeResident(roomCode: 'P.305'),
          contract: null,
          roommates: const [],
        );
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

      final toggleFinder = find.byKey(const Key('u417_sidebar_toggle'));
      expect(toggleFinder, findsOneWidget);
      final toggleRect = tester.getRect(toggleFinder);
      // Expanded sidebar width is 240. Toggle must sit completely inside [0, 240].
      expect(toggleRect.left, greaterThanOrEqualTo(0));
      expect(toggleRect.right, lessThanOrEqualTo(240));

      // Collapse to rail (width 72) and ensure toggle still sits completely inside [0, 72]
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      final collapsedRect = tester.getRect(toggleFinder);
      expect(collapsedRect.left, greaterThanOrEqualTo(0));
      expect(collapsedRect.right, lessThanOrEqualTo(72));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
