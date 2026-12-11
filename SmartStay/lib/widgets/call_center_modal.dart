import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/api_transport.dart';
import '../services/webrtc_call_service.dart';
import '../utils/provider_scope.dart';
import '../theme/smartstay_theme.dart';

const _callPrimary = Color(0xFF4F46E5);
const _callTextSecondary = Color(0xFF64748B);

/// Hiển thị hộp thoại Tổng Đài Gọi Thoại & Video Call trực tiếp giữa Người dùng, Ban Quản lý và Admin.
/// Hỗ trợ cả cuộc gọi bảo trì sự cố (ưu tiên cư dân) và cuộc gọi tư vấn thuê phòng (khách mới).
Future<void> showSmartStayCallModal(
  BuildContext context, {
  int? incidentId,
  String callPurpose = 'Maintenance',
  int? roomId,
  String? roomCode,
  int? targetUserId,
  int? socialRoomId,
  String? initialTargetRole,
  String? initialTargetName,
  List<String> participantNames = const [],
  bool isGroupCall = false,
  bool initialVideo = true,
  bool autoStart = false,
  Map<String, dynamic>? incomingCall,
}) {
  final isRentalInquiry = callPurpose == 'RentalInquiry';
  final isSocialChat = callPurpose == 'SocialChat';
  if (incidentId == null &&
      incomingCall == null &&
      !isRentalInquiry &&
      !isSocialChat) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chọn mục đích cuộc gọi'),
        content: const Text(
          'Để bảo vệ nhân sự trực và phân tuyến đúng bộ phận:\n• Cư dân cần báo sửa chữa: hãy mở một sự cố đang mở rồi bấm Gọi.\n• Khách tìm phòng / tư vấn hợp đồng: chọn "Gọi tư vấn thuê phòng".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Đóng'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              showSmartStayCallModal(
                context,
                callPurpose: 'RentalInquiry',
                roomId: roomId,
                roomCode: roomCode,
                initialTargetRole: 'QuanLy',
                initialTargetName: 'Ban Quản Lý (Tư vấn thuê phòng)',
                initialVideo: initialVideo,
              );
            },
            icon: const Icon(Icons.support_agent_rounded, size: 18),
            label: const Text('Gọi tư vấn thuê phòng'),
          ),
        ],
      ),
    );
  }

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _SmartStayCallDialog(
      initialTargetRole: initialTargetRole,
      initialTargetName: initialTargetName,
      initialVideo: initialVideo,
      autoStart: autoStart,
      incidentId: incidentId,
      callPurpose: isSocialChat
          ? 'SocialChat'
          : (isRentalInquiry ? 'RentalInquiry' : 'Maintenance'),
      roomId: roomId,
      roomCode: roomCode,
      targetUserId: targetUserId,
      socialRoomId: socialRoomId,
      participantNames: participantNames,
      isGroupCall: isGroupCall,
      incomingCall: incomingCall,
    ),
  );
}

class _SmartStayCallDialog extends StatefulWidget {
  final int? incidentId;
  final String callPurpose;
  final int? roomId;
  final String? roomCode;
  final int? targetUserId;
  final int? socialRoomId;
  final String? initialTargetRole;
  final String? initialTargetName;
  final List<String> participantNames;
  final bool isGroupCall;
  final bool initialVideo;
  final bool autoStart;
  final Map<String, dynamic>? incomingCall;

  const _SmartStayCallDialog({
    this.incidentId,
    this.callPurpose = 'Maintenance',
    this.roomId,
    this.roomCode,
    this.targetUserId,
    this.socialRoomId,
    this.initialTargetRole,
    this.initialTargetName,
    this.participantNames = const [],
    this.isGroupCall = false,
    required this.initialVideo,
    this.autoStart = false,
    this.incomingCall,
  });

  @override
  State<_SmartStayCallDialog> createState() => _SmartStayCallDialogState();
}

