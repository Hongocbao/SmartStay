class ResidentPeer {
  final int userId;
  final String fullName;
  final String phone;
  final String? avatarUrl;
  final String roomCode;
  final String role;
  final String relationStatus; // none | pending_sent | pending_received | accepted | blocked_by_me
  final int? friendshipId;

  const ResidentPeer({
    required this.userId,
    required this.fullName,
    required this.phone,
    this.avatarUrl,
    required this.roomCode,
    required this.role,
    required this.relationStatus,
    this.friendshipId,
  });

  factory ResidentPeer.fromJson(Map<String, dynamic> json) {
    return ResidentPeer(
      userId: ((json['userId'] ?? json['UserId'] ?? 0) as num).toInt(),
      fullName: (json['fullName'] ?? json['FullName'] ?? 'Cư dân').toString(),
      phone: (json['phone'] ?? json['Phone'] ?? '').toString(),
      avatarUrl: (json['avatarUrl'] ?? json['AvatarUrl'])?.toString(),
      roomCode: (json['roomCode'] ?? json['RoomCode'] ?? '').toString(),
      role: (json['role'] ?? json['Role'] ?? 'CuDan').toString(),
      relationStatus: (json['relationStatus'] ?? 'none').toString(),
      friendshipId: (json['friendshipId'] as num?)?.toInt(),
    );
  }
}

class FriendshipItem {
  final int friendshipId;
  final int userId;
  final String fullName;
  final String phone;
  final String? avatarUrl;
  final String roomCode;
  final String status; // accepted | pending | blocked
  final bool blockedByMe;
  final bool isOnline;

  const FriendshipItem({
    required this.friendshipId,
    required this.userId,
    required this.fullName,
    required this.phone,
    this.avatarUrl,
    required this.roomCode,
    required this.status,
    this.blockedByMe = false,
    this.isOnline = false,
  });

