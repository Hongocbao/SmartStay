import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../providers/admin_provider.dart';
import '../providers/ai_chat_provider.dart';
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
        toolColor: Color(0xFF7C3AED),
        details: [
          'Phạm vi: Toàn tòa nhà (Khẩn cấp)',
          'Tiêu đề: Nhắc lịch thanh toán hóa đơn dịch vụ tháng này',
          'Kênh đồng bộ: Supabase & Bảng tin Cư dân Realtime',
        ],
        statusSummary: 'Đã phát thông báo nhắc đóng tiền lên Bảng tin cư dân!',
        liveReplySummary:
            '📢 AI Copilot đã tự động phát thông báo nhắc đóng phí toàn tòa nhà lên Bảng tin Cư dân & đồng bộ Supabase Realtime thành công!',
        snackbarMessage:
            'AI Copilot đã phát thông báo nhắc đóng phí lên Bảng tin!',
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
        toolColor: const Color(0xFF2563EB),
        details: [
          'Phòng đang thuê: ${summary.occupiedRooms}/${summary.totalRooms} phòng (${summary.occupancyRate.toStringAsFixed(1)}%)',
          'Doanh thu tiền phòng dự kiến: $revenue',
          'Hóa đơn chưa hoàn tất: ${summary.uncollectedInvoices} hóa đơn ($uncollected)',
        ],
        statusSummary: 'Đã truy xuất số liệu Tài chính Realtime từ AdminProvider!',
        liveReplySummary: '📊 Báo cáo Tài chính Realtime ($userName):\n'
            '• Phòng đang ở: ${summary.occupiedRooms}/${summary.totalRooms} phòng (Tỷ lệ lấp đầy ${summary.occupancyRate.toStringAsFixed(1)}%).\n'
            '• Doanh thu tiền phòng dự kiến: $revenue.\n'
            '• Hóa đơn chờ thanh toán / chờ đối soát: ${summary.uncollectedInvoices} hóa đơn ($uncollected).\n'
            '💡 Bạn có thể mở mục "Tài Chính & Điện Nước" để đối soát biên lai hoặc gõ "Phát thông báo nhắc đóng phí" để AI gửi nhắc nhở tự động.',
      );
    }

    if (q.contains('phòng trống') ||
        q.contains('lấp đầy') ||
        q.contains('sơ đồ') ||
        q.contains('ma trận') ||
        q.contains('hợp đồng')) {
      final summary = adminProv.summary;
      final emptyRoomCodes = adminProv.rooms
          .where((r) => r.status == 'Trống')
          .map((r) => r.roomCode)
          .take(8)
          .join(', ');
      final emptyListText =
          emptyRoomCodes.isEmpty ? 'Không còn phòng trống' : emptyRoomCodes;
      return AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: inspect_room_matrix()',
        toolColor: const Color(0xFF0284C7),
        details: [
          'Tổng phòng: ${summary.totalRooms} | Đang ở: ${summary.occupiedRooms}',
          'Phòng trống (${summary.emptyRooms}): $emptyListText',
          'Bảo trì: ${summary.maintenanceRooms} | Đã đặt: ${summary.reservedRooms}',
        ],
        statusSummary: 'Đã thống kê Ma trận Phòng trực quan!',
        liveReplySummary: '🏢 Báo cáo Ma trận Phòng SmartStay ($userName):\n'
            '• Đang ở: ${summary.occupiedRooms}/${summary.totalRooms} phòng (${summary.occupancyRate.toStringAsFixed(1)}%).\n'
            '• Phòng trống (${summary.emptyRooms}): $emptyListText.\n'
            '• Phòng đang bảo trì: ${summary.maintenanceRooms} • Đã đặt cọc: ${summary.reservedRooms}.\n'
            '💡 Mở "Ma Trận Phòng Trực Quan" để bấm lọc theo trạng thái và check-in nhanh.',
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
      final urgentPreview = allTickets
          .where((t) => t.status != 'Hoàn thành')
          .take(3)
          .map((t) => '${t.ticketCode} (${t.roomCode}): ${t.title}')
          .join('\n• ');
      return AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: inspect_kanban_queue()',
        toolColor: const Color(0xFFD97706),
        details: [
          'Chờ xử lý: $waiting phiếu',
          'Đang sửa chữa: $inProgress phiếu',
          'Đã hoàn thành: $done phiếu',
        ],
        statusSummary: 'Đã quét hàng đợi Kanban Kỹ thuật!',
        liveReplySummary: '🛠️ Tình trạng Bảo trì & Sự cố Kanban ($userName):\n'
            '• Chờ xử lý: $waiting phiếu | Đang sửa: $inProgress phiếu | Hoàn thành: $done phiếu.\n'
            '${urgentPreview.isNotEmpty ? "• Các phiếu đang mở:\n• $urgentPreview\n" : ""}'
            '💡 Bạn có thể kéo thả thẻ trực tiếp trên Bảng Kanban để điều phối KTV.',
      );
    }

    if (q.contains('mở khóa') || q.contains('cửa') || q.contains('iot')) {
      await adminProv.remoteUnlockRoom('P.305');
      return AiToolExecutionResult(
        toolBadge: 'Kích hoạt Tool: admin_iot_lock_control()',
        toolColor: const Color(0xFF16A34A),
        details: [
          'Người thực hiện: $userName (Admin/Quản lý)',
          'Cửa phòng mục tiêu: P.305 (SmartLock MQTT TLS)',
          'Hành động: UNLOCK_TEMPORARY (5s) + Ghi log kiểm toán',
        ],
        statusSummary: 'Đã gửi xung mở khóa IoT & lưu nhật ký truy cập!',
        liveReplySummary:
            '🔐 Đã thực thi lệnh mở khóa thông minh IoT từ xa cho cửa phòng P.305 (5 giây) dưới quyền $userName và ghi nhận vào nhật ký truy cập.',
        snackbarMessage: 'Đã gửi lệnh mở khóa IoT từ xa cho phòng P.305!',
      );
    }

    return null;
  }

  // Chế độ Cư dân (Resident Agentic Concierge)
  // Tài khoản CHUA_CO_PHONG không được chạy các công cụ gắn phòng/hóa đơn/khóa cửa mẫu
  if (!hasRoom) {
    return null;
  }

  if (q.contains('rỉ nước') ||
      q.contains('vòi sen') ||
      q.contains('sửa') ||
      q.contains('hỏng') ||
      q.contains('máy lạnh')) {
    await ticketProv.createTicket(
      roomCode: roomCode,
      authorName: userName,
      title: query.length > 55 ? '${query.substring(0, 55)}...' : query,
      description:
          'Tự động khởi tạo bởi Agentic AI Concierge từ yêu cầu chat: "$query"',
      categoryName: q.contains('nước') || q.contains('vòi')
          ? 'Hệ thống nước'
          : 'Điện - Điện lạnh',
      priority: 'Khẩn cấp',
    );
    return AiToolExecutionResult(
      toolBadge: 'Kích hoạt Tool: create_kanban_ticket()',
      toolColor: const Color(0xFFDC2626),
      details: [
        'Phòng: $roomCode ($userName)',
        'Vấn đề: $query',
        'Mức độ: Khẩn cấp (Xử lý trong 2h)',
        'Kỹ thuật phụ trách: Nguyễn Văn Bình',
      ],
      statusSummary: 'Phiếu sự cố mới đã được đẩy lên Bảng Kanban!',
      snackbarMessage:
          'AI Agent đã tự động tạo thành công 1 Ticket sự cố mới trên bảng Kanban!',
    );
  }

  if (q.contains('tiền điện') || q.contains('hóa đơn') || q.contains('cao')) {
    return AiToolExecutionResult(
      toolBadge: 'Kích hoạt Tool: query_invoice_breakdown()',
      toolColor: const Color(0xFF2563EB),
      details: [
        'Phòng: $roomCode',
        'Tháng 10: 120 kWh (254.000 đ)',
        'Tháng 09: 90 kWh (162.000 đ)',
        'Chênh lệch: +30 kWh (+92.000 đ)',
      ],
      statusSummary: 'Đã phân tích biểu đồ lũy tiến Bậc 3',
    );
  }

  if (q.contains('vietqr') || q.contains('thanh toán')) {
    return AiToolExecutionResult(
      toolBadge: 'Kích hoạt Tool: generate_vietqr_link()',
      toolColor: const Color(0xFFD97706),
      details: [
        'Phòng lưu trú: $roomCode',
        'Mở mục "Hóa Đơn & Mã VietQR" để xem mã QR động khớp chính xác công nợ phòng bạn.',
      ],
      statusSummary: 'Đã kiểm tra thông tin thanh toán VietQR của phòng $roomCode.',
    );
  }

  if (q.contains('mở khóa') || q.contains('cửa')) {
    return AiToolExecutionResult(
      toolBadge: 'Kích hoạt Tool: remote_iot_lock_control()',
      toolColor: const Color(0xFF8B5CF6),
      details: [
        'Thiết bị: SmartLock-$roomCode (MQTT TLS)',
        'Lệnh: UNLOCK_TEMPORARY (5s)',
        'Người yêu cầu: $userName',
      ],
      statusSummary: 'Đã gửi xung mở khóa từ xa cho phòng $roomCode thành công!',
    );
  }

  return null;
}

