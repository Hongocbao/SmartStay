import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../providers/admin_provider.dart';
import '../providers/ai_chat_provider.dart';
import '../providers/ai_page_context_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/community_provider.dart';
import '../providers/ticket_provider.dart';
import '../theme/smartstay_theme.dart';
import '../utils/formatters.dart';
import '../utils/provider_scope.dart';
import 'ai_message_rich_blocks.dart';

class AiToolExecutionResult {
  final String toolBadge;
  final Color toolColor;
  final List<String> details;
  final String statusSummary;
  final String? liveReplySummary;
  final String? snackbarMessage;

  const AiToolExecutionResult({
    required this.toolBadge,
    required this.toolColor,
    required this.details,
    required this.statusSummary,
    this.liveReplySummary,
    this.snackbarMessage,
  });
}

Future<AiToolExecutionResult?> executeSmartStayAiTools({
  required BuildContext context,
  required String query,
  required bool isAdminMode,
}) async {
  final auth = context.read<AuthProvider>();
  final ticketProv = context.read<TicketProvider>();
  final adminProv = context.read<AdminProvider>();
  final commProv = context.read<CommunityProvider>();
  final q = query.trim().toLowerCase();
  final hasRoom = auth.hasAssignedRoom;
  final roomCode = auth.assignedRoomCode ?? 'Chưa có phòng';
  final userName =
      auth.user?.fullName ?? (isAdminMode ? 'Quản Trị Viên' : 'Cư dân');

  if (isAdminMode) {
    if ((q.contains('phát thông báo') || q.contains('gửi thông báo')) &&
        (q.contains('nhắc') || q.contains('phí') || q.contains('tiền'))) {
      commProv.broadcastAnnouncement(
        title: 'Nhắc lịch thanh toán hóa đơn dịch vụ tháng này',
        content:
            'Ban Quản Lý kính đề nghị Quý cư dân kiểm tra chỉ số điện nước và hoàn tất thanh toán qua VietQR trước ngày 05 hàng tháng.',
        scope: 'Toàn tòa nhà',
        isImportant: true,
      );
      return const AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: broadcast_notice()',
        toolColor: Color(0xFF4338CA),
        details: [
          'Phạm vi: Toàn tòa nhà (Khẩn cấp)',
          'Tiêu đề: Nhắc lịch thanh toán hóa đơn dịch vụ tháng này',
          'Kênh đồng bộ: Supabase & Bảng tin Cư dân Realtime',
        ],
        statusSummary: 'Đã phát thông báo nhắc đóng tiền lên Bảng tin cư dân.',
        liveReplySummary:
            'AI Copilot đã phát thông báo nhắc đóng phí toàn tòa nhà lên Bảng tin Cư dân & đồng bộ Supabase thành công.',
        snackbarMessage:
            'AI Copilot đã phát thông báo nhắc đóng phí lên Bảng tin.',
      );
    }

    if (q.contains('doanh thu') ||
        q.contains('công nợ') ||
        q.contains('hóa đơn') ||
        q.contains('tài chính') ||
        q.contains('chưa thu')) {
      final summary = adminProv.summary;
      final revenue = AppFormatters.currency(summary.monthlyRevenue);
      final uncollected = AppFormatters.currency(summary.uncollectedAmount);
      return AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: query_financial_kpi()',
        toolColor: const Color(0xFF1D4ED8),
        details: [
          'Phòng đang thuê: ${summary.occupiedRooms}/${summary.totalRooms} phòng (${summary.occupancyRate.toStringAsFixed(1)}%)',
          'Doanh thu tiền phòng dự kiến: $revenue',
          'Hóa đơn chưa hoàn tất: ${summary.uncollectedInvoices} hóa đơn ($uncollected)',
        ],
        statusSummary: 'Đã truy xuất số liệu Tài chính từ AdminProvider.',
        liveReplySummary: 'Báo cáo Tài chính ($userName):\n'
            '• Phòng đang ở: ${summary.occupiedRooms}/${summary.totalRooms} phòng (${summary.occupancyRate.toStringAsFixed(1)}%).\n'
            '• Doanh thu tiền phòng dự kiến: $revenue.\n'
            '• Hóa đơn chờ thanh toán / chờ đối soát: ${summary.uncollectedInvoices} hóa đơn ($uncollected).',
      );
    }

    if (q.contains('sự cố') ||
        q.contains('kanban') ||
        q.contains('bảo trì') ||
        q.contains('kỹ thuật')) {
      final allTickets = ticketProv.tickets;
      final waiting = allTickets.where((t) => t.status == 'Chờ xử lý').length;
      final inProgress =
          allTickets.where((t) => t.status == 'Đang sửa').length;
      final done = allTickets.where((t) => t.status == 'Hoàn thành').length;
      return AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: inspect_kanban_queue()',
        toolColor: const Color(0xFFB45309),
        details: [
          'Chờ xử lý: $waiting phiếu',
          'Đang sửa chữa: $inProgress phiếu',
          'Đã hoàn thành: $done phiếu',
        ],
        statusSummary: 'Đã quét hàng đợi Kanban Kỹ thuật.',
        liveReplySummary: 'Tình trạng Bảo trì & Sự cố Kanban ($userName):\n'
            '• Chờ xử lý: $waiting phiếu | Đang sửa: $inProgress phiếu | Hoàn thành: $done phiếu.',
      );
    }
    return null;
  }

  if (!hasRoom) return null;

  if (q.contains('rỉ nước') ||
      q.contains('vòi sen') ||
      q.contains('sửa') ||
      q.contains('hỏng') ||
      q.contains('máy lạnh')) {
    await ticketProv.createTicket(
      roomCode: roomCode,
      authorName: userName,
      title: query.length > 55 ? '${query.substring(0, 55)}...' : query,
      description: 'Khởi tạo qua SmartStay AI Concierge từ yêu cầu: "$query"',
      categoryName: q.contains('nước') || q.contains('vòi')
          ? 'Hệ thống nước'
          : 'Điện - Điện lạnh',
      priority: 'Khẩn cấp',
    );
    return AiToolExecutionResult(
      toolBadge: 'Kích hoạt Tool: create_kanban_ticket()',
      toolColor: const Color(0xFFBE123C),
      details: [
        'Phòng: $roomCode ($userName)',
        'Vấn đề: $query',
        'Mức độ: Khẩn cấp',
      ],
      statusSummary: 'Phiếu sự cố mới đã được đẩy lên Bảng Kanban.',
      snackbarMessage: 'AI đã tạo thành công 1 phiếu sự cố mới trên Kanban.',
    );
  }

  return null;
}

