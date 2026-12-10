import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/admin_provider.dart';
import 'package:smartstay/providers/ai_chat_provider.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/providers/community_provider.dart';
import 'package:smartstay/providers/invoice_provider.dart';
import 'package:smartstay/providers/room_discovery_provider.dart';
import 'package:smartstay/providers/social_chat_provider.dart';
import 'package:smartstay/providers/ticket_provider.dart';
import 'package:smartstay/screens/admin/admin_dashboard_screen.dart';
import 'package:smartstay/screens/ai_chat/ai_chat_screen.dart';
import 'package:smartstay/screens/community/community_screen.dart';
import 'package:smartstay/screens/home/home_screen.dart';
import 'package:smartstay/screens/profile/profile_screen.dart';
import 'package:smartstay/screens/resident_services/resident_services_screen.dart';
import 'package:smartstay/screens/social/resident_social_screen.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  group('WCAG 2.1 Contrast Ratios — Light & Dark Tokens', () {
    test('Light Mode separates canvas (#E2E8F0), dark slate sidebar (#0F172A), floor (#F8FAFC), card (#FFFFFF) and meets WCAG AA (>= 4.5:1)', () {
      expect(SmartStayColors.canvas, const Color(0xFFE2E8F0));
      expect(SmartStayColors.sidebarLight, const Color(0xFF0F172A));
      expect(SmartStayColors.floorGroupLight, const Color(0xFFF8FAFC));
      expect(SmartStayColors.surface, const Color(0xFFFFFFFF));

      // Clear separation between canvas, floor group, and card surface (anti-glare)
      expect(SmartStayColors.canvas != SmartStayColors.surface, isTrue);
      expect(SmartStayColors.canvas != SmartStayColors.floorGroupLight, isTrue);

      expect(_contrastRatio(SmartStayColors.ink, SmartStayColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.inkSecondary, SmartStayColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.inkMuted, SmartStayColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.ink, SmartStayColors.inputFillLight), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(Colors.white, SmartStayColors.accent), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.accent, SmartStayColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.priceLight, SmartStayColors.surface), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.purple, SmartStayColors.purpleSoft), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.success, SmartStayColors.successSoft), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(Colors.white, const Color(0xFF4F46E5)), greaterThanOrEqualTo(4.5));
    });

    test('Dark Mode uses deep slate canvas (#0B1120), slate cards (#1E293B), dark inputs (#0F172A) and meets WCAG AA (>= 4.5:1)', () {
      expect(SmartStayColors.bgDark, const Color(0xFF0B1120));
      expect(SmartStayColors.surfaceDark, const Color(0xFF1E293B));
      expect(SmartStayColors.inputFillDark, const Color(0xFF0F172A));

      // Text on cards (#1E293B)
      expect(_contrastRatio(SmartStayColors.textPrimaryDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.textSecondaryDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.textMutedDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));

      // Input text & label on input fill (#0F172A)
      expect(_contrastRatio(SmartStayColors.textPrimaryDark, SmartStayColors.inputFillDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.textMutedDark, SmartStayColors.inputFillDark), greaterThanOrEqualTo(4.5));

      // Accent / Secondary Buttons & Status Colors on Dark Card (#1E293B)
      expect(_contrastRatio(SmartStayColors.accentTextDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.successDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.warningDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(SmartStayColors.dangerDark, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(Colors.white, SmartStayColors.accentFillDark), greaterThanOrEqualTo(4.5));
    });

    test('SmartStayTheme.dark() defines dark InputDecorationTheme & transparent high-contrast OutlinedButtonTheme', () {
      final light = SmartStayTheme.light();
      final dark = SmartStayTheme.dark();
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0B1120));
      expect(dark.inputDecorationTheme.filled, isTrue);
      expect(dark.inputDecorationTheme.fillColor, const Color(0xFF0F172A));
      expect(dark.cardTheme.color, const Color(0xFF1E293B));

      // OutlinedButton must default to transparent so white-foreground outlined buttons on dark/colored banners never turn white-on-white
      expect(light.outlinedButtonTheme.style?.backgroundColor?.resolve({}), Colors.transparent);
      expect(dark.outlinedButtonTheme.style?.backgroundColor?.resolve({}), Colors.transparent);

      final outlinedFg = dark.outlinedButtonTheme.style?.foregroundColor?.resolve({});
      expect(outlinedFg, isNotNull);
      expect(_contrastRatio(outlinedFg!, SmartStayColors.surfaceDark), greaterThanOrEqualTo(4.5));
    });
  });

  group('Dark Mode Regression — ResidentServicesScreen (Ghi chỉ số điện nước) & Core Screens', () {
    UserModel makeActiveResident() => UserModel(
          userId: 305,
          username: 'hongocbao',
          email: 'bao@smartstay.vn',
          phone: '0901234567',
          fullName: 'Hồ Ngọc Bảo',
          role: 'Cư dân',
          backendRole: 'CuDan',
          roomCode: 'P.305',
          residentProfile: ResidentProfile(
            residentId: 305,
            roomCode: 'P.305',
            buildingName: 'Tòa nhà A',
            floorNumber: 3,
            dateOfBirth: null,
            gender: 'Nam',
            idCardNumber: '079203001234',
            permanentAddress: 'TP.HCM',
            emergencyContactName: 'Hồ Văn Minh',
            emergencyContactPhone: '0909999888',
          ),
        );

    testWidgets(
      'ResidentServicesScreen (Tab 1: Ghi chỉ số điện nước) renders with zero white-on-white surfaces and readable secondary buttons in Dark Mode',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 900);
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
        final theme = ThemeController()..setMode(ThemeMode.dark);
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
          user: makeActiveResident(),
          contract: null,
          roommates: const [],
        );

        Widget wrapDark(Widget child) => MultiProvider(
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
              child: MaterialApp(
                theme: SmartStayTheme.light(),
                darkTheme: SmartStayTheme.dark(),
                themeMode: ThemeMode.dark,
                home: child,
              ),
            );

        // 1. Ghi chỉ số điện nước (Tab 1)
        await tester.pumpWidget(
          wrapDark(const ResidentServicesScreen(initialTab: 1)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Verify no pure-white card Container leaked into Dark Mode
        final whiteBoxContainers = tester
            .widgetList<Container>(find.byType(Container))
            .where((c) {
              final dec = c.decoration;
              if (dec is BoxDecoration && dec.color == Colors.white) {
                return true;
              }
              return c.color == Colors.white;
            })
            .toList();
        expect(
          whiteBoxContainers,
          isEmpty,
          reason: 'Found hardcoded Colors.white containers in Dark Mode on ResidentServicesScreen!',
        );

        // Verify secondary buttons in Dark Mode have >= 4.5:1 contrast against dark surface (#1E293B)
        for (final btn in tester.widgetList<OutlinedButton>(find.byType(OutlinedButton))) {
          final fg = btn.style?.foregroundColor?.resolve({}) ??
              SmartStayTheme.dark().outlinedButtonTheme.style?.foregroundColor?.resolve({});
          if (fg != null) {
            expect(
              _contrastRatio(fg, SmartStayColors.surfaceDark),
              greaterThanOrEqualTo(4.5),
              reason: 'OutlinedButton foreground $fg fails WCAG 4.5:1 on Dark surface #1E293B',
            );
          }
        }

        // Verify core screens render cleanly in Dark Mode with zero white cards
        for (final screen in const <Widget>[
          HomeScreen(),
          ProfileScreen(),
          CommunityScreen(),
          ResidentSocialScreen(),
          AiChatScreen(),
          AdminDashboardScreen(),
        ]) {
          await tester.pumpWidget(wrapDark(screen));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          final leakedWhite = tester
              .widgetList<Container>(find.byType(Container))
              .where((c) {
                final dec = c.decoration;
                return (dec is BoxDecoration && dec.color == Colors.white) ||
                    c.color == Colors.white;
              })
              .toList();
          expect(
            leakedWhite,
            isEmpty,
            reason: 'Found hardcoded Colors.white container in Dark Mode on ${screen.runtimeType}',
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