class AiFloatingBubble extends StatefulWidget {
  final VoidCallback? onOpenFullScreen;
  final double scrollProgress;
  final bool showBackToTop;
  final VoidCallback? onBackToTop;

  const AiFloatingBubble({
    super.key,
    this.onOpenFullScreen,
    this.scrollProgress = 0.0,
    this.showBackToTop = false,
    this.onBackToTop,
  });

  @override
  State<AiFloatingBubble> createState() => _AiFloatingBubbleState();
}

class _AiFloatingBubbleState extends State<AiFloatingBubble>
    with SingleTickerProviderStateMixin {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final AnimationController _revealController;

  bool _isOpen = false;
  String _lastSyncedSessionKey = '';

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      reverseDuration: const Duration(milliseconds: 200),
    );
  }

  @override
  void dispose() {
    _revealController.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleOpen(String roleMode) {
    final next = !_isOpen;
    if (next) {
      final auth = context.read<AuthProvider>();
      final aiProv = context.read<AiChatProvider>();
      aiProv.syncRoleGreeting(
        isAdmin: roleMode != 'resident',
        roleMode: roleMode,
        userName: auth.user?.fullName,
        roomCode: auth.user?.effectiveRoomCode,
      );
      setState(() => _isOpen = true);
      _revealController.forward(from: 0);
      _scrollToBottom();
    } else {
      setState(() => _isOpen = false);
      _revealController.reverse();
    }
  }

  Widget _staggerSection(int index, Widget child) {
    final start = (0.14 + index * 0.11).clamp(0.0, 0.7);
    final end = (start + 0.36).clamp(0.25, 1.0);
    final anim = CurvedAnimation(
      parent: _revealController,
      curve: Interval(start, end, curve: Curves.easeOutBack),
      reverseCurve: Curves.easeIn,
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (_, c) {
        final t = anim.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - anim.value)),
            child: c,
          ),
        );
      },
      child: child,
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendBubbleMessage(
    String roleMode, [
    String? overrideText,
  ]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) return;

    if (overrideText == null) {
      _inputController.clear();
    }

    final auth = context.read<AuthProvider>();
    final aiProv = context.read<AiChatProvider>();
    final isAdminLike = roleMode != 'resident';

    // Gửi trực tiếp tới Backend AI Copilot (mọi thao tác ghi đều trả về thẻ PendingAction xác nhận)
    await aiProv.sendMessage(
      text,
      currentUser: auth.user,
      forceAdminMode: isAdminLike,
      roleMode: roleMode,
    );
    _scrollToBottom();
  }

  Widget _buildClosedFabContent(String roleMode) {
    return Tooltip(
      message: 'Trợ lý SmartStay',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('ai_morph_fab_trigger'),
          onTap: () => _toggleOpen(roleMode),
          customBorder: const CircleBorder(),
          child: const SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                color: Colors.white,
                size: 25,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBackToTopButton(BuildContext context) {
    final visible = !_isOpen && widget.showBackToTop && widget.onBackToTop != null;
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
          duration: const Duration(milliseconds: 360),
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
                onTap: widget.onBackToTop,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: CustomPaint(
                    painter: _ScrollRingPainter(
                      progress: widget.scrollProgress.clamp(0.0, 1.0),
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
    final auth = context.watch<AuthProvider>();
    final aiProv = context.watch<AiChatProvider>();
    final effectiveRoleMode = auth.effectiveAiRoleMode;
    final isAdminLike = effectiveRoleMode != 'resident';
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
    final roleLockBadgeText = switch (effectiveRoleMode) {
      'admin' => 'AI Quản trị Hệ thống • Admin',
      'manager' => 'AI Điều hành • Ban Quản lý',
      'technician' => 'AI Bảo trì • Kỹ thuật viên',
      _ =>
        'AI Hỗ trợ Cư dân • ${auth.user?.effectiveRoomCode ?? 'Phòng của bạn'}',
    };
    final size = MediaQuery.of(context).size;
    final popupWidth = math.min(388.0, math.max(260.0, size.width - 24));
    final popupHeight = math.min(520.0, math.max(300.0, size.height - 130));
    final quickPrompts = aiProv.quickChips;
    final headerTitleText = switch (effectiveRoleMode) {
      'admin' => 'AI Copilot Admin Hệ Thống',
      'manager' => 'AI Điều Hành Ban Quản Lý',
      'technician' => 'AI Copilot Kỹ Thuật Viên',
      _ => 'SmartStay AI Cư Dân',
    };
    final headerSubText = switch (effectiveRoleMode) {
      'admin' => 'Doanh thu, công nợ, VietQR & toàn bộ Kanban',
      'manager' => 'Công nợ, VietQR, điều phối KTV & thông báo',
      'technician' => 'Phiếu sự cố được giao & cập nhật tiến độ',
      _ => 'Hóa đơn phòng bạn, hợp đồng & báo sự cố',
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildBackToTopButton(context),
        const SizedBox(height: 10),
        AnimatedContainer(
          duration: const Duration(milliseconds: 460),
          curve: _isOpen ? Curves.easeOutBack : Curves.easeInOutCubic,
          width: _isOpen ? popupWidth : 56,
          height: _isOpen ? popupHeight : 56,
          decoration: BoxDecoration(
            color: _isOpen
                ? SmartStayColors.surfaceOf(context)
                : const Color(0xFF4F46E5),
            borderRadius: BorderRadius.circular(_isOpen ? 18 : 28),
            border: _isOpen
                ? Border.all(color: SmartStayColors.borderOf(context))
                : null,
            boxShadow: [
              BoxShadow(
                color: (_isOpen
                        ? Colors.black
                        : const Color(0xFF4F46E5))
                    .withValues(alpha: _isOpen ? 0.22 : 0.42),
                blurRadius: _isOpen ? 28 : 16,
                offset: Offset(0, _isOpen ? 12 : 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: _isOpen
              ? Column(
                  children: [
                    // Flat Header (explicit deep indigo, never flips white in Dark Mode)
                    _staggerSection(
                      0,
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        color: const Color(0xFF1E1B4B),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.2),
                                  ),
                                  child: const Icon(
                              Icons.auto_awesome_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  headerTitleText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  headerSubText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.onOpenFullScreen != null)
                            IconButton(
                              onPressed: () {
                                setState(() => _isOpen = false);
                                widget.onOpenFullScreen?.call();
                              },
                              tooltip: 'Mở toàn màn hình',
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              padding: EdgeInsets.zero,
                              icon: const Icon(
                                Icons.open_in_full_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                            ),
                          IconButton(
                            onPressed: () {
                              aiProv.clearChat(
                                isAdmin: isAdminLike,
                                roleMode: effectiveRoleMode,
                                userName: auth.user?.fullName,
                                roomCode: auth.user?.effectiveRoomCode,
                              );
                            },
                            tooltip: 'Làm mới hội thoại',
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          IconButton(
                            onPressed: () => _toggleOpen(effectiveRoleMode),
                            tooltip: 'Thu gọn',
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 19,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.verified_user_rounded,
                              color: Colors.white,
                              size: 13,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                roleLockBadgeText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ),

                // Messages list
                Expanded(
                  child: Container(
                    color: SmartStayColors.surfaceSubtleOf(context),
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(12),
                      itemCount:
                          aiProv.messages.length + (aiProv.isTyping ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == aiProv.messages.length &&
                            aiProv.isTyping) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                '⏳ AI đang phân tích dữ liệu...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.mutedInkOf(context),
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
                            margin: const EdgeInsets.only(bottom: 8),
                            constraints:
                                BoxConstraints(maxWidth: popupWidth * 0.84),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isMe
                                  ? const Color(0xFF4F46E5)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(13),
                              border: isMe
                                  ? null
                                  : Border.all(
                                      color: SmartStayColors.borderOf(context),
                                    ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  msg.content,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    color: isMe
                                        ? Colors.white
                                        : const Color(0xFF1E293B),
                                  ),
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
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                // Quick prompts (touch target >= 44dp, spacing >= 8px)
                Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: SmartStayColors.surfaceOf(context),
                    border: Border(top: BorderSide(color: SmartStayColors.borderOf(context))),
                  ),
                  child: ListView.separated(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    scrollDirection: Axis.horizontal,
                    itemCount: quickPrompts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final prompt = quickPrompts[idx];
                      return OutlinedButton(
                        onPressed: () =>
                            _sendBubbleMessage(effectiveRoleMode, prompt),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 0,
                          ),
                          side: BorderSide(color: SmartStayColors.borderOf(context)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        child: Text(
                          prompt,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SmartStayColors.secondaryInkOf(context),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Input bar
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                  color: SmartStayColors.surfaceOf(context),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          onSubmitted: (_) =>
                              _sendBubbleMessage(effectiveRoleMode),
                          style: const TextStyle(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: isAdminLike
                                ? 'Hỏi AI về doanh thu, Kanban, IoT...'
                                : 'Hỏi AI về hóa đơn, sự cố, nội quy...',
                            isDense: true,
                            filled: true,
                            fillColor: SmartStayColors.inputFillOf(context),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: SmartStayColors.borderOf(context)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        height: 40,
                        child: ElevatedButton(
                          onPressed: () =>
                              _sendBubbleMessage(effectiveRoleMode),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Icon(Icons.send_rounded, size: 17),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
              : _buildClosedFabContent(effectiveRoleMode),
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
