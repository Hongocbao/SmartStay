import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/smartstay_app_download_dialog.dart';

void main() {
  testWidgets(
    'SmartStayAppDownloadDialog switches Desktop / Android (APK+QR) / iOS (free Safari+QR+sideload) cleanly in Light Mode',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.light(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showSmartStayAppDownloadDialog(
                    ctx,
                    initialTabIndex: 0,
                  ),
                  child: const Text('Mở tải app'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở tải app'));
      await tester.pumpAndSettle();

      // Desktop tab
      expect(find.byKey(const Key('smartstay_app_download_dialog')), findsOneWidget);
      expect(find.text('Tải ứng dụng SmartStay'), findsOneWidget);
      expect(find.byKey(const Key('desktop_install_pwa_btn')), findsOneWidget);
      expect(find.byKey(const Key('desktop_releases_btn')), findsOneWidget);

      // Android tab
      await tester.tap(find.byKey(const Key('download_tab_android')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('android_apk_qr')), findsOneWidget);
      expect(find.byKey(const Key('android_download_apk_btn')), findsOneWidget);
      expect(find.byKey(const Key('android_install_pwa_btn')), findsOneWidget);

      // iOS tab
      await tester.tap(find.byKey(const Key('download_tab_ios')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Miễn phí 100%'), findsOneWidget);
      expect(find.byKey(const Key('ios_safari_qr')), findsOneWidget);
      expect(find.byKey(const Key('ios_copy_link_btn')), findsOneWidget);

      // Expand free .IPA sideload note
      await tester.ensureVisible(find.byKey(const Key('ios_sideload_toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ios_sideload_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('AltStore'), findsWidgets);

      // Close cleanly
      await tester.tap(find.byKey(const Key('app_download_close_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('smartstay_app_download_dialog')), findsNothing);
    },
  );

  testWidgets(
    'SmartStayAppDownloadDialog fits 375x812 Dark Mode with zero overflow across all 3 tabs',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: SmartStayTheme.dark(),
          home: const Scaffold(
            body: SmartStayAppDownloadDialog(initialTabIndex: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('android_apk_qr')), findsOneWidget);
      await tester.tap(find.byKey(const Key('download_tab_ios')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ios_safari_qr')), findsOneWidget);
      await tester.tap(find.byKey(const Key('download_tab_desktop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desktop_install_pwa_btn')), findsOneWidget);
    },
  );
}
