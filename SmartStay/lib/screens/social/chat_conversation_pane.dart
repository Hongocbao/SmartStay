import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/social_chat_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_chat_provider.dart';
import '../../services/api_transport.dart';
import '../../theme/smartstay_theme.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/smartstay_delete_dialog.dart';
import '../../widgets/smartstay_video_player_dialog.dart';
import '../../widgets/social_call_modal.dart';
import '../../widgets/u477_emoji_picker.dart';

const Color _kOnlineGreen = Color(0xFF22C55E);
const Color _kMineBubble = Color(0xFF4F46E5);

String _normalizeChatMediaUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('http://smartstay-admin.onrender.com')) {
    return 'https://${trimmed.substring('http://'.length)}';
  }
  return trimmed;
}

/// Chữ viết tắt từ họ tên (VD: "Hồ Ngọc Bảo" -> "HB").
String socialInitials(String fullName) {
  final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'CD';
  if (parts.length == 1) {
    final p = parts.first;
    return p.substring(0, p.length >= 2 ? 2 : 1).toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Thời gian gọn kiểu Messenger: hôm nay -> "14:05", khác ngày -> "12/10".
String socialShortTime(DateTime t) {
  final now = DateTime.now();
  final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
  return sameDay ? '${_two(t.hour)}:${_two(t.minute)}' : '${_two(t.day)}/${_two(t.month)}';
}

String _dayLabel(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Hôm nay';
  if (diff == 1) return 'Hôm qua';
  return '${_two(t.day)}/${_two(t.month)}/${t.year}';
}

/// Avatar tròn có chấm xanh "đang hoạt động".
class SocialAvatar extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final double radius;
  final bool isGroup;
  final bool isOnline;

  const SocialAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    this.radius = 22,
    this.isGroup = false,
    this.isOnline = false,
  });

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl?.trim() ?? '';
    final hasImage = url.startsWith('http');
    final dot = (radius * 0.62).clamp(9.0, 15.0);

    return Semantics(
      label: isOnline ? '$name, đang hoạt động' : name,
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: radius,
              backgroundColor: SmartStayColors.accentSoftOf(context),
              backgroundImage: hasImage ? NetworkImage(url) : null,
              child: hasImage
                  ? null
                  : (isGroup
                        ? Icon(
                            Icons.groups_outlined,
                            size: radius * 1.05,
                            color: SmartStayColors.accentOf(context),
                          )
                        : Text(
                            socialInitials(name),
                            style: TextStyle(
                              fontSize: radius * 0.66,
                              fontWeight: FontWeight.w700,
                              color: SmartStayColors.accentOf(context),
                            ),
                          )),
            ),
            if (isOnline)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  key: const Key('online_dot'),
                  width: dot,
                  height: dot,
                  decoration: BoxDecoration(
                    color: _kOnlineGreen,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: SmartStayColors.surfaceOf(context),
                      width: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Khung hội thoại dùng chung cho cột phải (Desktop/Web) và màn hình chat riêng (Mobile).
class ChatConversationPane extends StatefulWidget {
  final ChatRoomModel room;
  final bool autoStartVideoCall;
  final VoidCallback? onBack;
  final VoidCallback? onLeftRoom;

  const ChatConversationPane({
    super.key,
    required this.room,
    this.autoStartVideoCall = false,
    this.onBack,
    this.onLeftRoom,
  });

  @override
  State<ChatConversationPane> createState() => _ChatConversationPaneState();
}

class _ChatConversationPaneState extends State<ChatConversationPane> {
  final _msgController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  bool _sending = false;
  bool _uploadingImage = false;
  bool _uploadingVideo = false;
  bool _polling = false;
  bool _showInfo = false;
  bool _showComposerEmojiPicker = false;
  int? _hoveredMessageId;
  int? _activeMenuMessageId;
  int _lastMessageCount = 0;
  final Map<int, GlobalKey> _reactionAnchorKeys = {};
  final Map<int, GlobalKey> _moreButtonKeys = {};

  GlobalKey _anchorKeyFor(int messageId) =>
      _reactionAnchorKeys.putIfAbsent(messageId, () => GlobalKey());

  GlobalKey _moreButtonKeyFor(int messageId) =>
      _moreButtonKeys.putIfAbsent(messageId, () => GlobalKey());

  void _insertEmojiIntoComposer(String emoji) {
    final text = _msgController.text;
    final sel = _msgController.selection;
    if (sel.isValid && sel.start >= 0 && sel.end >= sel.start) {
      final next = text.replaceRange(sel.start, sel.end, emoji);
      _msgController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: sel.start + emoji.length),
      );
    } else {
      final next = '$text$emoji';
      _msgController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  Future<void> _commitReactionToggle(ChatMessageItem m, String emoji) async {
    if (!mounted) return;
    final myUserId = context.read<AuthProvider>().user?.userId ?? 0;
    final res = await context.read<SocialChatProvider>().toggleMessageReaction(
      _roomId,
      m.messageId,
      emoji,
      currentUserId: myUserId,
    );
    if (!mounted) return;
    if (!res.ok) {
      _snack(res.message, isError: true);
    }
  }

  void _triggerReactionWithFlight(
    ChatMessageItem m,
    String emoji,
    Offset? fromGlobalCenter,
  ) {
    if (fromGlobalCenter == null || fromGlobalCenter == Offset.zero) {
      unawaited(_commitReactionToggle(m, emoji));
      return;
    }
    final anchorBox =
        _anchorKeyFor(m.messageId).currentContext?.findRenderObject()
            as RenderBox?;
    if (anchorBox == null || !anchorBox.attached) {
      unawaited(_commitReactionToggle(m, emoji));
      return;
    }
    final toGlobalCenter = anchorBox.localToGlobal(
      Offset(
        m.isMine ? anchorBox.size.width - 14 : 14,
        anchorBox.size.height - 2,
      ),
    );
    launchU477ArcFlight(
      context,
      emoji: emoji,
      fromGlobalCenter: fromGlobalCenter,
      toGlobalCenter: toGlobalCenter,
      onLand: () => unawaited(_commitReactionToggle(m, emoji)),
    );
  }

  Future<void> _openReactionPickerForMessage(ChatMessageItem m) async {
    if (m.isRecalled) return;
    final picked = await showDialog<({String emoji, Offset pos})>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) {
        final maxW = (MediaQuery.of(ctx).size.width - 24).clamp(260.0, 304.0);
        return Center(
          child: U477EmojiPicker(
            width: maxW,
            onEmojiSelected: (emoji, globalCenter) {
              Navigator.of(ctx).pop((emoji: emoji, pos: globalCenter));
            },
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    _triggerReactionWithFlight(m, picked.emoji, picked.pos);
  }

  int get _roomId => widget.room.roomId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final prov = context.read<SocialChatProvider>();
      prov.loadMyActivePenalties();
      await _refreshMessages();
      if (!mounted) return;
      // Server đã cập nhật LastReadAt -> làm mới danh sách để xóa badge chưa đọc
      unawaited(prov.loadRooms());
      if (widget.autoStartVideoCall) {
        _startCall(isVideo: true);
      }
      _pollTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
        if (mounted) _refreshMessages();
      });
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refreshMessages() async {
    if (_polling || !mounted) return;
    _polling = true;
    try {
      await context.read<SocialChatProvider>().loadRoomMessages(_roomId);
    } finally {
      _polling = false;
    }
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (animate) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(target);
        // Nhịp cuộn phụ sau khi ảnh/video cao ở đáy hoàn tất đo layout
        Future<void>.delayed(const Duration(milliseconds: 180), () {
          if (!mounted || !_scrollController.hasClients) return;
          final settled = _scrollController.position.maxScrollExtent;
          if ((settled - _scrollController.offset).abs() > 8) {
            _scrollController.jumpTo(settled);
          }
        });
      }
    });
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            msg,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
          backgroundColor: isError ? SmartStayColors.danger : SmartStayColors.success,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _sendText() async {
    final text = _msgController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await context.read<SocialChatProvider>().sendTextMessage(_roomId, text);
      if (!mounted) return;
      if (res.ok) {
        _msgController.clear();
        _scrollToBottom();
      } else {
        _snack(res.error ?? 'Không thể gửi tin nhắn.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_uploadingImage || _uploadingVideo) return;
    final picked = await pickImageFile();
    if (picked == null || !mounted) return;
    final rawBase64 = picked.dataUrl.isNotEmpty
        ? picked.dataUrl
        : (picked.bytes != null ? base64Encode(picked.bytes!) : '');
    if (rawBase64.isEmpty) return;

    setState(() => _uploadingImage = true);
    try {
      final res = await context.read<SocialChatProvider>().uploadAndSendImage(
        roomId: _roomId,
        base64OrDataUrl: rawBase64,
        fileName: picked.fileName,
        contentType: picked.mimeType,
      );
      if (!mounted) return;
      if (res.ok) {
        _scrollToBottom();
      } else {
        _snack(res.error ?? 'Không thể gửi ảnh.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _pickAndSendVideo() async {
    if (_uploadingVideo || _uploadingImage) return;
    final picked = await pickMediaFile(acceptVideo: true, useCamera: false);
    if (picked == null || !mounted) return;
    final bytes = picked.bytes;
    if (bytes == null || bytes.isEmpty) {
      _snack('Không đọc được dữ liệu video đã chọn.', isError: true);
      return;
    }
    if (bytes.length > 20 * 1024 * 1024) {
      _snack('Kích thước video tối đa 20MB.', isError: true);
      return;
    }
    final mime = picked.mimeType.trim().isNotEmpty
        ? picked.mimeType.trim()
        : 'video/mp4';
    final rawBase64 = 'data:$mime;base64,${base64Encode(bytes)}';

    setState(() => _uploadingVideo = true);
    try {
      final res = await context.read<SocialChatProvider>().uploadAndSendVideo(
        roomId: _roomId,
        base64OrDataUrl: rawBase64,
        fileName: picked.fileName,
        contentType: mime,
      );
      if (!mounted) return;
      if (res.ok) {
        _scrollToBottom();
      } else {
        _snack(res.error ?? 'Không thể gửi video.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploadingVideo = false);
    }
  }

  Future<void> _startCall({required bool isVideo}) async {
    final prov = context.read<SocialChatProvider>();
    final callPenalty = prov.activePenaltyFor('call');
    if (callPenalty != null) {
      _snack(
        callPenalty.formattedMessage.isNotEmpty
            ? callPenalty.formattedMessage
            : 'Tính năng gọi đang bị tạm khóa.',
        isError: true,
      );
      return;
    }

    await showSocialCallModal(
      context,
      socialRoomId: _roomId,
      targetUserId: widget.room.peerUserId,
      peerOrGroupName: widget.room.name,
      participantNames: widget.room.members.map((m) => m.fullName).toList(),
      isGroupCall: widget.room.isGroup,
      initialVideo: isVideo,
      autoStart: true,
    );
    if (!mounted) return;
    await _refreshMessages();
    _scrollToBottom();
  }

  Future<void> _copyMessage(ChatMessageItem m) async {
    final text = m.content.isNotEmpty ? m.content : (m.mediaUrl ?? '');
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    _snack('Đã sao chép tin nhắn.');
  }

  Future<void> _confirmRecall(ChatMessageItem m) async {
    ({bool ok, String message})? recallRes;
    final ok = await showSmartStayDeleteDialog(
      context,
      title: 'Thu hồi tin nhắn?',
      message:
          'Tin nhắn sẽ được thu hồi với mọi người trong đoạn chat. Thao tác này không thể hoàn tác.',
      confirmText: 'Thu hồi',
      cancelText: 'Hủy',
      onConfirm: () async {
        recallRes = await context
            .read<SocialChatProvider>()
            .recallMessage(_roomId, m.messageId);
        if (recallRes?.ok != true) {
          throw Exception(
            recallRes?.message ?? 'Không thể thu hồi tin nhắn lúc này.',
          );
        }
        return true;
      },
    );
    if (!ok || !mounted) return;
    if (recallRes != null) {
      _snack(recallRes!.message, isError: !recallRes!.ok);
    }
  }

  void _showMessageActions(ChatMessageItem m) {
    if (m.isRecalled) return;
    final canRecall = m.canBeRecalled;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: SmartStayColors.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final quick in const ['👍', '❤️', '😂', '😮', '😢', '🙏'])
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(_commitReactionToggle(m, quick));
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(quick, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Chọn emoji khác',
                    icon: Icon(
                      Icons.add_reaction_outlined,
                      color: SmartStayColors.accentOf(ctx),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openReactionPickerForMessage(m);
                    },
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: SmartStayColors.borderOf(ctx)),
            ListTile(
              leading: Icon(Icons.copy_rounded, color: SmartStayColors.inkOf(ctx)),
              title: const Text('Sao chép'),
              onTap: () {
                Navigator.pop(ctx);
                _copyMessage(m);
              },
            ),
            if (canRecall)
              ListTile(
                leading: Icon(Icons.undo_rounded, color: SmartStayColors.dangerOf(ctx)),
                title: Text(
                  'Thu hồi',
                  style: TextStyle(color: SmartStayColors.dangerOf(ctx)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmRecall(m);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showImagePreview(String url, {ChatMessageItem? message}) {
    final canReact = message != null && !message.isRecalled;
    final canRecall = message != null && message.canBeRecalled;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(child: Image.network(url, fit: BoxFit.contain)),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canReact)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: IconButton(
                        tooltip: 'Thả cảm xúc vào ảnh',
                        icon: const Icon(
                          Icons.add_reaction_outlined,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _openReactionPickerForMessage(message);
                        },
                      ),
                    ),
                  if (canRecall)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: IconButton(
                        tooltip: 'Thu hồi ảnh',
                        icon: const Icon(
                          Icons.undo_rounded,
                          color: Color(0xFFFDA4AF),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmRecall(message);
                        },
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: IconButton(
                      tooltip: 'Đóng ảnh',
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showVideoPreview(String url, {ChatMessageItem? message}) {
    showSmartStayVideoPlayerDialog(
      context,
      title: message != null ? 'Video từ ${message.senderName}' : 'Video trong đoạn chat',
      videoUrl: url,
      headerPrefix: 'Video tin nhắn',
    );
  }

  Future<void> _leaveGroup() async {
    final myId = context.read<AuthProvider>().user?.userId;
    if (myId == null) return;
    ({bool ok, String message})? leaveRes;
    final ok = await showSmartStayDeleteDialog(
      context,
      title: 'Rời nhóm?',
      message:
          'Bạn sẽ không còn nhận tin nhắn từ nhóm "${widget.room.name}".',
      confirmText: 'Rời nhóm',
      cancelText: 'Ở lại',
      onConfirm: () async {
        leaveRes = await context
            .read<SocialChatProvider>()
            .leaveGroup(_roomId, myId);
        if (leaveRes?.ok != true) {
          throw Exception(
            leaveRes?.message ?? 'Không thể rời nhóm lúc này.',
          );
        }
        return true;
      },
    );
    if (!ok || !mounted) return;
    if (leaveRes != null) {
      _snack(leaveRes!.message, isError: !leaveRes!.ok);
      if (leaveRes!.ok) widget.onLeftRoom?.call();
    }
  }

  void _openInfo(bool wide, ChatRoomModel room, List<ChatMessageItem> messages) {
    if (wide) {
      setState(() => _showInfo = !_showInfo);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: SmartStayColors.surfaceOf(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _ChatInfoPanel(
          room: room,
          messages: messages,
          myUserId: context.read<AuthProvider>().user?.userId,
          onClose: () => Navigator.pop(ctx),
          onPreviewImage: _showImagePreview,
          onPreviewVideo: _showVideoPreview,
          onLeaveGroup: () {
            Navigator.pop(ctx);
            _leaveGroup();
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<SocialChatProvider>();
    final room = prov.rooms.where((r) => r.roomId == _roomId).firstOrNull ?? widget.room;
    final messages = prov.messagesForRoom(_roomId);
    final chatPenalty = prov.activePenaltyFor('chat');
    final callPenalty = prov.activePenaltyFor('call');

    if (messages.length != _lastMessageCount) {
      final firstLoad = _lastMessageCount == 0;
      _lastMessageCount = messages.length;
      _scrollToBottom(animate: !firstLoad);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final chatColumn = Container(
          color: SmartStayColors.surfaceOf(context),
          child: Column(
            children: [
              _buildHeader(room, messages, wide),
              if (chatPenalty != null || callPenalty != null)
                _buildPenaltyBanner(chatPenalty ?? callPenalty!),
              Expanded(child: _buildMessageList(room, messages)),
              _buildComposer(chatPenalty != null),
            ],
          ),
        );

        if (wide && _showInfo) {
          return Row(
            children: [
              Expanded(child: chatColumn),
              VerticalDivider(width: 1, thickness: 1, color: SmartStayColors.borderOf(context)),
              SizedBox(
                width: 300,
                child: _ChatInfoPanel(
                  room: room,
                  messages: messages,
                  myUserId: context.read<AuthProvider>().user?.userId,
                  onClose: () => setState(() => _showInfo = false),
                  onPreviewImage: _showImagePreview,
                  onPreviewVideo: _showVideoPreview,
                  onLeaveGroup: _leaveGroup,
                ),
              ),
            ],
          );
        }
        return chatColumn;
      },
    );
  }

  Widget _buildHeader(ChatRoomModel room, List<ChatMessageItem> messages, bool wide) {
    final onlineCount = room.members.where((m) => m.isOnline).length;
    final subtitle = room.isGroup
        ? '${room.memberCount} thành viên${onlineCount > 0 ? ' · $onlineCount đang hoạt động' : ''}'
        : (room.isOnline ? 'Đang hoạt động' : 'Ngoại tuyến');

    Widget action(IconData icon, String tooltip, VoidCallback onTap, {bool active = false}) {
      return IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        style: active
            ? IconButton.styleFrom(backgroundColor: SmartStayColors.accentSoftOf(context))
            : null,
        icon: Icon(icon, size: 22, color: SmartStayColors.accentOf(context)),
      );
    }

    return Container(
      height: 64,
      padding: EdgeInsets.only(left: widget.onBack != null ? 4 : 16, right: 8),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        border: Border(bottom: BorderSide(color: SmartStayColors.borderOf(context))),
      ),
      child: Row(
        children: [
          if (widget.onBack != null)
            IconButton(
              tooltip: 'Quay lại',
              onPressed: widget.onBack,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: Icon(Icons.arrow_back_rounded, color: SmartStayColors.inkOf(context)),
            ),
          SocialAvatar(
            name: room.name,
            avatarUrl: room.avatarUrl,
            radius: 20,
            isGroup: room.isGroup,
            isOnline: room.isOnline,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: (!room.isGroup && room.isOnline)
                        ? SmartStayColors.successOf(context)
                        : SmartStayColors.mutedInkOf(context),
                  ),
                ),
              ],
            ),
          ),
          action(Icons.call_outlined, 'Gọi thoại', () => _startCall(isVideo: false)),
          action(Icons.videocam_outlined, 'Gọi video', () => _startCall(isVideo: true)),
          action(
            Icons.info_outline_rounded,
            'Thông tin đoạn chat',
            () => _openInfo(wide, room, messages),
            active: wide && _showInfo,
          ),
        ],
      ),
    );
  }

  Widget _buildPenaltyBanner(ActiveSpamPenalty p) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: SmartStayColors.dangerSoftOf(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.gpp_bad_outlined, color: SmartStayColors.dangerOf(context), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              p.formattedMessage.isNotEmpty
                  ? p.formattedMessage
                  : 'Tài khoản của bạn đang bị hạn chế do vi phạm: ${p.reason}',
              style: TextStyle(
                fontSize: 12.5,
                color: SmartStayColors.dangerOf(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static bool _isChatBubble(ChatMessageItem m) =>
      m.messageType == 'text' ||
      m.messageType == 'image' ||
      m.messageType == 'video' ||
      m.messageType == 'recalled';

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool _chains(ChatMessageItem a, ChatMessageItem b) =>
      _isChatBubble(a) &&
      _isChatBubble(b) &&
      a.senderId == b.senderId &&
      _sameDay(a.createdAt, b.createdAt) &&
      b.createdAt.difference(a.createdAt).inMinutes.abs() <= 5;

  Widget _buildMessageList(ChatRoomModel room, List<ChatMessageItem> messages) {
    if (messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SocialAvatar(name: room.name, avatarUrl: room.avatarUrl, radius: 32, isGroup: room.isGroup),
              const SizedBox(height: 12),
              Text(
                room.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: SmartStayColors.inkOf(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Chưa có tin nhắn nào. Gửi lời chào để bắt đầu trò chuyện.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: SmartStayColors.mutedInkOf(context)),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final maxBubble = c.maxWidth * 0.65;
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          itemCount: messages.length,
          itemBuilder: (_, idx) {
            final m = messages[idx];
            final prev = idx > 0 ? messages[idx - 1] : null;
            final next = idx < messages.length - 1 ? messages[idx + 1] : null;
            final showDay = prev == null || !_sameDay(prev.createdAt, m.createdAt);

            final children = <Widget>[
              if (showDay) _buildDayChip(m.createdAt),
            ];

            if (!_isChatBubble(m)) {
              children.add(_buildSystemChip(m));
            } else {
              final isFirst = prev == null || !_chains(prev, m);
              final isLast = next == null || !_chains(m, next);
              children.add(
                _buildMessageRow(
                  m,
                  isGroupRoom: room.isGroup,
                  isFirst: isFirst,
                  isLast: isLast,
                  maxBubbleWidth: maxBubble,
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            );
          },
        );
      },
    );
  }

  Widget _buildDayChip(DateTime t) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Text(
          _dayLabel(t),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: SmartStayColors.mutedInkOf(context),
            fontFeatures: SmartStayTypography.tabularFeatures,
          ),
        ),
      ),
    );
  }

  Widget _buildSystemChip(ChatMessageItem m) {
    final isCall = m.messageType == 'call';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isCall
                ? SmartStayColors.accentSoftOf(context)
                : SmartStayColors.surfaceSubtleOf(context),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isCall) ...[
                Icon(Icons.call_outlined, size: 14, color: SmartStayColors.accentOf(context)),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  m.content,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: isCall
                        ? SmartStayColors.accentOf(context)
                        : SmartStayColors.secondaryInkOf(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMessagePopupMenu(ChatMessageItem m, GlobalKey btnKey) async {
    if (m.isRecalled || !mounted) return;
    final canRecall = m.canBeRecalled;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final btnBox = btnKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || btnBox == null) {
      _showMessageActions(m);
      return;
    }

    final topLeft = btnBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final bottomRight = btnBox.localToGlobal(
      btnBox.size.bottomRight(Offset.zero),
      ancestor: overlayBox,
    );
    final position = RelativeRect.fromRect(
      Rect.fromPoints(topLeft, bottomRight),
      Offset.zero & overlayBox.size,
    );

    setState(() => _activeMenuMessageId = m.messageId);
    String? action;
    try {
      action = await showMenu<String>(
        context: context,
        position: position,
        color: SmartStayColors.surfaceOf(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: SmartStayColors.borderOf(context)),
        ),
        items: [
          const PopupMenuItem<String>(
            value: 'react',
            child: Row(
              children: [
                Icon(Icons.add_reaction_outlined, size: 18),
                SizedBox(width: 8),
                Text('Thả cảm xúc'),
              ],
            ),
          ),
          if (m.content.trim().isNotEmpty)
            const PopupMenuItem<String>(
              value: 'copy',
              child: Row(
                children: [
                  Icon(Icons.copy_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('Sao chép tin nhắn'),
                ],
              ),
            ),
          if (canRecall)
            PopupMenuItem<String>(
              value: 'recall',
              child: Row(
                children: [
                  Icon(
                    Icons.undo_rounded,
                    size: 18,
                    color: SmartStayColors.dangerOf(context),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Thu hồi tin nhắn',
                    style: TextStyle(color: SmartStayColors.dangerOf(context)),
                  ),
                ],
              ),
            ),
        ],
      );
    } finally {
      if (mounted && _activeMenuMessageId == m.messageId) {
        setState(() => _activeMenuMessageId = null);
      }
    }

    if (!mounted || action == null) return;
    if (action == 'react') {
      await _openReactionPickerForMessage(m);
    } else if (action == 'copy') {
      await _copyMessage(m);
    } else if (action == 'recall' && canRecall) {
      await _confirmRecall(m);
    }
  }

  Widget _buildHoverActions(ChatMessageItem m) {
    final moreKey = _moreButtonKeyFor(m.messageId);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SmartStayColors.borderOf(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('msg_hover_emoji_${m.messageId}'),
            tooltip: 'Thả cảm xúc Emoji',
            onPressed: () => _openReactionPickerForMessage(m),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: Icon(
              Icons.add_reaction_outlined,
              size: 18,
              color: SmartStayColors.mutedInkOf(context),
            ),
          ),
          IconButton(
            key: moreKey,
            tooltip: 'Tùy chọn tin nhắn',
            onPressed: () => _openMessagePopupMenu(m, moreKey),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: SmartStayColors.mutedInkOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageRow(
    ChatMessageItem m, {
    required bool isGroupRoom,
    required bool isFirst,
    required bool isLast,
    required double maxBubbleWidth,
  }) {
    final isMe = m.isMine;
    final dark = SmartStayColors.isDark(context);
    final otherBubble = dark ? SmartStayColors.surfaceSubtleOf(context) : const Color(0xFFF1F5F9);
    const big = Radius.circular(18);
    const small = Radius.circular(5);

    final radius = isMe
        ? BorderRadius.only(
            topLeft: big,
            bottomLeft: big,
            topRight: isFirst ? big : small,
            bottomRight: isLast ? big : small,
          )
        : BorderRadius.only(
            topRight: big,
            bottomRight: big,
            topLeft: isFirst ? big : small,
            bottomLeft: isLast ? big : small,
          );

    Widget content;
    if (m.isRecalled) {
      content = Text(
        'Tin nhắn đã được thu hồi',
        style: TextStyle(
          fontSize: 13.5,
          fontStyle: FontStyle.italic,
          color: SmartStayColors.mutedInkOf(context),
        ),
      );
    } else if (m.messageType == 'image' && (m.mediaUrl?.isNotEmpty ?? false)) {
      final imgWidth = maxBubbleWidth < 240 ? maxBubbleWidth - 8 : 240.0;
      final mediaUrl = _normalizeChatMediaUrl(m.mediaUrl!);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => _showImagePreview(mediaUrl, message: m),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.network(
                mediaUrl,
                width: imgWidth,
                height: imgWidth * 0.75,
                fit: BoxFit.cover,
                semanticLabel: 'Ảnh do ${m.senderName} gửi',
                errorBuilder: (_, _, _) => Container(
                  width: imgWidth,
                  height: 80,
                  color: SmartStayColors.surfaceSubtleOf(context),
                  alignment: Alignment.center,
                  child: Text(
                    'Ảnh không tải được',
                    style: TextStyle(color: SmartStayColors.mutedInkOf(context)),
                  ),
                ),
              ),
            ),
          ),
          if (m.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Text(
                m.content,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: isMe ? Colors.white : SmartStayColors.inkOf(context),
                ),
              ),
            ),
        ],
      );
    } else if (m.messageType == 'video' && (m.mediaUrl?.isNotEmpty ?? false)) {
      final vidWidth = maxBubbleWidth < 248 ? maxBubbleWidth - 8 : 248.0;
      final mediaUrl = _normalizeChatMediaUrl(m.mediaUrl!);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: 'Phát video do ${m.senderName} gửi',
            child: GestureDetector(
              onTap: () => _showVideoPreview(mediaUrl, message: m),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: vidWidth,
                  height: vidWidth * 0.62,
                  color: const Color(0xFF0F172A),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: _kMineBubble,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.7),
                                width: 1.5,
                              ),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Video · Chạm để xem',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.videocam_rounded,
                                size: 13,
                                color: Colors.white,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'VIDEO',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (m.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Text(
                m.content,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: isMe ? Colors.white : SmartStayColors.inkOf(context),
                ),
              ),
            ),
        ],
      );
    } else {
      content = Text(
        m.content,
        style: TextStyle(
          fontSize: 14,
          height: 1.35,
          color: isMe ? Colors.white : SmartStayColors.inkOf(context),
        ),
      );
    }

    final isMedia =
        (m.messageType == 'image' || m.messageType == 'video') && !m.isRecalled;
    final myUserId = context.read<AuthProvider>().user?.userId;
    final hasReactions = !m.isRecalled && m.reactions.isNotEmpty;
    final bubbleCore = GestureDetector(
      onLongPress: () => _showMessageActions(m),
      onSecondaryTap: () => _showMessageActions(m),
      child: ConstrainedBox(
        key: Key('bubble-${m.messageId}'),
        constraints: BoxConstraints(maxWidth: maxBubbleWidth),
        child: Container(
          key: _anchorKeyFor(m.messageId),
          padding: isMedia
              ? const EdgeInsets.all(4)
              : const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: m.isRecalled ? Colors.transparent : (isMe ? _kMineBubble : otherBubble),
            borderRadius: radius,
            border: m.isRecalled ? Border.all(color: SmartStayColors.borderOf(context)) : null,
          ),
          child: content,
        ),
      ),
    );

    final bubble = hasReactions
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: bubbleCore,
              ),
              Positioned(
                bottom: 0,
                right: isMe ? 6 : null,
                left: isMe ? null : 6,
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: m.reactions.take(5).map((r) {
                    return U477ReactionPill(
                      key: ValueKey('rx_${m.messageId}_${r.emoji}'),
                      emoji: r.emoji,
                      count: r.count,
                      reactedByMe: r.hasUser(myUserId),
                      onTap: () => unawaited(_commitReactionToggle(m, r.emoji)),
                    );
                  }).toList(),
                ),
              ),
            ],
          )
        : bubbleCore;

    final hovered =
        (_hoveredMessageId == m.messageId ||
            _activeMenuMessageId == m.messageId) &&
        !m.isRecalled;
    final timeText = '${_two(m.createdAt.hour)}:${_two(m.createdAt.minute)}';

    final row = isMe
        ? Row(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (hovered) _buildHoverActions(m),
              Flexible(child: bubble),
            ],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 28,
                child: isLast
                    ? SocialAvatar(name: m.senderName, avatarUrl: m.senderAvatarUrl, radius: 14)
                    : null,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isGroupRoom && isFirst)
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 3),
                        child: Text(
                          m.senderName,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: SmartStayColors.mutedInkOf(context),
                          ),
                        ),
                      ),
                    bubble,
                  ],
                ),
              ),
              if (hovered) _buildHoverActions(m),
            ],
          );

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredMessageId = m.messageId),
      onExit: (_) {
        if (_hoveredMessageId == m.messageId) {
          setState(() => _hoveredMessageId = null);
        }
      },
      child: Padding(
        padding: EdgeInsets.only(top: isFirst ? 8 : 2),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            row,
            if (isLast)
              Padding(
                padding: EdgeInsets.only(top: 3, left: isMe ? 0 : 40, right: isMe ? 4 : 0),
                child: Text(
                  timeText,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: SmartStayColors.mutedInkOf(context),
                    fontFeatures: SmartStayTypography.tabularFeatures,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(bool locked) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        border: Border(top: BorderSide(color: SmartStayColors.borderOf(context))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_showComposerEmojiPicker && !locked)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LayoutBuilder(
                  builder: (ctx, c) {
                    final pickerW = c.maxWidth.clamp(260.0, 316.0);
                    return U477EmojiPicker(
                      width: pickerW,
                      onEmojiSelected: (emoji, _) => _insertEmojiIntoComposer(emoji),
                    );
                  },
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Gửi ảnh',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: (locked || _uploadingImage || _uploadingVideo)
                      ? null
                      : _pickAndSendImage,
                  icon: _uploadingImage
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.image_outlined, color: SmartStayColors.accentOf(context)),
                ),
                IconButton(
                  tooltip: 'Gửi video',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: (locked || _uploadingVideo || _uploadingImage)
                      ? null
                      : _pickAndSendVideo,
                  icon: _uploadingVideo
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.video_library_outlined,
                          color: SmartStayColors.accentOf(context),
                        ),
                ),
                IconButton(
                  tooltip: 'Chèn Emoji',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: locked
                      ? null
                      : () => setState(
                            () => _showComposerEmojiPicker = !_showComposerEmojiPicker,
                          ),
                  icon: Icon(
                    _showComposerEmojiPicker
                        ? Icons.keyboard_outlined
                        : Icons.sentiment_satisfied_alt_outlined,
                    color: _showComposerEmojiPicker
                        ? SmartStayColors.accentOf(context)
                        : SmartStayColors.mutedInkOf(context),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: _msgController,
                    enabled: !locked && !_sending,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) {
                      if (_showComposerEmojiPicker) {
                        setState(() => _showComposerEmojiPicker = false);
                      }
                      _sendText();
                    },
                    style: TextStyle(fontSize: 14, color: SmartStayColors.inkOf(context)),
                    decoration: InputDecoration(
                      hintText: locked ? 'Tính năng nhắn tin đang bị khóa' : 'Aa',
                      isDense: true,
                      filled: true,
                      fillColor: SmartStayColors.inputFillOf(context),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide(color: SmartStayColors.accentOf(context)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Gửi tin nhắn',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: (locked || _sending)
                      ? null
                      : () {
                          if (_showComposerEmojiPicker) {
                            setState(() => _showComposerEmojiPicker = false);
                          }
                          _sendText();
                        },
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.send_rounded,
                          color: locked ? SmartStayColors.mutedInkOf(context) : SmartStayColors.accentOf(context),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ngăn "Thông tin đoạn chat": thành viên, ảnh đã gửi, nút Rời nhóm.
class _ChatInfoPanel extends StatelessWidget {
  final ChatRoomModel room;
  final List<ChatMessageItem> messages;
  final int? myUserId;
  final VoidCallback onClose;
  final VoidCallback onLeaveGroup;
  final void Function(String url) onPreviewImage;
  final void Function(String url) onPreviewVideo;

  const _ChatInfoPanel({
    required this.room,
    required this.messages,
    required this.myUserId,
    required this.onClose,
    required this.onLeaveGroup,
    required this.onPreviewImage,
    required this.onPreviewVideo,
  });

  @override
  Widget build(BuildContext context) {
    final images = messages
        .where((m) => m.messageType == 'image' && (m.mediaUrl?.isNotEmpty ?? false))
        .map((m) => _normalizeChatMediaUrl(m.mediaUrl!))
        .toList()
        .reversed
        .toList();
    final videos = messages
        .where((m) => m.messageType == 'video' && (m.mediaUrl?.isNotEmpty ?? false))
        .map((m) => _normalizeChatMediaUrl(m.mediaUrl!))
        .toList()
        .reversed
        .toList();
    final members = [...room.members]
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.fullName.compareTo(b.fullName);
      });

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: SmartStayColors.inkOf(context),
            ),
          ),
        );

    return Container(
      color: SmartStayColors.surfaceOf(context),
      child: Column(
        children: [
          Container(
            height: 64,
            padding: const EdgeInsets.only(left: 16, right: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: SmartStayColors.borderOf(context))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Thông tin đoạn chat',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: SmartStayColors.inkOf(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng thông tin',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: onClose,
                  icon: Icon(Icons.close_rounded, color: SmartStayColors.secondaryInkOf(context)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                const SizedBox(height: 20),
                Center(
                  child: SocialAvatar(
                    name: room.name,
                    avatarUrl: room.avatarUrl,
                    radius: 36,
                    isGroup: room.isGroup,
                    isOnline: room.isOnline,
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    room.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: SmartStayColors.inkOf(context),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  room.isGroup ? 'Nhóm · ${room.memberCount} thành viên' : 'Trò chuyện 1-1',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: SmartStayColors.mutedInkOf(context)),
                ),
                sectionTitle('Thành viên (${members.length})'),
                ...members.map(
                  (mem) => ListTile(
                    dense: true,
                    minVerticalPadding: 8,
                    leading: SocialAvatar(
                      name: mem.fullName,
                      avatarUrl: mem.avatarUrl,
                      radius: 18,
                      isOnline: mem.isOnline,
                    ),
                    title: Text(
                      mem.userId == myUserId ? '${mem.fullName} (Bạn)' : mem.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (mem.role == 'owner') 'Trưởng nhóm',
                        if (mem.roomCode.isNotEmpty) 'Phòng ${mem.roomCode}',
                        mem.isOnline ? 'Đang hoạt động' : 'Ngoại tuyến',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                    ),
                  ),
                ),
                sectionTitle('Ảnh đã gửi (${images.length})'),
                if (images.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'Chưa có ảnh nào trong đoạn chat.',
                      style: TextStyle(fontSize: 12.5, color: SmartStayColors.mutedInkOf(context)),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                      children: images
                          .map(
                            (url) => InkWell(
                              onTap: () => onPreviewImage(url),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                  url,
                                  fit: BoxFit.cover,
                                  semanticLabel: 'Ảnh đã gửi trong đoạn chat',
                                  errorBuilder: (_, _, _) => Container(
                                    color: SmartStayColors.surfaceSubtleOf(context),
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      color: SmartStayColors.mutedInkOf(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                if (videos.isNotEmpty) ...[
                  sectionTitle('Video đã gửi (${videos.length})'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                      children: videos
                          .map(
                            (url) => InkWell(
                              onTap: () => onPreviewVideo(url),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  color: const Color(0xFF0F172A),
                                  child: const Center(
                                    child: Icon(
                                      Icons.play_circle_fill_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
                if (room.isGroup) ...[
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: OutlinedButton.icon(
                      onPressed: onLeaveGroup,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SmartStayColors.dangerOf(context),
                        side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.5)),
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Rời nhóm'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