  factory FriendshipItem.fromJson(Map<String, dynamic> json) {
    return FriendshipItem(
      friendshipId: ((json['friendshipId'] ?? 0) as num).toInt(),
      userId: ((json['userId'] ?? 0) as num).toInt(),
      fullName: (json['fullName'] ?? 'Cư dân').toString(),
      phone: (json['phone'] ?? '').toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      roomCode: (json['roomCode'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      blockedByMe: json['blockedByMe'] == true,
      isOnline: json['isOnline'] == true,
    );
  }
}

class ChatRoomMemberItem {
  final int userId;
  final String fullName;
  final String? avatarUrl;
  final String roomCode;
  final String role;
  final bool isOnline;

  const ChatRoomMemberItem({
    required this.userId,
    required this.fullName,
    this.avatarUrl,
    required this.roomCode,
    required this.role,
    this.isOnline = false,
  });

  factory ChatRoomMemberItem.fromJson(Map<String, dynamic> json) {
    return ChatRoomMemberItem(
      userId: ((json['userId'] ?? 0) as num).toInt(),
      fullName: (json['fullName'] ?? 'Cư dân').toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      roomCode: (json['roomCode'] ?? '').toString(),
      role: (json['role'] ?? 'member').toString(),
      isOnline: json['isOnline'] == true,
    );
  }
}

class ChatRoomModel {
  final int roomId;
  final String roomType; // direct | group
  final String name;
  final String? avatarUrl;
  final int? peerUserId;
  final int memberCount;
  final List<ChatRoomMemberItem> members;
  final String? lastMessageText;
  final String? lastMessageSender;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final bool isOnline;
  final String myRole;

  const ChatRoomModel({
    required this.roomId,
    required this.roomType,
    required this.name,
    this.avatarUrl,
    this.peerUserId,
    required this.memberCount,
    this.members = const [],
    this.lastMessageText,
    this.lastMessageSender,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.isOnline = false,
    this.myRole = 'member',
  });

  bool get isGroup => roomType == 'group';

  factory ChatRoomModel.fromJson(Map<String, dynamic> json) {
    final rawMembers = json['members'];
    final members = rawMembers is List
        ? rawMembers
            .whereType<Map>()
            .map((m) => ChatRoomMemberItem.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <ChatRoomMemberItem>[];
    final last = json['lastMessage'] is Map
        ? Map<String, dynamic>.from(json['lastMessage'] as Map)
        : null;
    final lastAtRaw = last?['createdAtUtc']?.toString() ?? json['updatedAtUtc']?.toString();
    final parsedAt = lastAtRaw != null ? DateTime.tryParse(lastAtRaw) : null;
    return ChatRoomModel(
      roomId: ((json['roomId'] ?? 0) as num).toInt(),
      roomType: (json['roomType'] ?? 'direct').toString(),
      name: (json['name'] ?? 'Phòng chat').toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      peerUserId: (json['peerUserId'] as num?)?.toInt(),
      memberCount: ((json['memberCount'] ?? members.length) as num).toInt(),
      members: members,
      lastMessageText: last?['content']?.toString(),
      lastMessageSender: last?['senderName']?.toString(),
      lastMessageAt: parsedAt != null
          ? (parsedAt.isUtc ? parsedAt.toLocal() : parsedAt)
          : null,
      unreadCount: ((json['unreadCount'] ?? 0) as num).toInt(),
      isOnline: json['isOnline'] == true,
      myRole: (json['myRole'] ?? 'member').toString(),
    );
  }
}

class ChatMessageReactionGroup {
  final String emoji;
  final int count;
  final List<int> userIds;

  const ChatMessageReactionGroup({
    required this.emoji,
    required this.count,
    required this.userIds,
  });

  bool hasUser(int? userId) => userId != null && userIds.contains(userId);

  factory ChatMessageReactionGroup.fromJson(Map<String, dynamic> json) {
    final rawUsers = json['userIds'];
    final users = rawUsers is List
        ? rawUsers.whereType<num>().map((e) => e.toInt()).toList()
        : <int>[];
    final cnt = (json['count'] as num?)?.toInt() ?? users.length;
    return ChatMessageReactionGroup(
      emoji: (json['emoji'] ?? '').toString(),
      count: cnt > 0 ? cnt : users.length,
      userIds: users,
    );
  }
}

class ChatMessageItem {
  final int messageId;
  final int roomId;
  final int senderId;
  final String senderName;
  final String? senderAvatarUrl;
  final bool isMine;
  final String messageType; // text | image | video | call | system | recalled
  final String content;
  final String? mediaUrl;
  final DateTime createdAt;
  final List<ChatMessageReactionGroup> reactions;

  bool get isRecalled => messageType == 'recalled';
  bool get isVideo => messageType == 'video';
  bool get canBeRecalled =>
      isMine &&
      !isRecalled &&
      (messageType == 'text' ||
          messageType == 'image' ||
          messageType == 'video') &&
      DateTime.now().difference(createdAt) < const Duration(hours: 24);

  const ChatMessageItem({
    required this.messageId,
    required this.roomId,
    required this.senderId,
    required this.senderName,
    this.senderAvatarUrl,
    required this.isMine,
    required this.messageType,
    required this.content,
    this.mediaUrl,
    required this.createdAt,
    this.reactions = const [],
  });

  ChatMessageItem copyWithReactions(List<ChatMessageReactionGroup> next) {
    return ChatMessageItem(
      messageId: messageId,
      roomId: roomId,
      senderId: senderId,
      senderName: senderName,
      senderAvatarUrl: senderAvatarUrl,
      isMine: isMine,
      messageType: messageType,
      content: content,
      mediaUrl: mediaUrl,
      createdAt: createdAt,
      reactions: next,
    );
  }

  factory ChatMessageItem.fromJson(Map<String, dynamic> json) {
    final rawAt = (json['createdAtUtc'] ?? json['createdAt'] ?? '').toString();
    final parsed = DateTime.tryParse(rawAt);
    final rawReactions = json['reactions'];
    final reactions = rawReactions is List
        ? rawReactions
            .whereType<Map>()
            .map(
              (r) => ChatMessageReactionGroup.fromJson(
                Map<String, dynamic>.from(r),
              ),
            )
            .where((r) => r.emoji.isNotEmpty && r.count > 0)
            .toList()
        : const <ChatMessageReactionGroup>[];
    return ChatMessageItem(
      messageId: ((json['messageId'] ?? 0) as num).toInt(),
      roomId: ((json['roomId'] ?? 0) as num).toInt(),
      senderId: ((json['senderId'] ?? 0) as num).toInt(),
      senderName: (json['senderName'] ?? 'Cư dân').toString(),
      senderAvatarUrl: json['senderAvatarUrl']?.toString(),
      isMine: json['isMine'] == true,
      messageType: (json['messageType'] ?? 'text').toString(),
      content: (json['content'] ?? '').toString(),
      mediaUrl: json['mediaUrl']?.toString(),
      createdAt: parsed != null
          ? (parsed.isUtc ? parsed.toLocal() : parsed)
          : DateTime.now(),
      reactions: reactions,
    );
  }
}

class ActiveSpamPenalty {
  final int id;
  final String scope; // chat | call | all
  final String durationPreset;
  final bool isPermanent;
  final DateTime? lockedUntil;
  final String reason;
  final String formattedMessage;

  const ActiveSpamPenalty({
    required this.id,
    required this.scope,
    required this.durationPreset,
    required this.isPermanent,
    this.lockedUntil,
    required this.reason,
    required this.formattedMessage,
  });

  bool blocksScope(String requiredScope) =>
      scope == 'all' || scope == requiredScope;

  factory ActiveSpamPenalty.fromJson(Map<String, dynamic> json) {
    final rawUntil = json['lockedUntilUtc']?.toString();
    final parsed = rawUntil != null ? DateTime.tryParse(rawUntil) : null;
    return ActiveSpamPenalty(
      id: ((json['id'] ?? json['Id'] ?? 0) as num).toInt(),
      scope: (json['scope'] ?? json['Scope'] ?? 'all').toString(),
      durationPreset:
          (json['durationPreset'] ?? json['DurationPreset'] ?? '').toString(),
      isPermanent: (json['isPermanent'] ?? json['IsPermanent']) == true,
      lockedUntil: parsed != null
          ? (parsed.isUtc ? parsed.toLocal() : parsed)
          : null,
      reason: (json['reason'] ?? json['Reason'] ?? '').toString(),
      formattedMessage:
          (json['formattedMessage'] ?? json['message'] ?? '').toString(),
    );
  }
}
