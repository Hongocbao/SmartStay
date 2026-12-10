import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/home/home_screen.dart';
import 'package:smartstay/screens/invoice/invoice_list_screen.dart';
import 'package:smartstay/screens/profile/profile_screen.dart';
import 'package:smartstay/screens/resident_services/resident_services_screen.dart';
import 'package:smartstay/screens/ticket/ticket_list_screen.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

const List<String> _forbiddenDemoStrings = [
  'P.305',
  'HD-2026-0305',
  'HĐ-2026-0305',
  'HĐ-2026-10-305',
  '4.159.000',
  'Hồ Ngọc Bảo',
  'Nguyễn Dương Bảo',
  'Trần Hoàng Gia Bảo',
  '079203001234',
  '091827364509',
  'Điện Biên Phủ',
  'Hồ Văn Minh',
];

void _assertNoDemoLeak(WidgetTester tester, String screenName) {
  final allTexts = tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .join('\n');
  for (final forbidden in _forbiddenDemoStrings) {
    expect(
      allTexts.contains(forbidden),
      isFalse,
      reason: '$screenName leaked forbidden demo string "$forbidden"!',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  UserModel createRoomlessUser() => UserModel(
    userId: 999,
    username: 'newuser99',
    email: 'newuser99@gmail.com',
    phone: '0911223344',
    fullName: 'Nguyễn Minh Khôi',
    role: 'Cư dân',
    backendRole: 'CuDan',
    roomCode: null,
    residentProfile: ResidentProfile(
      residentId: 999,
      roomCode: '',
      buildingName: '',
      floorNumber: 0,
      dateOfBirth: null,
      gender: '',
      idCardNumber: '079299887766',
      permanentAddress: '',
      emergencyContactName: '',
      emergencyContactPhone: '',
    ),
  );

  group('CHUA_CO_PHONG Isolation & Empty States', () {
    test('UserModel.hasAssignedRoom rejects null, empty, and CHUA_CO_PHONG', () {
      expect(UserModel.isValidRoomCode(null), isFalse);
      expect(UserModel.isValidRoomCode(''), isFalse);
      expect(UserModel.isValidRoomCode('CHUA_CO_PHONG'), isFalse);
      expect(UserModel.isValidRoomCode('chua_co_phong'), isFalse);
      expect(UserModel.isValidRoomCode('P.---'), isFalse);
      expect(UserModel.isValidRoomCode('P.202'), isTrue);

      final user = createRoomlessUser();
      expect(user.hasAssignedRoom, isFalse);
      expect(user.assignedRoomCode, isNull);
      expect(user.effectiveRoomCode, 'Chưa có phòng');
    });

    test('InvoiceProvider returns empty list for CHUA_CO_PHONG resident', () {
      final invProv = InvoiceProvider();
      addTearDown(invProv.dispose);
      invProv.setActiveRoom('CHUA_CO_PHONG');
      expect(invProv.hasAssignedRoom, isFalse);
      expect(invProv.invoices, isEmpty);
      expect(invProv.currentUnpaidInvoice, isNull);
    });

    testWidgets(
      'HomeScreen, ProfileScreen, InvoiceListScreen, TicketListScreen & ResidentServicesScreen show clean Empty States without P.305 leaks',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = AuthProvider();
        final inv = InvoiceProvider();
        final tickets = TicketProvider();
        final comm = CommunityProvider();
        final admin = AdminProvider();
        final theme = ThemeController();
        addTearDown(auth.dispose);
        addTearDown(inv.dispose);
        addTearDown(tickets.dispose);
        addTearDown(comm.dispose);
        addTearDown(admin.dispose);
        addTearDown(theme.dispose);

        final roomlessUser = createRoomlessUser();
        auth.setSessionForTest(user: roomlessUser, contract: null, roommates: const []);
        inv.setActiveRoom(null);

        int? lastNavigatedTab;

        Widget wrap(Widget child) => MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<InvoiceProvider>.value(value: inv),
            ChangeNotifierProvider<TicketProvider>.value(value: tickets),
            ChangeNotifierProvider<CommunityProvider>.value(value: comm),
            ChangeNotifierProvider<AdminProvider>.value(value: admin),
            ChangeNotifierProvider<ThemeController>.value(value: theme),
          ],
          child: MaterialApp(home: child),
        );

        final overflowErrors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details.exceptionAsString().contains('overflowed') ||
              details.exceptionAsString().contains('RenderFlex')) {
            overflowErrors.add(details);
          }
          prevOnError?.call(details);
        };

        try {
          // 1. HomeScreen
          await tester.pumpWidget(
            wrap(HomeScreen(onNavigateTab: (idx) => lastNavigatedTab = idx)),
          );
          await tester.pump();
          expect(find.text('Bạn chưa có phòng lưu trú'), findsOneWidget);
          expect(find.text('Khám Phá & Thuê Phòng'), findsOneWidget);
          _assertNoDemoLeak(tester, 'HomeScreen');
          await tester.tap(find.text('Khám Phá & Thuê Phòng'));
          await tester.pump();
          expect(lastNavigatedTab, 7);

          // 2. ProfileScreen
          await tester.pumpWidget(
            wrap(ProfileScreen(onNavigateTab: (idx) => lastNavigatedTab = idx)),
          );
          await tester.pump();
          expect(find.text('Nguyễn Minh Khôi'), findsOneWidget);
          expect(find.text('079299887766'), findsOneWidget);
          expect(find.text('Chưa cập nhật'), findsAtLeastNWidgets(2));
          expect(find.text('Chưa có hợp đồng hiệu lực'), findsOneWidget);
          expect(find.text('Danh mục tài sản bàn giao kiểm kê'), findsNothing);
          _assertNoDemoLeak(tester, 'ProfileScreen');

          // 3. InvoiceListScreen
          await tester.pumpWidget(
            wrap(InvoiceListScreen(onNavigateTab: (idx) => lastNavigatedTab = idx)),
          );
          await tester.pump();
          expect(find.text('Bạn chưa có phòng lưu trú'), findsOneWidget);
          expect(find.text('Khám Phá & Thuê Phòng'), findsOneWidget);
          _assertNoDemoLeak(tester, 'InvoiceListScreen');

          // 4. TicketListScreen
          await tester.pumpWidget(
            wrap(TicketListScreen(onNavigateTab: (idx) => lastNavigatedTab = idx)),
          );
          await tester.pump();
          expect(find.text('Bạn chưa có phòng lưu trú'), findsOneWidget);
          expect(find.text('Khám Phá & Thuê Phòng'), findsOneWidget);
          _assertNoDemoLeak(tester, 'TicketListScreen');

          // 5. ResidentServicesScreen (Tab 0: Chia Tiền Phòng Ở Ghép)
          await tester.pumpWidget(
            wrap(
              ResidentServicesScreen(
                initialTab: 0,
                onNavigateTab: (idx) => lastNavigatedTab = idx,
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('Bạn chưa có phòng lưu trú'), findsOneWidget);
          expect(find.text('Khám Phá & Thuê Phòng'), findsOneWidget);
          _assertNoDemoLeak(tester, 'ResidentServicesScreen(Tab0)');

          // Clean unmount so ResidentServicesScreen timer cancels cleanly
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = prevOnError;
        }

        expect(
          overflowErrors,
          isEmpty,
          reason: overflowErrors.map((e) => e.exceptionAsString()).join('\n'),
        );
      },
    );
  });
}
