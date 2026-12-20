import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../models/ticket_model.dart';
import '../../providers/ai_page_context_provider.dart';
import '../../providers/ticket_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_chat_provider.dart';
import '../../services/api_service.dart';
import '../../utils/provider_scope.dart';
import '../../utils/formatters.dart';
import '../../widgets/call_center_modal.dart';
import '../../theme/smartstay_theme.dart';

class TicketDetailScreen extends StatefulWidget {
  final TicketModel ticket;

  const TicketDetailScreen({super.key, required this.ticket});

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  final _commentController = TextEditingController();
  final _scrollController = ScrollController();
  int _selectedRating = 5;
  final _ratingCommentController = TextEditingController();
  Timer? _commentsPollTimer;
  bool _isPollingComments = false;
  bool _isSendingComment = false;
  AiPageContextProvider? _aiPageCtx;

  bool _isStaffRole(BuildContext ctx) {
    final roleLower = ctx.read<AuthProvider>().currentRole.toLowerCase();
    return roleLower.contains('admin') ||
        roleLower.contains('quản trị') ||
        roleLower.contains('quản lý') ||
        roleLower.contains('kỹ thuật');
  }

  Future<void> _refreshComments({bool silent = false}) async {
    if (!mounted || _isPollingComments) return;
    _isPollingComments = true;
    try {
      await context.read<TicketProvider>().loadComments(
        widget.ticket.ticketId,
        ticketCode: widget.ticket.ticketCode,
        silent: silent,
        includeInternal: _isStaffRole(context),
      );
    } finally {
      _isPollingComments = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _aiPageCtx = context.maybeRead<AiPageContextProvider>();
      _aiPageCtx?.setSelectedEntity(
        AiSelectedEntity(
          type: 'incident',
          code: widget.ticket.ticketCode,
          label: widget.ticket.title,
        ),
      );
      _refreshComments(silent: false);
      _commentsPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (mounted) {
          _refreshComments(silent: true);
        }
      });
    });
  }

  @override
  void dispose() {
    _aiPageCtx?.clearSelectedEntity(widget.ticket.ticketCode);
    _commentsPollTimer?.cancel();
    _scrollController.dispose();
    _commentController.dispose();
    _ratingCommentController.dispose();
    super.dispose();
  }

  Uint8List? _decodeDataUrlBytes(String? dataUrl) {
    if (dataUrl == null || !dataUrl.startsWith('data:image')) return null;
    final comma = dataUrl.indexOf(',');
    if (comma <= 0 || comma + 1 >= dataUrl.length) return null;
    try {
      return base64Decode(dataUrl.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  Future<void> _showVideoAttachmentDialog(String title, String videoUrl) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.videocam_rounded, color: SmartStayColors.dangerOf(context)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Video hiện trường sự cố',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 165,
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.play_circle_fill_rounded,
                    color: Colors.redAccent,
                    size: 46,
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Video hiện trường đã được đính kèm vào phiếu Kanban',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Media URI: ${videoUrl.length > 52 ? '${videoUrl.substring(0, 52)}...' : videoUrl}',
              style: TextStyle(fontSize: 11.5, color: SmartStayColors.mutedInkOf(context)),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _sendComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _isSendingComment) return;

    setState(() => _isSendingComment = true);
    try {
      final prov = context.read<TicketProvider>();
      final success = await prov.addComment(
        widget.ticket.ticketId,
        text,
        ticketCode: widget.ticket.ticketCode,
      );
      if (!mounted) return;
      if (success) {
        _commentController.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        });
      } else {
        final errMsg =
            prov.lastCommentPostError ??
            ApiService().lastErrorMessage ??
            'Không thể lưu tin nhắn. Vui lòng thử lại.';
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(errMsg),
              backgroundColor: const Color(0xFFDC2626),
              duration: const Duration(seconds: 4),
            ),
          );
      }
    } finally {
      if (mounted) {
        setState(() => _isSendingComment = false);
      }
    }
  }

  void _submitRating() {
    final prov = context.read<TicketProvider>();
    prov.rateTicket(
      widget.ticket.ticketId,
      _selectedRating,
      _ratingCommentController.text.trim(),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cảm ơn bạn đã gửi đánh giá chất lượng dịch vụ!'),
        backgroundColor: Color(0xFF16A34A),
      ),
    );
  }

  Future<void> _openFlexibleSpamPenaltyDialog(TicketModel ticket) async {
    final reporterId = ticket.reporterUserId;
    if (reporterId == null) return;
    String selectedScope = 'all';
    String selectedDuration = '24h';
    final customHoursCtrl = TextEditingController(text: '12');
    final reasonCtrl = TextEditingController(
      text: 'Vi phạm / Spam từ phiếu sự cố ${ticket.ticketCode}',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Khóa Spam linh hoạt'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedScope,
                  decoration: const InputDecoration(labelText: 'Phạm vi khóa'),
                  items: const [
                    DropdownMenuItem(value: 'chat', child: Text('Khóa Nhắn tin')),
                    DropdownMenuItem(value: 'call', child: Text('Khóa Gọi điện / Video')),
                    DropdownMenuItem(value: 'all', child: Text('Khóa Toàn bộ (Chat + Gọi)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlgState(() => selectedScope = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedDuration,
                  decoration: const InputDecoration(labelText: 'Thời hạn khóa'),
                  items: const [
                    DropdownMenuItem(value: '1h', child: Text('1 giờ')),
                    DropdownMenuItem(value: '6h', child: Text('6 giờ')),
                    DropdownMenuItem(value: '24h', child: Text('24 giờ')),
                    DropdownMenuItem(value: '3d', child: Text('3 ngày')),
                    DropdownMenuItem(value: '7d', child: Text('7 ngày')),
                    DropdownMenuItem(value: 'custom', child: Text('Tùy chỉnh số giờ')),
                    DropdownMenuItem(value: 'permanent', child: Text('Vĩnh viễn')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlgState(() => selectedDuration = v);
                  },
                ),
                if (selectedDuration == 'custom') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: customHoursCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Số giờ khóa (1 - 8760)',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Lý do xử phạt (bắt buộc) *',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              child: const Text('Xác nhận Khóa Spam'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      customHoursCtrl.dispose();
      reasonCtrl.dispose();
      return;
    }
    final res = await context.read<SocialChatProvider>().issueSpamPenalty(
      userId: reporterId,
      scope: selectedScope,
      durationPreset: selectedDuration,
      customHours: selectedDuration == 'custom'
          ? int.tryParse(customHoursCtrl.text.trim())
          : null,
      reason: reasonCtrl.text.trim(),
      incidentId: ticket.ticketId,
    );
    customHoursCtrl.dispose();
    reasonCtrl.dispose();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.ok
            ? const Color(0xFF16A34A)
            : const Color(0xFFDC2626),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ticketProv = context.watch<TicketProvider>();
    final auth = context.watch<AuthProvider>();
    final roleLower = auth.currentRole.toLowerCase();
    final canManageCallRestrictions =
        roleLower.contains('quản lý') ||
        roleLower.contains('quản trị') ||
        roleLower.contains('admin');
    // Lấy ticket mới nhất từ provider
    final currentTicket = ticketProv.tickets.firstWhere(
      (t) => t.ticketId == widget.ticket.ticketId,
      orElse: () => widget.ticket,
    );

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      appBar: AppBar(
        title: Text(currentTicket.ticketCode),
        centerTitle: true,
        backgroundColor: SmartStayColors.topbarOf(context),
        foregroundColor: SmartStayColors.inkOf(context),
        elevation: 0,
        actions: [
          if (canManageCallRestrictions && currentTicket.reporterUserId != null)
            IconButton(
              tooltip: 'Khóa Spam linh hoạt',
              onPressed: () => _openFlexibleSpamPenaltyDialog(currentTicket),
              icon: Icon(Icons.shield_rounded, color: SmartStayColors.dangerOf(context)),
            ),
          IconButton(
            tooltip: 'Gọi Thoại / Video Kỹ Thuật & Quản Lý',
            onPressed: () => showSmartStayCallModal(
              context,
              incidentId: currentTicket.ticketId,
              initialTargetRole: currentTicket.technicianName != null
                  ? 'KyThuat'
                  : 'QuanLy',
              initialTargetName:
                  currentTicket.technicianName ??
                  'Ban Quản Lý (${currentTicket.ticketCode})',
              initialVideo: true,
            ),
            icon: Icon(Icons.videocam_rounded, color: SmartStayColors.accentOf(context)),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Thanh tiến độ 3 bước trực quan
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Tiến độ giải quyết sự cố',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: SmartStayColors.mutedInkOf(context),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _buildStep(
                              step: 1,
                              label: 'Chờ xử lý',
                              isPassed: currentTicket.statusStep >= 0,
                              isActive: currentTicket.statusStep == 0,
                            ),
                            _buildLine(isPassed: currentTicket.statusStep >= 1),
                            _buildStep(
                              step: 2,
                              label: 'Đang sửa',
                              isPassed: currentTicket.statusStep >= 1,
                              isActive: currentTicket.statusStep == 1,
                            ),
                            _buildLine(isPassed: currentTicket.statusStep >= 2),
                            _buildStep(
                              step: 3,
                              label: 'Hoàn thành',
                              isPassed: currentTicket.statusStep >= 2,
                              isActive: currentTicket.statusStep == 2,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Chi tiết thông tin phiếu
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppFormatters.priorityColor(
                                  currentTicket.priority,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                currentTicket.priority,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppFormatters.priorityColor(
                                    currentTicket.priority,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Danh mục: ${currentTicket.categoryName}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppFormatters.ticketStatusColor(
                                  currentTicket.status,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                currentTicket.status,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppFormatters.ticketStatusColor(
                                    currentTicket.status,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          currentTicket.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.inkOf(context),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          currentTicket.description,
                          style: TextStyle(
                            fontSize: 13,
                            color: SmartStayColors.secondaryInkOf(context),
                            height: 1.4,
                          ),
                        ),
                        const Divider(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Thời gian tạo:',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            Text(
                              AppFormatters.dateTime(currentTicket.createdAt),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                        if (currentTicket.technicianName != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Kỹ thuật viên:',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                              Text(
                                currentTicket.technicianName!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: SmartStayColors.accentOf(context),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => showSmartStayCallModal(
                              context,
                              incidentId: currentTicket.ticketId,
                              initialTargetRole:
                                  currentTicket.technicianName != null
                                  ? 'KyThuat'
                                  : 'QuanLy',
                              initialTargetName:
                                  currentTicket.technicianName ??
                                  'Ban Quản Lý (${currentTicket.ticketCode})',
                              initialVideo: true,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              side: BorderSide(color: SmartStayColors.accentOf(context).withValues(alpha: 0.65)),
                            ),
                            icon: Icon(
                              Icons.videocam_rounded,
                              size: 18,
                              color: SmartStayColors.accentOf(context),
                            ),
                            label: Text(
                              'Gọi Thoại / Video KTV & Quản lý',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: SmartStayColors.accentOf(context),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Ảnh & Video hiện trường đính kèm
                  if (currentTicket.images.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: SmartStayColors.surfaceOf(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: SmartStayColors.borderOf(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ảnh & Video hiện trường đính kèm',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...currentTicket.images.map((media) {
                            if (media.imageType == 'VideoSuCo') {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: OutlinedButton.icon(
                                  onPressed: () => _showVideoAttachmentDialog(
                                    currentTicket.title,
                                    media.mediaUrl,
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(
                                      double.infinity,
                                      44,
                                    ),
                                    side: BorderSide(
                                      color: SmartStayColors.dangerOf(context).withValues(alpha: 0.65),
                                    ),
                                  ),
                                  icon: Icon(
                                    Icons.play_circle_fill_rounded,
                                    color: SmartStayColors.dangerOf(context),
                                  ),
                                  label: Text(
                                    'Xem Video hiện trường đính kèm',
                                    style: TextStyle(
                                      color: SmartStayColors.dangerOf(context),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                            }
                            final mem = _decodeDataUrlBytes(media.mediaUrl);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: mem != null
                                    ? Image.memory(
                                        mem,
                                        width: double.infinity,
                                        height: 170,
                                        fit: BoxFit.cover,
                                      )
                                    : Image.network(
                                        media.mediaUrl,
                                        width: double.infinity,
                                        height: 170,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Container(
                                          height: 70,
                                          color: SmartStayColors.surfaceSubtleOf(context),
                                          child: const Center(
                                            child: Text('Ảnh sự cố đính kèm'),
                                          ),
                                        ),
                                      ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Khung Đánh giá sao nếu hoàn thành
                  if (currentTicket.status == 'Hoàn thành') ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: SmartStayColors.warningSoftOf(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: SmartStayColors.warningOf(context).withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.star_rounded,
                                color: Colors.amber,
                                size: 22,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Đánh giá nghiệm thu sửa chữa',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (currentTicket.rating != null) ...[
                            Row(
                              children: List.generate(5, (index) {
                                return Icon(
                                  index < currentTicket.rating!
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  color: Colors.amber,
                                  size: 24,
                                );
                              }),
                            ),
                            if (currentTicket.ratingComment != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Nhận xét: "${currentTicket.ratingComment}"',
                                style: const TextStyle(
                                  fontStyle: FontStyle.italic,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ] else ...[
                            const Text(
                              'Bạn thấy kết quả sửa chữa thế nào?',
                              style: TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: List.generate(5, (index) {
                                final star = index + 1;
                                return IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  icon: Icon(
                                    star <= _selectedRating
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: Colors.amber,
                                    size: 28,
                                  ),
                                  onPressed: () {
                                    setState(() => _selectedRating = star);
                                  },
                                );
                              }),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _ratingCommentController,
                              decoration: InputDecoration(
                                hintText:
                                    'Nhận xét thêm (nhanh nhẹn, sạch sẽ...)...',
                                filled: true,
                                fillColor: SmartStayColors.inputFillOf(context),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _submitRating,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFD97706),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Text('Gửi đánh giá'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Trao đổi tin nhắn
                  Builder(
                    builder: (context) {
                      final comments = ticketProv.commentsFor(
                        currentTicket.ticketId,
                        fallback: currentTicket.comments,
                      );
                      final isLoadingComments = ticketProv.isLoadingComments(
                        currentTicket.ticketId,
                      );
                      final commentsError = ticketProv.commentsErrorFor(
                        currentTicket.ticketId,
                      );

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Trao đổi với Kỹ thuật viên & Quản lý',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: SmartStayColors.inkOf(context),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Tải lại tin nhắn trao đổi',
                                onPressed: () =>
                                    _refreshComments(silent: false),
                                icon: Icon(
                                  Icons.refresh_rounded,
                                  size: 20,
                                  color: SmartStayColors.accentOf(context),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (isLoadingComments && comments.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: SmartStayColors.surfaceOf(context),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: SmartStayColors.borderOf(context),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Đang tải lịch sử trao đổi...',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: SmartStayColors.mutedInkOf(context),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (commentsError != null && comments.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: SmartStayColors.dangerSoftOf(context),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.error_outline_rounded,
                                        color: SmartStayColors.dangerOf(context),
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          commentsError,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: SmartStayColors.dangerOf(context),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton.icon(
                                    onPressed: () =>
                                        _refreshComments(silent: false),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Thử lại'),
                                  ),
                                ],
                              ),
                            )
                          else if (comments.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: SmartStayColors.surfaceOf(context),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: SmartStayColors.borderOf(context),
                                ),
                              ),
                              child: Text(
                                'Chưa có tin nhắn trao đổi nào. Hãy nhắn tin để trao đổi trực tiếp với Kỹ thuật viên & Ban Quản lý.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                            )
                          else
                            ...comments.map((c) {
                              final isMe = c.isFromResident;
                              return Align(
                                alignment: isMe
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.of(context).size.width *
                                        0.78,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? const Color(0xFF2563EB)
                                        : Colors.white,
                                    borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(14),
                                      topRight: const Radius.circular(14),
                                      bottomLeft: Radius.circular(
                                        isMe ? 14 : 2,
                                      ),
                                      bottomRight: Radius.circular(
                                        isMe ? 2 : 14,
                                      ),
                                    ),
                                    border: isMe
                                        ? null
                                        : Border.all(
                                            color: SmartStayColors.borderOf(context),
                                          ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.authorName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: isMe
                                              ? Colors.white70
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        c.content,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: isMe
                                              ? Colors.white
                                              : const Color(0xFF1E293B),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Align(
                                        alignment: Alignment.bottomRight,
                                        child: Text(
                                          AppFormatters.dateTime(c.createdAt),
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: isMe
                                                ? Colors.white60
                                                : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // Bottom comment input
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      enabled: !_isSendingComment,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendComment(),
                      decoration: InputDecoration(
                        hintText: 'Nhập tin nhắn trao đổi...',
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
                      color: const Color(0xFF2563EB),
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Gửi tin nhắn trao đổi',
                        icon: _isSendingComment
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
                        onPressed: _isSendingComment ? null : _sendComment,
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

  Widget _buildStep({
    required int step,
    required String label,
    required bool isPassed,
    required bool isActive,
  }) {
    final color = isActive
        ? const Color(0xFF2563EB)
        : (isPassed ? const Color(0xFF16A34A) : const Color(0xFFCBD5E1));

    return Expanded(
      child: Column(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: color,
            child: isPassed && !isActive
                ? const Icon(Icons.check, size: 14, color: Colors.white)
                : Text(
                    '$step',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              color: isActive
                  ? const Color(0xFF2563EB)
                  : const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLine({required bool isPassed}) {
    return Container(
      width: 24,
      height: 2,
      color: isPassed ? const Color(0xFF16A34A) : const Color(0xFFE2E8F0),
    );
  }
}
