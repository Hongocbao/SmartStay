import 'dart:async';

import 'package:flutter/material.dart';
import 'utils/provider_scope.dart';
import 'theme/smartstay_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/invoice_provider.dart';
import 'providers/ticket_provider.dart';
import 'providers/community_provider.dart';
import 'providers/ai_chat_provider.dart';
import 'providers/ai_page_context_provider.dart';
import 'providers/admin_provider.dart';
import 'providers/room_discovery_provider.dart';
import 'providers/social_chat_provider.dart';
import 'screens/main_layout.dart';
import 'screens/auth/login_screen.dart';
import 'services/api_service.dart';
import 'services/local_storage_service.dart';
import 'widgets/call_center_modal.dart';
import 'widgets/social_call_modal.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalStorageService.init();
  runApp(const SmartStayApp());
}

class SmartStayApp extends StatelessWidget {
  const SmartStayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeController>(
          create: (_) => ThemeController(),
        ),
        ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ChangeNotifierProvider<InvoiceProvider>(
          create: (_) => InvoiceProvider(),
        ),
        ChangeNotifierProvider<TicketProvider>(create: (_) => TicketProvider()),
        ChangeNotifierProvider<CommunityProvider>(
          create: (_) => CommunityProvider(),
        ),
        ChangeNotifierProvider<AiChatProvider>(create: (_) => AiChatProvider()),
        ChangeNotifierProvider<AiPageContextProvider>(
          create: (_) => AiPageContextProvider(),
        ),
        ChangeNotifierProvider<AdminProvider>(create: (_) => AdminProvider()),
        ChangeNotifierProvider<RoomDiscoveryProvider>(
          create: (_) => RoomDiscoveryProvider(),
        ),
        ChangeNotifierProvider<SocialChatProvider>(
          create: (_) => SocialChatProvider(),
        ),
      ],
      child: Builder(
        builder: (context) {
          final themeCtrl = context.watch<ThemeController>();
          return MaterialApp(
            navigatorKey: _rootNavigatorKey,
            title: 'SmartStay - Quản Trị Hệ Sinh Thái Lưu Trú',
            debugShowCheckedModeBanner: false,
            theme: SmartStayTheme.light(),
            darkTheme: SmartStayTheme.dark(),
            themeMode: themeCtrl.mode,
            home: const AppRoot(),
            builder: (context, child) =>
                _IncomingCallWatcher(child: child ?? const SizedBox.shrink()),
          );
        },
      ),
    );
  }
}

class _IncomingCallWatcher extends StatefulWidget {
  final Widget child;
  const _IncomingCallWatcher({required this.child});

  @override
  State<_IncomingCallWatcher> createState() => _IncomingCallWatcherState();
}

class _IncomingCallWatcherState extends State<_IncomingCallWatcher> {
  Timer? _timer;
  bool _checking = false;
  bool _dialogOpen = false;
  final Set<String> _shownSessions = <String>{};

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _checkIncomingCalls(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkIncomingCalls());
  }

  Future<void> _checkIncomingCalls() async {
    if (_checking || _dialogOpen || !mounted) return;
    final auth = context.read<AuthProvider>();
    final user = auth.user;
    if (!auth.isAuthenticated ||
        user == null ||
        ApiService().authToken == null) {
      return;
    }

    _checking = true;
    try {
      final role = user.effectiveBackendRole;
      final calls = await ApiService().getActiveIncidentCalls();
      final activeIds = calls
          .map((c) => (c['sessionId'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet();
      _shownSessions.removeWhere((id) => !activeIds.contains(id));
      final incoming = calls.where((call) {
        if (call['status'] != 'Ringing') return false;
        if ((call['initiatorUserId'] as num?)?.toInt() == user.userId) {
          return false;
        }
        final isSocial =
            (call['callPurpose'] ?? '').toString().toLowerCase() == 'socialchat';
        final targetUid = (call['targetUserId'] as num?)?.toInt();
        final socialRoomId = (call['socialRoomId'] as num?)?.toInt();
        if (isSocial) {
          return (targetUid != null && targetUid == user.userId) ||
              (socialRoomId != null && socialRoomId > 0);
        }
        if (targetUid != null && targetUid == user.userId) return true;
        return call['targetRole'] == role ||
            role == 'Admin' ||
            (role == 'QuanLy' && call['targetRole'] == 'KyThuat');
      });
      if (!mounted || incoming.isEmpty) return;
      final call = incoming.first;
      final sessionId = (call['sessionId'] ?? '').toString();
      if (sessionId.isEmpty || !_shownSessions.add(sessionId)) return;

      final navContext = _rootNavigatorKey.currentContext;
      if (navContext == null || !navContext.mounted) return;
      _dialogOpen = true;
      final isSocialIncoming =
          (call['contextType'] ?? '').toString().toLowerCase() ==
              'social_chat' ||
          (call['callPurpose'] ?? '').toString().toLowerCase() == 'socialchat';
      if (isSocialIncoming) {
        await showSocialCallModal(navContext, incomingCall: call);
      } else {
        await showSmartStayCallModal(navContext, incomingCall: call);
      }
      _dialogOpen = false;
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AppRoot extends StatelessWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.isAuthenticated) {
      return const MainLayout();
    } else {
      return const LoginScreen();
    }
  }
}
