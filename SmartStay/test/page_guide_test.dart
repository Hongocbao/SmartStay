import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/smartstay_page_guide.dart';

void main() {
  group('SmartStayPageGuideCatalog', () {
    test('resolves distinct contextual guides for all 4 Resident Services tabs', () {
      final tabGuides = [
        for (var tab = 0; tab < 4; tab++)
          SmartStayPageGuideCatalog.resolve(
            isAdmin: false,
            isTechnician: false,
            hasAssignedRoom: true,
            screenIndex: 2,
            residentServiceTab: tab,
            roomCode: 'P.305',
          ),
      ];

      expect(tabGuides.map((g) => g.id).toSet().length, 4);
      expect(tabGuides[0].title, contains('Chia tiền'));
      expect(tabGuides[1].title, contains('Quét công tơ'));
      expect(tabGuides[2].title, contains('Vé khách'));
      expect(tabGuides[3].title, contains('Chợ đồ cũ'));
      for (final g in tabGuides) {
        expect(g.roleLabel, 'Cư dân · P.305');
        expect(g.steps.length, greaterThanOrEqualTo(3));
        expect(g.tip.trim(), isNotEmpty);
      }
    });

    test('resolves role-specific guides for Roomless, Admin and Technician', () {
      final roomless = SmartStayPageGuideCatalog.resolve(
        isAdmin: false,
        isTechnician: false,
        hasAssignedRoom: false,
        screenIndex: 7,
      );
      expect(roomless.id, 'roomless_discovery');
      expect(roomless.roleLabel, contains('Chưa có phòng'));

      final adminIot = SmartStayPageGuideCatalog.resolve(
        isAdmin: true,
        isTechnician: false,
        hasAssignedRoom: true,
        screenIndex: 3,
      );
      expect(adminIot.id, 'admin_iot');
      expect(adminIot.title, contains('Khóa IoT'));

      final techDevices = SmartStayPageGuideCatalog.resolve(
        isAdmin: false,
        isTechnician: true,
        hasAssignedRoom: true,
        screenIndex: 1,
      );
      expect(techDevices.id, 'tech_devices');
      expect(techDevices.title, contains('Chỉ xem'));
      expect(techDevices.roleLabel, 'Kỹ thuật viên');
    });

    test('every Admin, Technician and Resident screen index has steps and tip', () {
      for (var i = 0; i <= 10; i++) {
        final g = SmartStayPageGuideCatalog.resolve(
          isAdmin: true,
          isTechnician: false,
          hasAssignedRoom: true,
          screenIndex: i,
        );
        expect(g.steps, isNotEmpty, reason: 'Admin screen $i missing steps');
        expect(g.tip, isNotEmpty, reason: 'Admin screen $i missing tip');
      }
      for (var i = 0; i <= 3; i++) {
        final g = SmartStayPageGuideCatalog.resolve(
          isAdmin: false,
          isTechnician: true,
          hasAssignedRoom: true,
          screenIndex: i,
        );
        expect(g.steps, isNotEmpty, reason: 'Technician screen $i missing steps');
      }
      for (var i = 0; i <= 8; i++) {
        final g = SmartStayPageGuideCatalog.resolve(
          isAdmin: false,
          isTechnician: false,
          hasAssignedRoom: true,
          screenIndex: i,
        );
        expect(g.steps, isNotEmpty, reason: 'Resident screen $i missing steps');
      }
    });
  });

  group('showSmartStayPageGuide widget', () {
    testWidgets('steps forward, backward, and closes cleanly on Desktop Light Mode',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final guide = SmartStayPageGuideCatalog.resolve(
        isAdmin: false,
        isTechnician: false,
        hasAssignedRoom: true,
        screenIndex: 1,
        roomCode: 'P.305',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  key: const Key('open_guide_btn'),
                  onPressed: () => showSmartStayPageGuide(ctx, guide: guide),
                  child: const Text('Mở hướng dẫn'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_guide_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Hóa đơn & VietQR'), findsOneWidget);
      expect(find.text('Bước 1 / 3'), findsOneWidget);
      expect(find.text('Bước tiếp theo'), findsOneWidget);

      await tester.tap(find.byKey(const Key('page_guide_next_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Bước 2 / 3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('page_guide_next_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Bước 3 / 3'), findsOneWidget);
      expect(find.text('Đã hiểu'), findsOneWidget);

      await tester.tap(find.byKey(const Key('page_guide_prev_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Bước 2 / 3'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('page_guide_step_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('page_guide_step_2')));
      await tester.pumpAndSettle();
      expect(find.text('Đã hiểu'), findsOneWidget);

      await tester.tap(find.byKey(const Key('page_guide_next_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Hóa đơn & VietQR'), findsNothing);
    });

    testWidgets('renders bottom sheet without overflow on Mobile 390x844 Dark Mode and passes a11y checks',
        (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final guide = SmartStayPageGuideCatalog.resolve(
        isAdmin: false,
        isTechnician: false,
        hasAssignedRoom: true,
        screenIndex: 8,
        roomCode: 'P.305',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  key: const Key('open_guide_mobile_btn'),
                  onPressed: () => showSmartStayPageGuide(ctx, guide: guide),
                  child: const Text('Mở hướng dẫn'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_guide_mobile_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Bạn bè & Nhắn tin'), findsOneWidget);
      expect(find.text('Bước 1 / 3'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}
