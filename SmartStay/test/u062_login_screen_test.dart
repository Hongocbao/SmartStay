import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/screens/auth/login_screen.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

void main() {
  Widget buildHost({required ThemeData theme}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ChangeNotifierProvider<ThemeController>(create: (_) => ThemeController()),
      ],
      child: MaterialApp(
        theme: theme,
        home: const LoginScreen(),
      ),
    );
  }

  testWidgets(
      'u062 LoginScreen renders SmartStay UI, toggles password eye, validates empty submit, and fits 375x812 Dark Mode',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildHost(theme: SmartStayTheme.dark()));
    await tester.pumpAndSettle();

    expect(find.text('Chào mừng trở lại'), findsOneWidget);
    expect(
      find.text('Đăng nhập hệ thống quản lý lưu trú SmartStay'),
      findsOneWidget,
    );
    expect(find.text('Quên mật khẩu?'), findsOneWidget);
    expect(find.text('Đăng ký ngay'), findsOneWidget);
    // Ensure zero Lumen demo data
    expect(find.textContaining('seoyeon@example.com'), findsNothing);
    expect(find.textContaining('lumen2026'), findsNothing);

    // Password starts obscured -> tap eye toggle -> becomes visible
    final pwFieldBefore = tester.widget<TextField>(
      find.byKey(const Key('u062_password_field')),
    );
    expect(pwFieldBefore.obscureText, isTrue);

    await tester.tap(find.byKey(const Key('u062_eye_toggle')));
    await tester.pumpAndSettle();

    final pwFieldAfter = tester.widget<TextField>(
      find.byKey(const Key('u062_password_field')),
    );
    expect(pwFieldAfter.obscureText, isFalse);

    // Submitting empty form triggers inline error + shake cleanly
    await tester.tap(find.byKey(const Key('u062_submit_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('u062_error_text')), findsOneWidget);

    // Smooth single-card switch: Đăng nhập -> Đăng ký -> Đăng nhập (~400ms)
    await tester.ensureVisible(find.byKey(const Key('u062_switch_to_register')));
    await tester.tap(find.byKey(const Key('u062_switch_to_register')));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Tạo tài khoản SmartStay'), findsOneWidget);
    expect(find.byKey(const Key('u062_reg_role_CuDan')), findsOneWidget);
    expect(find.byKey(const Key('u062_reg_staff_code')), findsNothing);

    // Switching to Ban Quản lý reveals internal verification code input
    await tester.tap(find.byKey(const Key('u062_reg_role_QuanLy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('u062_reg_staff_code')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('u062_switch_to_login')));
    await tester.tap(find.byKey(const Key('u062_switch_to_login')));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Chào mừng trở lại'), findsOneWidget);
  });
}
