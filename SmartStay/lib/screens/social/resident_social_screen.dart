import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/social_chat_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_chat_provider.dart';
import '../../theme/smartstay_theme.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/smartstay_delete_dialog.dart';
import '../../widgets/smartstay_ui.dart';
import 'chat_conversation_pane.dart';
import 'chat_room_screen.dart';

class ResidentSocialScreen extends StatefulWidget {
  const ResidentSocialScreen({super.key});

  @override
  State<ResidentSocialScreen> createState() => _ResidentSocialScreenState();
}

class _ResidentSocialScreenState extends State<ResidentSocialScreen>
    with SingleTickerProviderStateMixin {
  static const double _desktopBreakpoint = 840;
  static const double _leftPaneWidth = 328;

  late final TabController _tabController;
  final _quickFilterCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  Timer? _syncTimer;

  int? _selectedRoomId;
  bool _autoStartVideo = false;
  int _paneNonce = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final prov = context.read<SocialChatProvider>();
      prov.clearSearch();
      if (auth.isAdmin || auth.hasAssignedRoom) {
        prov.refreshAll(silent: false);
        _syncTimer = Timer.periodic(const Duration(seconds: 12), (_) {
          if (!mounted) return;
          final currentAuth = context.read<AuthProvider>();
          if (currentAuth.isAdmin || currentAuth.hasAssignedRoom) {
            context.read<SocialChatProvider>().refreshAll(silent: true);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _tabController.dispose();
    _quickFilterCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor:
              isError ? SmartStayColors.danger : SmartStayColors.success,
        ),
      );
  }

  void _openRoom(
    ChatRoomModel room, {
    required bool isDesktop,
    bool autoStartVideoCall = false,
  }) {
    if (isDesktop) {
      setState(() {
        _selectedRoomId = room.roomId;
        _autoStartVideo = autoStartVideoCall;
        _paneNonce++;
      });
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen(
          room: room,
          autoStartVideoCall: autoStartVideoCall,
        ),
      ),
    );
  }

  Future<void> _openDirectChat(
    int targetUserId, {
    required bool isDesktop,
    bool autoStartVideoCall = false,
  }) async {
    final res = await context.read<SocialChatProvider>().openDirectRoom(
      targetUserId,
    );
    if (!mounted) return;
    if (res.room == null) {
      _showSnack(res.error ?? 'Không thể mở phòng chat.', isError: true);
      return;
    }
    _openRoom(
      res.room!,
      isDesktop: isDesktop,
      autoStartVideoCall: autoStartVideoCall,
    );
  }

  Future<void> _handleAcceptRequest(
    SocialChatProvider prov,
    int friendshipId, {
    bool refreshSearch = false,
  }) async {
    final r = await prov.acceptFriendRequest(friendshipId);
    if (!mounted) return;
    _showSnack(r.message, isError: !r.ok);
    if (r.ok) {
      if (refreshSearch && _searchCtrl.text.trim().isNotEmpty) {
        unawaited(prov.searchResidents(_searchCtrl.text));
      }
      _tabController.animateTo(1);
    }
  }

  Future<void> _showCreateGroupDialog({required bool isDesktop}) async {
    final prov = context.read<SocialChatProvider>();
    final candidates = prov.friends;
    if (candidates.isEmpty) {
      _showSnack(
        'Hãy kết bạn với ít nhất 1 cư dân trước khi lập nhóm chat.',
        isError: true,
      );
      return;
    }
    final nameCtrl = TextEditingController();
    final selectedIds = <int>{};
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Tạo nhóm chat cư dân'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên nhóm chat *',
                      hintText: 'VD: Hội cư dân Tầng 3, Nhóm Cầu lông...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Chọn thành viên từ danh sách bạn bè:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...candidates.map(
                    (f) => CheckboxListTile(
                      dense: true,
                      value: selectedIds.contains(f.userId),
                      title: Text(f.fullName),
                      subtitle: Text(
                        f.roomCode.isNotEmpty ? 'Phòng ${f.roomCode}' : f.phone,
                      ),
                      onChanged: (checked) {
                        setDlgState(() {
                          if (checked == true) {
                            selectedIds.add(f.userId);
                          } else {
                            selectedIds.remove(f.userId);
                          }
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || selectedIds.isEmpty) {
                  _showSnack(
                    'Nhập tên nhóm và chọn ít nhất 1 thành viên.',
                    isError: true,
                  );
                  return;
                }
                final res = await prov.createGroupRoom(
                  name: nameCtrl.text,
                  memberIds: selectedIds.toList(),
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (res.room != null && mounted) {
                  _openRoom(res.room!, isDesktop: isDesktop);
                } else {
                  _showSnack(
                    res.error ?? 'Không thể tạo nhóm chat.',
                    isError: true,
                  );
                }
              },
              child: const Text('Tạo nhóm'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required int count,
    bool highlightCount = false,
  }) {
    final badgeBg = highlightCount && count > 0
        ? SmartStayColors.danger
        : SmartStayColors.surfaceSubtleOf(context);
    final badgeFg = highlightCount && count > 0
        ? Colors.white
        : SmartStayColors.secondaryInkOf(context);

    return Row(
      children: [
        Icon(icon, size: 17, color: SmartStayColors.accentOf(context)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: SmartStayColors.inkOf(context),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: badgeFg,
              fontFeatures: SmartStayTypography.tabularFeatures,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAdmin && !auth.hasAssignedRoom) {
      return Scaffold(
        backgroundColor: SmartStayColors.canvasOf(context),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: SmartStayEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Tính năng dành cho cư dân chính thức',
              subtitle:
                  'Chức năng Bạn Bè & Nhắn Tin chỉ mở sau khi yêu cầu thuê phòng của bạn được Ban Quản Lý duyệt và gán phòng lưu trú.',
            ),
          ),
        ),
      );
    }

    final prov = context.watch<SocialChatProvider>();

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= _desktopBreakpoint;

          ChatRoomModel? activeRoom;
          if (isDesktop && prov.rooms.isNotEmpty) {
            if (_selectedRoomId != null) {
              activeRoom = prov.rooms
                  .where((r) => r.roomId == _selectedRoomId)
                  .firstOrNull;
            }
            activeRoom ??= prov.rooms.first;
          }

          if (!isDesktop) {
            return _buildLeftPanel(
              prov,
              isDesktop: false,
              activeRoomId: null,
            );
          }

          return Row(
            children: [
              SizedBox(
                width: _leftPaneWidth,
                child: _buildLeftPanel(
                  prov,
                  isDesktop: true,
                  activeRoomId: activeRoom?.roomId,
                ),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: SmartStayColors.borderOf(context),
              ),
              Expanded(
                child: activeRoom != null
                    ? ChatConversationPane(
                        key: ValueKey(
                          'desktop-chat-${activeRoom.roomId}-$_paneNonce',
                        ),
                        room: activeRoom,
                        autoStartVideoCall: _autoStartVideo,
                        onLeftRoom: () {
                          setState(() {
                            _selectedRoomId = null;
                            _autoStartVideo = false;
                          });
                        },
                      )
                    : _buildDesktopEmptyPane(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDesktopEmptyPane() {
    return Container(
      color: SmartStayColors.canvasOf(context),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: SmartStayColors.accentSoftOf(context),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: 30,
                color: SmartStayColors.accentOf(context),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Chọn một cuộc trò chuyện',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: SmartStayColors.inkOf(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Chọn hội thoại bên trái để nhắn tin hoặc chuyển sang tab Tìm & Lời mời để kết nối với cư dân cùng tòa nhà.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: SmartStayColors.mutedInkOf(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeftPanel(
    SocialChatProvider prov, {
    required bool isDesktop,
    required int? activeRoomId,
  }) {
    final incomingCount = prov.incomingRequests.length;
    final showQuickFilter = _tabController.index == 0 || _tabController.index == 1;

    return Container(
      color: SmartStayColors.surfaceOf(context),
      child: Column(
        children: [
          if (prov.activePenalties.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              color: SmartStayColors.dangerSoftOf(context),
              child: Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: SmartStayColors.dangerOf(context),
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      prov.activePenalties.first.formattedMessage,
                      style: TextStyle(
                        fontSize: 12,
                        color: SmartStayColors.dangerOf(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Bạn bè & Nhắn tin',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: SmartStayColors.inkOf(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tạo nhóm chat',
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  style: IconButton.styleFrom(
                    backgroundColor: SmartStayColors.surfaceSubtleOf(context),
                  ),
                  onPressed: () => _showCreateGroupDialog(isDesktop: isDesktop),
                  icon: Icon(
                    Icons.group_add_outlined,
                    size: 20,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
              ],
            ),
          ),
          if (showQuickFilter)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
              child: TextField(
                controller: _quickFilterCtrl,
                onChanged: (_) => setState(() {}),
                style: TextStyle(
                  fontSize: 13.5,
                  color: SmartStayColors.inkOf(context),
                ),
                decoration: InputDecoration(
                  hintText: _tabController.index == 0
                      ? 'Tìm kiếm cuộc trò chuyện...'
                      : 'Lọc danh sách bạn bè...',
                  isDense: true,
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: SmartStayColors.mutedInkOf(context),
                  ),
                  suffixIcon: _quickFilterCtrl.text.trim().isNotEmpty
                      ? IconButton(
                          tooltip: 'Xóa bộ lọc',
                          onPressed: () {
                            _quickFilterCtrl.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 17),
                        )
                      : null,
                  filled: true,
                  fillColor: SmartStayColors.inputFillOf(context),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(
                      color: SmartStayColors.accentOf(context),
                    ),
                  ),
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: SmartStayColors.borderOf(context)),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: false,
              labelColor: SmartStayColors.accentOf(context),
              unselectedLabelColor: SmartStayColors.mutedInkOf(context),
              indicatorColor: SmartStayColors.accentOf(context),
              indicatorWeight: 2.2,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              labelStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
              tabs: [
                Tab(
                  child: Text(
                    'Tin nhắn (${prov.rooms.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Tab(
                  child: Text(
                    'Bạn bè (${prov.friends.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          incomingCount > 0
                              ? 'Lời mời ($incomingCount)'
                              : 'Lời mời',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (incomingCount > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: SmartStayColors.danger,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Tab(
                  key: const Key('social_call_history_tab'),
                  child: Text(
                    'Cuộc gọi (${prov.callHistory.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildRoomsTab(
                  prov,
                  isDesktop: isDesktop,
                  activeRoomId: activeRoomId,
                ),
                _buildFriendsTab(prov, isDesktop: isDesktop),
                _buildDiscoverAndRequestsTab(prov, isDesktop: isDesktop),
                _buildCallHistoryTab(prov),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallHistoryTab(SocialChatProvider prov) {
    final myUserId = context.read<AuthProvider>().user?.userId;
    final items = prov.callHistory.where((item) {
      if (myUserId == null) return true;
      final initiatorId = (item['initiatorUserId'] as num?)?.toInt();
      final receiverId = (item['receiverUserId'] as num?)?.toInt();
      final targetId = (item['targetUserId'] as num?)?.toInt();
      // Phòng thủ cô lập theo người tham gia (song song với backend)
      if (initiatorId == null && receiverId == null && targetId == null) {
        return true;
      }
      return initiatorId == myUserId ||
          receiverId == myUserId ||
          targetId == myUserId;
    }).toList();

    if (prov.isLoadingCalls && items.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }

    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => prov.loadSocialCallHistory(silent: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: const [
            SizedBox(height: 36),
            SmartStayEmptyState(
              icon: Icons.call_outlined,
              title: 'Chưa có lịch sử cuộc gọi',
              subtitle:
                  'Các cuộc gọi thoại & video riêng của bạn trong mục Bạn bè & Nhắn tin sẽ hiển thị tại đây.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => prov.loadSocialCallHistory(silent: false),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, idx) {
          final row = items[idx];
          final callMode = (row['callMode'] ?? 'audio').toString().toLowerCase();
          final isVideo = callMode == 'video';
          final status = (row['status'] ?? '').toString();
          final initiatorId = (row['initiatorUserId'] as num?)?.toInt();
          final isOutgoing = myUserId != null && initiatorId == myUserId;
          final initiatorName = (row['initiatorName'] ?? 'Cư dân').toString();
          final receiverName =
              (row['receiverName'] ?? row['targetName'] ?? 'Bạn bè').toString();
          final peerName = isOutgoing ? receiverName : initiatorName;
          final durationSec = (row['durationSeconds'] as num?)?.toInt() ?? 0;
          final startedAt = DateTime.tryParse(
            (row['initiatedAtUtc'] ?? row['createdAtUtc'] ?? '').toString(),
          )?.toLocal();
          final timeLabel = startedAt != null
              ? '${startedAt.hour.toString().padLeft(2, '0')}:${startedAt.minute.toString().padLeft(2, '0')} · ${startedAt.day.toString().padLeft(2, '0')}/${startedAt.month.toString().padLeft(2, '0')}'
              : '';
          final statusNorm = status.toLowerCase();
          final isMissed = statusNorm == 'missed' ||
              statusNorm == 'rejected' ||
              statusNorm == 'timeout';
          final statusLabel = switch (statusNorm) {
            'ended' || 'completed' || 'connected' =>
              durationSec > 0 ? '${durationSec}s' : 'Đã kết nối',
            'rejected' => 'Đã từ chối',
            'missed' || 'timeout' => 'Cuộc gọi nhỡ',
            'ringing' => 'Đang đổ chuông',
            _ => status.isEmpty ? 'Đã kết thúc' : status,
          };

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceSubtleOf(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isMissed
                        ? SmartStayColors.dangerSoftOf(context)
                        : SmartStayColors.accentSoftOf(context),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isVideo ? Icons.videocam_outlined : Icons.call_outlined,
                    size: 19,
                    color: isMissed
                        ? SmartStayColors.dangerOf(context)
                        : SmartStayColors.accentOf(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${isOutgoing ? "Gọi đi" : "Gọi đến"} · $statusLabel${timeLabel.isNotEmpty ? " · $timeLabel" : ""}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isMissed
                              ? SmartStayColors.dangerOf(context)
                              : SmartStayColors.mutedInkOf(context),
                          fontFeatures: SmartStayTypography.tabularFeatures,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRoomsTab(
    SocialChatProvider prov, {
    required bool isDesktop,
    required int? activeRoomId,
  }) {
    final filter = _quickFilterCtrl.text.trim().toLowerCase();
    final filtered = filter.isEmpty
        ? List<ChatRoomModel>.from(prov.rooms)
        : prov.rooms
              .where(
                (r) =>
                    r.name.toLowerCase().contains(filter) ||
                    (r.lastMessageText?.toLowerCase().contains(filter) ?? false),
              )
              .toList();
    // Đẩy các hội thoại được ghim (giống Zalo) lên đầu danh sách nhưng vẫn giữ thứ tự mới nhất trong từng nhóm
    final rooms = [
      ...filtered.where((r) => prov.isRoomPinned(r.roomId)),
      ...filtered.where((r) => !prov.isRoomPinned(r.roomId)),
    ];

    if (rooms.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => prov.refreshAll(silent: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 36),
            SmartStayEmptyState(
              icon: Icons.forum_outlined,
              title: filter.isEmpty
                  ? 'Chưa có cuộc trò chuyện nào'
                  : 'Không tìm thấy hội thoại phù hợp',
              subtitle: filter.isEmpty
                  ? 'Sang tab "Tìm & Lời mời" để kết bạn với cư dân cùng tòa nhà rồi nhắn tin 1-1 hoặc tạo nhóm.'
                  : 'Thử nhập từ khóa khác để tìm kiếm hội thoại.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        itemCount: rooms.length,
        itemBuilder: (_, idx) {
          final room = rooms[idx];
          final selected = isDesktop && activeRoomId == room.roomId;
          final isPinned = prov.isRoomPinned(room.roomId);
          final isMuted = prov.isRoomMuted(room.roomId);
          final hasUnread = room.unreadCount > 0;
          final preview = room.lastMessageText?.isNotEmpty == true
              ? room.lastMessageText!
              : (room.isGroup
                    ? '${room.memberCount} thành viên'
                    : 'Bắt đầu trò chuyện...');

          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: selected
                  ? SmartStayColors.accentSoftOf(context)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: Key('room-tile-${room.roomId}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openRoom(room, isDesktop: isDesktop),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      SocialAvatar(
                        name: room.name,
                        avatarUrl: room.avatarUrl,
                        radius: 23,
                        isGroup: room.isGroup,
                        isOnline: room.isOnline,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    room.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: hasUnread
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: SmartStayColors.inkOf(context),
                                    ),
                                  ),
                                ),
                                  if (isPinned) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.push_pin_rounded,
                                      key: Key('room-pin-${room.roomId}'),
                                      size: 13,
                                      color: SmartStayColors.accentOf(context),
                                    ),
                                  ],
                                  if (isMuted) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.notifications_off_outlined,
                                      key: Key('room-mute-${room.roomId}'),
                                      size: 13,
                                      color: SmartStayColors.mutedInkOf(context),
                                    ),
                                  ],
                                  if (room.lastMessageAt != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    socialShortTime(room.lastMessageAt!),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: hasUnread
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: hasUnread
                                          ? SmartStayColors.accentOf(context)
                                          : SmartStayColors.mutedInkOf(context),
                                      fontFeatures:
                                          SmartStayTypography.tabularFeatures,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: hasUnread
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: hasUnread
                                          ? SmartStayColors.inkOf(context)
                                          : SmartStayColors.mutedInkOf(context),
                                    ),
                                  ),
                                ),
                                if (hasUnread) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    key: Key('unread-badge-${room.roomId}'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: SmartStayColors.accent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      room.unreadCount > 99
                                          ? '99+'
                                          : '${room.unreadCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: SmartStayTypography
                                            .tabularFeatures,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFriendsTab(
    SocialChatProvider prov, {
    required bool isDesktop,
  }) {
    final filter = _quickFilterCtrl.text.trim().toLowerCase();
    final friends = filter.isEmpty
        ? prov.friends
        : prov.friends
              .where(
                (f) =>
                    f.fullName.toLowerCase().contains(filter) ||
                    f.roomCode.toLowerCase().contains(filter) ||
                    f.phone.toLowerCase().contains(filter),
              )
              .toList();

    if (friends.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => prov.refreshAll(silent: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 36),
            SmartStayEmptyState(
              icon: Icons.people_outline_rounded,
              title: filter.isEmpty
                  ? 'Bạn chưa có bạn bè nào'
                  : 'Không tìm thấy bạn bè phù hợp',
              subtitle: filter.isEmpty
                  ? 'Hãy sang tab "Tìm & Lời mời" để gửi lời mời hoặc chấp nhận lời mời kết bạn.'
                  : 'Thử nhập tên, số phòng hoặc số điện thoại khác.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        itemCount: friends.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (_, idx) {
          final f = friends[idx];
          final subtitleParts = [
            if (f.roomCode.isNotEmpty) 'Phòng ${f.roomCode}',
            if (f.isOnline) 'Đang hoạt động' else if (f.phone.isNotEmpty) f.phone,
          ];

          return Container(
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              onTap: () => _openDirectChat(f.userId, isDesktop: isDesktop),
              leading: SocialAvatar(
                name: f.fullName,
                avatarUrl: f.avatarUrl,
                radius: 20,
                isOnline: f.isOnline,
              ),
              title: Text(
                f.fullName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: SmartStayColors.inkOf(context),
                ),
              ),
              subtitle: Text(
                subtitleParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: f.isOnline
                      ? SmartStayColors.successOf(context)
                      : SmartStayColors.mutedInkOf(context),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Nhắn tin 1-1',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 44,
                    ),
                    onPressed: () =>
                        _openDirectChat(f.userId, isDesktop: isDesktop),
                    icon: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: SmartStayColors.accentOf(context),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Gọi Video',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 44,
                    ),
                    onPressed: () => _openDirectChat(
                      f.userId,
                      isDesktop: isDesktop,
                      autoStartVideoCall: true,
                    ),
                    icon: Icon(
                      Icons.videocam_outlined,
                      size: 20,
                      color: SmartStayColors.successOf(context),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Tùy chọn bạn bè',
                    onSelected: (act) async {
                      if (act == 'unfriend') {
                        ({bool ok, String message})? res;
                        final confirmed = await showSmartStayDeleteDialog(
                          context,
                          title: 'Hủy kết bạn?',
                          message:
                              'Bạn sẽ hủy kết bạn với ${f.fullName}. Hai bên cần gửi lại lời mời nếu muốn kết bạn lại.',
                          confirmText: 'Hủy kết bạn',
                          cancelText: 'Hủy',
                          onConfirm: () async {
                            res = await prov.unfriendOrCancel(f.userId);
                            if (res?.ok != true) {
                              throw Exception(
                                res?.message ?? 'Không thể hủy kết bạn.',
                              );
                            }
                            return true;
                          },
                        );
                        if (confirmed && mounted && res != null) {
                          _showSnack(res!.message, isError: !res!.ok);
                        }
                      } else if (act == 'block') {
                        ({bool ok, String message})? res;
                        final confirmed = await showSmartStayDeleteDialog(
                          context,
                          title: 'Chặn ${f.fullName}?',
                          message:
                              'Người này sẽ không thể nhắn tin hoặc gọi điện cho bạn nữa.',
                          confirmText: 'Chặn',
                          cancelText: 'Hủy',
                          onConfirm: () async {
                            res = await prov.blockUser(f.userId);
                            if (res?.ok != true) {
                              throw Exception(
                                res?.message ?? 'Không thể chặn người dùng này.',
                              );
                            }
                            return true;
                          },
                        );
                        if (confirmed && mounted && res != null) {
                          _showSnack(res!.message, isError: !res!.ok);
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'unfriend',
                        child: Text('Hủy kết bạn'),
                      ),
                      PopupMenuItem(
                        value: 'block',
                        child: Text(
                          'Chặn người này',
                          style: TextStyle(
                            color: SmartStayColors.dangerOf(context),
                          ),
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
    );
  }

  Widget _buildIncomingRequestCard(
    SocialChatProvider prov,
    FriendshipItem req,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: SmartStayColors.accentOf(context).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SocialAvatar(
                name: req.fullName,
                avatarUrl: req.avatarUrl,
                radius: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      req.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      req.phone.isNotEmpty
                          ? '${req.phone} · Muốn kết bạn'
                          : 'Cư dân SmartStay · Muốn kết bạn',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: SmartStayColors.secondaryInkOf(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _handleAcceptRequest(prov, req.friendshipId),
                style: FilledButton.styleFrom(
                  backgroundColor: SmartStayColors.success,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(116, 44),
                ),
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text('Chấp nhận'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final r = await prov.rejectFriendRequest(req.friendshipId);
                  _showSnack(r.message, isError: !r.ok);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: SmartStayColors.inkOf(context),
                  side: BorderSide(
                    color: SmartStayColors.borderStrongOf(context),
                  ),
                  minimumSize: const Size(100, 44),
                ),
                icon: const Icon(Icons.close_rounded, size: 17),
                label: const Text('Từ chối'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOutgoingRequestCard(
    SocialChatProvider prov,
    FriendshipItem req,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Row(
        children: [
          SocialAvatar(
            name: req.fullName,
            avatarUrl: req.avatarUrl,
            radius: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  req.fullName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  req.phone.isNotEmpty
                      ? '${req.phone} · Đang chờ'
                      : 'Đang chờ phản hồi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: SmartStayColors.secondaryInkOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            onPressed: () async {
              ({bool ok, String message})? res;
              final confirmed = await showSmartStayDeleteDialog(
                context,
                title: 'Hủy lời mời kết bạn?',
                message:
                    'Thu hồi lời mời kết bạn đã gửi tới ${req.fullName}?',
                confirmText: 'Hủy lời mời',
                cancelText: 'Giữ lại',
                onConfirm: () async {
                  res = await prov.unfriendOrCancel(req.userId);
                  if (res?.ok != true) {
                    throw Exception(
                      res?.message ?? 'Không thể hủy lời mời kết bạn.',
                    );
                  }
                  return true;
                },
              );
              if (confirmed && mounted && res != null) {
                _showSnack(res!.message, isError: !res!.ok);
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: SmartStayColors.dangerOf(context),
              side: BorderSide(
                color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45),
              ),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Hủy lời mời'),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscoverAndRequestsTab(
    SocialChatProvider prov, {
    required bool isDesktop,
  }) {
    final queryText = _searchCtrl.text.trim();

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) {
                    setState(() {});
                    if (v.trim().isEmpty) {
                      prov.clearSearch();
                    }
                  },
                  onSubmitted: (v) => prov.searchResidents(v),
                  style: TextStyle(
                    fontSize: 13.5,
                    color: SmartStayColors.inkOf(context),
                  ),
                  decoration: InputDecoration(
                    hintText: 'Nhập chính xác SĐT, email...',
                    isDense: true,
                    prefixIcon: const Icon(Icons.person_search_outlined, size: 19),
                    suffixIcon: queryText.isNotEmpty
                        ? IconButton(
                            tooltip: 'Xóa từ khóa',
                            onPressed: () {
                              _searchCtrl.clear();
                              prov.clearSearch();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 17),
                          )
                        : null,
                    filled: true,
                    fillColor: SmartStayColors.inputFillOf(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: SmartStayColors.borderOf(context),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: prov.isSearching || queryText.isEmpty
                      ? null
                      : () => prov.searchResidents(_searchCtrl.text),
                  style: FilledButton.styleFrom(
                    backgroundColor: SmartStayColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: prov.isSearching
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Tìm'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!prov.hasSearched || queryText.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceSubtleOf(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: SmartStayColors.accentOf(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nhập chính xác số điện thoại của cư dân để tìm và gửi lời mời kết bạn (hỗ trợ SĐT đủ số, email hoặc tên đăng nhập; không hiển thị danh sách công khai).',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: SmartStayColors.secondaryInkOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (prov.searchResults.isEmpty)
            SmartStayEmptyState(
              icon: Icons.search_off_rounded,
              title: 'Không tìm thấy cư dân phù hợp',
              subtitle: prov.lastError ??
                  'Không có tài khoản cư dân nào khớp chính xác với "${prov.lastSearchQuery}". Hãy kiểm tra đủ 9–12 chữ số SĐT hoặc email/username chính xác.',
            )
          else ...[
            _buildSectionHeader(
              icon: Icons.search_rounded,
              title: 'Kết quả tìm kiếm',
              count: prov.searchResults.length,
            ),
            const SizedBox(height: 8),
            ...prov.searchResults.map((peer) {
              Widget action;
              switch (peer.relationStatus) {
                case 'accepted':
                  action = OutlinedButton.icon(
                    onPressed: () =>
                        _openDirectChat(peer.userId, isDesktop: isDesktop),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                    label: const Text('Nhắn tin'),
                  );
                case 'pending_sent':
                  action = OutlinedButton(
                    onPressed: () async {
                      ({bool ok, String message})? res;
                      final confirmed = await showSmartStayDeleteDialog(
                        context,
                        title: 'Hủy lời mời kết bạn?',
                        message:
                            'Thu hồi lời mời kết bạn đã gửi tới ${peer.fullName}?',
                        confirmText: 'Hủy lời mời',
                        cancelText: 'Giữ lại',
                        onConfirm: () async {
                          res = await prov.unfriendOrCancel(peer.userId);
                          if (res?.ok != true) {
                            throw Exception(
                              res?.message ?? 'Không thể hủy lời mời kết bạn.',
                            );
                          }
                          return true;
                        },
                      );
                      if (confirmed && mounted && res != null) {
                        _showSnack(res!.message, isError: !res!.ok);
                        if (_searchCtrl.text.trim().isNotEmpty) {
                          unawaited(prov.searchResidents(_searchCtrl.text));
                        }
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    child: const Text('Hủy lời mời'),
                  );
                case 'pending_received':
                  action = Wrap(
                    spacing: 6,
                    children: [
                      FilledButton(
                        onPressed: peer.friendshipId == null
                            ? null
                            : () => _handleAcceptRequest(
                                prov,
                                peer.friendshipId!,
                                refreshSearch: true,
                              ),
                        style: FilledButton.styleFrom(
                          backgroundColor: SmartStayColors.success,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('Chấp nhận'),
                      ),
                      OutlinedButton(
                        onPressed: peer.friendshipId == null
                            ? null
                            : () async {
                                final r = await prov.rejectFriendRequest(
                                  peer.friendshipId!,
                                );
                                _showSnack(r.message, isError: !r.ok);
                                if (mounted &&
                                    _searchCtrl.text.trim().isNotEmpty) {
                                  unawaited(
                                    prov.searchResidents(_searchCtrl.text),
                                  );
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('Từ chối'),
                      ),
                    ],
                  );
                case 'blocked_by_me':
                  action = TextButton(
                    onPressed: () async {
                      final r = await prov.unblockUser(peer.userId);
                      _showSnack(r.message, isError: !r.ok);
                      if (mounted && _searchCtrl.text.trim().isNotEmpty) {
                        unawaited(prov.searchResidents(_searchCtrl.text));
                      }
                    },
                    child: const Text('Bỏ chặn'),
                  );
                default:
                  action = FilledButton.icon(
                    onPressed: () async {
                      final r = await prov.sendFriendRequest(peer.userId);
                      _showSnack(r.message, isError: !r.ok);
                      if (mounted && _searchCtrl.text.trim().isNotEmpty) {
                        unawaited(prov.searchResidents(_searchCtrl.text));
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: SmartStayColors.accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                    label: const Text('Kết bạn'),
                  );
              }

              final isFriend = peer.relationStatus == 'accepted';
              final subtitleText = (isFriend && peer.roomCode.isNotEmpty)
                  ? 'Phòng ${peer.roomCode} · ${peer.phone}'
                  : (peer.phone.isNotEmpty ? peer.phone : 'Cư dân SmartStay');

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SmartStayColors.borderOf(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SocialAvatar(
                          name: peer.fullName,
                          avatarUrl: peer.avatarUrl,
                          radius: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                peer.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: SmartStayColors.inkOf(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.secondaryInkOf(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    action,
                  ],
                ),
              );
            }),
          ],

          const SizedBox(height: 16),
          _buildSectionHeader(
            icon: Icons.person_add_alt_1_outlined,
            title: 'Lời mời kết bạn đã nhận',
            count: prov.incomingRequests.length,
            highlightCount: true,
          ),
          const SizedBox(height: 8),
          if (prov.incomingRequests.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceSubtleOf(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Text(
                'Chưa có lời mời kết bạn nào đang chờ duyệt.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: SmartStayColors.mutedInkOf(context),
                ),
              ),
            )
          else
            ...prov.incomingRequests.map(
              (req) => _buildIncomingRequestCard(prov, req),
            ),

          const SizedBox(height: 16),
          _buildSectionHeader(
            icon: Icons.schedule_send_outlined,
            title: 'Lời mời đã gửi',
            count: prov.outgoingRequests.length,
          ),
          const SizedBox(height: 8),
          if (prov.outgoingRequests.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceSubtleOf(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Text(
                'Bạn chưa gửi lời mời kết bạn nào đang chờ phản hồi.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: SmartStayColors.mutedInkOf(context),
                ),
              ),
            )
          else
            ...prov.outgoingRequests.map(
              (req) => _buildOutgoingRequestCard(prov, req),
            ),

          if (prov.blockedUsers.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildSectionHeader(
              icon: Icons.block_outlined,
              title: 'Danh sách đã chặn',
              count: prov.blockedUsers.length,
            ),
            const SizedBox(height: 8),
            ...prov.blockedUsers.map(
              (b) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SmartStayColors.borderOf(context)),
                ),
                child: ListTile(
                  leading: SocialAvatar(
                    name: b.fullName,
                    avatarUrl: b.avatarUrl,
                    radius: 18,
                  ),
                  title: Text(b.fullName),
                  trailing: TextButton(
                    onPressed: () async {
                      final r = await prov.unblockUser(b.userId);
                      _showSnack(r.message, isError: !r.ok);
                    },
                    child: const Text('Bỏ chặn'),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
