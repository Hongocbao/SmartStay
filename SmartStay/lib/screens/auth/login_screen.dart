import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../providers/auth_provider.dart';
import '../../services/api_transport.dart';
import '../../theme/smartstay_theme.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/smartstay_app_download_dialog.dart';
import '../../widgets/smartstay_grid_background.dart';
import '../../widgets/smartstay_lucian_widgets.dart';

enum _LoginBtnState { idle, busy, ok }

/// Màn hình Đăng nhập & Đăng ký phong cách "Glassy Login Form v3"
/// (Glassmorphism tối cao cấp trên nền lưới tia sáng u226,
/// chuyển mượt 1-thẻ Đăng nhập <-> Đăng ký ~400ms và giữ trọn bộ hiệu ứng u062).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  // Login controllers
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();

  // Register controllers
  final _regFullNameCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  final _regEmailCtrl = TextEditingController();
  final _regIdCardCtrl = TextEditingController();
  final _regStaffCodeCtrl = TextEditingController();
  final _regPassCtrl = TextEditingController();
  final _regConfirmPassCtrl = TextEditingController();
  String _regRole = 'CuDan'; // 'CuDan' | 'QuanLy' | 'KyThuat'
  String _regResidentSubType = 'SinhVien'; // 'SinhVien' | 'NguoiDiLam'

  late final AnimationController _shakeCtrl;
  late final AnimationController _eyeCtrl;
  late final AnimationController _checkCtrl;

  String _selectedRole = 'Cư dân';
  bool _rememberMe = true;
  bool _showPassword = false;
  bool _showRegPassword = false;
  bool _agreedToTerms = true;
  bool _capsLockOn = false;
  bool _showForgotHint = false;
  bool _showWelcome = false;
  bool _isRegisterMode = false;
  bool _isSwitchingMode = false;
  _LoginBtnState _btnState = _LoginBtnState.idle;
  String? _errorText;
  Timer? _welcomeTimer;
  Timer? _redirectTimer;
  Timer? _switchMidTimer;
  Timer? _switchEndTimer;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _eyeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _checkCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _syncCapsLockState();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _welcomeTimer?.cancel();
    _redirectTimer?.cancel();
    _switchMidTimer?.cancel();
    _switchEndTimer?.cancel();
    _shakeCtrl.dispose();
    _eyeCtrl.dispose();
    _checkCtrl.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    _regFullNameCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regEmailCtrl.dispose();
    _regIdCardCtrl.dispose();
    _regStaffCodeCtrl.dispose();
    _regPassCtrl.dispose();
    _regConfirmPassCtrl.dispose();
    super.dispose();
  }

  bool _handleHardwareKey(KeyEvent event) {
    _syncCapsLockState();
    return false;
  }

  void _syncCapsLockState() {
    final on = HardwareKeyboard.instance.lockModesEnabled.contains(
      KeyboardLockMode.capsLock,
    );
    if (on != _capsLockOn && mounted) {
      setState(() => _capsLockOn = on);
    }
  }

  void _togglePasswordVisibility() {
    setState(() => _showPassword = !_showPassword);
    if (_showPassword) {
      _eyeCtrl.forward();
    } else {
      _eyeCtrl.reverse();
    }
  }

  void _clearError() {
    if (_errorText != null) {
      setState(() => _errorText = null);
    }
  }

  void _triggerFailure(String message) {
    setState(() {
      _btnState = _LoginBtnState.idle;
      _errorText = message;
    });
    _shakeCtrl.forward(from: 0);
  }

  /// Chuyển mượt Đăng nhập <-> Đăng ký trên cùng 1 thẻ với lớp kính mờ + logo SmartStay (~400ms).
  void _switchAuthMode(bool toRegister) {
    if (_isSwitchingMode || _btnState != _LoginBtnState.idle) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      setState(() {
        _isRegisterMode = toRegister;
        _errorText = null;
        _showForgotHint = false;
      });
      return;
    }

    setState(() {
      _isSwitchingMode = true;
      _errorText = null;
      _showForgotHint = false;
    });

    _switchMidTimer?.cancel();
    _switchEndTimer?.cancel();
    _switchMidTimer = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() => _isRegisterMode = toRegister);
      _switchEndTimer = Timer(const Duration(milliseconds: 200), () {
        if (!mounted) return;
        setState(() => _isSwitchingMode = false);
      });
    });
  }

  void _fillDemoAccount(String username, String password, String role) {
    setState(() {
      _selectedRole = role;
      _usernameController.text = username;
      _passwordController.text = password;
      _errorText = null;
    });
  }

  Future<void> _handleLogin() async {
    if (_btnState != _LoginBtnState.idle) return;

    final userText = _usernameController.text.trim();
    final passText = _passwordController.text;
    if (userText.isEmpty || passText.isEmpty) {
      _triggerFailure('Vui lòng nhập đầy đủ tài khoản và mật khẩu.');
      return;
    }

    setState(() {
      _errorText = null;
      _btnState = _LoginBtnState.busy;
    });

    final auth = context.read<AuthProvider>();
    final success = await auth.login(
      userText,
      passText,
      deferNavigation: true,
      rememberMe: _rememberMe,
    );

    if (!mounted) return;
    if (!success) {
      auth.completeLoginTransition();
      _triggerFailure(
        auth.errorMessage ?? 'Tài khoản hoặc mật khẩu không chính xác.',
      );
      return;
    }

    // Success -> morph button to mint green checkmark -> slide to Welcome -> route after 800ms
    setState(() => _btnState = _LoginBtnState.ok);
    _checkCtrl.forward(from: 0);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _welcomeTimer = Timer(Duration(milliseconds: reduceMotion ? 80 : 520), () {
      if (!mounted) return;
      setState(() => _showWelcome = true);
      _redirectTimer = Timer(
        Duration(milliseconds: reduceMotion ? 120 : 800),
        () {
          if (!mounted) return;
          context.read<AuthProvider>().completeLoginTransition();
        },
      );
    });
  }

  Future<void> _handleRegister() async {
    if (_btnState != _LoginBtnState.idle) return;

    final fullName = _regFullNameCtrl.text.trim();
    final phone = _regPhoneCtrl.text.trim();
    final email = _regEmailCtrl.text.trim();
    final idCard = _regIdCardCtrl.text.trim();
    final staffCode = _regStaffCodeCtrl.text.trim();
    final pass = _regPassCtrl.text;
    final confirm = _regConfirmPassCtrl.text;

    if (fullName.isEmpty || phone.isEmpty || pass.isEmpty) {
      _triggerFailure('Vui lòng nhập đầy đủ Họ tên, Số điện thoại và Mật khẩu.');
      return;
    }
    final auth = context.read<AuthProvider>();
    final residentOnly = auth.residentOnlyMode;
    final effectiveRegRole = residentOnly ? 'CuDan' : _regRole;
    if ((effectiveRegRole == 'QuanLy' || effectiveRegRole == 'KyThuat') && staffCode.isEmpty) {
      _triggerFailure(
        'Vui lòng nhập Mã xác thực nội bộ (VD: SMARTSTAY2026) để đăng ký vai trò vận hành.',
      );
      return;
    }
    if (pass.length < 6) {
      _triggerFailure('Mật khẩu phải có ít nhất 6 ký tự.');
      return;
    }
    if (pass != confirm) {
      _triggerFailure('Mật khẩu xác nhận không khớp.');
      return;
    }
    if (!_agreedToTerms) {
      _triggerFailure('Vui lòng đồng ý với Nội quy và Điều khoản SmartStay.');
      return;
    }

    setState(() {
      _errorText = null;
      _btnState = _LoginBtnState.busy;
    });

    final ok = await auth.register(
      username: phone,
      password: pass,
      fullName: fullName,
      phone: phone,
      email: email.isEmpty ? '$phone@smartstay.vn' : email,
      nationalId: effectiveRegRole == 'CuDan' ? idCard : '',
      roomCode: effectiveRegRole == 'CuDan' ? 'CHUA_CO_PHONG' : null,
      role: effectiveRegRole,
      userType: _regResidentSubType,
      staffCode: effectiveRegRole == 'CuDan' ? null : staffCode,
    );

    if (!mounted) return;
    if (!ok) {
      _triggerFailure(
        auth.errorMessage ?? 'Không thể tạo tài khoản lúc này. Vui lòng thử lại.',
      );
      return;
    }

    setState(() => _btnState = _LoginBtnState.ok);
    _checkCtrl.forward(from: 0);
  }

  String _initialsOf(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    if (parts.isNotEmpty && parts.first.length >= 2) {
      return parts.first.substring(0, 2).toUpperCase();
    }
    return 'SS';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isIosWeb = kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            getPwaInstallState()['platform'] == 'ios');
    // Glassy Login Form v3 palette (trên iOS Web dùng nền bán trong suốt mượt thay BackdropFilter WebGL nặng)
    final glassBg = isIosWeb
        ? const Color(0xEB0F172A)
        : const Color(0x8C0F172A); // rgba(15, 23, 42, 0.55)
    final glassBorder = Colors.white.withValues(alpha: 0.16);
    const inputBg = Color(0x990F172A);
    const ink = Color(0xFFF8FAFC);
    const labelInk = Color(0xFFCBD5E1);
    const muted = Color(0xFF94A3B8);
    const cyanBlue = Color(0xFF38BDF8);
    const brightBlue = Color(0xFF2563EB);
    const danger = Color(0xFFFB7185);
    const mint = Color(0xFF10B981);
    const warn = Color(0xFFFBBF24);

    ThemeController? themeCtrl;
    try {
      themeCtrl = context.watch<ThemeController>();
    } catch (_) {
      themeCtrl = null;
    }

    final loggedUser = auth.user;
    final displayName = loggedUser?.fullName.isNotEmpty == true
        ? loggedUser!.fullName
        : 'bạn';
    final displayRole = loggedUser?.role ?? 'SmartStay';
    final avatarUrl = loggedUser?.avatarUrl?.trim() ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFF07080F),
      body: SmartStayGridBackground(
        child: SafeArea(
          child: Stack(
            children: [
              // Soft blue/cyan ambient orb behind card
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 520,
                      height: 360,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            cyanBlue.withValues(alpha: 0.22),
                            brightBlue.withValues(alpha: 0.14),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.48, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  child: AnimatedBuilder(
                    animation: _shakeCtrl,
                    builder: (context, child) {
                      if (_shakeCtrl.value == 0 || _shakeCtrl.value == 1) {
                        return child!;
                      }
                      final offset = _evalShake(_shakeCtrl.value);
                      return Transform.translate(
                        offset: Offset(offset.$1, 0),
                        child: Transform.rotate(angle: offset.$2, child: child),
                      );
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Builder(
                          builder: (context) {
                            final cardBody = Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: glassBg,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: glassBorder),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    blurRadius: 52,
                                    offset: const Offset(0, 26),
                                    spreadRadius: -14,
                                  ),
                                  BoxShadow(
                                    color: cyanBlue.withValues(alpha: 0.14),
                                    blurRadius: 36,
                                    spreadRadius: -10,
                                  ),
                                ],
                              ),
                              child: Stack(
                              children: [
                                // Main Auth Pane (Login or Register)
                                AnimatedSlide(
                                  duration: const Duration(milliseconds: 560),
                                  curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                                  offset: _showWelcome
                                      ? const Offset(-0.30, 0)
                                      : Offset.zero,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 220),
                                    opacity: (_showWelcome || _isSwitchingMode)
                                        ? 0.0
                                        : 1.0,
                                    child: IgnorePointer(
                                      ignoring:
                                          _showWelcome || _isSwitchingMode,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          24,
                                          26,
                                          24,
                                          22,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            // SmartStay Brand Header
                                            Row(
                                              children: [
                                                Container(
                                                  width: 44,
                                                  height: 44,
                                                  decoration: BoxDecoration(
                                                    gradient:
                                                        const LinearGradient(
                                                      colors: [
                                                        brightBlue,
                                                        Color(0xFF0EA5E9),
                                                      ],
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          13,
                                                        ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: cyanBlue
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                        blurRadius: 16,
                                                        offset: const Offset(
                                                          0,
                                                          6,
                                                        ),
                                                        spreadRadius: -4,
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Icon(
                                                    Icons.apartment_rounded,
                                                    color: Colors.white,
                                                    size: 24,
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      const Text(
                                                        'SmartStay',
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 16,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          letterSpacing: -0.3,
                                                          color: ink,
                                                        ),
                                                      ),
                                                      Text(
                                                        auth.residentOnlyMode
                                                            ? 'Ứng dụng Cư dân thông minh'
                                                            : 'Hệ thống quản lý lưu trú',
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 11.5,
                                                          color: muted,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 20),

                                              if (!_isRegisterMode)
                                                ..._buildLoginFields(
                                                  residentOnly: auth.residentOnlyMode,
                                                  ink: ink,
                                                  labelInk: labelInk,
                                                  muted: muted,
                                                  inputBg: inputBg,
                                                  glassBorder: glassBorder,
                                                  cyanBlue: cyanBlue,
                                                  brightBlue: brightBlue,
                                                  danger: danger,
                                                  mint: mint,
                                                  warn: warn,
                                                )
                                              else
                                                ..._buildRegisterFields(
                                                  residentOnly: auth.residentOnlyMode,
                                                  ink: ink,
                                                  labelInk: labelInk,
                                                  muted: muted,
                                                  inputBg: inputBg,
                                                  glassBorder: glassBorder,
                                                  cyanBlue: cyanBlue,
                                                  brightBlue: brightBlue,
                                                  danger: danger,
                                                  mint: mint,
                                                ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Pane 2: Welcome Slide-in Pane
                                Positioned.fill(
                                  child: IgnorePointer(
                                    ignoring: !_showWelcome,
                                    child: AnimatedSlide(
                                      duration: const Duration(
                                        milliseconds: 560,
                                      ),
                                      curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                                      offset: _showWelcome
                                          ? Offset.zero
                                          : const Offset(1.0, 0),
                                      child: AnimatedOpacity(
                                        duration: const Duration(
                                          milliseconds: 360,
                                        ),
                                        opacity: _showWelcome ? 1.0 : 0.0,
                                        child: Padding(
                                          padding: const EdgeInsets.all(28),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.all(
                                                  4,
                                                ),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: mint,
                                                    width: 2.5,
                                                  ),
                                                ),
                                                child: CircleAvatar(
                                                  radius: 42,
                                                  backgroundColor: brightBlue,
                                                  backgroundImage:
                                                      avatarUrl.startsWith(
                                                        'http',
                                                      )
                                                      ? NetworkImage(avatarUrl)
                                                      : null,
                                                  child:
                                                      avatarUrl.startsWith(
                                                        'http',
                                                      )
                                                      ? null
                                                      : Text(
                                                          _initialsOf(
                                                            displayName,
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 26,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                              ),
                                                        ),
                                                ),
                                              ),
                                              const SizedBox(height: 22),
                                              Text(
                                                'Chào mừng, $displayName',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.5,
                                                  color: ink,
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: cyanBlue.withValues(
                                                    alpha: 0.18,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  displayRole,
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: cyanBlue,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              const Text(
                                                'Đang mở giao diện làm việc của bạn...',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Glassy Mode-Switch Veil (~400ms Login <-> Register)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    ignoring: !_isSwitchingMode,
                                    child: AnimatedOpacity(
                                      duration: const Duration(
                                        milliseconds: 190,
                                      ),
                                      opacity: _isSwitchingMode ? 1.0 : 0.0,
                                      child: Container(
                                        color: const Color(0x9907080F),
                                        alignment: Alignment.center,
                                        child: Container(
                                          width: 64,
                                          height: 64,
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [
                                                brightBlue,
                                                Color(0xFF0EA5E9),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: cyanBlue.withValues(
                                                  alpha: 0.65,
                                                ),
                                                blurRadius: 28,
                                                spreadRadius: 2,
                                              ),
                                            ],
                                          ),
                                          child: const Icon(
                                            Icons.apartment_rounded,
                                            color: Colors.white,
                                            size: 34,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                            if (isIosWeb) return cardBody;
                            return BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                              child: cardBody,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Subtle Light/Dark Mode toggle button
              if (themeCtrl != null)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Material(
                    color: glassBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: glassBorder),
                    ),
                    child: IconButton(
                      tooltip: isDark
                          ? 'Chuyển sang giao diện Sáng'
                          : 'Chuyển sang giao diện Tối',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      onPressed: () => themeCtrl!.toggle(),
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 20,
                        color: labelInk,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLoginFields({
    required bool residentOnly,
    required Color ink,
    required Color labelInk,
    required Color muted,
    required Color inputBg,
    required Color glassBorder,
    required Color cyanBlue,
    required Color brightBlue,
    required Color danger,
    required Color mint,
    required Color warn,
  }) {
    return [
      Text(
        'Chào mừng trở lại',
        style: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: ink,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        residentOnly
            ? 'Đăng nhập ứng dụng Cư dân SmartStay'
            : 'Đăng nhập hệ thống quản lý lưu trú SmartStay',
        style: TextStyle(fontSize: 13, height: 1.45, color: muted),
      ),
      const SizedBox(height: 16),

      // Role selector pills (ẩn ở chế độ Cư dân thuần — giữ nguyên code để phục hồi khi cần)
      if (!residentOnly) ...[
        Row(
          children: [
            for (final r in const ['Cư dân', 'Ban Quản lý & Kỹ thuật'])
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: r == 'Cư dân' ? 8 : 0),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => setState(() => _selectedRole = r),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 38,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: _selectedRole == r
                            ? brightBlue.withValues(alpha: 0.28)
                            : inputBg,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: _selectedRole == r ? cyanBlue : glassBorder,
                        ),
                      ),
                      child: Text(
                        r,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _selectedRole == r ? ink : labelInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],

      Text(
        'Tên đăng nhập / MSSV / SĐT',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: labelInk,
        ),
      ),
      const SizedBox(height: 6),
      _buildGlassyInput(
        controller: _usernameController,
        key: const Key('u062_username_field'),
        hint: 'Nhập email, SĐT hoặc tên đăng nhập',
        inputBg: inputBg,
        glassBorder: glassBorder,
        cyanBlue: cyanBlue,
        danger: danger,
        ink: ink,
        muted: muted,
        enabled: _btnState == _LoginBtnState.idle,
        hasError: false,
        textInputAction: TextInputAction.next,
        onChanged: (_) => _clearError(),
        onSubmitted: (_) => _passwordFocus.requestFocus(),
      ),
      const SizedBox(height: 12),

      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              'Mật khẩu',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: labelInk,
              ),
            ),
          ),
          if (_capsLockOn)
            Flexible(
              child: Text(
                'Đang bật Caps Lock',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: warn,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      _buildGlassyInput(
        controller: _passwordController,
        focusNode: _passwordFocus,
        key: const Key('u062_password_field'),
        hint: 'Nhập mật khẩu của bạn',
        inputBg: inputBg,
        glassBorder: glassBorder,
        cyanBlue: cyanBlue,
        danger: danger,
        ink: ink,
        muted: muted,
        enabled: _btnState == _LoginBtnState.idle,
        obscureText: !_showPassword,
        hasError: _errorText != null,
        textInputAction: TextInputAction.done,
        onChanged: (_) => _clearError(),
        onSubmitted: (_) => _handleLogin(),
        suffix: Semantics(
          button: true,
          label: _showPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
          child: InkWell(
            key: const Key('u062_eye_toggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: _togglePasswordVisibility,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: AnimatedBuilder(
                  animation: _eyeCtrl,
                  builder: (context, _) => SizedBox(
                    width: 22,
                    height: 22,
                    child: CustomPaint(
                      painter: _U062EyePainter(
                        openProgress: _eyeCtrl.value,
                        color: muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),

      _buildErrorBlock(danger),

      // Remember me + Forgot password
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _rememberMe = !_rememberMe),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: _rememberMe,
                        activeColor: brightBlue,
                        side: BorderSide(color: glassBorder, width: 1.5),
                        onChanged: (v) =>
                            setState(() => _rememberMe = v ?? true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Ghi nhớ phiên',
                      style: TextStyle(fontSize: 12.5, color: labelInk),
                    ),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed: () =>
                  setState(() => _showForgotHint = !_showForgotHint),
              style: TextButton.styleFrom(
                foregroundColor: cyanBlue,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                minimumSize: const Size(44, 34),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Quên mật khẩu?'),
            ),
          ],
        ),
      ),

      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        child: _showForgotHint
            ? Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: inputBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: glassBorder),
                ),
                child: Text(
                  'Vui lòng liên hệ Ban Quản lý tòa nhà hoặc quản trị viên SmartStay để được cấp lại mật khẩu an toàn.',
                  style: TextStyle(fontSize: 12, height: 1.45, color: muted),
                ),
              )
            : const SizedBox.shrink(),
      ),

      _buildMorphSubmitButton(
        label: 'Đăng nhập →',
        onTap: _handleLogin,
        brightBlue: brightBlue,
        cyanBlue: cyanBlue,
        mint: mint,
      ),

      const SizedBox(height: 14),

      // Compact 1-tap Demo Account Quick Bar
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: inputBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: glassBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chọn nhanh tài khoản Demo (1-chạm)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _demoChip(
                  'Cư dân P.305',
                  () => _fillDemoAccount('2380600133', '123456', 'Cư dân'),
                  glassBorder,
                  labelInk,
                ),
                if (residentOnly)
                  _demoChip(
                    'Bạn cùng phòng P.305',
                    () => _fillDemoAccount('2380600154', '123456', 'Cư dân'),
                    glassBorder,
                    labelInk,
                  )
                else ...[
                  _demoChip(
                    'Admin',
                    () => _fillDemoAccount(
                      'admin',
                      '123456',
                      'Ban Quản lý & Kỹ thuật',
                    ),
                    glassBorder,
                    labelInk,
                  ),
                  _demoChip(
                    'Quản lý',
                    () => _fillDemoAccount(
                      'quanly',
                      '123456',
                      'Ban Quản lý & Kỹ thuật',
                    ),
                    glassBorder,
                    labelInk,
                  ),
                  _demoChip(
                    'Kỹ thuật',
                    () => _fillDemoAccount(
                      'kythuat',
                      '123456',
                      'Ban Quản lý & Kỹ thuật',
                    ),
                    glassBorder,
                    labelInk,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),

      const SizedBox(height: 14),

      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Chưa có tài khoản? ',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          GestureDetector(
            key: const Key('u062_switch_to_register'),
            onTap: () => _switchAuthMode(true),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Text(
                'Đăng ký ngay',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: cyanBlue,
                ),
              ),
            ),
          ),
        ],
      ),

      const SizedBox(height: 10),

      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const Key('login_download_app_btn'),
          onPressed: () => showSmartStayAppDownloadDialog(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: labelInk,
            side: BorderSide(color: glassBorder),
            backgroundColor: inputBg,
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: Icon(Icons.download_for_offline_outlined, size: 17, color: cyanBlue),
          label: const Text('Tải ứng dụng (Máy tính · Android · iOS)'),
        ),
      ),
    ];
  }

  List<Widget> _buildRegisterFields({
    required bool residentOnly,
    required Color ink,
    required Color labelInk,
    required Color muted,
    required Color inputBg,
    required Color glassBorder,
    required Color cyanBlue,
    required Color brightBlue,
    required Color danger,
    required Color mint,
  }) {
    final effectiveRegRole = residentOnly ? 'CuDan' : _regRole;
    return [
      Text(
        residentOnly ? 'Tạo tài khoản Cư dân' : 'Tạo tài khoản SmartStay',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: ink,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        effectiveRegRole == 'CuDan'
            ? 'Đăng ký nhanh để khám phá phòng trống & nộp hồ sơ thuê trực tuyến'
            : 'Đăng ký tài khoản vận hành (yêu cầu mã xác thực nội bộ)',
        style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
      ),
      const SizedBox(height: 12),

      if (!residentOnly) ...[
        Text(
          'Loại tài khoản / Phân loại người dùng',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: labelInk,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: inputBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: glassBorder),
          ),
          child: Row(
            children: [
              _buildRegRoleTab(
                role: 'CuDan',
                label: 'Cư dân',
                icon: Icons.home_outlined,
                brightBlue: brightBlue,
                muted: muted,
              ),
              _buildRegRoleTab(
                role: 'QuanLy',
                label: 'Ban Quản lý',
                icon: Icons.admin_panel_settings_outlined,
                brightBlue: brightBlue,
                muted: muted,
              ),
              _buildRegRoleTab(
                role: 'KyThuat',
                label: 'Kỹ thuật viên',
                icon: Icons.build_outlined,
                brightBlue: brightBlue,
                muted: muted,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ] else ...[
        Text(
          'Phân loại cư dân',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: labelInk,
          ),
        ),
        const SizedBox(height: 6),
      ],

      if (effectiveRegRole == 'CuDan') ...[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _buildRegSubChip(
              value: 'SinhVien',
              label: 'Sinh viên',
              icon: Icons.school_outlined,
              cyanBlue: cyanBlue,
              glassBorder: glassBorder,
              inputBg: inputBg,
              labelInk: labelInk,
            ),
            _buildRegSubChip(
              value: 'NguoiDiLam',
              label: 'Người đi làm',
              icon: Icons.work_outline_rounded,
              cyanBlue: cyanBlue,
              glassBorder: glassBorder,
              inputBg: inputBg,
              labelInk: labelInk,
            ),
          ],
        ),
        const SizedBox(height: 10),
      ] else ...[
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0x1AF59E0B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x59FBBF24)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mã xác thực nội bộ *',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFDE68A),
                ),
              ),
              const SizedBox(height: 5),
              _buildGlassyInput(
                key: const Key('u062_reg_staff_code'),
                controller: _regStaffCodeCtrl,
                hint: 'VD: SMARTSTAY2026',
                inputBg: inputBg,
                glassBorder: const Color(0x59FBBF24),
                cyanBlue: cyanBlue,
                danger: danger,
                ink: ink,
                muted: muted,
                enabled: _btnState == _LoginBtnState.idle,
                hasError: false,
                onChanged: (_) => _clearError(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],

      Text(
        'Họ và tên',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: labelInk),
      ),
      const SizedBox(height: 5),
      _buildGlassyInput(
        controller: _regFullNameCtrl,
        hint: 'VD: Nguyễn Văn A',
        inputBg: inputBg,
        glassBorder: glassBorder,
        cyanBlue: cyanBlue,
        danger: danger,
        ink: ink,
        muted: muted,
        enabled: _btnState == _LoginBtnState.idle,
        hasError: false,
        onChanged: (_) => _clearError(),
      ),
      const SizedBox(height: 10),

      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Số điện thoại',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: labelInk),
                ),
                const SizedBox(height: 5),
                _buildGlassyInput(
                  controller: _regPhoneCtrl,
                  hint: '09xxxxxxxx',
                  inputBg: inputBg,
                  glassBorder: glassBorder,
                  cyanBlue: cyanBlue,
                  danger: danger,
                  ink: ink,
                  muted: muted,
                  enabled: _btnState == _LoginBtnState.idle,
                  hasError: false,
                  onChanged: (_) => _clearError(),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Email',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: labelInk),
                ),
                const SizedBox(height: 5),
                _buildGlassyInput(
                  controller: _regEmailCtrl,
                  hint: 'email@domain.com',
                  inputBg: inputBg,
                  glassBorder: glassBorder,
                  cyanBlue: cyanBlue,
                  danger: danger,
                  ink: ink,
                  muted: muted,
                  enabled: _btnState == _LoginBtnState.idle,
                  hasError: false,
                  onChanged: (_) => _clearError(),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),

      if (effectiveRegRole == 'CuDan') ...[
        Text(
          _regResidentSubType == 'SinhVien'
              ? 'Mã số sinh viên / CCCD (tùy chọn)'
              : 'Số CCCD / CMND (tùy chọn)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: labelInk,
          ),
        ),
        const SizedBox(height: 5),
        _buildGlassyInput(
          controller: _regIdCardCtrl,
          hint: _regResidentSubType == 'SinhVien'
              ? 'VD: 2380600133 hoặc 07920300xxxx'
              : '07920300xxxx',
          inputBg: inputBg,
          glassBorder: glassBorder,
          cyanBlue: cyanBlue,
          danger: danger,
          ink: ink,
          muted: muted,
          enabled: _btnState == _LoginBtnState.idle,
          hasError: false,
          onChanged: (_) => _clearError(),
        ),
        const SizedBox(height: 10),
      ],

      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mật khẩu',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: labelInk),
                ),
                const SizedBox(height: 5),
                _buildGlassyInput(
                  controller: _regPassCtrl,
                  hint: 'Tối thiểu 6 ký tự',
                  inputBg: inputBg,
                  glassBorder: glassBorder,
                  cyanBlue: cyanBlue,
                  danger: danger,
                  ink: ink,
                  muted: muted,
                  enabled: _btnState == _LoginBtnState.idle,
                  obscureText: !_showRegPassword,
                  hasError: false,
                  onChanged: (_) => _clearError(),
                  suffix: IconButton(
                    tooltip: _showRegPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    onPressed: () =>
                        setState(() => _showRegPassword = !_showRegPassword),
                    icon: Icon(
                      _showRegPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                      color: muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Xác nhận mật khẩu',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: labelInk),
                ),
                const SizedBox(height: 5),
                _buildGlassyInput(
                  controller: _regConfirmPassCtrl,
                  hint: 'Nhập lại mật khẩu',
                  inputBg: inputBg,
                  glassBorder: glassBorder,
                  cyanBlue: cyanBlue,
                  danger: danger,
                  ink: ink,
                  muted: muted,
                  enabled: _btnState == _LoginBtnState.idle,
                  obscureText: !_showRegPassword,
                  hasError: false,
                  onChanged: (_) => _clearError(),
                  suffix: IconButton(
                    tooltip: _showRegPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    onPressed: () =>
                        setState(() => _showRegPassword = !_showRegPassword),
                    icon: Icon(
                      _showRegPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                      color: muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      SmartStayPasswordStrengthMeter(
        passwordController: _regPassCtrl,
        confirmController: _regConfirmPassCtrl,
        minLength: 6,
        forceDarkSurface: true,
      ),
      const SizedBox(height: 10),

      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Checkbox(
              value: _agreedToTerms,
              activeColor: brightBlue,
              side: BorderSide(color: glassBorder, width: 1.5),
              onChanged: (v) => setState(() => _agreedToTerms = v ?? false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tôi đồng ý với Nội quy & Điều khoản dịch vụ SmartStay',
              style: TextStyle(fontSize: 12, color: labelInk),
            ),
          ),
        ],
      ),

      _buildErrorBlock(danger),
      const SizedBox(height: 10),

      _buildMorphSubmitButton(
        label: 'Tạo tài khoản →',
        onTap: _handleRegister,
        brightBlue: brightBlue,
        cyanBlue: cyanBlue,
        mint: mint,
      ),

      const SizedBox(height: 14),

      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Đã có tài khoản? ',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          GestureDetector(
            key: const Key('u062_switch_to_login'),
            onTap: () => _switchAuthMode(false),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Text(
                'Đăng nhập',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: cyanBlue,
                ),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _demoChip(
    String label,
    VoidCallback onTap,
    Color border,
    Color textColor,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBlock(Color danger) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: const Cubic(0.2, 0.8, 0.2, 1.0),
      alignment: Alignment.topLeft,
      child: _errorText == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _errorText!,
                key: const Key('u062_error_text'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: danger,
                  height: 1.4,
                ),
              ),
            ),
    );
  }

  Widget _buildRegRoleTab({
    required String role,
    required String label,
    required IconData icon,
    required Color brightBlue,
    required Color muted,
  }) {
    final selected = _regRole == role;
    return Expanded(
      child: GestureDetector(
        key: Key('u062_reg_role_$role'),
        onTap: _btnState == _LoginBtnState.idle
            ? () => setState(() {
                _regRole = role;
                _errorText = null;
              })
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? brightBlue : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: brightBlue.withValues(alpha: 0.38),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRegSubChip({
    required String value,
    required String label,
    required IconData icon,
    required Color cyanBlue,
    required Color glassBorder,
    required Color inputBg,
    required Color labelInk,
  }) {
    final selected = _regResidentSubType == value;
    return GestureDetector(
      onTap: _btnState == _LoginBtnState.idle
          ? () => setState(() => _regResidentSubType = value)
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? cyanBlue.withValues(alpha: 0.16) : inputBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? cyanBlue.withValues(alpha: 0.6) : glassBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? const Color(0xFF7DD3FC) : labelInk,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? const Color(0xFF7DD3FC) : labelInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlassyInput({
    Key? key,
    required TextEditingController controller,
    FocusNode? focusNode,
    required String hint,
    required Color inputBg,
    required Color glassBorder,
    required Color cyanBlue,
    required Color danger,
    required Color ink,
    required Color muted,
    required bool enabled,
    required bool hasError,
    bool obscureText = false,
    TextInputAction? textInputAction,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    Widget? suffix,
  }) {
    return TextField(
      key: key,
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      obscureText: obscureText,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: muted, fontWeight: FontWeight.w400),
        filled: true,
        fillColor: hasError ? danger.withValues(alpha: 0.10) : inputBg,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: hasError ? danger : glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: hasError ? danger : glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: hasError ? danger : cyanBlue,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildMorphSubmitButton({
    required String label,
    required VoidCallback onTap,
    required Color brightBlue,
    required Color cyanBlue,
    required Color mint,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = _btnState != _LoginBtnState.idle;
        final targetWidth = isCompact ? 52.0 : constraints.maxWidth;
        return Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 440),
            curve: Curves.easeOutBack,
            width: targetWidth,
            height: 52,
            decoration: BoxDecoration(
              gradient: _btnState == _LoginBtnState.ok
                  ? null
                  : LinearGradient(
                      colors: [brightBlue, const Color(0xFF0EA5E9)],
                    ),
              color: _btnState == _LoginBtnState.ok ? mint : null,
              borderRadius: BorderRadius.circular(isCompact ? 26 : 12),
              boxShadow: [
                BoxShadow(
                  color: (_btnState == _LoginBtnState.ok ? mint : cyanBlue)
                      .withValues(alpha: 0.48),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                  spreadRadius: -6,
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('u062_submit_btn'),
                borderRadius: BorderRadius.circular(isCompact ? 26 : 12),
                onTap: _btnState == _LoginBtnState.idle ? onTap : null,
                child: Center(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: _btnState == _LoginBtnState.idle ? 1.0 : 0.0,
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_btnState == _LoginBtnState.busy)
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.6,
                            color: Colors.white,
                          ),
                        ),
                      if (_btnState == _LoginBtnState.ok)
                        AnimatedBuilder(
                          animation: _checkCtrl,
                          builder: (ctx, _) => SizedBox(
                            width: 26,
                            height: 26,
                            child: CustomPaint(
                              painter: _U062CheckPainter(
                                progress: _checkCtrl.value,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static (double, double) _evalShake(double t) {
    if (t <= 0 || t >= 1) return (0.0, 0.0);
    final decay = 1.0 - t;
    final dx = math.sin(t * math.pi * 6) * 9.0 * decay;
    final rot = math.sin(t * math.pi * 6) * 0.008 * decay;
    return (dx, rot);
  }
}

class _U062EyePainter extends CustomPainter {
  final double openProgress;
  final Color color;

  const _U062EyePainter({required this.openProgress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final lidScaleY = 0.52 + 0.48 * Curves.easeOutBack.transform(openProgress);
    canvas.save();
    canvas.translate(12, 12);
    canvas.scale(1.0, lidScaleY.clamp(0.45, 1.15));
    canvas.translate(-12, -12);

    final eyePath = Path()
      ..moveTo(2.5, 12)
      ..cubicTo(6, 5.5, 18, 5.5, 21.5, 12)
      ..cubicTo(18, 18.5, 6, 18.5, 2.5, 12)
      ..close();
    canvas.drawPath(eyePath, paint);
    canvas.drawCircle(const Offset(12, 12), 3, paint);
    canvas.restore();

    final slashRemain = 1.0 - Curves.easeOut.transform(openProgress);
    if (slashRemain > 0.02) {
      final endX = 4.0 + 16.0 * slashRemain;
      final endY = 4.0 + 16.0 * slashRemain;
      canvas.drawLine(const Offset(4, 4), Offset(endX, endY), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _U062EyePainter oldDelegate) =>
      oldDelegate.openProgress != openProgress || oldDelegate.color != color;
}

class _U062CheckPainter extends CustomPainter {
  final double progress;
  const _U062CheckPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 26.0;
    final sy = size.height / 26.0;
    canvas.save();
    canvas.scale(sx, sy);

    final path = Path()
      ..moveTo(6, 13.5)
      ..lineTo(10.5, 18)
      ..lineTo(20, 8.5);
    final metrics = path.computeMetrics().first;
    final extracted = metrics.extractPath(
      0,
      metrics.length * Curves.easeOut.transform(progress),
    );
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(extracted, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _U062CheckPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
