import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../models/social_chat_models.dart';
import '../../providers/social_chat_provider.dart';
import '../../services/api_transport.dart';
import '../../utils/formatters.dart';
import '../../utils/provider_scope.dart';
import '../../theme/smartstay_theme.dart';

class ChatRoomScreen extends StatefulWidget {
  final ChatRoomModel room;
  final bool autoStartVideoCall;

  const ChatRoomScreen({
    super.key,
    required this.room,
    this.autoStartVideoCall = false,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _msgController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  bool _sending = false;
  bool _uploadingImage = false;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshMessages();
      context.read<SocialChatProvider>().loadMyActivePenalties();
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
      await context.read<SocialChatProvider>().loadRoomMessages(
        widget.room.roomId,
      );
    } finally {
      _polling = false;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendText() async {
    final text = _msgController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final res = await context.read<SocialChatProvider>().sendTextMessage(
        widget.room.roomId,
        text,
      );
      if (!mounted) return;
      if (res.ok) {
        _msgController.clear();
        _scrollToBottom();
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(res.error ?? 'Không thể gửi tin nhắn.'),
              backgroundColor: const Color(0xFFDC2626),
              duration: const Duration(seconds: 4),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_uploadingImage) return;
    final picked = await pickImageFile();
    if (picked == null || !mounted) return;

    final rawBase64 = picked.dataUrl.isNotEmpty
        ? picked.dataUrl
        : (picked.bytes != null ? base64Encode(picked.bytes!) : '');
    if (rawBase64.isEmpty) return;

    setState(() => _uploadingImage = true);
    try {
      final res = await context.read<SocialChatProvider>().uploadAndSendImage(
        roomId: widget.room.roomId,
        base64OrDataUrl: rawBase64,
        fileName: picked.fileName,
        contentType: picked.mimeType,
      );
      if (!mounted) return;
      if (res.ok) {
        _scrollToBottom();
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(res.error ?? 'Không thể gửi ảnh.'),
              backgroundColor: const Color(0xFFDC2626),
              duration: const Duration(seconds: 4),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  Future<void> _startCall({required bool isVideo}) async {
    final prov = context.read<SocialChatProvider>();
    final res = await prov.startRoomCall(widget.room.roomId, isVideo: isVideo);
    if (!mounted) return;
    if (!res.ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(res.error ?? 'Không thể thực hiện cuộc gọi.'),
            backgroundColor: const Color(0xFFDC2626),
            duration: const Duration(seconds: 4),
          ),
        );
      return;
    }
    await _refreshMessages();
    if (!mounted) return;
    _scrollToBottom();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            isVideo
                ? 'Đã gửi lời mời Gọi Video tới ${widget.room.name}.'
                : 'Đã gửi lời mời Gọi Thoại tới ${widget.room.name}.',
          ),
          backgroundColor: SmartStayColors.success,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  void _showImagePreview(String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Image.network(url, fit: BoxFit.contain),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: 'Đóng ảnh',
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<SocialChatProvider>();
    final messages = prov.messagesForRoom(widget.room.roomId);
    final chatPenalty = prov.activePenaltyFor('chat');
    final callPenalty = prov.activePenaltyFor('call');

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      appBar: AppBar(
        backgroundColor: SmartStayColors.topbarOf(context),
        foregroundColor: SmartStayColors.inkOf(context),
        elevation: 0.5,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.room.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              widget.room.isGroup
                  ? 'Nhóm cư dân • ${widget.room.memberCount} thành viên'
                  : 'Trò chuyện trực tiếp',
              style: TextStyle(fontSize: 11.5, color: SmartStayColors.mutedInkOf(context)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Gọi thoại',
            onPressed: () => _startCall(isVideo: false),
            icon: Icon(Icons.call_rounded, color: SmartStayColors.accentOf(context)),
          ),
          IconButton(
            tooltip: 'Gọi Video',
            onPressed: () => _startCall(isVideo: true),
            icon: Icon(Icons.videocam_rounded, color: SmartStayColors.accentOf(context)),
          ),
        ],
      ),
      body: Column(
        children: [
          if (chatPenalty != null || callPenalty != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: SmartStayColors.dangerSoftOf(context),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.gpp_bad_rounded,
                    color: SmartStayColors.dangerOf(context),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      (chatPenalty ?? callPenalty)!.formattedMessage.isNotEmpty
                          ? (chatPenalty ?? callPenalty)!.formattedMessage
                          : 'Tài khoản của bạn đang bị hạn chế do vi phạm: ${(chatPenalty ?? callPenalty)!.reason}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: SmartStayColors.dangerOf(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Chưa có tin nhắn nào. Hãy gửi lời chào hoặc chia sẻ ảnh với hàng xóm SmartStay!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount: messages.length,
                    itemBuilder: (_, idx) {
                      final m = messages[idx];
                      if (m.messageType == 'system' || m.messageType == 'call') {
                        return Center(
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: m.messageType == 'call'
                                  ? const Color(0xFFEEF2FF)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              m.content,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: m.messageType == 'call'
                                    ? const Color(0xFF4338CA)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        );
                      }

                      final isMe = m.isMine;
                      return Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.76,
                          ),
                          decoration: BoxDecoration(
                            color: isMe
                                ? const Color(0xFF4F46E5)
                                : Colors.white,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(14),
                              topRight: const Radius.circular(14),
                              bottomLeft: Radius.circular(isMe ? 14 : 3),
                              bottomRight: Radius.circular(isMe ? 3 : 14),
                            ),
                            border: isMe
                                ? null
                                : Border.all(color: SmartStayColors.borderOf(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isMe)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    m.senderName,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: SmartStayColors.accentOf(context),
                                    ),
                                  ),
                                ),
                              if (m.messageType == 'image' &&
                                  m.mediaUrl != null &&
                                  m.mediaUrl!.isNotEmpty)
                                GestureDetector(
                                  onTap: () => _showImagePreview(m.mediaUrl!),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(
                                      m.mediaUrl!,
                                      width: 220,
                                      height: 170,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Container(
                                        width: 200,
                                        height: 90,
                                        color: const Color(0xFFE2E8F0),
                                        alignment: Alignment.center,
                                        child: const Text('Ảnh không tải được'),
                                      ),
                                    ),
                                  ),
                                ),
                              if (m.content.isNotEmpty) ...[
                                if (m.messageType == 'image')
                                  const SizedBox(height: 6),
                                Text(
                                  m.content,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: isMe
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.bottomRight,
                                child: Text(
                                  AppFormatters.dateTime(m.createdAt),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: isMe
                                        ? Colors.white70
                                        : const Color(0xFF94A3B8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      tooltip: 'Gửi ảnh vào phòng chat',
                      onPressed: (chatPenalty != null || _uploadingImage)
                          ? null
                          : _pickAndSendImage,
                      icon: _uploadingImage
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Icons.photo_library_rounded,
                              color: SmartStayColors.accentOf(context),
                            ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      enabled: chatPenalty == null && !_sending,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendText(),
                      decoration: InputDecoration(
                        hintText: chatPenalty != null
                            ? 'Tính năng nhắn tin đang bị khóa...'
                            : 'Nhập tin nhắn...',
                        filled: true,
                        fillColor: SmartStayColors.inputFillOf(context),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Material(
                      color: chatPenalty != null
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF4F46E5),
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Gửi tin nhắn',
                        onPressed: (chatPenalty != null || _sending)
                            ? null
                            : _sendText,
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.send_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                      ),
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
}
