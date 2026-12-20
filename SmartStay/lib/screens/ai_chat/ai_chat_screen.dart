import 'package:flutter/material.dart';
import '../../providers/ai_chat_provider.dart';
import '../../providers/ai_page_context_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/provider_scope.dart';
import '../../utils/formatters.dart';
import '../../widgets/ai_message_rich_blocks.dart';
import '../../theme/smartstay_theme.dart';

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key});

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  String _activeToolBadge = 'Trạng thái: Sẵn sàng (RBAC)';
  Color _activeToolColor = const Color(0xFF4F46E5);
  List<String> _actionLogDetails = [
    'AI Copilot tự động nhận diện đúng vai trò từ JWT (Admin / Quản lý / Kỹ thuật / Cư dân). Mọi thao tác ghi dữ liệu đều yêu cầu bạn bấm Xác nhận trên thẻ.',
  ];
  String? _actionStatusSummary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final roleMode = auth.effectiveAiRoleMode;
      final aiProv = context.read<AiChatProvider>();
      aiProv.syncRoleGreeting(
        isAdmin: roleMode != 'resident',
        roleMode: roleMode,
        userName: auth.user?.fullName,
        roomCode: auth.user?.effectiveRoomCode,
      );
      aiProv.bootstrapFromServer(
        isAdmin: roleMode != 'resident',
        roleMode: roleMode,
        userName: auth.user?.fullName,
        roomCode: auth.user?.effectiveRoomCode,
      );
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? textToSend]) async {
    final text = (textToSend ?? _inputController.text).trim();
    if (text.isEmpty) return;

    final auth = context.read<AuthProvider>();
    final prov = context.read<AiChatProvider>();
    final pageCtx = context.maybeRead<AiPageContextProvider>();

    if (textToSend == null) {
      _inputController.clear();
    }

    await prov.sendMessage(
      text,
      currentUser: auth.user,
      forceAdminMode: auth.effectiveAiRoleMode != 'resident',
      roleMode: auth.effectiveAiRoleMode,
      pageContext: pageCtx?.buildApiPayload(),
    );
    if (!mounted) return;

    final lastMsg = prov.messages.isNotEmpty ? prov.messages.last : null;
    if (lastMsg != null && !lastMsg.isUser) {
      setState(() {
        if (lastMsg.pendingAction != null) {
          _activeToolBadge = 'Chờ xác nhận: ${lastMsg.pendingAction!.toolName}';
          _activeToolColor = const Color(0xFFD97706);
          _actionLogDetails = [
            lastMsg.pendingAction!.title,
            lastMsg.pendingAction!.summary,
          ];
          _actionStatusSummary = 'Bấm "Xác nhận" trong khung chat để thực thi.';
        } else {
          _activeToolBadge = 'Đã phản hồi (${prov.activeRoleLabel})';
          _activeToolColor = const Color(0xFF16A34A);
          _actionLogDetails = [
            'Truy vấn dữ liệu trực tiếp từ Supabase theo đúng quyền ${prov.activeRoleLabel}.',
            if (lastMsg.cards.isNotEmpty)
              'Đã render ${lastMsg.cards.length} thẻ số liệu/bảng tóm tắt.',
          ];
          _actionStatusSummary = 'Đồng bộ lịch sử hội thoại theo phiên.';
        }
      });
    }
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final aiProv = context.watch<AiChatProvider>();
    final auth = context.watch<AuthProvider>();
    final effectiveRoleMode = auth.effectiveAiRoleMode;

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      appBar: AppBar(
        title: Text(
          switch (effectiveRoleMode) {
            'admin' => 'AI Copilot Quản Trị Hệ Thống',
            'manager' => 'AI Copilot Ban Quản Lý',
            'technician' => 'AI Copilot Kỹ Thuật Viên',
            _ => 'AI Concierge Hỗ Trợ Cư Dân',
          },
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              aiProv.clearChat(
                isAdmin: effectiveRoleMode != 'resident',
                roleMode: effectiveRoleMode,
                userName: auth.user?.fullName,
                roomCode: auth.user?.effectiveRoomCode,
              );
              setState(() {
                _activeToolBadge = 'Trạng thái: Chờ lệnh';
                _activeToolColor = const Color(0xFF64748B);
                _actionLogDetails = [
                  'Khi bạn chat yêu cầu kiểm tra doanh thu, phòng trống, sửa chữa hoặc phát thông báo, AI sẽ tự động kích hoạt API & cập nhật dữ liệu Realtime.',
                ];
                _actionStatusSummary = null;
              });
            },
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Làm mới chat', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 8),
        ],
        backgroundColor: SmartStayColors.topbarOf(context),
        foregroundColor: SmartStayColors.inkOf(context),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Banner Header giống hệt Web AiConcierge.cshtml
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8B5CF6),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'AGENTIC AI 2026',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: SmartStayColors.infoSoftOf(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
                            ),
                            child: Text(
                              'Gemini Multi-turn Assistant',
                              style: TextStyle(
                                color: SmartStayColors.accentOf(context),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.smart_toy_rounded, color: Color(0xFF8B5CF6), size: 22),
                          SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Trợ Lý Ảo AI Tự Hành (Agentic Concierge 24/7)',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: SmartStayColors.inkOf(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tự động nhận diện ngữ cảnh chat, phân tích tài chính điện nước, và tự hành tạo phiếu sự cố kỹ thuật Kanban mà cư dân không cần điền form',
                        style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                      ),
                    ],
                  ),
                  Builder(
                    builder: (context) {
                      final online = aiProv.isLlmOnline;
                      final badgeBg = online
                          ? SmartStayColors.successSoftOf(context)
                          : SmartStayColors.warningSoftOf(context);
                      final badgeFg = online
                          ? SmartStayColors.successOf(context)
                          : SmartStayColors.warningOf(context);
                      return Container(
                        key: const Key('ai_llm_status_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: badgeFg.withValues(alpha: 0.40),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              online
                                  ? Icons.sensors_rounded
                                  : Icons.hub_outlined,
                              color: badgeFg,
                              size: 15,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              aiProv.llmStatusBadgeLabel,
                              style: TextStyle(
                                color: badgeFg,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Layout 2 cột trên màn hình rộng (Web/Tablet) hoặc xếp dọc trên Mobile
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 760;
                final chatBox = _buildChatPanel(aiProv, auth);
                final toolBox = _buildToolCallingPanel();

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 8, child: chatBox),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: toolBox),
                    ],
                  );
                }
                return Column(
                  children: [
                    chatBox,
                    const SizedBox(height: 16),
                    toolBox,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatPanel(AiChatProvider aiProv, AuthProvider auth) {
    final pageCtx = context.maybeWatch<AiPageContextProvider>();
    final roleMode = auth.effectiveAiRoleMode;
    final quickCommands = pageCtx != null
        ? pageCtx.quickSuggestionsForCurrentPage(
            roleMode,
            hasRoom: auth.isStaff || auth.hasAssignedRoom,
          )
        : aiProv.quickChips.take(3).toList();
    final currentMode = pageCtx?.mode ?? 'auto';
    final surface = SmartStayColors.surfaceOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final mutedInk = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);
    final isDark = SmartStayColors.isDark(context);

    return Container(
      height: 580,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          // Header khung chat
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentSoft,
                ),
                child: Icon(Icons.auto_awesome_outlined, color: accent, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SmartStay AI Copilot (${aiProv.activeRoleLabel})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: ink,
                      ),
                    ),
                    Row(
                      children: [
                        Icon(Icons.circle, color: SmartStayColors.successOf(context), size: 8),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            roleMode == 'resident'
                                ? 'Phiên bảo mật Cư dân ${auth.user?.fullName ?? ""} (${auth.user?.effectiveRoomCode ?? "Chưa có phòng"})'
                                : 'Phiên bảo mật ${aiProv.activeRoleLabel} · ${auth.user?.fullName ?? ""}',
                            style: TextStyle(fontSize: 11, color: SmartStayColors.successOf(context)),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20),

          // Danh sách tin nhắn
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              itemCount: aiProv.messages.length + (aiProv.isTyping ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == aiProv.messages.length && aiProv.isTyping) {
                  return Semantics(
                    container: true,
                    liveRegion: true,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: subtle,
                          borderRadius: BorderRadius.circular(14),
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
                            Text(
                              'AI đang đối chiếu ngữ cảnh & dữ liệu Supabase...',
                              style: TextStyle(fontSize: 12, color: mutedInk),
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
                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    constraints: const BoxConstraints(maxWidth: 520),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: isMe
                          ? (isDark
                              ? SmartStayColors.accentFillDark
                              : SmartStayColors.accent)
                          : subtle,
                      borderRadius: BorderRadius.circular(14),
                      border: isMe ? null : Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AiMarkdownText(
                          text: msg.content,
                          style: TextStyle(
                            fontSize: 13,
                            color: isMe ? Colors.white : ink,
                            height: 1.45,
                          ),
                          codeBackground: isMe
                              ? Colors.white.withValues(alpha: 0.16)
                              : SmartStayColors.surfaceOf(context),
                          codeForeground: isMe ? Colors.white : ink,
                        ),
                        if (!isMe)
                          AiMessageRichBlocks(
                            cards: msg.cards,
                            pendingAction: msg.pendingAction,
                            onConfirmAction: () =>
                                aiProv.confirmPendingAction(msg.id),
                            onCancelAction: () =>
                                aiProv.cancelPendingAction(msg.id),
                          ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isMe &&
                                msg.metaLabel != null &&
                                msg.metaLabel!.isNotEmpty) ...[
                              Text(
                                '${msg.metaLabel} · ',
                                style: TextStyle(fontSize: 10, color: mutedInk),
                              ),
                            ],
                            Text(
                              AppFormatters.dateTime(msg.timestamp),
                              style: TextStyle(
                                fontSize: 10,
                                color: isMe ? Colors.white70 : mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const Divider(height: 16),

          // 3 chip gợi ý theo đúng vai trò & màn hình (touch target >= 44dp)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: quickCommands.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cmd = quickCommands[index];
                return OutlinedButton(
                  onPressed: () => _sendMessage(cmd),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    side: BorderSide(color: border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  ),
                  child: Text(
                    cmd,
                    style: TextStyle(fontSize: 12, color: SmartStayColors.secondaryInkOf(context)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // Ô nhập tin nhắn + Dropdown chế độ (Tự động / Phân tích sâu / Chỉ tóm tắt nhanh)
          Row(
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: SmartStayColors.inputFillOf(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: currentMode,
                    dropdownColor: surface,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      fontFamily: SmartStayTypography.fontFamily,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'auto', child: Text('Tự động')),
                      DropdownMenuItem(value: 'deep', child: Text('Phân tích sâu')),
                      DropdownMenuItem(value: 'quick', child: Text('Chỉ tóm tắt nhanh')),
                    ],
                    onChanged: (v) {
                      if (v != null) pageCtx?.setMode(v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _inputController,
                  onSubmitted: (_) => _sendMessage(),
                  style: TextStyle(fontSize: 13, color: ink),
                  decoration: InputDecoration(
                    hintText: 'Hỏi AI hoặc gõ @ để gắn thẻ ngữ cảnh...',
                    filled: true,
                    fillColor: SmartStayColors.inputFillOf(context),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed: () => _sendMessage(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark
                        ? SmartStayColors.accentFillDark
                        : SmartStayColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Icon(Icons.send_rounded, size: 18, semanticLabel: 'Gửi tin nhắn'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToolCallingPanel() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.bolt_rounded, color: Color(0xFFF59E0B), size: 20),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Nhật Ký Hành Động Tự Hành Của AI (Tool Calling)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Hộp trạng thái thực thi Tool
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceSubtleOf(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _activeToolColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _activeToolBadge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ..._actionLogDetails.map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      line,
                      style: TextStyle(fontSize: 12, color: SmartStayColors.secondaryInkOf(context)),
                    ),
                  ),
                ),
                if (_actionStatusSummary != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.check_circle, color: SmartStayColors.successOf(context), size: 15),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          _actionStatusSummary!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.successOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Danh sách các Function Tools tích hợp
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CÁC CÔNG CỤ TỰ HÀNH ĐÃ ĐƯỢC TÍCH HỢP (FUNCTION TOOLS):',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
                const SizedBox(height: 10),
                _buildToolRow(
                  'create_kanban_ticket(): Tạo phiếu sự cố',
                  const Color(0xFF2563EB),
                ),
                const SizedBox(height: 6),
                _buildToolRow(
                  'query_invoice_breakdown(): Bóc tách hóa đơn',
                  const Color(0xFF16A34A),
                ),
                const SizedBox(height: 6),
                _buildToolRow(
                  'generate_vietqr_link(): Sinh link VietQR',
                  const Color(0xFFD97706),
                ),
                const SizedBox(height: 6),
                _buildToolRow(
                  'remote_iot_lock_control(): Điều khiển khóa',
                  const Color(0xFFDC2626),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolRow(String label, Color color) {
    return Row(
      children: [
        Icon(Icons.check_circle_outline_rounded, size: 15, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
