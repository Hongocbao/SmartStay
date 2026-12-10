import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/social_chat_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/social_chat_provider.dart';
import '../../utils/formatters.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/smartstay_ui.dart';
import 'chat_room_screen.dart';
import '../../theme/smartstay_theme.dart';

class ResidentSocialScreen extends StatefulWidget {
  const ResidentSocialScreen({super.key});

  @override
  State<ResidentSocialScreen> createState() => _ResidentSocialScreenState();
}

class _ResidentSocialScreenState extends State<ResidentSocialScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchCtrl = TextEditingController();
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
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
          backgroundColor: isError
              ? const Color(0xFFDC2626)
              : const Color(0xFF16A34A),
        ),
      );
  }

  Future<void> _openDirectChat(
    int targetUserId, {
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
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen(
          room: res.room!,
          autoStartVideoCall: autoStartVideoCall,
        ),
      ),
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
      // Tự động chuyển sang tab "Bạn bè" để có thể nhắn tin / gọi video ngay
      _tabController.animateTo(1);
    }
  }

  Widget _buildUserAvatar(String fullName, String? avatarUrl, {double radius = 21}) {
    final hasHttpAvatar = avatarUrl != null && avatarUrl.trim().startsWith('http');
    final trimmed = fullName.trim();
    final parts = trimmed.isEmpty ? <String>[] : trimmed.split(RegExp(r'\s+'));
    final initials = parts.isEmpty
        ? 'CD'
        : (parts.length == 1
              ? parts.first.substring(0, parts.first.length >= 2 ? 2 : 1)
              : '${parts.first[0]}${parts.last[0]}')
            .toUpperCase();

    return CircleAvatar(
      radius: radius,
      backgroundColor: SmartStayColors.accentSoftOf(context),
      backgroundImage: hasHttpAvatar ? NetworkImage(avatarUrl.trim()) : null,
      child: hasHttpAvatar
          ? null
          : Text(
              initials,
              style: TextStyle(
                fontSize: radius * 0.62,
                fontWeight: FontWeight.w700,
                color: SmartStayColors.accentOf(context),
              ),
            ),
    );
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
        Icon(icon, size: 18, color: SmartStayColors.accentOf(context)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14.5,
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
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: badgeFg,
              fontFeatures: SmartStayTypography.tabularFeatures,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showCreateGroupDialog() async {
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
          title: const Text('Tạo Nhóm Chat Cư Dân'),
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
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatRoomScreen(room: res.room!),
                    ),
                  );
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

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAdmin && !auth.hasAssignedRoom) {
      return Scaffold(
        backgroundColor: SmartStayColors.canvasOf(context),
        body: Center(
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
    final incomingCount = prov.incomingRequests.length;

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      body: Column(
        children: [
          if (prov.activePenalties.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: SmartStayColors.dangerSoftOf(context),
              child: Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: SmartStayColors.dangerOf(context),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      prov.activePenalties.first.formattedMessage,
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
          Container(
            color: SmartStayColors.surfaceOf(context),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Bạn Bè & Nhắn Tin Cư Dân',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _showCreateGroupDialog,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.group_add_rounded, size: 18),
                      label: const Text('Tạo nhóm'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TabBar(
                  controller: _tabController,
                  labelColor: SmartStayColors.accentOf(context),
                  unselectedLabelColor: SmartStayColors.mutedInkOf(context),
                  indicatorColor: SmartStayColors.accentOf(context),
                  tabs: [
                    Tab(text: 'Tin nhắn (${prov.rooms.length})'),
                    Tab(text: 'Bạn bè (${prov.friends.length})'),
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              incomingCount > 0
                                  ? 'Tìm & Lời mời ($incomingCount)'
                                  : 'Tìm & Lời mời',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (incomingCount > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: SmartStayColors.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildRoomsTab(prov),
                _buildFriendsTab(prov),
                _buildDiscoverAndRequestsTab(prov),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomsTab(SocialChatProvider prov) {
    if (prov.rooms.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.forum_outlined,
                size: 48,
                color: SmartStayColors.mutedInkOf(context),
              ),
              const SizedBox(height: 10),
              const Text(
                'Chưa có cuộc trò chuyện nào',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                'Hãy sang tab "Tìm & Lời mời" để kết bạn với cư dân cùng tòa nhà rồi nhắn tin 1-1 hoặc lập nhóm chat.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: SmartStayColors.mutedInkOf(context)),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView.separated(
        padding: const EdgeInsets.all(14),
        itemCount: prov.rooms.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final room = prov.rooms[idx];
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: SmartStayColors.borderOf(context)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: CircleAvatar(
                radius: 22,
                backgroundColor: room.isGroup
                    ? SmartStayColors.accentSoftOf(context)
                    : SmartStayColors.infoSoftOf(context),
                child: Icon(
                  room.isGroup ? Icons.groups_outlined : Icons.person_outline,
                  color: SmartStayColors.accentOf(context),
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      room.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (room.lastMessageAt != null)
                    Text(
                      AppFormatters.dateTime(room.lastMessageAt!),
                      style: TextStyle(
                        fontSize: 11,
                        color: SmartStayColors.mutedInkOf(context),
                      ),
                    ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        room.lastMessageText ??
                            (room.isGroup
                                ? '${room.memberCount} thành viên'
                                : 'Bắt đầu trò chuyện...'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                      ),
                    ),
                    if (room.unreadCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${room.unreadCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ChatRoomScreen(room: room)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFriendsTab(SocialChatProvider prov) {
    if (prov.friends.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => prov.refreshAll(silent: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            SmartStayEmptyState(
              icon: Icons.people_outline_rounded,
              title: 'Bạn chưa có bạn bè nào',
              subtitle:
                  'Hãy sang tab "Tìm & Lời mời" để gửi lời mời hoặc chấp nhận lời mời kết bạn từ cư dân khác.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        itemCount: prov.friends.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final f = prov.friends[idx];
          return Card(
            elevation: 0,
            color: SmartStayColors.surfaceOf(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: SmartStayColors.borderOf(context)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: _buildUserAvatar(f.fullName, f.avatarUrl),
              title: Text(
                f.fullName,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: SmartStayColors.inkOf(context),
                ),
              ),
              subtitle: Text(
                f.roomCode.isNotEmpty
                    ? 'Phòng ${f.roomCode} · ${f.phone}'
                    : f.phone,
                style: TextStyle(
                  color: SmartStayColors.secondaryInkOf(context),
                  fontSize: 12.5,
                ),
              ),
              trailing: Wrap(
                spacing: 2,
                children: [
                  IconButton(
                    tooltip: 'Nhắn tin 1-1',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: () => _openDirectChat(f.userId),
                    icon: Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: SmartStayColors.accentOf(context),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Gọi Video',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: () => _openDirectChat(
                      f.userId,
                      autoStartVideoCall: true,
                    ),
                    icon: Icon(
                      Icons.videocam_outlined,
                      color: SmartStayColors.successOf(context),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Tùy chọn bạn bè',
                    onSelected: (act) async {
                      if (act == 'unfriend') {
                        final r = await prov.unfriendOrCancel(f.userId);
                        _showSnack(r.message, isError: !r.ok);
                      } else if (act == 'block') {
                        final r = await prov.blockUser(f.userId);
                        _showSnack(r.message, isError: !r.ok);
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

  Widget _buildIncomingRequestCard(SocialChatProvider prov, FriendshipItem req) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: SmartStayColors.accentOf(context).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildUserAvatar(req.fullName, req.avatarUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      req.fullName,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      req.phone.isNotEmpty
                          ? '${req.phone} · Muốn kết bạn với bạn'
                          : 'Cư dân SmartStay · Muốn kết bạn với bạn',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: SmartStayColors.secondaryInkOf(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _handleAcceptRequest(prov, req.friendshipId),
                style: FilledButton.styleFrom(
                  backgroundColor: SmartStayColors.success,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(124, 44),
                ),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Chấp nhận'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final r = await prov.rejectFriendRequest(req.friendshipId);
                  _showSnack(r.message, isError: !r.ok);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: SmartStayColors.inkOf(context),
                  side: BorderSide(color: SmartStayColors.borderStrongOf(context)),
                  minimumSize: const Size(108, 44),
                ),
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Từ chối'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOutgoingRequestCard(SocialChatProvider prov, FriendshipItem req) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Row(
        children: [
          _buildUserAvatar(req.fullName, req.avatarUrl),
          const SizedBox(width: 12),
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
                    fontSize: 14.5,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  req.phone.isNotEmpty
                      ? '${req.phone} · Đang chờ phản hồi'
                      : 'Đang chờ phản hồi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: SmartStayColors.secondaryInkOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final r = await prov.unfriendOrCancel(req.userId);
              _showSnack(r.message, isError: !r.ok);
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: SmartStayColors.dangerOf(context),
              side: BorderSide(
                color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45),
              ),
              minimumSize: const Size(0, 44),
            ),
            icon: const Icon(Icons.person_remove_outlined, size: 17),
            label: const Text('Hủy lời mời'),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscoverAndRequestsTab(SocialChatProvider prov) {
    final queryText = _searchCtrl.text.trim();

    return RefreshIndicator(
      onRefresh: () => prov.refreshAll(silent: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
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
                  decoration: InputDecoration(
                    hintText: 'Nhập chính xác SĐT, email hoặc tên đăng nhập...',
                    prefixIcon: const Icon(Icons.person_search_outlined),
                    suffixIcon: queryText.isNotEmpty
                        ? IconButton(
                            tooltip: 'Xóa từ khóa',
                            onPressed: () {
                              _searchCtrl.clear();
                              prov.clearSearch();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                    filled: true,
                    fillColor: SmartStayColors.inputFillOf(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: SmartStayColors.borderOf(context),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed: prov.isSearching || queryText.isEmpty
                      ? null
                      : () => prov.searchResidents(_searchCtrl.text),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: prov.isSearching
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.search_rounded, size: 18),
                  label: const Text('Tìm'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Kết quả tìm kiếm (nếu đã bấm Tìm) hoặc hướng dẫn tìm kiếm bảo mật
          if (!prov.hasSearched || queryText.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 20,
                    color: SmartStayColors.accentOf(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nhập chính xác số điện thoại của cư dân để tìm và gửi lời mời kết bạn (hỗ trợ SĐT đủ số, email hoặc tên đăng nhập; không hiển thị danh sách công khai).',
                      style: TextStyle(
                        fontSize: 13,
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
              Widget trailing;
              switch (peer.relationStatus) {
                case 'accepted':
                  trailing = OutlinedButton.icon(
                    onPressed: () => _openDirectChat(peer.userId),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                    label: const Text('Nhắn tin'),
                  );
                case 'pending_sent':
                  trailing = OutlinedButton(
                    onPressed: () async {
                      final r = await prov.unfriendOrCancel(peer.userId);
                      _showSnack(r.message, isError: !r.ok);
                      if (mounted && _searchCtrl.text.trim().isNotEmpty) {
                        unawaited(prov.searchResidents(_searchCtrl.text));
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    child: const Text('Hủy lời mời'),
                  );
                case 'pending_received':
                  trailing = Wrap(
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
                  trailing = TextButton(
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
                  trailing = FilledButton.icon(
                    onPressed: () async {
                      final r = await prov.sendFriendRequest(peer.userId);
                      _showSnack(r.message, isError: !r.ok);
                      if (mounted && _searchCtrl.text.trim().isNotEmpty) {
                        unawaited(prov.searchResidents(_searchCtrl.text));
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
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

              return Card(
                elevation: 0,
                color: SmartStayColors.surfaceOf(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: SmartStayColors.borderOf(context)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      _buildUserAvatar(peer.fullName, peer.avatarUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              peer.fullName,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: SmartStayColors.inkOf(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitleText,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: SmartStayColors.secondaryInkOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      trailing,
                    ],
                  ),
                ),
              );
            }),
          ],

          // KHU VỰC 1: LỜI MỜI KẾT BẠN ĐÃ NHẬN (luôn hiển thị rõ)
          const SizedBox(height: 18),
          _buildSectionHeader(
            icon: Icons.person_add_alt_1_outlined,
            title: 'Lời mời kết bạn đã nhận',
            count: prov.incomingRequests.length,
            highlightCount: true,
          ),
          const SizedBox(height: 8),
          if (prov.incomingRequests.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Text(
                'Chưa có lời mời kết bạn nào đang chờ duyệt.',
                style: TextStyle(
                  fontSize: 13,
                  color: SmartStayColors.mutedInkOf(context),
                ),
              ),
            )
          else
            ...prov.incomingRequests.map(
              (req) => _buildIncomingRequestCard(prov, req),
            ),

          // KHU VỰC 2: LỜI MỜI ĐÃ GỬI (luôn hiển thị rõ)
          const SizedBox(height: 18),
          _buildSectionHeader(
            icon: Icons.schedule_send_outlined,
            title: 'Lời mời đã gửi',
            count: prov.outgoingRequests.length,
          ),
          const SizedBox(height: 8),
          if (prov.outgoingRequests.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Text(
                'Bạn chưa gửi lời mời kết bạn nào đang chờ phản hồi.',
                style: TextStyle(
                  fontSize: 13,
                  color: SmartStayColors.mutedInkOf(context),
                ),
              ),
            )
          else
            ...prov.outgoingRequests.map(
              (req) => _buildOutgoingRequestCard(prov, req),
            ),

          if (prov.blockedUsers.isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildSectionHeader(
              icon: Icons.block_outlined,
              title: 'Danh sách đã chặn',
              count: prov.blockedUsers.length,
            ),
            const SizedBox(height: 8),
            ...prov.blockedUsers.map(
              (b) => Card(
                elevation: 0,
                color: SmartStayColors.surfaceOf(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: SmartStayColors.borderOf(context)),
                ),
                child: ListTile(
                  leading: _buildUserAvatar(b.fullName, b.avatarUrl),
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
