import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/providers/auth_provider.dart';
import 'package:smartstay/screens/auth/login_screen.dart';
import 'package:smartstay/services/api_service.dart';
import 'package:smartstay/services/api_transport.dart' as api_transport;
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/utils/provider_scope.dart';

void main() {
  Widget buildHost({required ThemeData theme, bool? residentOnlyMode}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => AuthProvider(
            autoRestoreSession: false,
            residentOnlyMode: residentOnlyMode,
          ),
        ),
        ChangeNotifierProvider<ThemeController>(create: (_) => ThemeController()),
      ],
      child: MaterialApp(
        theme: theme,
        home: const LoginScreen(),
      ),
    );
  }

  testWidgets(
      'u062 LoginScreen defaults to Resident-Only portal: hides Admin/Staff UI & links, toggles password eye, validates empty submit, and fits 375x812 Dark Mode',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildHost(theme: SmartStayTheme.dark()));
    await tester.pumpAndSettle();

    expect(find.text('Chào mừng trở lại'), findsOneWidget);
    expect(find.text('Đăng nhập ứng dụng Cư dân SmartStay'), findsOneWidget);
    expect(find.text('Quên mật khẩu?'), findsOneWidget);
    expect(find.text('Đăng ký ngay'), findsOneWidget);

    // Portal separation: hide all staff roles, staff demo chips & admin URLs
    expect(find.text('Ban Quản lý & Kỹ thuật'), findsNothing);
    expect(find.text('Admin'), findsNothing);
    expect(find.text('Quản lý'), findsNothing);
    expect(find.text('Kỹ thuật'), findsNothing);
    expect(find.textContaining('smartstay-admin'), findsNothing);
    expect(find.text('Cư dân P.305'), findsOneWidget);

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

    // Smooth single-card switch: Đăng nhập -> Đăng ký (Cư dân only) -> Đăng nhập
    await tester.ensureVisible(find.byKey(const Key('u062_switch_to_register')));
    await tester.tap(find.byKey(const Key('u062_switch_to_register')));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('Tạo tài khoản Cư dân'), findsOneWidget);
    expect(find.byKey(const Key('u062_reg_role_QuanLy')), findsNothing);
    expect(find.byKey(const Key('u062_reg_role_KyThuat')), findsNothing);
    expect(find.byKey(const Key('u062_reg_staff_code')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('u062_switch_to_login')));
    await tester.tap(find.byKey(const Key('u062_switch_to_login')));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Chào mừng trở lại'), findsOneWidget);
  });

  testWidgets(
      'u062 LoginScreen preserves multi-role source code when residentOnlyMode is disabled',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      buildHost(theme: SmartStayTheme.dark(), residentOnlyMode: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ban Quản lý & Kỹ thuật'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('u062_switch_to_register')));
    await tester.tap(find.byKey(const Key('u062_switch_to_register')));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('u062_reg_role_QuanLy')), findsOneWidget);
    await tester.tap(find.byKey(const Key('u062_reg_role_QuanLy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('u062_reg_staff_code')), findsOneWidget);
  });

  test('AuthProvider residentOnlyMode blocks Admin/QuanLy/KyThuat login (online API & offline fallback) and persisted staff session without exposing Admin link', () async {
    LocalStorageService.resetForTest();
    ApiService().authToken = null;
    ApiService().isConnectedToBackend = false;
    addTearDown(() {
      api_transport.debugApiRequestOverride = null;
      ApiService().authToken = null;
      ApiService().isConnectedToBackend = false;
    });

    final auth = AuthProvider(autoRestoreSession: false, residentOnlyMode: true);

    // 1. Online Backend API returns valid staff JWT -> Resident App must block without revealing Admin URL
    api_transport.debugApiRequestOverride = ({
      required String method,
      required Uri uri,
      required Map<String, String> headers,
      String? body,
      Duration? timeout,
    }) async {
      final decoded = body != null ? jsonDecode(body) as Map<String, dynamic> : const <String, dynamic>{};
      final u = (decoded['TenDangNhap'] ?? '').toString().toLowerCase();
      final role = switch (u) {
        'admin' => 'Admin',
        'quanly' => 'QuanLy',
        'kythuat' => 'KyThuat',
        _ => 'CuDan',
      };
      return api_transport.ApiResponse(
        200,
        jsonEncode({
          'token': 'jwt-mock-$u',
          'maNguoiDung': 99,
          'hoTen': 'Tài khoản $u',
          'vaiTro': role,
          'soPhong': role == 'CuDan' ? 'P.305' : null,
        }),
      );
    };

    for (final staffUser in const ['admin', 'quanly', 'kythuat']) {
      final ok = await auth.login(staffUser, '123456', rememberMe: false);
      expect(ok, isFalse, reason: '$staffUser must be blocked online in resident-only app');
      expect(auth.isAuthenticated, isFalse);
      expect(ApiService().authToken, isNull);
      expect(auth.errorMessage, isNotNull);
      expect(auth.errorMessage, contains('không hỗ trợ đăng nhập'));
      expect(auth.errorMessage!.toLowerCase(), isNot(contains('smartstay-admin')));
      expect(auth.errorMessage!.toLowerCase(), isNot(contains('http')));
    }

    // 2. Offline fallback (network unreachable) -> staff still blocked, resident demo succeeds
    api_transport.debugApiRequestOverride = ({
      required String method,
      required Uri uri,
      required Map<String, String> headers,
      String? body,
      Duration? timeout,
    }) async {
      throw Exception('Simulated offline backend');
    };

    for (final staffUser in const ['admin', 'quanly', 'kythuat']) {
      final ok = await auth.login(staffUser, '123456', rememberMe: false);
      expect(ok, isFalse, reason: '$staffUser must be blocked offline in resident-only app');
      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, contains('không hỗ trợ đăng nhập'));
      expect(auth.errorMessage!.toLowerCase(), isNot(contains('smartstay-admin')));
    }

    // 3. Persisted staff session must also be rejected and cleared on restore
    LocalStorageService.writeSync(
      AuthProvider.persistedSessionKey,
      jsonEncode({
        'token': 'offline-jwt-token-admin',
        'user': UserModel(
          userId: 1,
          username: 'admin',
          email: 'admin@smartstay.vn',
          phone: '0909999888',
          fullName: 'Admin',
          role: 'Quản trị viên',
          backendRole: 'Admin',
        ).toJson(),
      }),
    );
    expect(auth.restoreSession(notify: false), isFalse);
    expect(auth.user, isNull);
    expect(LocalStorageService.getString(AuthProvider.persistedSessionKey), isNull);

    // 4. Resident login still succeeds cleanly in offline fallback
    final residentOk = await auth.login('2380600133', '123456', rememberMe: false);
    expect(residentOk, isTrue);
    expect(auth.isResident, isTrue);
  });
}