class _SmartStayCallDialogState extends State<_SmartStayCallDialog>
    with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  final WebRtcCallService _rtc = WebRtcCallService();
  late final AnimationController _pulseController;
  late final TextEditingController _targetController;
  final TextEditingController _noteController = TextEditingController();

  Timer? _callTimer;
  Timer? _autoConnectTimer;
  Timer? _securePollTimer;
  bool _pollingSecure = false;
  bool _startingCallerPeer = false;
  bool _isInitiator = false;
  bool _incomingPending = false;
  int _lastSecureSignalId = 0;
  bool _inCall = false;
  bool _ringingOutgoing = false;
  bool _connected = false;
  bool _isFullscreen = false;
  late bool _isVideo;
  bool _micOn = true;
  bool _camOn = true;
  bool _speakerOn = true;
  int _elapsedSeconds = 0;
  String _activeCallId = '';
  late String _targetRole;
  bool _savingLog = false;
  bool _hasSavedCurrentCall = false;
  String? _statusNote;
  List<Map<String, dynamic>> _callLogs = [];

  bool get _isSocialChatMode =>
      widget.callPurpose == 'SocialChat' ||
      (widget.incomingCall?['callPurpose'] ?? '').toString().toLowerCase() ==
          'socialchat';

  @override
  void initState() {
    super.initState();
    _isVideo = widget.initialVideo;
    _camOn = widget.initialVideo;
    _targetRole = widget.initialTargetRole ?? (_isSocialChatMode ? 'CuDan' : 'QuanLy');
    _targetController = TextEditingController(
      text: widget.initialTargetName ??
          (_isSocialChatMode ? 'Cư dân SmartStay' : 'Ban Quản Lý (Trực ca 24/7)'),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _rtc.addListener(_onRtcChanged);
    unawaited(_rtc.ensureRenderersInitialized());

    if (!_isSocialChatMode) {
      _loadRecentLogs();
    }

    if (widget.incomingCall != null) {
      _incomingPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final call = widget.incomingCall!;
        final isInquiry =
            (call['callPurpose'] ?? '').toString().toLowerCase() ==
            'rentalinquiry';
        final isSocial =
            (call['callPurpose'] ?? '').toString().toLowerCase() ==
            'socialchat';
        final roomStr = (call['roomCode'] ?? '').toString();
        setState(() {
          _activeCallId = (call['sessionId'] ?? '').toString();
          _targetRole = (call['targetRole'] ?? 'QuanLy').toString();
          _targetController.text = (call['initiatorName'] ?? 'Người gọi')
              .toString();
          _isVideo =
              (call['callMode'] ?? 'Video').toString().toLowerCase() != 'audio';
          _camOn = _isVideo;
          _statusNote = isSocial
              ? 'Cuộc gọi ${_isVideo ? 'Video' : 'Thoại'} đến từ ${_targetController.text}'
              : (isInquiry
                    ? 'Tư vấn thuê phòng${roomStr.isNotEmpty ? ' ($roomStr)' : ''} từ ${_targetController.text}'
                    : 'ƯU TIÊN CƯ DÂN · Sự cố ${call['ticketCode'] ?? ''}${roomStr.isNotEmpty ? ' ($roomStr)' : ''} từ ${_targetController.text}');
        });
      });
    } else if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startCall(video: widget.initialVideo);
      });
    }
  }

  void _onRtcChanged() {
    if (!mounted) return;
    setState(() {
      _speakerOn = _rtc.speakerphoneOn;
    });
  }

  @override
  void dispose() {
    _rtc.removeListener(_onRtcChanged);
    _callTimer?.cancel();
    _autoConnectTimer?.cancel();
    _securePollTimer?.cancel();
    if (_inCall || _ringingOutgoing) {
      rtcHangup();
    }
    if (_activeCallId.isNotEmpty && (_inCall || _ringingOutgoing)) {
      unawaited(
        _api.endIncidentCall(_activeCallId, reason: 'Đóng cửa sổ cuộc gọi'),
      );
    } else if (_incomingPending) {
      unawaited(_api.rejectIncidentCall(_activeCallId));
    }
    _api.setSecureCallCredentials(null, null);
    _pulseController.dispose();
    _targetController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _myCallerRole(AuthProvider auth) {
    return auth.user?.effectiveBackendRole ?? 'CuDan';
  }

  Future<void> _acceptIncomingSignal(Map<String, dynamic> pkt) async {
    if (_savingLog) return;
    setState(() => _savingLog = true);
    final auth = context.read<AuthProvider>();
    final myRole = _myCallerRole(auth);
    final myName = auth.user?.fullName ?? myRole;
    final callId = (pkt['sessionId'] ?? '').toString();
    if (callId.isEmpty) {
      setState(() => _savingLog = false);
      return;
    }
    final accepted = await _api.acceptIncidentCall(callId);
    if (!mounted) {
      if (accepted?['success'] == true) {
        await _api.endIncidentCall(callId, reason: 'Màn hình cuộc gọi đã đóng');
      }
      return;
    }
    final session = accepted?['data'];
    if (accepted?['success'] != true || session is! Map) {
      if (mounted) {
        setState(() {
          _savingLog = false;
          _statusNote = _api.lastErrorMessage ?? 'Không thể nhận cuộc gọi này.';
        });
      }
      return;
    }
    final channelToken = (session['channelToken'] ?? '').toString();
    if (channelToken.isEmpty) {
      await _api.endIncidentCall(callId, reason: 'Thiếu token kênh gọi');
      setState(() {
        _savingLog = false;
        _statusNote = 'Máy chủ không cấp token phiên gọi.';
      });
      return;
    }
    final peerRole = (pkt['initiatorRole'] ?? pkt['InitiatorRole'] ?? 'CuDan')
        .toString();
    final peerName = (pkt['initiatorName'] ?? 'Người gọi SmartStay').toString();
    final isVid =
        (pkt['callMode'] ?? 'Video').toString().toLowerCase() != 'audio';

    _callTimer?.cancel();
    _api.setSecureCallCredentials(callId, channelToken);
    setState(() {
      _activeCallId = callId;
      _incomingPending = false;
      _isInitiator = false;
      _savingLog = false;
      _targetRole = peerRole;
      _targetController.text = peerName;
      _inCall = true;
      _ringingOutgoing = false;
      _connected = true;
      _hasSavedCurrentCall = false;
      _isVideo = isVid;
      _camOn = isVid;
      _micOn = true;
      _elapsedSeconds = 0;
      _statusNote = 'Đã nhận máy! Đang thiết lập WebRTC 2 chiều...';
    });

    await rtcPrepareLocalMedia(isVid, '$myName ($myRole)');
    await rtcStartCalleePeer(
      jsonEncode({
        'callId': callId,
        'isVideo': isVid,
        'fromClientId': ApiService.callClientId,
        'fromName': myName,
        'fromRole': myRole,
        'peerClientId': (pkt['initiatorUserId'] ?? '').toString(),
        'peerRole': peerRole,
      }),
    );
    _startSecurePolling();
    _startElapsedTimer();
  }

  Future<void> _rejectIncomingCall() async {
    final sessionId = (widget.incomingCall?['sessionId'] ?? '').toString();
    if (sessionId.isNotEmpty) await _api.rejectIncidentCall(sessionId);
    _incomingPending = false;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _blockIncomingCaller() async {
    final call = widget.incomingCall;
    final callerId = (call?['initiatorUserId'] as num?)?.toInt();
    final sessionId = (call?['sessionId'] ?? '').toString();
    if (callerId == null || callerId <= 0 || _savingLog) return;
    setState(() => _savingLog = true);
    if (sessionId.isNotEmpty) {
      await _api.rejectIncidentCall(sessionId);
    }
    final res = await _api.manageCallRestriction(
      userId: callerId,
      restricted: true,
      blockMinutes: 30,
      reason: 'Chặn quấy rối / spam từ popup cuộc gọi đến',
    );
    _incomingPending = false;
    if (!mounted) return;
    setState(() => _savingLog = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res?['success'] == true
              ? 'Đã từ chối và tạm khóa quyền gọi của tài khoản 30 phút.'
              : (_api.lastErrorMessage ?? 'Không thể khóa quyền gọi lúc này.'),
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  void _startElapsedTimer() {
    _callTimer?.cancel();
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final iceState = _rtc.iceConnectionStateLabel;
      setState(() {
        _elapsedSeconds += 1;
        _statusNote = _isVideo
            ? 'Đang đàm thoại Video WebRTC 2 chiều (ICE: $iceState)'
            : 'Đang đàm thoại Thoại WebRTC HD (ICE: $iceState)';
      });
    });
  }

  void _startSecurePolling() {
    _securePollTimer?.cancel();
    _securePollTimer = Timer.periodic(const Duration(milliseconds: 800), (
      _,
    ) async {
      if (_pollingSecure || _activeCallId.isEmpty || !mounted) return;
      _pollingSecure = true;
      try {
        final signals = await _api.pollSecureCallSignals(
          _activeCallId,
          _lastSecureSignalId,
        );
        for (final signal in signals) {
          final id = (signal['seq'] as num?)?.toInt() ?? 0;
          if (id > _lastSecureSignalId) _lastSecureSignalId = id;
          await _handleRemoteCallSignal(signal);
        }

        final sessions = await _api.getActiveIncidentCalls();
        if (!mounted) return;
        final matching = sessions
            .where((item) => item['sessionId'] == _activeCallId)
            .toList();
        final current = matching.isEmpty ? null : matching.first;
        if (current == null) {
          if (_inCall || _ringingOutgoing) {
            _callTimer?.cancel();
            await _rtc.hangup();
            if (mounted) {
              setState(() {
                _inCall = false;
                _ringingOutgoing = false;
                _connected = false;
                _activeCallId = '';
                _statusNote = 'Cuộc gọi đã kết thúc.';
              });
              Future.delayed(const Duration(milliseconds: 700), () {
                if (mounted) Navigator.of(context).maybePop();
              });
            }
          }
          _securePollTimer?.cancel();
          return;
        }
        if (current['status'] == 'Connected' &&
            _isInitiator &&
            !_startingCallerPeer) {
          _startingCallerPeer = true;
          if (!mounted) return;
          final auth = context.read<AuthProvider>();
          final meta = {
            'callId': _activeCallId,
            'isVideo': _isVideo,
            'fromClientId': ApiService.callClientId,
            'fromName': auth.user?.fullName ?? 'SmartStay',
            'fromRole': _myCallerRole(auth),
            'peerRole': (current['targetRole'] ?? _targetRole).toString(),
          };
          await rtcStartCallerPeer(jsonEncode(meta));
          if (mounted) {
            setState(() {
              _ringingOutgoing = false;
              _inCall = true;
              _connected = true;
              _statusNote = 'Người nhận đã nghe máy. Đang kết nối WebRTC...';
            });
            _startElapsedTimer();
          }
        }
      } finally {
        _pollingSecure = false;
      }
    });
  }

  Future<void> _handleRemoteCallSignal(Map<String, dynamic> pkt) async {
    if (!mounted) return;
    final sigType = (pkt['signalType'] ?? '').toString();
    final callId = (pkt['callId'] ?? '').toString();
    if (_activeCallId.isEmpty || callId != _activeCallId) return;

    if (sigType == 'webrtc_offer' ||
        sigType == 'webrtc_answer' ||
        sigType == 'webrtc_ice') {
      await rtcHandleSignal(jsonEncode(pkt));
      return;
    }

    if (sigType == 'call_accepted') {
      _autoConnectTimer?.cancel();
      final auth = context.read<AuthProvider>();
      final myRole = _myCallerRole(auth);
      final myName = auth.user?.fullName ?? myRole;
      final peerRole = (pkt['fromRole'] ?? _targetRole).toString();
      final peerName = (pkt['fromName'] ?? '').toString();

      setState(() {
        _ringingOutgoing = false;
        _inCall = true;
        _connected = true;
        if (peerName.isNotEmpty) _targetController.text = peerName;
        _statusNote = 'Người nhận đã nghe máy! Đang kết nối WebRTC...';
      });
      _startElapsedTimer();

      await rtcStartCallerPeer(
        jsonEncode({
          'callId': callId,
          'apiBase': ApiService.baseUrl,
          'isVideo': _isVideo,
          'fromClientId': ApiService.callClientId,
          'fromName': myName,
          'fromRole': myRole,
          'peerRole': peerRole,
        }),
      );
    } else if (sigType == 'call_rejected') {
      _callTimer?.cancel();
      rtcHangup();
      setState(() {
        _ringingOutgoing = false;
        _inCall = false;
        _connected = false;
        _statusNote = 'Người nhận đã từ chối cuộc gọi';
      });
      await _persistCallRecord(status: 'Từ chối', duration: 0);
    } else if (sigType == 'call_ended') {
      _callTimer?.cancel();
      rtcHangup();
      final wasConnected = _connected;
      final dur = _elapsedSeconds;
      setState(() {
        _ringingOutgoing = false;
        _inCall = false;
        _connected = false;
        _statusNote =
            'Đối phương đã kết thúc cuộc gọi (${_formatDuration(dur)})';
      });
      if (wasConnected) {
        Future.delayed(const Duration(milliseconds: 500), _loadRecentLogs);
      }
    }
  }

  String get _contextType {
    if (_isSocialChatMode) return 'social_chat';
    if (widget.callPurpose == 'RentalInquiry' ||
        (widget.incomingCall?['contextType'] ?? '').toString() == 'booking') {
      return 'booking';
    }
    return 'incident';
  }

  String get _contextId {
    final incomingCtxId = (widget.incomingCall?['contextId'] ?? '').toString().trim();
    if (incomingCtxId.isNotEmpty) return incomingCtxId;
    if (_isSocialChatMode) {
      return widget.socialRoomId?.toString() ?? widget.targetUserId?.toString() ?? '';
    }
    if (_contextType == 'booking') {
      if (widget.roomCode != null && widget.roomCode!.isNotEmpty) {
        return widget.roomCode!;
      }
      return widget.roomId != null ? 'ROOM-${widget.roomId}' : '';
    }
    return widget.incidentId?.toString() ?? '';
  }

  Future<void> _loadRecentLogs() async {
    if (_isSocialChatMode) return;
    final ctxId = _contextId;
    if (ctxId.isEmpty) return;
    final list = await _api.getCallHistory(
      contextType: _contextType,
      contextId: ctxId,
    );
    if (!mounted) return;
    setState(() {
      _callLogs = list;
    });
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _startCall({required bool video}) async {
    if (_savingLog || _activeCallId.isNotEmpty) return;
    final isRentalInquiry = widget.callPurpose == 'RentalInquiry';
    final isSocialChat = widget.callPurpose == 'SocialChat';
    if (!isRentalInquiry && !isSocialChat && widget.incidentId == null) {
      setState(
        () => _statusNote =
            'Cuộc gọi bảo trì phải gắn với một sự cố. Mở cuộc gọi từ trang chi tiết sự cố.',
      );
      return;
    }
    setState(() {
      _savingLog = true;
      _statusNote = isSocialChat
          ? 'Đang khởi tạo cuộc gọi tới ${_targetController.text}...'
          : (isRentalInquiry
                ? 'Đang kết nối bộ phận Tư vấn thuê phòng...'
                : 'Đang kiểm tra quyền và khởi tạo phiên gọi ưu tiên...');
    });
    final effectiveTargetRole = isSocialChat
        ? 'CuDan'
        : (isRentalInquiry && _targetRole != 'Admin' ? 'QuanLy' : _targetRole);
    final response = await _api.initiateIncidentCall(
      incidentId: (isRentalInquiry || isSocialChat) ? null : widget.incidentId,
      callPurpose: widget.callPurpose,
      contextType: _contextType,
      contextId: _contextId,
      roomId: widget.roomId,
      targetUserId: widget.targetUserId,
      socialRoomId: widget.socialRoomId,
      targetRole: effectiveTargetRole,
      callMode: video ? 'Video' : 'Audio',
      note: _noteController.text.trim(),
    );
    final session = response?['data'];
    final sessionId = session is Map
        ? (session['sessionId'] ?? '').toString()
        : '';
    final token = session is Map
        ? (session['channelToken'] ?? '').toString()
        : '';
    if (response?['success'] != true || sessionId.isEmpty || token.isEmpty) {
      if (mounted) {
        setState(() {
          _savingLog = false;
          _statusNote =
              _api.lastErrorMessage ??
              response?['message']?.toString() ??
              'Không thể tạo phiên gọi.';
        });
      }
      return;
    }

    if (!mounted) {
      await _api.endIncidentCall(
        sessionId,
        reason: 'Màn hình cuộc gọi đã đóng',
      );
      return;
    }
    final auth = context.read<AuthProvider>();
    final myRole = _myCallerRole(auth);
    final myName = auth.user?.fullName ?? 'Người dùng SmartStay';
    _api.setSecureCallCredentials(sessionId, token);
    setState(() {
      _savingLog = false;
      _activeCallId = sessionId;
      _isInitiator = true;
      _ringingOutgoing = true;
      _inCall = false;
      _connected = false;
      _hasSavedCurrentCall = false;
      _isVideo = video;
      _camOn = video;
      _micOn = true;
      _elapsedSeconds = 0;
      _statusNote = isSocialChat
          ? 'Đang đổ chuông tới ${_targetController.text}...'
          : (isRentalInquiry
                ? 'Đang đổ chuông tới Ban Quản Lý (Tư vấn thuê phòng${widget.roomCode != null ? ' ${widget.roomCode}' : ''}).'
                : 'Đang đổ chuông tới $effectiveTargetRole cho sự cố #${widget.incidentId}. Chờ người trực nhận cuộc gọi.');
    });
    await rtcPrepareLocalMedia(video, '$myName ($myRole)');
    if (mounted) _startSecurePolling();
  }

  Future<void> _persistCallRecord({
    required String status,
    required int duration,
  }) async {
    if (_hasSavedCurrentCall) return;
    _hasSavedCurrentCall = true;
    final auth = context.read<AuthProvider>();
    final callerName = auth.user?.fullName ?? 'Người dùng SmartStay';
    final callerRole = _myCallerRole(auth);
    final partnerName = _targetController.text.trim().isEmpty
        ? 'Ban Quản Lý'
        : _targetController.text.trim();
    final note = _noteController.text.trim().isEmpty
        ? 'Cuộc gọi ${_isVideo ? 'Video Call' : 'Thoại'} WebRTC ($status)'
        : _noteController.text.trim();

    setState(() => _savingLog = true);
    final res = await _api.postSyncCallLog({
      'CallId': _activeCallId.isEmpty ? null : _activeCallId,
      'NguoiGoi': '$callerName (${auth.currentRole})',
      'VaiTroNguoiGoi': callerRole,
      'NguoiNhan': partnerName,
      'VaiTroNguoiNhan': _targetRole,
      'LoaiCuocGoi': _isVideo ? 'Video' : 'Thoại',
      'TrangThai': status,
      'ThoiLuongGiay': duration,
      'NoiDungTraoDoi': note,
    });

    if (!mounted) return;
    setState(() {
      _savingLog = false;
      if (res != null && res['cuocGois'] is List) {
        _callLogs = (res['cuocGois'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      } else {
        _callLogs.insert(0, {
          'nguoiGoi': callerName,
          'nguoiNhan': partnerName,
          'vaiTroNguoiNhan': _targetRole,
          'loaiCuocGoi': _isVideo ? 'Video' : 'Thoại',
          'trangThai': status,
          'thoiLuongGiay': duration,
          'noiDungTraoDoi': note,
        });
      }
    });
  }

  Future<void> _endAndSaveCall() async {
    if (!_inCall && !_ringingOutgoing && widget.incomingCall == null) return;
    _callTimer?.cancel();
    _autoConnectTimer?.cancel();
    final wasConnected = _connected;
    final duration = wasConnected
        ? (_elapsedSeconds > 0 ? _elapsedSeconds : 1)
        : 0;
    rtcHangup();
    setState(() {
      _inCall = false;
      _ringingOutgoing = false;
      _connected = false;
      _statusNote = wasConnected
          ? 'Đã kết thúc & đồng bộ nhật ký (${_formatDuration(duration)})'
          : 'Đã hủy cuộc gọi trước khi nghe máy';
    });

    final endedSessionId = _activeCallId;
    _activeCallId = '';
    if (endedSessionId.isNotEmpty) {
      await _api.endIncidentCall(
        endedSessionId,
        reason: wasConnected
            ? 'Kết thúc bởi người tham gia'
            : 'Hủy trước khi nhận',
      );
    }
    _securePollTimer?.cancel();
    _api.setSecureCallCredentials(null, null);
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSocialMode = _isSocialChatMode;
    final size = MediaQuery.of(context).size;
    final width = size.width;
    final height = size.height;
    final maxDialogWidth = _isFullscreen
        ? width
        : (isSocialMode
              ? (width > 560 ? 520.0 : width - 24)
              : (width > 720 ? 680.0 : width - 24));
    final maxDialogHeight = _isFullscreen ? height : 680.0;

    final headerTitle = isSocialMode
        ? (_targetController.text.trim().isNotEmpty
              ? _targetController.text.trim()
              : 'Cuộc gọi cư dân')
        : 'Tổng Đài Thoại & Video Call SmartStay';
    final headerSubtitle = isSocialMode
        ? (widget.isGroupCall
              ? 'Cuộc gọi nhóm · ${widget.participantNames.isNotEmpty ? widget.participantNames.length : 2} thành viên'
              : (_isVideo ? 'Cuộc gọi Video riêng tư' : 'Cuộc gọi Thoại riêng tư'))
        : 'Kết nối Người dùng • Ban Quản lý • Admin • Kỹ thuật viên';

    return Dialog(
      insetPadding: _isFullscreen
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_isFullscreen ? 0 : 20),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxDialogWidth,
          maxHeight: maxDialogHeight,
        ),
        child: Column(
          mainAxisSize: _isFullscreen ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              color: const Color(0xFF0F172A),
              child: Row(
                children: [
                  Icon(
                    _isVideo
                        ? Icons.videocam_outlined
                        : Icons.call_outlined,
                    color: const Color(0xFF93C5FD),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          headerSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      _isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      color: Colors.white,
                    ),
                    tooltip: _isFullscreen ? 'Thu nhỏ' : 'Toàn màn hình',
                    onPressed: () {
                      setState(() => _isFullscreen = !_isFullscreen);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Đóng',
                    onPressed: () {
                      if (_inCall || _ringingOutgoing) {
                        _endAndSaveCall();
                      } else {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildVideoStage(),
                    if (isSocialMode && widget.participantNames.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        widget.isGroupCall
                            ? 'Thành viên trong nhóm (${widget.participantNames.length})'
                            : 'Người tham gia',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: widget.participantNames
                            .map(
                              (name) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: SmartStayColors.surfaceSubtleOf(context),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: SmartStayColors.borderOf(context),
                                  ),
                                ),
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: SmartStayColors.inkOf(context),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _buildCallControls(),
                    if (!isSocialMode) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: SmartStayColors.accentSoftOf(context),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: SmartStayColors.accentOf(context)
                                .withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _contextType == 'booking'
                                  ? Icons.home_work_outlined
                                  : Icons.build_circle_outlined,
                              size: 18,
                              color: SmartStayColors.accentOf(context),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _contextType == 'booking'
                                    ? 'Tư vấn / Duyệt thuê phòng${_contextId.isNotEmpty ? ' · $_contextId' : ''}'
                                    : 'Sự cố kỹ thuật${_contextId.isNotEmpty ? ' · #$_contextId' : ''}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: SmartStayColors.inkOf(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    TextField(
                      controller: _targetController,
                      enabled: !_inCall,
                      decoration: const InputDecoration(
                        labelText: 'Người nhận cuộc gọi / Số phòng',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _noteController,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Biên bản / Ghi chú tình hình trao đổi',
                        hintText:
                            'VD: Báo cáo rò rỉ nước P.305 hoặc xác nhận gia hạn...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(
                          Icons.history_rounded,
                          size: 17,
                          color: _callPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Nhật ký cuộc gọi gần đây (${_callLogs.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_callLogs.isEmpty)
                      Text(
                        'Chưa có cuộc gọi nào được ghi nhận trong phiên.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      )
                    else
                      ..._callLogs.take(4).map((log) {
                        final isVid = log['loaiCuocGoi'] == 'Video';
                        final secs =
                            (log['thoiLuongGiay'] as num?)?.toInt() ?? 0;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isVid
                                    ? Icons.videocam_rounded
                                    : Icons.call_rounded,
                                size: 18,
                                color: isVid ? Colors.blue : Colors.green,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${log['nguoiNhan'] ?? 'Ban Quản Lý'} (${log['vaiTroNguoiNhan'] ?? 'QuanLy'})',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    if ((log['noiDungTraoDoi'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      Text(
                                        log['noiDungTraoDoi'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: _callTextSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: SmartStayColors.surfaceOf(context),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.grey.shade300,
                                  ),
                                ),
                                child: Text(
                                  _formatDuration(secs),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoStage() {
    final screenHeight = MediaQuery.of(context).size.height;
    final stageHeight = _isFullscreen
        ? (screenHeight - 235).clamp(320.0, 760.0)
        : 255.0;
    final showRemoteVideo =
        _inCall &&
        _isVideo &&
        _rtc.isRenderersInitialized &&
        _rtc.remoteRenderer.srcObject != null &&
        _rtc.hasRemoteVideo;
    final showLocalVideo =
        _inCall &&
        _isVideo &&
        _camOn &&
        _rtc.isRenderersInitialized &&
        _rtc.localRenderer.srcObject != null &&
        _rtc.hasLocalVideo;

    return Container(
      height: stageHeight,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const RadialGradient(
          center: Alignment.topRight,
          radius: 1.4,
          colors: [Color(0xFF1E293B), Color(0xFF0F172A), Color(0xFF020617)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Remote Video / Audio Renderer (cũng chịu trách nhiệm phát âm thanh từ đối phương)
          if (_inCall &&
              _rtc.isRenderersInitialized &&
              _rtc.remoteRenderer.srcObject != null)
            Positioned.fill(
              child: Opacity(
                opacity: showRemoteVideo ? 1.0 : 0.01,
                child: RTCVideoView(
                  _rtc.remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ),

          // 2. Avatar & Trạng thái (hiển thị khi cuộc gọi thoại hoặc chưa có hình camera đối phương)
          if (!showRemoteVideo)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _pulseController,
                    builder: (_, child) {
                      final glow = _inCall
                          ? (6 + _pulseController.value * 14)
                          : 0.0;
                      return Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFF4F46E5), Color(0xFF2563EB)],
                          ),
                          boxShadow: _inCall
                              ? [
                                  BoxShadow(
                                    color: Colors.blueAccent.withValues(
                                      alpha: 0.55,
                                    ),
                                    blurRadius: 16,
                                    spreadRadius: glow / 2,
                                  ),
                                ]
                              : null,
                        ),
                        child: Icon(
                          _inCall && _isVideo && _camOn
                              ? Icons.videocam_rounded
                              : Icons.headset_mic_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _targetController.text.isEmpty
                          ? 'Ban Quản Lý SmartStay'
                          : _targetController.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _connected
                          ? Colors.green.shade700
                          : (_ringingOutgoing
                                ? Colors.amber.shade800
                                : Colors.blueGrey.shade700),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _connected
                          ? '${_isVideo ? 'VIDEO WEBRTC' : 'VOICE WEBRTC'} • ${_formatDuration(_elapsedSeconds)}'
                          : (_ringingOutgoing
                                ? 'ĐANG ĐỔ CHUÔNG...'
                                : (_savingLog
                                      ? 'ĐANG LƯU...'
                                      : 'SẴN SÀNG KẾT NỐI')),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (_statusNote != null) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        _statusNote!,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.lightBlueAccent,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          // 3. Thanh trạng thái nổi trên góc trái khi đang xem Video trực tiếp
          if (showRemoteVideo)
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.fiber_manual_record,
                      color: Color(0xFF4ADE80),
                      size: 12,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${_targetController.text} • ${_formatDuration(_elapsedSeconds)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 3b. Nút Phóng to / Thu nhỏ toàn màn hình ở góc trên bên phải khung hình Video
          Positioned(
            right: 10,
            top: 10,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => setState(() => _isFullscreen = !_isFullscreen),
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white38),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isFullscreen ? 'Thu nhỏ' : 'Toàn màn hình',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Ô Picture-in-Picture (PiP) hiển thị Camera của chính bạn
          if (_isVideo && _camOn)
            Positioned(
              right: 12,
              bottom: 12,
              child: Container(
                width: _isFullscreen ? 156 : 112,
                height: _isFullscreen ? 112 : 80,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF334155),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white70, width: 1.5),
                ),
                child: showLocalVideo
                    ? RTCVideoView(
                        _rtc.localRenderer,
                        mirror: true,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _inCall
                                ? Icons.face_retouching_natural
                                : Icons.videocam_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Cam của bạn',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCallControls() {
    final auth = context.watch<AuthProvider>();
    final myRole = auth.user?.effectiveBackendRole ?? 'CuDan';
    final isSocialChat = widget.callPurpose == 'SocialChat' ||
        (widget.incomingCall?['callPurpose'] ?? '').toString().toLowerCase() ==
            'socialchat';
    final canBlockCaller = (myRole == 'Admin' || myRole == 'QuanLy') && !isSocialChat;
    final isRentalInquiry = widget.callPurpose == 'RentalInquiry';
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        if (_incomingPending) ...[
          ElevatedButton.icon(
            onPressed: _savingLog
                ? null
                : () => _acceptIncomingSignal(widget.incomingCall!),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.call_rounded, size: 18),
            label: const Text('Nghe máy'),
          ),
          ElevatedButton.icon(
            onPressed: _savingLog ? null : _rejectIncomingCall,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.call_end_rounded, size: 18),
            label: const Text('Từ chối cuộc gọi'),
          ),
          if (canBlockCaller)
            OutlinedButton.icon(
              onPressed: _savingLog ? null : _blockIncomingCaller,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.orange.shade900,
                side: BorderSide(color: Colors.orange.shade700),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              icon: const Icon(Icons.block_rounded, size: 18),
              label: const Text('Chặn 30p'),
            ),
        ] else if (_ringingOutgoing && !_inCall) ...[
          ElevatedButton.icon(
            onPressed: _savingLog ? null : _endAndSaveCall,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.call_end_rounded, size: 18),
            label: const Text('Hủy / Kết thúc cuộc gọi'),
          ),
        ] else if (!_inCall &&
            widget.incidentId == null &&
            !isRentalInquiry &&
            !isSocialChat) ...[
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Cuộc gọi phải gắn với sự cố. Mở mục Gọi từ trang chi tiết sự cố để tiếp tục.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _callTextSecondary, fontSize: 13),
            ),
          ),
        ] else if (!_inCall) ...[
          ElevatedButton.icon(
            onPressed: _savingLog ? null : () => _startCall(video: false),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.call_rounded, size: 18),
            label: const Text('Gọi Thoại'),
          ),
          ElevatedButton.icon(
            onPressed: _savingLog ? null : () => _startCall(video: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _callPrimary,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.videocam_rounded, size: 18),
            label: const Text('Gọi Video HD'),
          ),
        ] else ...[
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _micOn = !_micOn);
              rtcSetMic(_micOn);
            },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: Icon(
              _micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
              color: _micOn ? Colors.blue : Colors.red,
            ),
            label: Text(_micOn ? 'Tắt Mic' : 'Bật Mic'),
          ),
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _camOn = !_camOn;
                if (_camOn) _isVideo = true;
              });
              rtcSetCam(_camOn);
            },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: Icon(
              _camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
              color: _camOn ? Colors.blue : Colors.red,
            ),
            label: Text(_camOn ? 'Tắt Camera' : 'Bật Camera'),
          ),
          if (!kIsWeb)
            OutlinedButton.icon(
              onPressed: () async {
                await _rtc.toggleSpeakerphone();
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              icon: Icon(
                _speakerOn
                    ? Icons.volume_up_rounded
                    : Icons.phone_in_talk_rounded,
                color: _speakerOn ? Colors.indigo : Colors.orange,
              ),
              label: Text(_speakerOn ? 'Loa ngoài' : 'Loa trong'),
            ),
          if (!kIsWeb && _isVideo)
            IconButton(
              onPressed: _camOn ? () => _rtc.switchCamera() : null,
              tooltip: 'Đổi camera trước/sau',
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              icon: const Icon(Icons.cameraswitch_rounded, size: 20),
            ),
          ElevatedButton.icon(
            onPressed: _endAndSaveCall,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            icon: const Icon(Icons.call_end_rounded, size: 18),
            label: const Text('Kết thúc cuộc gọi'),
          ),
        ],
      ],
    );
  }
}