/// Ngăn trò chuyện SmartStay AI Copilot kiểu Gemini Side Panel:
/// - Dùng chung cho cả Side Panel cố định bên phải (Desktop) và Cửa sổ nổi (Floating / Mobile).
/// - Tự đồng bộ Context Pill (`Đang chia sẻ: "<Tên trang>" ×`), 3 gợi ý theo trang,
///   thẻ `@` mention nhanh và dropdown chế độ (`Tự động`, `Phân tích sâu`, `Chỉ tóm tắt nhanh`).
class AiCopilotPanel extends StatefulWidget {
  final bool isDockedSidePanel;
  final bool canToggleDockMode;
  final VoidCallback onClose;
  final VoidCallback? onToggleDockMode;
  final VoidCallback? onOpenFullScreen;

  const AiCopilotPanel({
    super.key,
    required this.isDockedSidePanel,
    required this.canToggleDockMode,
    required this.onClose,
    this.onToggleDockMode,
    this.onOpenFullScreen,
  });

  @override
  State<AiCopilotPanel> createState() => _AiCopilotPanelState();
}

class _AiCopilotPanelState extends State<AiCopilotPanel> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocusNode = FocusNode();

  bool _showMentionMenu = false;
  String _mentionFilter = '';
  bool _replaceMentionToken = false;
  String _lastSyncedSessionKey = '';

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_handleInputChanged);
  }

  @override
  void dispose() {
    _inputController.removeListener(_handleInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _handleInputChanged() {
    final text = _inputController.text;
    final sel = _inputController.selection;
    final cursor = sel.isValid ? sel.baseOffset : text.length;
    final before = text.substring(0, cursor.clamp(0, text.length));
    final atIdx = before.lastIndexOf('@');
    if (atIdx >= 0 && (atIdx == 0 || RegExp(r'\s').hasMatch(before[atIdx - 1]))) {
      final query = before.substring(atIdx + 1);
      if (!query.contains(' ') && query.length <= 24) {
        if (!_showMentionMenu || _mentionFilter != query || !_replaceMentionToken) {
          setState(() {
            _showMentionMenu = true;
            _mentionFilter = query;
            _replaceMentionToken = true;
          });
        }
        return;
      }
    }
    if (_showMentionMenu && _replaceMentionToken) {
      setState(() {
        _showMentionMenu = false;
        _mentionFilter = '';
        _replaceMentionToken = false;
      });
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _selectMention(AiMentionOption option) {
    final pageCtx = context.maybeRead<AiPageContextProvider>();
    pageCtx?.addMention(option.tag);

    final text = _inputController.text;
    if (_replaceMentionToken) {
      final sel = _inputController.selection;
      final cursor = sel.isValid ? sel.baseOffset : text.length;
      final before = text.substring(0, cursor.clamp(0, text.length));
      final after = text.substring(cursor.clamp(0, text.length));
      final atIdx = before.lastIndexOf('@');
      if (atIdx >= 0) {
        final next = '${before.substring(0, atIdx)}${option.tag} $after';
        final nextOffset = atIdx + option.tag.length + 1;
        _inputController.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: nextOffset),
        );
      }
    } else if (!text.contains(option.tag)) {
      final prefix = text.trim().isEmpty ? '' : '${text.trimRight()} ';
      final next = '$prefix${option.tag} ';
      _inputController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }

    setState(() {
      _showMentionMenu = false;
      _mentionFilter = '';
      _replaceMentionToken = false;
    });
    _inputFocusNode.requestFocus();
  }

  Future<void> _sendMessage(String roleMode, [String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) return;

    if (overrideText == null) {
      _inputController.clear();
    }
    if (_showMentionMenu) {
      setState(() {
        _showMentionMenu = false;
        _mentionFilter = '';
        _replaceMentionToken = false;
      });
    }

    HapticFeedback.lightImpact();
    final auth = context.read<AuthProvider>();
    final aiProv = context.read<AiChatProvider>();
    final pageCtx = context.maybeRead<AiPageContextProvider>();
    final payload = pageCtx?.buildApiPayload();

    await aiProv.sendMessage(
      text,
      currentUser: auth.user,
      forceAdminMode: roleMode != 'resident',
      roleMode: roleMode,
      pageContext: payload,
    );
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final aiProv = context.watch<AiChatProvider>();
    final pageCtx = context.maybeWatch<AiPageContextProvider>();
    final effectiveRoleMode = auth.effectiveAiRoleMode;
    final isAdminLike = effectiveRoleMode != 'resident';
    final hasRoom = auth.isAdmin || auth.hasAssignedRoom;

    final sessionKey =
        '${auth.user?.userId ?? ''}|${auth.currentRole}|$effectiveRoleMode';
    if (_lastSyncedSessionKey != sessionKey) {
      _lastSyncedSessionKey = sessionKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<AiChatProvider>().syncRoleGreeting(
              isAdmin: isAdminLike,
              roleMode: effectiveRoleMode,
              userName: auth.user?.fullName,
              roomCode: auth.user?.effectiveRoomCode,
            );
      });
    }

    final surface = SmartStayColors.surfaceOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final secondaryInk = SmartStayColors.secondaryInkOf(context);
    final mutedInk = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);
    final isDark = SmartStayColors.isDark(context);

    final roleLockBadgeText = switch (effectiveRoleMode) {
      'admin' => 'Admin Hệ thống',
      'manager' => 'Ban Quản lý',
      'technician' => 'Kỹ thuật viên · Bảo trì',
      _ => 'Cư dân · ${auth.user?.effectiveRoomCode ?? 'Chưa có phòng'}',
    };

    final quickSuggestions = pageCtx != null
        ? pageCtx.quickSuggestionsForCurrentPage(
            effectiveRoleMode,
            hasRoom: hasRoom,
          )
        : aiProv.quickChips.take(3).toList();

    final allMentions = pageCtx != null
        ? pageCtx.mentionOptionsForCurrentPage(
            effectiveRoleMode,
            ownRoomCode: auth.user?.effectiveRoomCode,
            hasRoom: hasRoom,
          )
        : const <AiMentionOption>[];

    final filteredMentions = _mentionFilter.isEmpty
        ? allMentions
        : allMentions.where((m) {
            final q = _mentionFilter.toLowerCase();
            return m.tag.toLowerCase().contains(q) ||
                m.label.toLowerCase().contains(q);
          }).toList();

    final sharedTitle = (pageCtx?.snapshot.pageTitle.isNotEmpty ?? false)
        ? pageCtx!.snapshot.pageTitle
        : 'Trang hiện tại';
    final isSharing = pageCtx?.sharePageContext ?? false;
    final activeEntity = pageCtx?.activeSelectedEntity;
    final attachedMentions = pageCtx?.attachedMentions ?? const <String>[];
    final currentMode = pageCtx?.mode ?? 'auto';

    return Material(
      color: surface,
      child: Container(
        decoration: BoxDecoration(
          color: surface,
          border: widget.isDockedSidePanel
              ? Border(left: BorderSide(color: border, width: 1))
              : Border.all(color: SmartStayColors.borderStrongOf(context)),
          borderRadius: widget.isDockedSidePanel
              ? BorderRadius.zero
              : BorderRadius.circular(16),
        ),
        child: SafeArea(
          left: false,
          top: widget.isDockedSidePanel,
          bottom: widget.isDockedSidePanel,
          child: Column(
            children: [
              // 1. Clean Flat Header
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(bottom: BorderSide(color: border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            Icons.auto_awesome_outlined,
                            color: accent,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SmartStay AI Copilot',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                roleLockBadgeText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mutedInk,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.canToggleDockMode &&
                            widget.onToggleDockMode != null)
                          IconButton(
                            key: const Key('ai_panel_dock_toggle_btn'),
                            onPressed: widget.onToggleDockMode,
                            tooltip: widget.isDockedSidePanel
                                ? 'Chuyển sang dạng cửa sổ nổi'
                                : 'Gắn thành ngăn trượt bên phải',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              widget.isDockedSidePanel
                                  ? Icons.picture_in_picture_alt_outlined
                                  : Icons.view_sidebar_outlined,
                              color: secondaryInk,
                              size: 19,
                            ),
                          ),
                        if (widget.onOpenFullScreen != null)
                          IconButton(
                            onPressed: () {
                              widget.onClose();
                              widget.onOpenFullScreen?.call();
                            },
                            tooltip: 'Mở toàn màn hình',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              Icons.open_in_full_rounded,
                              color: secondaryInk,
                              size: 18,
                            ),
                          ),
                        IconButton(
                          onPressed: () {
                            pageCtx?.clearMentions();
                            aiProv.clearChat(
                              isAdmin: isAdminLike,
                              roleMode: effectiveRoleMode,
                              userName: auth.user?.fullName,
                              roomCode: auth.user?.effectiveRoomCode,
                            );
                          },
                          tooltip: 'Làm mới hội thoại',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            Icons.refresh_rounded,
                            color: secondaryInk,
                            size: 19,
                          ),
                        ),
                        IconButton(
                          key: const Key('ai_panel_close_btn'),
                          onPressed: widget.onClose,
                          tooltip: 'Đóng Trợ lý AI',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            color: secondaryInk,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 2. Messages Area
              Expanded(
                child: Container(
                  color: subtle,
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount:
                        aiProv.messages.length + (aiProv.isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == aiProv.messages.length && aiProv.isTyping) {
                        return Semantics(
                          container: true,
                          liveRegion: true,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'Đang đối chiếu ngữ cảnh & dữ liệu Supabase...',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: mutedInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      final msg = aiProv.messages[index];
                      final isMe = msg.isUser;
                      return Align(
                        alignment: isMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          constraints: const BoxConstraints(maxWidth: 316),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isMe
                                ? (isDark
                                    ? SmartStayColors.accentFillDark
                                    : SmartStayColors.accent)
                                : surface,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(14),
                              topRight: const Radius.circular(14),
                              bottomLeft: Radius.circular(isMe ? 14 : 4),
                              bottomRight: Radius.circular(isMe ? 4 : 14),
                            ),
                            border: isMe ? null : Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AiMarkdownText(
                                text: msg.content,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: isMe ? Colors.white : ink,
                                ),
                                codeBackground: isMe
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : SmartStayColors.surfaceSubtleOf(context),
                                codeForeground: isMe ? Colors.white : ink,
                              ),
                              if (!isMe)
                                AiMessageRichBlocks(
                                  cards: msg.cards,
                                  pendingAction: msg.pendingAction,
                                  onConfirmAction: () {
                                    aiProv.confirmPendingAction(msg.id);
                                    _scrollToBottom();
                                  },
                                  onCancelAction: () =>
                                      aiProv.cancelPendingAction(msg.id),
                                ),
                              if (!isMe &&
                                  msg.metaLabel != null &&
                                  msg.metaLabel!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  msg.metaLabel!,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: mutedInk,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // 3. 3 Contextual Suggestion Chips (Gemini Side Panel stacked pills)
              if (quickSuggestions.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  decoration: BoxDecoration(
                    color: surface,
                    border: Border(top: BorderSide(color: border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Gợi ý cho "$sharedTitle"',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: mutedInk,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (var i = 0; i < quickSuggestions.length && i < 3; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 40),
                          child: OutlinedButton(
                            onPressed: () => _sendMessage(
                              effectiveRoleMode,
                              quickSuggestions[i],
                            ),
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              backgroundColor: subtle,
                              foregroundColor: ink,
                              side: BorderSide(color: border),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    quickSuggestions[i],
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.north_east_rounded,
                                  size: 14,
                                  color: mutedInk,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // 4. @Mention Popover (when user types @ or taps @ button)
              if (_showMentionMenu && filteredMentions.isNotEmpty)
                Container(
                  constraints: const BoxConstraints(maxHeight: 180),
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: SmartStayColors.borderStrongOf(context),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                        blurRadius: 16,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(6),
                    itemCount: filteredMentions.length,
                    itemBuilder: (context, idx) {
                      final opt = filteredMentions[idx];
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _selectMention(opt),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              Text(
                                opt.tag,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                  fontFeatures:
                                      SmartStayTypography.tabularFeatures,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  opt.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: mutedInk,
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

              // 5. Gemini-style Composer Box (Context Pill + @Mentions + Input + Mode Dropdown + Send)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                color: surface,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: SmartStayColors.inputFillOf(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: SmartStayColors.borderStrongOf(context),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Context Pill
                      if (pageCtx != null && !pageCtx.snapshot.isPrivateScreen)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (isSharing)
                              Container(
                                key: const Key('ai_context_pill_active'),
                                padding: const EdgeInsets.only(
                                  left: 9,
                                  right: 4,
                                  top: 3,
                                  bottom: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: accentSoft,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.30),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.web_asset_outlined,
                                      size: 13,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        'Đang chia sẻ: "$sharedTitle"',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Semantics(
                                      button: true,
                                      label: 'Tắt chia sẻ ngữ cảnh trang hiện tại',
                                      child: InkWell(
                                        key: const Key('ai_context_pill_dismiss'),
                                        borderRadius: BorderRadius.circular(6),
                                        onTap: () =>
                                            pageCtx.setSharePageContext(false),
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 14,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Semantics(
                                button: true,
                                label: 'Bật lại chia sẻ ngữ cảnh trang hiện tại',
                                child: InkWell(
                                  key: const Key('ai_context_pill_enable'),
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => pageCtx.setSharePageContext(true),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.add_circle_outline_rounded,
                                          size: 13,
                                          color: mutedInk,
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            'Chia sẻ trang "$sharedTitle"',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: mutedInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (isSharing && activeEntity != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: SmartStayColors.infoSoftOf(context),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  activeEntity.code,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: SmartStayColors.infoOf(context),
                                    fontFeatures:
                                        SmartStayTypography.tabularFeatures,
                                  ),
                                ),
                              ),
                          ],
                        ),

                      // Attached @Mention chips
                      if (attachedMentions.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: attachedMentions
                              .map(
                                (tag) => InputChip(
                                  label: Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: accent,
                                    ),
                                  ),
                                  backgroundColor: surface,
                                  side: BorderSide(color: border),
                                  deleteIconColor: mutedInk,
                                  visualDensity: VisualDensity.compact,
                                  onDeleted: () => pageCtx?.removeMention(tag),
                                ),
                              )
                              .toList(),
                        ),
                      ],

                      const SizedBox(height: 4),
                      TextField(
                        controller: _inputController,
                        focusNode: _inputFocusNode,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(effectiveRoleMode),
                        style: TextStyle(fontSize: 13, color: ink),
                        decoration: InputDecoration(
                          hintText: 'Nhập câu hỏi hoặc gõ @ để thêm thẻ...',
                          hintStyle: TextStyle(fontSize: 12.5, color: mutedInk),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Composer Bottom Bar: [@] button + Mode Dropdown + Send CTA
                      Row(
                        children: [
                          IconButton(
                            key: const Key('ai_mention_trigger_btn'),
                            tooltip: 'Gắn thẻ ngữ cảnh (@)',
                            onPressed: () {
                              setState(() {
                                _showMentionMenu = !_showMentionMenu;
                                _mentionFilter = '';
                                _replaceMentionToken = false;
                              });
                            },
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.alternate_email_rounded,
                              size: 19,
                              color: _showMentionMenu ? accent : secondaryInk,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 184,
                                  minHeight: 38,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: surface,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: border),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      key: const Key('ai_mode_dropdown'),
                                      value: currentMode,
                                      isDense: true,
                                      isExpanded: true,
                                      dropdownColor: surface,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: ink,
                                        fontFamily: SmartStayTypography.fontFamily,
                                      ),
                                      icon: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: mutedInk,
                                      ),
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'auto',
                                          child: Text(
                                            'Tự động',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: 'deep',
                                          child: Text(
                                            'Phân tích sâu',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: 'quick',
                                          child: Text(
                                            'Chỉ tóm tắt nhanh',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                      onChanged: (val) {
                                        if (val != null) {
                                          pageCtx?.setMode(val);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 44,
                            height: 40,
                            child: ElevatedButton(
                              key: const Key('ai_send_btn'),
                              onPressed: aiProv.isTyping
                                  ? null
                                  : () => _sendMessage(effectiveRoleMode),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isDark
                                    ? SmartStayColors.accentFillDark
                                    : SmartStayColors.accent,
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(44, 40),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: const Icon(
                                Icons.send_rounded,
                                size: 17,
                                semanticLabel: 'Gửi tin nhắn',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AiFloatingBubble extends StatelessWidget {
  final VoidCallback? onOpenFullScreen;
  final double scrollProgress;
  final bool showBackToTop;
  final VoidCallback? onBackToTop;
  final bool isDesktopWide;

  const AiFloatingBubble({
    super.key,
    this.onOpenFullScreen,
    this.scrollProgress = 0.0,
    this.showBackToTop = false,
    this.onBackToTop,
    this.isDesktopWide = false,
  });

  Widget _buildBackToTopButton(BuildContext context, bool hideBecauseOpen) {
    final visible = !hideBecauseOpen && showBackToTop && onBackToTop != null;
    final surface = SmartStayColors.surfaceOf(context);
    final ink = SmartStayColors.inkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final track = SmartStayColors.borderOf(context);

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 220),
        opacity: visible ? 1.0 : 0.0,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 320),
          curve: visible ? Curves.easeOutBack : Curves.easeInCubic,
          scale: visible ? 1.0 : 0.6,
          child: Tooltip(
            message: 'Cuộn lên đầu trang',
            child: Material(
              key: const Key('back_to_top_progress_btn'),
              color: surface,
              shape: const CircleBorder(),
              elevation: 4,
              shadowColor: Colors.black.withValues(alpha: 0.22),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onBackToTop,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: CustomPaint(
                    painter: _ScrollRingPainter(
                      progress: scrollProgress.clamp(0.0, 1.0),
                      trackColor: track,
                      progressColor: accent,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        size: 19,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageCtx = context.maybeWatch<AiPageContextProvider>();
    final isOpen = pageCtx?.isPanelOpen ?? false;
    final isDocked = isDesktopWide && (pageCtx?.useDockedSidePanel ?? true);
    final showFloatingPopup = isOpen && !isDocked;

    final size = MediaQuery.of(context).size;
    final popupWidth = math.min(392.0, math.max(280.0, size.width - 24));
    final popupHeight = math.min(580.0, math.max(360.0, size.height - 116));

    // Khi đang mở ở dạng Docked Side Panel trên Desktop, ẩn FAB nổi để không trùng nút mở
    if (isOpen && isDocked) {
      return _buildBackToTopButton(context, false);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildBackToTopButton(context, showFloatingPopup),
        const SizedBox(height: 10),
        AnimatedContainer(
          duration: const Duration(milliseconds: 340),
          curve: showFloatingPopup ? Curves.easeOutCubic : Curves.easeInOutCubic,
          width: showFloatingPopup ? popupWidth : 56,
          height: showFloatingPopup ? popupHeight : 56,
          decoration: BoxDecoration(
            color: showFloatingPopup
                ? SmartStayColors.surfaceOf(context)
                : const Color(0xFF4338CA),
            borderRadius: BorderRadius.circular(showFloatingPopup ? 16 : 28),
            boxShadow: [
              BoxShadow(
                color: (showFloatingPopup
                        ? Colors.black
                        : const Color(0xFF4338CA))
                    .withValues(alpha: showFloatingPopup ? 0.22 : 0.40),
                blurRadius: showFloatingPopup ? 28 : 16,
                offset: Offset(0, showFloatingPopup ? 12 : 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: showFloatingPopup
              ? AiCopilotPanel(
                  isDockedSidePanel: false,
                  canToggleDockMode: isDesktopWide,
                  onClose: () => pageCtx?.setPanelOpen(false),
                  onToggleDockMode: () => pageCtx?.setUseDockedSidePanel(true),
                  onOpenFullScreen: onOpenFullScreen,
                )
              : Tooltip(
                  message: 'Mở Trợ lý SmartStay AI Copilot',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('ai_morph_fab_trigger'),
                      onTap: () => pageCtx?.setPanelOpen(true),
                      customBorder: const CircleBorder(),
                      child: const SizedBox(
                        width: 56,
                        height: 56,
                        child: Center(
                          child: Icon(
                            Icons.auto_awesome_outlined,
                            color: Colors.white,
                            size: 25,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ScrollRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;

  const _ScrollRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 3) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final progPaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        progPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScrollRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor;
}
