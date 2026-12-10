import 'package:flutter/material.dart';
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
      }
    });
  }

  @override
  void dispose() {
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

  Future<void> _openDirectChat(int targetUserId) async {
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
      MaterialPageRoute(builder: (_) => ChatRoomScreen(room: res.room!)),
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
                      text: incomingCount > 0
                          ? 'Tìm & Lời mời ($incomingCount)'
                          : 'Tìm & Lời mời',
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
                    ? const Color(0xFFEEF2FF)
                    : const Color(0xFFE0F2FE),
                child: Icon(
                  room.isGroup ? Icons.groups_rounded : Icons.person_rounded,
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
      return Center(
        child: Text(
          'Bạn chưa có bạn bè nào. Hãy gửi lời mời kết bạn ở tab "Tìm & Lời mời".',
          textAlign: TextAlign.center,
          style: TextStyle(color: SmartStayColors.mutedInkOf(context)),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: prov.friends.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final f = prov.friends[idx];
        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: SmartStayColors.borderOf(context)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: Color(0xFFEEF2FF),
              child: Icon(Icons.person_rounded, color: SmartStayColors.accentOf(context)),
            ),
            title: Text(
              f.fullName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              f.roomCode.isNotEmpty ? 'Phòng ${f.roomCode} • ${f.phone}' : f.phone,
            ),
            trailing: Wrap(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: 'Nhắn tin 1-1',
                  onPressed: () => _openDirectChat(f.userId),
                  icon: Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: SmartStayColors.accentOf(context),
                  ),
                ),
                PopupMenuButton<String>(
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
                    PopupMenuItem(
                      value: 'unfriend',
                      child: Text('Hủy kết bạn'),
                    ),
                    PopupMenuItem(
                      value: 'block',
                      child: Text(
                        'Chặn người này',
                        style: TextStyle(color: SmartStayColors.dangerOf(context)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDiscoverAndRequestsTab(SocialChatProvider prov) {
    final queryText = _searchCtrl.text.trim();

    return ListView(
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
                  prefixIcon: const Icon(Icons.person_search_rounded),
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
                    borderSide: BorderSide(color: SmartStayColors.borderOf(context)),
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
        if (prov.incomingRequests.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Lời mời kết bạn đến',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          ...prov.incomingRequests.map(
            (req) => Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
              ),
              child: ListTile(
                title: Text(
                  req.fullName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  req.phone.isNotEmpty ? req.phone : 'Cư dân SmartStay',
                ),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        final r = await prov.acceptFriendRequest(
                          req.friendshipId,
                        );
                        _showSnack(r.message, isError: !r.ok);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        minimumSize: const Size(0, 40),
                      ),
                      child: const Text('Chấp nhận'),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        final r = await prov.rejectFriendRequest(
                          req.friendshipId,
                        );
                        _showSnack(r.message, isError: !r.ok);
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                      ),
                      child: const Text('Từ chối'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (!prov.hasSearched || queryText.isEmpty)
          const SmartStayEmptyState(
            icon: Icons.person_search_rounded,
            title: 'Tìm kiếm bạn bè bảo mật',
            subtitle:
                'Nhập chính xác số điện thoại của cư dân để tìm và gửi lời mời kết bạn (hỗ trợ tìm chính xác SĐT đủ số, email hoặc tên đăng nhập; không hiển thị danh sách công khai).',
          )
        else if (prov.searchResults.isEmpty)
          SmartStayEmptyState(
            icon: Icons.search_off_rounded,
            title: 'Không tìm thấy cư dân phù hợp',
            subtitle: prov.lastError ??
                'Không có tài khoản cư dân nào khớp chính xác với "${prov.lastSearchQuery}". Hãy kiểm tra đủ 9–12 chữ số SĐT hoặc email/username chính xác.',
          )
        else ...[
          const Text(
            'Kết quả tìm kiếm',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          ...prov.searchResults.map((peer) {
            Widget trailing;
            switch (peer.relationStatus) {
              case 'accepted':
                trailing = OutlinedButton.icon(
                  onPressed: () => _openDirectChat(peer.userId),
                  icon: const Icon(Icons.chat_rounded, size: 16),
                  label: const Text('Nhắn tin'),
                );
              case 'pending_sent':
                trailing = TextButton(
                  onPressed: () async {
                    final r = await prov.unfriendOrCancel(peer.userId);
                    _showSnack(r.message, isError: !r.ok);
                    prov.searchResidents(_searchCtrl.text);
                  },
                  child: const Text('Đã gửi (Hủy)'),
                );
              case 'pending_received':
                trailing = FilledButton(
                  onPressed: peer.friendshipId == null
                      ? null
                      : () async {
                          final r = await prov.acceptFriendRequest(
                            peer.friendshipId!,
                          );
                          _showSnack(r.message, isError: !r.ok);
                          prov.searchResidents(_searchCtrl.text);
                        },
                  child: const Text('Chấp nhận'),
                );
              case 'blocked_by_me':
                trailing = TextButton(
                  onPressed: () async {
                    final r = await prov.unblockUser(peer.userId);
                    _showSnack(r.message, isError: !r.ok);
                    prov.searchResidents(_searchCtrl.text);
                  },
                  child: const Text('Bỏ chặn'),
                );
              default:
                trailing = FilledButton.icon(
                  onPressed: () async {
                    final r = await prov.sendFriendRequest(peer.userId);
                    _showSnack(r.message, isError: !r.ok);
                    prov.searchResidents(_searchCtrl.text);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: const Text('Kết bạn'),
                );
            }

            final isFriend = peer.relationStatus == 'accepted';
            final subtitleText = (isFriend && peer.roomCode.isNotEmpty)
                ? 'Phòng ${peer.roomCode} • ${peer.phone}'
                : (peer.phone.isNotEmpty ? peer.phone : 'Cư dân SmartStay');

            return Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: SmartStayColors.borderOf(context)),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: SmartStayColors.surfaceSubtleOf(context),
                  backgroundImage: (peer.avatarUrl != null &&
                          peer.avatarUrl!.startsWith('http'))
                      ? NetworkImage(peer.avatarUrl!)
                      : null,
                  child: (peer.avatarUrl == null ||
                          !peer.avatarUrl!.startsWith('http'))
                      ? Icon(Icons.person_outline, color: SmartStayColors.secondaryInkOf(context))
                      : null,
                ),
                title: Text(
                  peer.fullName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(subtitleText),
                trailing: trailing,
              ),
            );
          }),
        ],
        if (prov.blockedUsers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Danh sách đã chặn',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          ...prov.blockedUsers.map(
            (b) => Card(
              elevation: 0,
              child: ListTile(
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
    );
  }
}
