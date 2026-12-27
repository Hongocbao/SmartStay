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

/// Chuẩn hóa chuỗi tiếng Việt bỏ dấu để tìm kiếm / tag tên @ mượt như Zalo.
String _foldVietnamese(String input) {
  const src =
      'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ'
      'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ';
  const dst =
      'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
      'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final sb = StringBuffer();
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    final idx = src.indexOf(ch);
    sb.write(idx >= 0 ? dst[idx] : ch.toLowerCase());
  }
  return sb.toString();
}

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
  final _msgFocusNode = FocusNode();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  bool _sending = false;
  bool _uploadingImage = false;
  bool _uploadingVideo = false;
  bool _updatingGroupAvatar = false;
  bool _polling = false;
  bool _showInfo = false;
  bool _infoOpenSettings = false;
  bool _showComposerEmojiPicker = false;
  String? _mentionQuery;
  int _mentionStartOffset = -1;
  int? _hoveredMessageId;
  int? _activeMenuMessageId;
  int _lastMessageCount = 0;
  final Map<int, GlobalKey> _reactionAnchorKeys = {};
  final Map<int, GlobalKey> _moreButtonKeys = {};

  ChatRoomModel get _currentRoom {
    if (!mounted) return widget.room;
    final prov = context.read<SocialChatProvider>();
    return prov.rooms.where((r) => r.roomId == _roomId).firstOrNull ?? widget.room;
  }

  void _onComposerChanged() {
    if (!mounted) return;
    final room = _currentRoom;
    if (!room.isGroup) {
      if (_mentionQuery != null) {
        setState(() {
          _mentionQuery = null;
          _mentionStartOffset = -1;
        });
      }
      return;
    }

    final text = _msgController.text;
    final sel = _msgController.selection;
    final cursor = (sel.isValid && sel.baseOffset >= 0 && sel.baseOffset <= text.length)
        ? sel.baseOffset
        : text.length;

    final beforeCursor = text.substring(0, cursor);
    final atIndex = beforeCursor.lastIndexOf('@');
    if (atIndex >= 0) {
      final validBoundary = atIndex == 0 || RegExp(r'\s').hasMatch(beforeCursor[atIndex - 1]);
      final query = beforeCursor.substring(atIndex + 1);
      final spaceCount = ' '.allMatches(query).length;
      if (validBoundary && !query.contains('\n') && query.length <= 32 && spaceCount <= 2) {
        if (_mentionQuery != query || _mentionStartOffset != atIndex) {
          setState(() {
            _mentionQuery = query;
            _mentionStartOffset = atIndex;
          });
        }
        return;
      }
    }

    if (_mentionQuery != null) {
      setState(() {
        _mentionQuery = null;
        _mentionStartOffset = -1;
      });
    }
  }

  void _insertMentionText(String displayName) {
    final text = _msgController.text;
    final sel = _msgController.selection;
    final cursor = (sel.isValid && sel.baseOffset >= 0 && sel.baseOffset <= text.length)
        ? sel.baseOffset
        : text.length;
    final replacement = '@$displayName ';

    String next;
    int nextOffset;
    if (_mentionStartOffset >= 0 && _mentionStartOffset <= cursor && _mentionStartOffset < text.length) {
      next = text.replaceRange(_mentionStartOffset, cursor, replacement);
      nextOffset = _mentionStartOffset + replacement.length;
    } else {
      final needsSpace = cursor > 0 && !RegExp(r'\s').hasMatch(text[cursor - 1]);
      final insert = needsSpace ? ' $replacement' : replacement;
      next = text.replaceRange(cursor, cursor, insert);
      nextOffset = cursor + insert.length;
    }

    setState(() {
      _mentionQuery = null;
      _mentionStartOffset = -1;
      _showComposerEmojiPicker = false;
    });
    _msgController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _msgFocusNode.requestFocus();
  }

  void _triggerMentionInComposer() {
    final text = _msgController.text;
    final sel = _msgController.selection;
    final cursor = (sel.isValid && sel.baseOffset >= 0 && sel.baseOffset <= text.length)
        ? sel.baseOffset
        : text.length;
    final needsSpace = cursor > 0 && !RegExp(r'\s').hasMatch(text[cursor - 1]);
    final insert = needsSpace ? ' @' : '@';
    final next = text.replaceRange(cursor, cursor, insert);
    final nextOffset = cursor + insert.length;
    if (_showComposerEmojiPicker) {
      setState(() => _showComposerEmojiPicker = false);
    }
    _msgController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _msgFocusNode.requestFocus();
  }

  ({List<int> userIds, bool mentionAll}) _extractMentions(String text, ChatRoomModel room) {
    if (!room.isGroup || !text.contains('@')) {
      return (userIds: const [], mentionAll: false);
    }
    final lower = text.toLowerCase();
    final mentionAll = lower.contains('@mọi người') ||
        lower.contains('@moi nguoi') ||
        RegExp(r'(^|\s)@all(\s|$)', caseSensitive: false).hasMatch(text);
    final ids = <int>[];
    for (final mem in room.members) {
      final name = mem.fullName.trim();
      if (name.isEmpty) continue;
      if (lower.contains('@${name.toLowerCase()}')) {
        ids.add(mem.userId);
      }
    }
    return (userIds: ids, mentionAll: mentionAll);
  }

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
    _msgController.addListener(_onComposerChanged);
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
    _msgController.removeListener(_onComposerChanged);
    _msgController.dispose();
    _msgFocusNode.dispose();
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
    final room = _currentRoom;
    final mentions = _extractMentions(text, room);
    setState(() {
      _sending = true;
      _mentionQuery = null;
      _mentionStartOffset = -1;
    });
    try {
      final res = await context.read<SocialChatProvider>().sendTextMessage(
        _roomId,
        text,
        mentionedUserIds: mentions.userIds,
        mentionAll: mentions.mentionAll,
      );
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

  Future<void> _showRenameGroupDialog(ChatRoomModel room) async {
    final res = await showDialog<({bool ok, String message})>(
      context: context,
      builder: (_) => _RenameGroupDialog(
        roomId: _roomId,
        initialName: room.name,
        onError: (msg) => _snack(msg, isError: true),
      ),
    );
    if (!mounted || res == null) return;
    _snack(res.message, isError: !res.ok);
  }

  Future<void> _pickAndUpdateGroupAvatar() async {
    if (_updatingGroupAvatar) return;
    final picked = await pickImageFile();
    if (picked == null || !mounted) return;
    final rawBase64 = picked.dataUrl.isNotEmpty
        ? picked.dataUrl
        : (picked.bytes != null ? base64Encode(picked.bytes!) : '');
    if (rawBase64.isEmpty) return;

    setState(() => _updatingGroupAvatar = true);
    try {
      final res = await context.read<SocialChatProvider>().updateGroupAvatarFromImage(
        roomId: _roomId,
        base64OrDataUrl: rawBase64,
        fileName: picked.fileName,
        contentType: picked.mimeType,
      );
      if (!mounted) return;
      _snack(res.message, isError: !res.ok);
    } finally {
      if (mounted) setState(() => _updatingGroupAvatar = false);
    }
  }

  Future<void> _showAddMembersDialog(ChatRoomModel room) async {
    final res = await showDialog<({bool ok, String message})>(
      context: context,
      builder: (_) => _AddMembersDialog(
        roomId: _roomId,
        existingMemberIds: room.members.map((m) => m.userId).toSet(),
        onError: (msg) => _snack(msg, isError: true),
      ),
    );
    if (!mounted || res == null) return;
    _snack(res.message, isError: !res.ok);
  }

  Future<void> _confirmRemoveMember(ChatRoomModel room, ChatRoomMemberItem member) async {
    ({bool ok, String message})? removeRes;
    final ok = await showSmartStayDeleteDialog(
      context,
      title: 'Xóa thành viên khỏi nhóm?',
      message:
          '${member.fullName} sẽ bị mời ra khỏi nhóm "${room.name}" và không thể đọc tin nhắn mới.',
      confirmText: 'Xóa khỏi nhóm',
      cancelText: 'Hủy',
      onConfirm: () async {
        removeRes = await context
            .read<SocialChatProvider>()
            .removeGroupMember(_roomId, member.userId);
        if (removeRes?.ok != true) {
          throw Exception(removeRes?.message ?? 'Không thể xóa thành viên lúc này.');
        }
        return true;
      },
    );
    if (!ok || !mounted) return;
    if (removeRes != null) {
      _snack(removeRes!.message, isError: !removeRes!.ok);
    }
  }

  Future<void> _confirmTransferOwner(ChatRoomModel room, ChatRoomMemberItem member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SmartStayColors.surfaceOf(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Chuyển quyền Trưởng nhóm?'),
        content: Text(
          '${member.fullName} sẽ trở thành Trưởng nhóm "${room.name}" và có quyền quản lý thành viên hoặc giải tán nhóm. Bạn sẽ chuyển thành Thành viên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Chuyển quyền'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final res = await context
        .read<SocialChatProvider>()
        .transferGroupOwner(_roomId, member.userId);
    if (!mounted) return;
    _snack(res.message, isError: !res.ok);
  }

  Future<void> _confirmDissolveGroup(ChatRoomModel room) async {
    ({bool ok, String message})? dissolveRes;
    final ok = await showSmartStayDeleteDialog(
      context,
      title: 'Giải tán nhóm?',
      message:
          'Toàn bộ tin nhắn và thành viên trong nhóm "${room.name}" sẽ bị xóa vĩnh viễn. Thao tác này không thể hoàn tác.',
      confirmText: 'Giải tán nhóm',
      cancelText: 'Hủy',
      onConfirm: () async {
        dissolveRes = await context.read<SocialChatProvider>().dissolveGroup(_roomId);
        if (dissolveRes?.ok != true) {
          throw Exception(dissolveRes?.message ?? 'Không thể giải tán nhóm lúc này.');
        }
        return true;
      },
    );
    if (!ok || !mounted) return;
    if (dissolveRes != null) {
      _snack(dissolveRes!.message, isError: !dissolveRes!.ok);
      if (dissolveRes!.ok) widget.onLeftRoom?.call();
    }
  }

  Future<void> _leaveGroup() async {
    final myId = context.read<AuthProvider>().user?.userId;
    if (myId == null) return;
    final room = _currentRoom;
    final ownerNote = room.myRole == 'owner' && room.memberCount > 1
        ? '\nQuyền Trưởng nhóm sẽ tự động bàn giao cho thành viên tham gia sớm nhất.'
        : '';
    ({bool ok, String message})? leaveRes;
    final ok = await showSmartStayDeleteDialog(
      context,
      title: 'Rời nhóm?',
      message:
          'Bạn sẽ không còn nhận tin nhắn từ nhóm "${room.name}".$ownerNote',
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

  void _openInfo(
    bool wide,
    ChatRoomModel room,
    List<ChatMessageItem> messages, {
    bool openSettings = false,
  }) {
    if (wide) {
      setState(() {
        if (openSettings) {
          if (_showInfo && _infoOpenSettings) {
            _showInfo = false;
            _infoOpenSettings = false;
          } else {
            _showInfo = true;
            _infoOpenSettings = true;
          }
        } else {
          _showInfo = !_showInfo;
          if (!_showInfo) _infoOpenSettings = false;
        }
      });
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
        heightFactor: 0.88,
        child: Builder(
          builder: (sheetCtx) {
            final liveProv = sheetCtx.watch<SocialChatProvider>();
            final liveRoom =
                liveProv.rooms.where((r) => r.roomId == _roomId).firstOrNull ?? room;
            final liveMsgs = liveProv.messagesForRoom(_roomId);
            return _ChatInfoPanel(
              room: liveRoom,
              messages: liveMsgs,
              myUserId: sheetCtx.read<AuthProvider>().user?.userId,
              updatingAvatar: _updatingGroupAvatar,
              initialShowSettings: openSettings,
              isPinned: liveProv.isRoomPinned(_roomId),
              isMuted: liveProv.isRoomMuted(_roomId),
              onTogglePin: () => liveProv.togglePinRoom(_roomId),
              onToggleMute: () => liveProv.toggleMuteRoom(_roomId),
              onClose: () => Navigator.pop(ctx),
              onPreviewImage: _showImagePreview,
              onPreviewVideo: _showVideoPreview,
              onRenameGroup: () => _showRenameGroupDialog(liveRoom),
              onChangeGroupAvatar: _pickAndUpdateGroupAvatar,
              onAddMembers: () => _showAddMembersDialog(liveRoom),
              onTagMember: (mem) {
                Navigator.pop(ctx);
                _insertMentionText(mem.fullName);
              },
              onRemoveMember: (mem) => _confirmRemoveMember(liveRoom, mem),
              onTransferOwner: (mem) => _confirmTransferOwner(liveRoom, mem),
              onDissolveGroup: () {
                Navigator.pop(ctx);
                _confirmDissolveGroup(liveRoom);
              },
              onLeaveGroup: () {
                Navigator.pop(ctx);
                _leaveGroup();
              },
            );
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
              _buildComposer(room, chatPenalty != null),
            ],
          ),
        );

        if (wide && _showInfo) {
          return Row(
            children: [
              Expanded(child: chatColumn),
              VerticalDivider(width: 1, thickness: 1, color: SmartStayColors.borderOf(context)),
              SizedBox(
                width: 316,
                child: _ChatInfoPanel(
                  room: room,
                  messages: messages,
                  myUserId: context.read<AuthProvider>().user?.userId,
                  updatingAvatar: _updatingGroupAvatar,
                  initialShowSettings: _infoOpenSettings,
                  isPinned: prov.isRoomPinned(_roomId),
                  isMuted: prov.isRoomMuted(_roomId),
                  onTogglePin: () => prov.togglePinRoom(_roomId),
                  onToggleMute: () => prov.toggleMuteRoom(_roomId),
                  onClose: () => setState(() {
                    _showInfo = false;
                    _infoOpenSettings = false;
                  }),
                  onPreviewImage: _showImagePreview,
                  onPreviewVideo: _showVideoPreview,
                  onRenameGroup: () => _showRenameGroupDialog(room),
                  onChangeGroupAvatar: _pickAndUpdateGroupAvatar,
                  onAddMembers: () => _showAddMembersDialog(room),
                  onTagMember: (mem) => _insertMentionText(mem.fullName),
                  onRemoveMember: (mem) => _confirmRemoveMember(room, mem),
                  onTransferOwner: (mem) => _confirmTransferOwner(room, mem),
                  onDissolveGroup: () => _confirmDissolveGroup(room),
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
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openInfo(wide, room, messages),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  children: [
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
                  ],
                ),
              ),
            ),
          ),
          action(Icons.call_outlined, 'Gọi thoại', () => _startCall(isVideo: false)),
          action(Icons.videocam_outlined, 'Gọi video', () => _startCall(isVideo: true)),
          if (room.isGroup && wide)
            IconButton(
              key: const Key('header_group_settings_btn'),
              tooltip: 'Cài đặt nhóm',
              onPressed: () => _openInfo(wide, room, messages, openSettings: true),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              style: (wide && _showInfo && _infoOpenSettings)
                  ? IconButton.styleFrom(backgroundColor: SmartStayColors.accentSoftOf(context))
                  : null,
              icon: Icon(
                Icons.settings_outlined,
                size: 21,
                color: SmartStayColors.accentOf(context),
              ),
            ),
          action(
            Icons.info_outline_rounded,
            'Thông tin đoạn chat',
            () => _openInfo(wide, room, messages),
            active: wide && _showInfo && !_infoOpenSettings,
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
                  room: room,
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

  Widget _buildRichMessageText(
    String text,
    ChatRoomModel room, {
    required bool isMe,
    String? myFullName,
  }) {
    final baseStyle = TextStyle(
      fontSize: 14,
      height: 1.35,
      color: isMe ? Colors.white : SmartStayColors.inkOf(context),
    );
    if (!text.contains('@')) {
      return Text(text, style: baseStyle);
    }

    final mentionTokens = <String>{'@Mọi người', '@All'};
    for (final mem in room.members) {
      final n = mem.fullName.trim();
      if (n.isNotEmpty) mentionTokens.add('@$n');
    }
    final sortedTokens = mentionTokens.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final pattern = sortedTokens.map(RegExp.escape).join('|');
    final regex = RegExp('($pattern)', caseSensitive: false);

    final matches = regex.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }

    final myMentionLower = myFullName != null && myFullName.trim().isNotEmpty
        ? '@${myFullName.trim().toLowerCase()}'
        : null;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = text.substring(match.start, match.end);
      final tokenLower = token.toLowerCase();
      final tagsMeOrAll = tokenLower == '@mọi người' ||
          tokenLower == '@all' ||
          (myMentionLower != null && tokenLower == myMentionLower);
      spans.add(
        TextSpan(
          text: token,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: isMe
                ? const Color(0xFFFEF08A)
                : SmartStayColors.accentOf(context),
            backgroundColor: isMe
                ? Colors.white.withValues(alpha: 0.16)
                : (tagsMeOrAll
                      ? SmartStayColors.accentSoftOf(context)
                      : Colors.transparent),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }

  Widget _buildMessageRow(
    ChatMessageItem m, {
    required ChatRoomModel room,
    required bool isFirst,
    required bool isLast,
    required double maxBubbleWidth,
  }) {
    final isGroupRoom = room.isGroup;
    final isMe = m.isMine;
    final myFullName = context.read<AuthProvider>().user?.fullName;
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
              child: _buildRichMessageText(
                m.content,
                room,
                isMe: isMe,
                myFullName: myFullName,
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
              child: _buildRichMessageText(
                m.content,
                room,
                isMe: isMe,
                myFullName: myFullName,
              ),
            ),
        ],
      );
    } else {
      content = _buildRichMessageText(
        m.content,
        room,
        isMe: isMe,
        myFullName: myFullName,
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
                        child: Tooltip(
                          message: 'Bấm để tag @${m.senderName}',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => _insertMentionText(m.senderName),
                            child: Text(
                              m.senderName,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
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

  Widget _buildMentionPopup(ChatRoomModel room) {
    final q = _mentionQuery;
    if (!room.isGroup || q == null) return const SizedBox.shrink();
    final qFold = _foldVietnamese(q.trim());
    final myUserId = context.read<AuthProvider>().user?.userId;

    final showAll = qFold.isEmpty ||
        'all'.contains(qFold) ||
        'moi nguoi'.contains(qFold) ||
        'tat ca'.contains(qFold);
    final candidates = room.members.where((m) {
      if (m.userId == myUserId) return false;
      if (qFold.isEmpty) return true;
      return _foldVietnamese(m.fullName).contains(qFold) ||
          _foldVietnamese(m.roomCode).contains(qFold);
    }).toList()
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.fullName.compareTo(b.fullName);
      });

    if (!showAll && candidates.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      key: const Key('chat_mention_popup'),
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxHeight: 220),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SmartStayColors.borderOf(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Text(
                'Tag tên thành viên trong nhóm',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: SmartStayColors.mutedInkOf(context),
                ),
              ),
            ),
            if (showAll)
              ListTile(
                key: const Key('mention_option_all'),
                dense: true,
                minVerticalPadding: 6,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: SmartStayColors.accentSoftOf(context),
                  child: Icon(
                    Icons.campaign_outlined,
                    size: 18,
                    color: SmartStayColors.accentOf(context),
                  ),
                ),
                title: Text(
                  '@Mọi người',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SmartStayColors.accentOf(context),
                  ),
                ),
                subtitle: Text(
                  'Thông báo đến tất cả ${room.memberCount} thành viên',
                  style: TextStyle(fontSize: 11.5, color: SmartStayColors.mutedInkOf(context)),
                ),
                onTap: () => _insertMentionText('Mọi người'),
              ),
            ...candidates.map(
              (mem) => ListTile(
                key: Key('mention_option_${mem.userId}'),
                dense: true,
                minVerticalPadding: 6,
                leading: SocialAvatar(
                  name: mem.fullName,
                  avatarUrl: mem.avatarUrl,
                  radius: 16,
                  isOnline: mem.isOnline,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        mem.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                    ),
                    if (mem.role == 'owner') ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: SmartStayColors.accentSoftOf(context),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Trưởng nhóm',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: SmartStayColors.accentOf(context),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: mem.roomCode.isNotEmpty
                    ? Text(
                        'Phòng ${mem.roomCode}',
                        style: TextStyle(fontSize: 11.5, color: SmartStayColors.mutedInkOf(context)),
                      )
                    : null,
                onTap: () => _insertMentionText(mem.fullName),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(ChatRoomModel room, bool locked) {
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
            if (!locked && _mentionQuery != null) _buildMentionPopup(room),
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
                  padding: EdgeInsets.zero,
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
                  padding: EdgeInsets.zero,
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
                if (room.isGroup)
                  IconButton(
                    key: const Key('composer_mention_btn'),
                    tooltip: 'Tag tên thành viên (@)',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: locked ? null : _triggerMentionInComposer,
                    icon: Icon(
                      Icons.alternate_email_rounded,
                      color: _mentionQuery != null
                          ? SmartStayColors.accentOf(context)
                          : SmartStayColors.mutedInkOf(context),
                    ),
                  ),
                IconButton(
                  tooltip: 'Chèn Emoji',
                  padding: EdgeInsets.zero,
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
                    focusNode: _msgFocusNode,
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
                      hintText: locked
                          ? 'Tính năng nhắn tin đang bị khóa'
                          : (room.isGroup ? 'Nhập tin nhắn... (gõ @ để tag)' : 'Aa'),
                      isDense: true,
                      filled: true,
                      fillColor: SmartStayColors.inputFillOf(context),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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

/// Ngăn "Thông tin đoạn chat" phong cách Zalo: đổi tên/ảnh nhóm, cài đặt nhóm, thêm/xóa thành viên, chuyển quyền, tìm tin nhắn, kho ảnh/video.
class _ChatInfoPanel extends StatefulWidget {
  final ChatRoomModel room;
  final List<ChatMessageItem> messages;
  final int? myUserId;
  final bool updatingAvatar;
  final bool initialShowSettings;
  final bool isPinned;
  final bool isMuted;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleMute;
  final VoidCallback onClose;
  final VoidCallback onRenameGroup;
  final VoidCallback onChangeGroupAvatar;
  final VoidCallback onAddMembers;
  final void Function(ChatRoomMemberItem member) onTagMember;
  final void Function(ChatRoomMemberItem member) onRemoveMember;
  final void Function(ChatRoomMemberItem member) onTransferOwner;
  final VoidCallback onDissolveGroup;
  final VoidCallback onLeaveGroup;
  final void Function(String url) onPreviewImage;
  final void Function(String url) onPreviewVideo;

  const _ChatInfoPanel({
    required this.room,
    required this.messages,
    required this.myUserId,
    required this.updatingAvatar,
    this.initialShowSettings = false,
    this.isPinned = false,
    this.isMuted = false,
    required this.onTogglePin,
    required this.onToggleMute,
    required this.onClose,
    required this.onRenameGroup,
    required this.onChangeGroupAvatar,
    required this.onAddMembers,
    required this.onTagMember,
    required this.onRemoveMember,
    required this.onTransferOwner,
    required this.onDissolveGroup,
    required this.onLeaveGroup,
    required this.onPreviewImage,
    required this.onPreviewVideo,
  });

  @override
  State<_ChatInfoPanel> createState() => _ChatInfoPanelState();
}

class _ChatInfoPanelState extends State<_ChatInfoPanel> {
  bool _showSearch = false;
  late bool _showSettings;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _showSettings = widget.initialShowSettings;
  }

  @override
  void didUpdateWidget(covariant _ChatInfoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialShowSettings && !oldWidget.initialShowSettings) {
      _showSettings = true;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _quickActionBtn({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: active
                      ? SmartStayColors.accentOf(context)
                      : SmartStayColors.surfaceSubtleOf(context),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: active ? Colors.white : SmartStayColors.inkOf(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: SmartStayColors.secondaryInkOf(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final messages = widget.messages;
    final myUserId = widget.myUserId;
    final isOwner = room.isGroup &&
        (room.myRole == 'owner' ||
            room.members.any((m) => m.userId == myUserId && m.role == 'owner'));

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
        if ((a.role == 'owner') != (b.role == 'owner')) {
          return a.role == 'owner' ? -1 : 1;
        }
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.fullName.compareTo(b.fullName);
      });

    final searchFold = _foldVietnamese(_searchCtrl.text.trim());
    final matchedMsgs = (_showSearch && searchFold.isNotEmpty)
        ? messages
            .where((m) =>
                !m.isRecalled &&
                m.content.trim().isNotEmpty &&
                (_foldVietnamese(m.content).contains(searchFold) ||
                    _foldVietnamese(m.senderName).contains(searchFold)))
            .toList()
            .reversed
            .take(15)
            .toList()
        : const <ChatMessageItem>[];

    Widget sectionTitle(String text, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
              ),
              ?trailing,
            ],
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
                  onPressed: widget.onClose,
                  icon: Icon(Icons.close_rounded, color: SmartStayColors.secondaryInkOf(context)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                const SizedBox(height: 18),
                Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SocialAvatar(
                        name: room.name,
                        avatarUrl: room.avatarUrl,
                        radius: 36,
                        isGroup: room.isGroup,
                        isOnline: room.isOnline,
                      ),
                      if (room.isGroup)
                        Positioned(
                          right: -4,
                          bottom: -4,
                          child: Material(
                            color: SmartStayColors.surfaceOf(context),
                            shape: const CircleBorder(),
                            elevation: 1,
                            child: InkWell(
                              key: const Key('info_change_avatar_btn'),
                              customBorder: const CircleBorder(),
                              onTap: widget.updatingAvatar ? null : widget.onChangeGroupAvatar,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: SmartStayColors.borderOf(context)),
                                ),
                                child: widget.updatingAvatar
                                    ? const Padding(
                                        padding: EdgeInsets.all(6),
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Icon(
                                        Icons.camera_alt_outlined,
                                        size: 16,
                                        color: SmartStayColors.inkOf(context),
                                      ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          room.name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: SmartStayColors.inkOf(context),
                          ),
                        ),
                      ),
                      if (room.isGroup) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          key: const Key('info_rename_group_btn'),
                          tooltip: 'Đổi tên nhóm',
                          onPressed: widget.onRenameGroup,
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 17,
                            color: SmartStayColors.mutedInkOf(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  room.isGroup ? 'Nhóm · ${room.memberCount} thành viên' : 'Trò chuyện 1-1',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: SmartStayColors.mutedInkOf(context)),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (room.isGroup)
                        _quickActionBtn(
                          key: const Key('info_quick_rename'),
                          icon: Icons.drive_file_rename_outline_rounded,
                          label: 'Đổi tên',
                          onTap: widget.onRenameGroup,
                        ),
                      if (room.isGroup)
                        _quickActionBtn(
                          key: const Key('info_quick_add_member'),
                          icon: Icons.person_add_alt_1_outlined,
                          label: 'Thêm TV',
                          onTap: widget.onAddMembers,
                        ),
                      _quickActionBtn(
                        key: const Key('info_quick_search_msg'),
                        icon: Icons.search_rounded,
                        label: 'Tìm tin',
                        active: _showSearch,
                        onTap: () => setState(() {
                          _showSearch = !_showSearch;
                          if (!_showSearch) _searchCtrl.clear();
                        }),
                      ),
                      _quickActionBtn(
                        key: const Key('info_quick_settings'),
                        icon: Icons.settings_outlined,
                        label: 'Cài đặt',
                        active: _showSettings,
                        onTap: () => setState(() => _showSettings = !_showSettings),
                      ),
                    ],
                  ),
                ),
                if (_showSettings) ...[
                  Container(
                    key: const Key('info_group_settings_card'),
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceSubtleOf(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 16,
                                  color: SmartStayColors.accentOf(context),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    room.isGroup ? 'Cài đặt & điều chỉnh nhóm' : 'Cài đặt đoạn chat',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: SmartStayColors.inkOf(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (room.isGroup) ...[
                            ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              leading: const Icon(Icons.edit_outlined, size: 18),
                              title: const Text('Đổi tên nhóm', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                room.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                              onTap: widget.onRenameGroup,
                            ),
                            ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              leading: const Icon(Icons.photo_camera_outlined, size: 18),
                              title: const Text('Đổi ảnh đại diện nhóm', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                              onTap: widget.updatingAvatar ? null : widget.onChangeGroupAvatar,
                            ),
                            ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              leading: const Icon(Icons.group_add_outlined, size: 18),
                              title: const Text('Thêm thành viên mới', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                              onTap: widget.onAddMembers,
                            ),
                            Divider(height: 1, color: SmartStayColors.borderOf(context)),
                          ],
                          SwitchListTile(
                            key: const Key('info_setting_pin_switch'),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                            secondary: Icon(
                              Icons.push_pin_outlined,
                              size: 18,
                              color: widget.isPinned ? SmartStayColors.accentOf(context) : null,
                            ),
                            title: const Text('Ghim lên đầu', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                            value: widget.isPinned,
                            activeThumbColor: Colors.white,
                            activeTrackColor: SmartStayColors.accentOf(context),
                            inactiveThumbColor: SmartStayColors.mutedInkOf(context),
                            inactiveTrackColor: SmartStayColors.surfaceOf(context),
                            onChanged: (_) => widget.onTogglePin(),
                          ),
                          SwitchListTile(
                            key: const Key('info_setting_mute_switch'),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                            secondary: Icon(
                              widget.isMuted
                                  ? Icons.notifications_off_outlined
                                  : Icons.notifications_active_outlined,
                              size: 18,
                              color: widget.isMuted ? SmartStayColors.mutedInkOf(context) : null,
                            ),
                            title: const Text('Tắt thông báo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                            value: widget.isMuted,
                            activeThumbColor: Colors.white,
                            activeTrackColor: SmartStayColors.accentOf(context),
                            inactiveThumbColor: SmartStayColors.mutedInkOf(context),
                            inactiveTrackColor: SmartStayColors.surfaceOf(context),
                            onChanged: (_) => widget.onToggleMute(),
                          ),
                          if (room.isGroup) ...[
                            Divider(height: 1, color: SmartStayColors.borderOf(context)),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                              child: Text(
                                isOwner
                                    ? 'Bạn là Trưởng nhóm: bấm dấu ⋮ cạnh từng thành viên bên dưới để xóa thành viên, chuyển quyền trưởng nhóm hoặc giải tán nhóm.'
                                    : 'Trưởng nhóm (${members.where((m) => m.role == 'owner').firstOrNull?.fullName ?? 'Chủ nhóm'}) có quyền xóa thành viên, chuyển quyền hoặc giải tán nhóm. Bạn có thể đổi tên, đổi ảnh, thêm thành viên và tag @tên.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.35,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                if (_showSearch) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                    child: TextField(
                      key: const Key('info_search_msg_input'),
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Tìm nội dung tin nhắn...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () => setState(() => _searchCtrl.clear()),
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (searchFold.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: matchedMsgs.isEmpty
                          ? Text(
                              'Không tìm thấy tin nhắn khớp "$searchFold".',
                              style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: matchedMsgs
                                  .map(
                                    (m) => Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: SmartStayColors.surfaceSubtleOf(context),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  m.senderName,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: SmartStayColors.accentOf(context),
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                socialShortTime(m.createdAt),
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: SmartStayColors.mutedInkOf(context),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            m.content,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: SmartStayColors.inkOf(context),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                ],
                Divider(height: 16, color: SmartStayColors.borderOf(context)),
                sectionTitle(
                  'Thành viên (${members.length})',
                  trailing: room.isGroup
                      ? TextButton.icon(
                          key: const Key('info_add_member_inline'),
                          onPressed: widget.onAddMembers,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.person_add_outlined, size: 16),
                          label: const Text('Thêm', style: TextStyle(fontSize: 12.5)),
                        )
                      : null,
                ),
                ...members.map((mem) {
                  final isSelf = mem.userId == myUserId;
                  return ListTile(
                    dense: true,
                    minVerticalPadding: 6,
                    contentPadding: const EdgeInsets.only(left: 16, right: 6),
                    leading: SocialAvatar(
                      name: mem.fullName,
                      avatarUrl: mem.avatarUrl,
                      radius: 18,
                      isOnline: mem.isOnline,
                    ),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            isSelf ? '${mem.fullName} (Bạn)' : mem.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      [
                        if (mem.role == 'owner') 'Trưởng nhóm',
                        if (mem.roomCode.isNotEmpty) 'Phòng ${mem.roomCode}',
                        mem.isOnline ? 'Đang hoạt động' : 'Ngoại tuyến',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: mem.role == 'owner'
                            ? SmartStayColors.accentOf(context)
                            : SmartStayColors.mutedInkOf(context),
                      ),
                    ),
                    trailing: (room.isGroup && !isSelf)
                        ? PopupMenuButton<String>(
                            key: Key('member_menu_${mem.userId}'),
                            tooltip: 'Tùy chọn thành viên',
                            icon: Icon(
                              Icons.more_vert_rounded,
                              size: 19,
                              color: SmartStayColors.mutedInkOf(context),
                            ),
                            onSelected: (action) {
                              if (action == 'tag') {
                                widget.onTagMember(mem);
                              } else if (action == 'transfer') {
                                widget.onTransferOwner(mem);
                              } else if (action == 'remove') {
                                widget.onRemoveMember(mem);
                              }
                            },
                            itemBuilder: (menuCtx) => [
                              PopupMenuItem<String>(
                                value: 'tag',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.alternate_email_rounded,
                                      size: 18,
                                      color: SmartStayColors.accentOf(menuCtx),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'Tag @${mem.fullName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isOwner && mem.role != 'owner')
                                PopupMenuItem<String>(
                                  value: 'transfer',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.workspace_premium_outlined,
                                        size: 18,
                                        color: SmartStayColors.inkOf(menuCtx),
                                      ),
                                      const SizedBox(width: 8),
                                      const Flexible(
                                        child: Text(
                                          'Chuyển quyền trưởng nhóm',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (isOwner && mem.role != 'owner')
                                PopupMenuItem<String>(
                                  value: 'remove',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.person_remove_outlined,
                                        size: 18,
                                        color: SmartStayColors.dangerOf(menuCtx),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'Xóa khỏi nhóm',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: SmartStayColors.dangerOf(menuCtx),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          )
                        : null,
                  );
                }),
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
                              onTap: () => widget.onPreviewImage(url),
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
                              onTap: () => widget.onPreviewVideo(url),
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
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: OutlinedButton.icon(
                      onPressed: widget.onLeaveGroup,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SmartStayColors.dangerOf(context),
                        side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.5)),
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Rời nhóm'),
                    ),
                  ),
                  if (isOwner) ...[
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextButton.icon(
                        key: const Key('info_dissolve_group_btn'),
                        onPressed: widget.onDissolveGroup,
                        style: TextButton.styleFrom(
                          foregroundColor: SmartStayColors.dangerOf(context),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        icon: const Icon(Icons.delete_forever_outlined, size: 18),
                        label: const Text('Giải tán nhóm'),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Hộp thoại Đổi tên nhóm (StatefulWidget riêng để giải phóng TextEditingController đúng vòng đời).
class _RenameGroupDialog extends StatefulWidget {
  final int roomId;
  final String initialName;
  final void Function(String msg) onError;

  const _RenameGroupDialog({
    required this.roomId,
    required this.initialName,
    required this.onError,
  });

  @override
  State<_RenameGroupDialog> createState() => _RenameGroupDialogState();
}

class _RenameGroupDialogState extends State<_RenameGroupDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final nextName = _ctrl.text.trim();
    if (nextName.isEmpty) {
      widget.onError('Vui lòng nhập tên nhóm.');
      return;
    }
    setState(() => _saving = true);
    final res = await context
        .read<SocialChatProvider>()
        .updateGroupInfo(widget.roomId, name: nextName);
    if (!mounted) return;
    Navigator.pop(context, res);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: SmartStayColors.surfaceOf(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Đổi tên nhóm'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tên mới sẽ hiển thị với tất cả thành viên trong nhóm.',
              style: TextStyle(fontSize: 12.5, color: SmartStayColors.mutedInkOf(context)),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('rename_group_input'),
              controller: _ctrl,
              autofocus: true,
              maxLength: 120,
              onSubmitted: (_) {
                if (!_saving) _submit();
              },
              decoration: const InputDecoration(
                labelText: 'Tên nhóm mới',
                hintText: 'Nhập tên nhóm...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          key: const Key('rename_group_submit'),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Lưu tên nhóm'),
        ),
      ],
    );
  }
}

/// Hộp thoại Thêm thành viên vào nhóm (chọn từ Bạn bè hoặc tìm cư dân theo SĐT/email/username).
class _AddMembersDialog extends StatefulWidget {
  final int roomId;
  final Set<int> existingMemberIds;
  final void Function(String msg) onError;

  const _AddMembersDialog({
    required this.roomId,
    required this.existingMemberIds,
    required this.onError,
  });

  @override
  State<_AddMembersDialog> createState() => _AddMembersDialogState();
}

class _AddMembersDialogState extends State<_AddMembersDialog> {
  final _filterCtrl = TextEditingController();
  final Set<int> _selectedIds = <int>{};
  List<ResidentPeer> _remoteMatches = const [];
  bool _searchingRemote = false;
  bool _submitting = false;

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _runRemoteSearch() async {
    final q = _filterCtrl.text.trim();
    if (q.length < 3) {
      widget.onError(
        'Nhập chính xác SĐT, email hoặc tên đăng nhập để tìm cư dân ngoài danh sách bạn bè.',
      );
      return;
    }
    setState(() => _searchingRemote = true);
    final found = await context.read<SocialChatProvider>().searchResidentsForPicker(q);
    if (!mounted) return;
    setState(() {
      _remoteMatches = found;
      _searchingRemote = false;
    });
  }

  Future<void> _submit() async {
    if (_submitting || _selectedIds.isEmpty) return;
    setState(() => _submitting = true);
    final res = await context
        .read<SocialChatProvider>()
        .addGroupMembers(widget.roomId, _selectedIds.toList());
    if (!mounted) return;
    Navigator.pop(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<SocialChatProvider>();
    final friendCandidates = prov.friends
        .where((f) => !widget.existingMemberIds.contains(f.userId))
        .toList();
    final qFold = _foldVietnamese(_filterCtrl.text.trim());
    final visibleFriends = qFold.isEmpty
        ? friendCandidates
        : friendCandidates.where((f) {
            return _foldVietnamese(f.fullName).contains(qFold) ||
                f.phone.contains(qFold) ||
                _foldVietnamese(f.roomCode).contains(qFold);
          }).toList();
    final friendIdSet = friendCandidates.map((f) => f.userId).toSet();
    final extraResidents = _remoteMatches
        .where(
          (r) =>
              !widget.existingMemberIds.contains(r.userId) &&
              !friendIdSet.contains(r.userId),
        )
        .toList();

    return AlertDialog(
      backgroundColor: SmartStayColors.surfaceOf(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Thêm thành viên vào nhóm'),
      content: SizedBox(
        width: 400,
        height: 390,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('add_member_search_input'),
                    controller: _filterCtrl,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _runRemoteSearch(),
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 19),
                      hintText: 'Lọc bạn bè hoặc nhập SĐT/email...',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: _searchingRemote ? null : _runRemoteSearch,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(64, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: _searchingRemote
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Tìm'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: (visibleFriends.isEmpty && extraResidents.isEmpty)
                  ? Center(
                      child: Text(
                        friendCandidates.isEmpty
                            ? 'Tất cả bạn bè đã ở trong nhóm.\nNhập SĐT / email / tên đăng nhập rồi bấm "Tìm" để mời cư dân khác.'
                            : 'Không tìm thấy bạn bè khớp từ khóa.\nBấm nút "Tìm" để tra cứu cư dân khác theo SĐT/email.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    )
                  : ListView(
                      children: [
                        if (visibleFriends.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              'Bạn bè (${visibleFriends.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
                          ),
                          ...visibleFriends.map(
                            (f) => CheckboxListTile(
                              key: Key('add_member_cb_${f.userId}'),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              secondary: SocialAvatar(
                                name: f.fullName,
                                avatarUrl: f.avatarUrl,
                                radius: 17,
                                isOnline: f.isOnline,
                              ),
                              value: _selectedIds.contains(f.userId),
                              title: Text(
                                f.fullName,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                f.roomCode.isNotEmpty ? 'Phòng ${f.roomCode}' : f.phone,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onChanged: (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedIds.add(f.userId);
                                  } else {
                                    _selectedIds.remove(f.userId);
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                        if (extraResidents.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 4),
                            child: Text(
                              'Cư dân tìm thấy (${extraResidents.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
                          ),
                          ...extraResidents.map(
                            (r) => CheckboxListTile(
                              key: Key('add_member_cb_${r.userId}'),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              secondary: SocialAvatar(
                                name: r.fullName,
                                avatarUrl: r.avatarUrl,
                                radius: 17,
                              ),
                              value: _selectedIds.contains(r.userId),
                              title: Text(
                                r.fullName,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                r.roomCode.isNotEmpty ? 'Phòng ${r.roomCode}' : r.phone,
                                style: const TextStyle(fontSize: 12),
                              ),
                              onChanged: (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedIds.add(r.userId);
                                  } else {
                                    _selectedIds.remove(r.userId);
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          key: const Key('add_member_submit'),
          onPressed: (_submitting || _selectedIds.isEmpty) ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  _selectedIds.isEmpty
                      ? 'Thêm thành viên'
                      : 'Thêm (${_selectedIds.length})',
                ),
        ),
      ],
    );
  }
}
