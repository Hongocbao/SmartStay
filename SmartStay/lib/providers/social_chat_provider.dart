import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/social_chat_models.dart';
import '../services/api_service.dart';
import '../services/api_transport.dart';
import '../services/local_storage_service.dart';

class SocialChatProvider extends ChangeNotifier {
  List<ResidentPeer> _searchResults = [];
  List<FriendshipItem> _friends = [];
  List<FriendshipItem> _incomingRequests = [];
  List<FriendshipItem> _outgoingRequests = [];
  List<FriendshipItem> _blockedUsers = [];
  List<ChatRoomModel> _rooms = [];
  final Map<int, List<ChatMessageItem>> _messagesByRoom = {};
  List<ActiveSpamPenalty> _activePenalties = [];
  List<Map<String, dynamic>> _callHistory = [];

  static const String _kPinnedRoomsKey = 'ss_chat_pinned_rooms_v1';
  static const String _kMutedRoomsKey = 'ss_chat_muted_rooms_v1';

  final Set<int> _pinnedRoomIds = <int>{};
  final Set<int> _mutedRoomIds = <int>{};
  bool _prefsLoaded = false;

  void _ensurePrefsLoaded() {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    _pinnedRoomIds
      ..clear()
      ..addAll(_readIntSet(_kPinnedRoomsKey));
    _mutedRoomIds
      ..clear()
      ..addAll(_readIntSet(_kMutedRoomsKey));
  }

  static Set<int> _readIntSet(String key) {
    final raw = LocalStorageService.getString(key);
    if (raw == null || raw.trim().isEmpty) return const <int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<num>().map((e) => e.toInt()).toSet();
      }
    } catch (_) {}
    return const <int>{};
  }

  bool isRoomPinned(int roomId) {
    _ensurePrefsLoaded();
    return _pinnedRoomIds.contains(roomId);
  }

  bool isRoomMuted(int roomId) {
    _ensurePrefsLoaded();
    return _mutedRoomIds.contains(roomId);
  }

  Future<void> togglePinRoom(int roomId) async {
    _ensurePrefsLoaded();
    if (_pinnedRoomIds.contains(roomId)) {
      _pinnedRoomIds.remove(roomId);
    } else {
      _pinnedRoomIds.add(roomId);
    }
    notifyListeners();
    await LocalStorageService.setString(
      _kPinnedRoomsKey,
      jsonEncode(_pinnedRoomIds.toList()),
    );
  }

  Future<void> toggleMuteRoom(int roomId) async {
    _ensurePrefsLoaded();
    if (_mutedRoomIds.contains(roomId)) {
      _mutedRoomIds.remove(roomId);
    } else {
      _mutedRoomIds.add(roomId);
    }
    notifyListeners();
    await LocalStorageService.setString(
      _kMutedRoomsKey,
      jsonEncode(_mutedRoomIds.toList()),
    );
  }

  bool _isLoading = false;
  bool _isLoadingCalls = false;
  bool _isSearching = false;
  bool _hasSearched = false;
  String _lastSearchQuery = '';
  String? _lastError;

  List<ResidentPeer> get searchResults => List.unmodifiable(_searchResults);
  List<FriendshipItem> get friends => List.unmodifiable(_friends);
  List<FriendshipItem> get incomingRequests =>
      List.unmodifiable(_incomingRequests);
  List<FriendshipItem> get outgoingRequests =>
      List.unmodifiable(_outgoingRequests);
  List<FriendshipItem> get blockedUsers => List.unmodifiable(_blockedUsers);
  List<ChatRoomModel> get rooms => List.unmodifiable(_rooms);
  List<ActiveSpamPenalty> get activePenalties =>
      List.unmodifiable(_activePenalties);
  List<Map<String, dynamic>> get callHistory => List.unmodifiable(_callHistory);
  bool get isLoading => _isLoading;
  bool get isLoadingCalls => _isLoadingCalls;
  bool get isSearching => _isSearching;
  bool get hasSearched => _hasSearched;
  String get lastSearchQuery => _lastSearchQuery;
  String? get lastError => _lastError;

  int get incomingRequestCount => _incomingRequests.length;
  int get outgoingRequestCount => _outgoingRequests.length;

  void clear() {
    _searchResults = [];
    _friends = [];
    _incomingRequests = [];
    _outgoingRequests = [];
    _blockedUsers = [];
    _rooms = [];
    _messagesByRoom.clear();
    _activePenalties = [];
    _callHistory = [];
    _isLoading = false;
    _isLoadingCalls = false;
    _isSearching = false;
    _hasSearched = false;
    _lastSearchQuery = '';
    _lastError = null;
    _callHistoryFailureCount = 0;
    _callHistoryBackoffUntil = null;
    notifyListeners();
  }

  @visibleForTesting
  void setSocialStateForTest({
    List<FriendshipItem>? friends,
    List<FriendshipItem>? incomingRequests,
    List<FriendshipItem>? outgoingRequests,
    List<FriendshipItem>? blockedUsers,
    List<ChatRoomModel>? rooms,
    List<ResidentPeer>? searchResults,
    bool? hasSearched,
    String? lastSearchQuery,
  }) {
    if (friends != null) _friends = List<FriendshipItem>.from(friends);
    if (incomingRequests != null) {
      _incomingRequests = List<FriendshipItem>.from(incomingRequests);
    }
    if (outgoingRequests != null) {
      _outgoingRequests = List<FriendshipItem>.from(outgoingRequests);
    }
    if (blockedUsers != null) {
      _blockedUsers = List<FriendshipItem>.from(blockedUsers);
    }
    if (rooms != null) _rooms = List<ChatRoomModel>.from(rooms);
    if (searchResults != null) {
      _searchResults = List<ResidentPeer>.from(searchResults);
    }
    if (hasSearched != null) _hasSearched = hasSearched;
    if (lastSearchQuery != null) _lastSearchQuery = lastSearchQuery;
    notifyListeners();
  }

  void clearSearch() {
    _searchResults = [];
    _hasSearched = false;
    _isSearching = false;
    _lastSearchQuery = '';
    _lastError = null;
    _callHistoryFailureCount = 0;
    _callHistoryBackoffUntil = null;
    notifyListeners();
  }

  int get totalBadgeCount =>
      _incomingRequests.length +
      _rooms.fold<int>(0, (sum, r) => sum + r.unreadCount);

  ActiveSpamPenalty? activePenaltyFor(String scope) {
    for (final p in _activePenalties) {
      if (p.blocksScope(scope)) return p;
    }
    return null;
  }

  List<ChatMessageItem> messagesForRoom(int roomId) =>
      List.unmodifiable(_messagesByRoom[roomId] ?? const []);

  Map<String, String> _headers({bool json = false}) {
    final token = ApiService().authToken;
    return <String, String>{
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  String _extractError(String body, int status) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['message'] != null) {
        return decoded['message'].toString();
      }
    } catch (_) {}
    if (status == 401) return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    if (status == 403) return 'Bạn không có quyền thực hiện thao tác này.';
    return 'Lỗi máy chủ ($status).';
  }

  Future<void> refreshAll({bool silent = true}) async {
    final token = ApiService().authToken;
    if (token == null || token.isEmpty) return;
    if (!silent) {
      _isLoading = true;
      notifyListeners();
    }
    try {
      await Future.wait([
        loadFriendships(),
        loadRooms(),
        loadMyActivePenalties(),
        loadSocialCallHistory(silent: silent),
      ]);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  int _callHistoryFailureCount = 0;
  DateTime? _callHistoryBackoffUntil;

  /// Tải lịch sử cuộc gọi riêng của màn Bạn bè & Nhắn tin (cô lập theo người tham gia trên Backend).
  /// Áp dụng backoff tăng dần nếu API lỗi để không bao giờ spam polling mỗi 12 giây.
  Future<void> loadSocialCallHistory({bool silent = true}) async {
    final token = ApiService().authToken;
    if (token == null || token.isEmpty) return;
    if (silent &&
        _callHistoryBackoffUntil != null &&
        DateTime.now().isBefore(_callHistoryBackoffUntil!)) {
      return;
    }
    if (!silent) {
      _callHistoryFailureCount = 0;
      _callHistoryBackoffUntil = null;
      _isLoadingCalls = true;
      notifyListeners();
    }
    try {
      final rows = await ApiService().getCallHistoryOrNull(
        contextType: 'social_chat',
      );
      if (rows != null) {
        _callHistory = rows;
        _callHistoryFailureCount = 0;
        _callHistoryBackoffUntil = null;
      } else {
        _callHistoryFailureCount = (_callHistoryFailureCount + 1).clamp(1, 5);
        final waitSeconds = (30 * (1 << (_callHistoryFailureCount - 1))).clamp(30, 300);
        _callHistoryBackoffUntil = DateTime.now().add(Duration(seconds: waitSeconds));
      }
    } catch (_) {
      _callHistoryFailureCount = (_callHistoryFailureCount + 1).clamp(1, 5);
      final waitSeconds = (30 * (1 << (_callHistoryFailureCount - 1))).clamp(30, 300);
      _callHistoryBackoffUntil = DateTime.now().add(Duration(seconds: waitSeconds));
    } finally {
      _isLoadingCalls = false;
      notifyListeners();
    }
  }

  Future<void> loadMyActivePenalties() async {
    try {
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/spam-penalties/me'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List) {
          _activePenalties = list
              .whereType<Map>()
              .map((e) => ActiveSpamPenalty.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> searchResidents(String query) async {
    final trimmed = query.trim();
    _lastError = null;
    if (trimmed.isEmpty) {
      clearSearch();
      return;
    }

    _isSearching = true;
    _lastSearchQuery = trimmed;
    notifyListeners();

    try {
      final encoded = Uri.encodeQueryComponent(trimmed);
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/social/residents/search?q=$encoded'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List) {
          _searchResults = list
              .whereType<Map>()
              .map((e) => ResidentPeer.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          _hasSearched = true;
          _isSearching = false;
          notifyListeners();
          return;
        }
      }
      _searchResults = [];
      _hasSearched = true;
      _lastError = _extractError(res.body, res.statusCode);
    } catch (_) {
      _searchResults = [];
      _hasSearched = true;
      _lastError = 'Không thể tìm kiếm cư dân lúc này.';
    }
    _isSearching = false;
    notifyListeners();
  }

  Future<void> loadFriendships() async {
    try {
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map ? decoded['data'] : null;
        if (data is Map) {
          List<FriendshipItem> parse(dynamic raw) => raw is List
              ? raw
                  .whereType<Map>()
                  .map((e) => FriendshipItem.fromJson(Map<String, dynamic>.from(e)))
                  .toList()
              : <FriendshipItem>[];
          _friends = parse(data['friends']);
          _incomingRequests = parse(data['incoming']);
          _outgoingRequests = parse(data['outgoing']);
          _blockedUsers = parse(data['blocked']);
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<({bool ok, String message})> sendFriendRequest(int targetUserId) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends/requests'),
        headers: _headers(json: true),
        body: jsonEncode({'targetUserId': targetUserId}),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await Future.wait([loadFriendships(), loadRooms()]);
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể gửi lời mời kết bạn.');
    }
  }

  Future<({bool ok, String message, int? roomId})> acceptFriendRequest(
    int friendshipId,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse(
          '${ApiService.baseUrl}/social/friends/$friendshipId/accept',
        ),
        headers: _headers(json: true),
        body: '{}',
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        int? roomId;
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map && decoded['roomId'] is num) {
            roomId = (decoded['roomId'] as num).toInt();
          }
        } catch (_) {}
        await Future.wait([loadFriendships(), loadRooms()]);
        return (ok: true, message: msg, roomId: roomId);
      }
      return (ok: false, message: msg, roomId: null);
    } catch (_) {
      return (ok: false, message: 'Không thể chấp nhận lời mời.', roomId: null);
    }
  }

  Future<({bool ok, String message})> declineFriendRequest(int friendshipId) =>
      rejectFriendRequest(friendshipId);

  Future<({bool ok, String message})> rejectFriendRequest(int friendshipId) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends/$friendshipId/reject'),
        headers: _headers(json: true),
        body: '{}',
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await loadFriendships();
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể từ chối lời mời.');
    }
  }

  Future<({bool ok, String message})> unfriendOrCancel(int targetUserId) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends/$targetUserId'),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await loadFriendships();
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể hủy kết bạn.');
    }
  }

  Future<({bool ok, String message})> blockUser(int targetUserId) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends/$targetUserId/block'),
        headers: _headers(json: true),
        body: '{}',
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await loadFriendships();
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể chặn tài khoản này.');
    }
  }

  Future<({bool ok, String message})> unblockUser(int targetUserId) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('${ApiService.baseUrl}/social/friends/$targetUserId/block'),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await loadFriendships();
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể bỏ chặn tài khoản này.');
    }
  }

  Future<void> loadRooms() async {
    try {
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List) {
          _rooms = list
              .whereType<Map>()
              .map((e) => ChatRoomModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<({ChatRoomModel? room, String? error})> openDirectRoom(
    int targetUserId,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/direct'),
        headers: _headers(json: true),
        body: jsonEncode({'targetUserId': targetUserId}),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map ? decoded['data'] : null;
        if (data is Map) {
          final room = ChatRoomModel.fromJson(Map<String, dynamic>.from(data));
          await loadRooms();
          final matched = _rooms.where((r) => r.roomId == room.roomId).firstOrNull;
          return (room: matched ?? room, error: null);
        }
      }
      return (room: null, error: _extractError(res.body, res.statusCode));
    } catch (_) {
      return (room: null, error: 'Không thể mở phòng trò chuyện.');
    }
  }

  Future<({ChatRoomModel? room, String? error})> createGroupRoom({
    required String name,
    required List<int> memberIds,
  }) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/group'),
        headers: _headers(json: true),
        body: jsonEncode({'name': name.trim(), 'memberIds': memberIds}),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map ? decoded['data'] : null;
        if (data is Map) {
          final room = ChatRoomModel.fromJson(Map<String, dynamic>.from(data));
          await loadRooms();
          final matched = _rooms.where((r) => r.roomId == room.roomId).firstOrNull;
          return (room: matched ?? room, error: null);
        }
      }
      return (room: null, error: _extractError(res.body, res.statusCode));
    } catch (_) {
      return (room: null, error: 'Không thể tạo nhóm chat lúc này.');
    }
  }

  /// Tìm kiếm nhanh cư dân (SĐT / email / tên đăng nhập) cho hộp thoại Thêm thành viên nhóm mà không ảnh hưởng tab Tìm kiếm chính.
  Future<List<ResidentPeer>> searchResidentsForPicker(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final encoded = Uri.encodeQueryComponent(trimmed);
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/social/residents/search?q=$encoded'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List) {
          return list
              .whereType<Map>()
              .map((e) => ResidentPeer.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<({bool ok, String message})> updateGroupInfo(
    int roomId, {
    String? name,
    String? avatarUrl,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (name != null) body['name'] = name.trim();
      if (avatarUrl != null) body['avatarUrl'] = avatarUrl.trim();
      final res = await sendApiRequest(
        method: 'PATCH',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId'),
        headers: _headers(json: true),
        body: jsonEncode(body),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await Future.wait([loadRooms(), loadRoomMessages(roomId)]);
        return (ok: true, message: msg.startsWith('Lỗi') ? 'Đã cập nhật thông tin nhóm.' : msg);
      }
      if (res.statusCode == 403) await loadMyActivePenalties();
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể cập nhật thông tin nhóm lúc này.');
    }
  }

  Future<({bool ok, String message})> updateGroupAvatarFromImage({
    required int roomId,
    required String base64OrDataUrl,
    required String fileName,
    required String contentType,
  }) async {
    try {
      final uploadRes = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/media'),
        headers: _headers(json: true),
        body: jsonEncode({
          'base64Data': base64OrDataUrl,
          'fileName': fileName,
          'contentType': contentType,
        }),
        timeout: const Duration(seconds: 40),
      );
      if (uploadRes.statusCode < 200 || uploadRes.statusCode >= 300) {
        if (uploadRes.statusCode == 403) await loadMyActivePenalties();
        return (ok: false, message: _extractError(uploadRes.body, uploadRes.statusCode));
      }
      final uploadJson = jsonDecode(uploadRes.body);
      final publicUrl = uploadJson is Map ? uploadJson['publicUrl']?.toString() : null;
      if (publicUrl == null || publicUrl.isEmpty) {
        return (ok: false, message: 'Không nhận được đường dẫn ảnh từ máy chủ.');
      }
      return await updateGroupInfo(roomId, avatarUrl: publicUrl);
    } catch (_) {
      return (ok: false, message: 'Không thể cập nhật ảnh đại diện nhóm.');
    }
  }

  Future<({bool ok, String message})> addGroupMembers(
    int roomId,
    List<int> userIds,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/members'),
        headers: _headers(json: true),
        body: jsonEncode({'userIds': userIds}),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await Future.wait([loadRooms(), loadRoomMessages(roomId)]);
        return (ok: true, message: msg.startsWith('Lỗi') ? 'Đã thêm thành viên vào nhóm.' : msg);
      }
      if (res.statusCode == 403) await loadMyActivePenalties();
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể thêm thành viên.');
    }
  }

  Future<({bool ok, String message})> removeGroupMember(
    int roomId,
    int targetUserId,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/members/$targetUserId'),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await Future.wait([loadRooms(), loadRoomMessages(roomId)]);
        return (ok: true, message: msg.startsWith('Lỗi') ? 'Đã xóa thành viên khỏi nhóm.' : msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể xóa thành viên khỏi nhóm.');
    }
  }

  Future<({bool ok, String message})> transferGroupOwner(
    int roomId,
    int targetUserId,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/transfer-owner'),
        headers: _headers(json: true),
        body: jsonEncode({'targetUserId': targetUserId}),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await Future.wait([loadRooms(), loadRoomMessages(roomId)]);
        return (ok: true, message: msg.startsWith('Lỗi') ? 'Đã chuyển quyền trưởng nhóm.' : msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể chuyển quyền trưởng nhóm.');
    }
  }

  Future<({bool ok, String message})> dissolveGroup(int roomId) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId'),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _rooms = _rooms.where((r) => r.roomId != roomId).toList();
        _messagesByRoom.remove(roomId);
        notifyListeners();
        unawaited(loadRooms());
        return (ok: true, message: msg.startsWith('Lỗi') ? 'Đã giải tán nhóm chat.' : msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể giải tán nhóm lúc này.');
    }
  }

  /// Thu hồi tin nhắn của chính mình (cập nhật lạc quan ngay trên UI rồi đồng bộ lại từ server).
  Future<({bool ok, String message})> recallMessage(
    int roomId,
    int messageId,
  ) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('${ApiService.baseUrl}/chat/messages/$messageId'),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final list = _messagesByRoom[roomId];
        if (list != null) {
          _messagesByRoom[roomId] = list
              .map(
                (m) => m.messageId == messageId
                    ? ChatMessageItem(
                        messageId: m.messageId,
                        roomId: m.roomId,
                        senderId: m.senderId,
                        senderName: m.senderName,
                        senderAvatarUrl: m.senderAvatarUrl,
                        isMine: m.isMine,
                        messageType: 'recalled',
                        content: '',
                        mediaUrl: null,
                        createdAt: m.createdAt,
                        reactions: const [],
                      )
                    : m,
              )
              .toList();
          notifyListeners();
        }
        unawaited(loadRooms());
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể thu hồi tin nhắn lúc này.');
    }
  }

  /// Thả hoặc gỡ cảm xúc (emoji reaction) cho một tin nhắn (optimistic UI + đồng bộ server).
  Future<({bool ok, String message})> toggleMessageReaction(
    int roomId,
    int messageId,
    String emoji, {
    required int currentUserId,
  }) async {
    final trimmed = emoji.trim();
    if (trimmed.isEmpty) {
      return (ok: false, message: 'Biểu tượng cảm xúc không hợp lệ.');
    }

    final previousList = _messagesByRoom[roomId];
    if (previousList != null) {
      _messagesByRoom[roomId] = previousList.map((m) {
        if (m.messageId != messageId) return m;
        final next = <ChatMessageReactionGroup>[];
        var matched = false;
        for (final g in m.reactions) {
          if (g.emoji == trimmed) {
            matched = true;
            final nextUsers = List<int>.from(g.userIds);
            if (nextUsers.contains(currentUserId)) {
              nextUsers.remove(currentUserId);
            } else {
              nextUsers.add(currentUserId);
            }
            if (nextUsers.isNotEmpty) {
              next.add(
                ChatMessageReactionGroup(
                  emoji: g.emoji,
                  count: nextUsers.length,
                  userIds: nextUsers,
                ),
              );
            }
          } else {
            next.add(g);
          }
        }
        if (!matched) {
          next.add(
            ChatMessageReactionGroup(
              emoji: trimmed,
              count: 1,
              userIds: [currentUserId],
            ),
          );
        }
        return m.copyWithReactions(next);
      }).toList();
      notifyListeners();
    }

    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse(
          '${ApiService.baseUrl}/chat/messages/$messageId/reactions',
        ),
        headers: _headers(json: true),
        body: jsonEncode({'emoji': trimmed}),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is Map) {
          final rawReactions = (decoded['data'] as Map)['reactions'];
          if (rawReactions is List) {
            final serverGroups = rawReactions
                .whereType<Map>()
                .map(
                  (r) => ChatMessageReactionGroup.fromJson(
                    Map<String, dynamic>.from(r),
                  ),
                )
                .where((r) => r.emoji.isNotEmpty && r.count > 0)
                .toList();
            applyRealtimeReactions(roomId, messageId, serverGroups);
          }
        }
        return (ok: true, message: 'Đã cập nhật cảm xúc.');
      }
      if (previousList != null) {
        _messagesByRoom[roomId] = previousList;
        notifyListeners();
      }
      return (ok: false, message: _extractError(res.body, res.statusCode));
    } catch (_) {
      if (previousList != null) {
        _messagesByRoom[roomId] = previousList;
        notifyListeners();
      }
      return (ok: false, message: 'Không thể cập nhật cảm xúc lúc này.');
    }
  }

  /// Áp dụng danh sách cảm xúc mới nhận từ server hoặc SignalR Realtime.
  void applyRealtimeReactions(
    int roomId,
    int messageId,
    List<ChatMessageReactionGroup> reactions,
  ) {
    final list = _messagesByRoom[roomId];
    if (list == null) return;
    var changed = false;
    _messagesByRoom[roomId] = list.map((m) {
      if (m.messageId != messageId) return m;
      changed = true;
      return m.copyWithReactions(reactions);
    }).toList();
    if (changed) notifyListeners();
  }

  /// Rời nhóm chat (xóa chính mình khỏi danh sách thành viên).
  Future<({bool ok, String message})> leaveGroup(int roomId, int myUserId) async {
    try {
      final res = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse(
          '${ApiService.baseUrl}/chat/rooms/$roomId/members/$myUserId',
        ),
        headers: _headers(),
      );
      final msg = _extractError(res.body, res.statusCode);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _rooms = _rooms.where((r) => r.roomId != roomId).toList();
        _messagesByRoom.remove(roomId);
        notifyListeners();
        unawaited(loadRooms());
        return (ok: true, message: msg);
      }
      return (ok: false, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể rời nhóm lúc này.');
    }
  }

  @visibleForTesting
  void setRoomMessagesForTest(int roomId, List<ChatMessageItem> messages) {
    _messagesByRoom[roomId] = List<ChatMessageItem>.from(messages);
    notifyListeners();
  }

  Future<bool> loadRoomMessages(int roomId) async {
    try {
      final res = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/messages?limit=80'),
        headers: _headers(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List) {
          _messagesByRoom[roomId] = list
              .whereType<Map>()
              .map((e) => ChatMessageItem.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          notifyListeners();
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<({bool ok, String? error})> sendTextMessage(
    int roomId,
    String content, {
    List<int>? mentionedUserIds,
    bool mentionAll = false,
  }) async {
    try {
      final payload = <String, dynamic>{
        'messageType': 'text',
        'content': content.trim(),
        if (mentionedUserIds != null && mentionedUserIds.isNotEmpty)
          'mentionedUserIds': mentionedUserIds,
        if (mentionAll) 'mentionAll': true,
      };
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/messages'),
        headers: _headers(json: true),
        body: jsonEncode(payload),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final data = decoded is Map ? decoded['data'] : null;
        if (data is Map) {
          final msg = ChatMessageItem.fromJson(Map<String, dynamic>.from(data));
          final list = List<ChatMessageItem>.from(_messagesByRoom[roomId] ?? const []);
          if (!list.any((m) => m.messageId == msg.messageId)) {
            list.add(msg);
          }
          _messagesByRoom[roomId] = list;
          notifyListeners();
          return (ok: true, error: null);
        }
      }
      if (res.statusCode == 403) {
        await loadMyActivePenalties();
      }
      return (ok: false, error: _extractError(res.body, res.statusCode));
    } catch (_) {
      return (ok: false, error: 'Không thể gửi tin nhắn lúc này.');
    }
  }

  Future<({bool ok, String? error})> uploadAndSendImage({
    required int roomId,
    required String base64OrDataUrl,
    required String fileName,
    required String contentType,
    String? caption,
  }) async {
    try {
      final uploadRes = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/media'),
        headers: _headers(json: true),
        body: jsonEncode({
          'base64Data': base64OrDataUrl,
          'fileName': fileName,
          'contentType': contentType,
        }),
        timeout: const Duration(seconds: 40),
      );
      if (uploadRes.statusCode < 200 || uploadRes.statusCode >= 300) {
        if (uploadRes.statusCode == 403) await loadMyActivePenalties();
        return (
          ok: false,
          error: _extractError(uploadRes.body, uploadRes.statusCode),
        );
      }
      final uploadJson = jsonDecode(uploadRes.body);
      final publicUrl = uploadJson is Map ? uploadJson['publicUrl']?.toString() : null;
      if (publicUrl == null || publicUrl.isEmpty) {
        return (ok: false, error: 'Không nhận được đường dẫn ảnh từ chat-media.');
      }

      final sendRes = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/messages'),
        headers: _headers(json: true),
        body: jsonEncode({
          'messageType': 'image',
          'content': caption?.trim() ?? '',
          'mediaUrl': publicUrl,
        }),
      );
      if (sendRes.statusCode >= 200 && sendRes.statusCode < 300) {
        await loadRoomMessages(roomId);
        return (ok: true, error: null);
      }
      if (sendRes.statusCode == 403) await loadMyActivePenalties();
      return (ok: false, error: _extractError(sendRes.body, sendRes.statusCode));
    } catch (_) {
      return (ok: false, error: 'Lỗi tải ảnh lên chat-media.');
    }
  }

  Future<({bool ok, String? error})> uploadAndSendVideo({
    required int roomId,
    required String base64OrDataUrl,
    required String fileName,
    required String contentType,
    String? caption,
  }) async {
    try {
      final uploadRes = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/media'),
        headers: _headers(json: true),
        body: jsonEncode({
          'base64Data': base64OrDataUrl,
          'fileName': fileName,
          'contentType': contentType,
        }),
        timeout: const Duration(seconds: 90),
      );
      if (uploadRes.statusCode < 200 || uploadRes.statusCode >= 300) {
        if (uploadRes.statusCode == 403) await loadMyActivePenalties();
        return (
          ok: false,
          error: _extractError(uploadRes.body, uploadRes.statusCode),
        );
      }
      final uploadJson = jsonDecode(uploadRes.body);
      final publicUrl = uploadJson is Map ? uploadJson['publicUrl']?.toString() : null;
      if (publicUrl == null || publicUrl.isEmpty) {
        return (ok: false, error: 'Không nhận được đường dẫn video từ chat-media.');
      }

      final sendRes = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/messages'),
        headers: _headers(json: true),
        body: jsonEncode({
          'messageType': 'video',
          'content': caption?.trim() ?? '',
          'mediaUrl': publicUrl,
        }),
      );
      if (sendRes.statusCode >= 200 && sendRes.statusCode < 300) {
        await loadRoomMessages(roomId);
        return (ok: true, error: null);
      }
      if (sendRes.statusCode == 403) await loadMyActivePenalties();
      return (ok: false, error: _extractError(sendRes.body, sendRes.statusCode));
    } catch (_) {
      return (ok: false, error: 'Lỗi tải video lên chat-media (tối đa 20MB).');
    }
  }

  Future<({bool ok, String? error})> startRoomCall(
    int roomId, {
    required bool isVideo,
  }) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/chat/rooms/$roomId/call'),
        headers: _headers(json: true),
        body: jsonEncode({'isVideo': isVideo}),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await loadRoomMessages(roomId);
        return (ok: true, error: null);
      }
      if (res.statusCode == 403) await loadMyActivePenalties();
      return (ok: false, error: _extractError(res.body, res.statusCode));
    } catch (_) {
      return (ok: false, error: 'Không thể khởi tạo cuộc gọi.');
    }
  }

  /// Admin/Quản lý áp dụng lệnh phạt linh hoạt từ Flutter App
  Future<({bool ok, String message})> issueSpamPenalty({
    required int userId,
    required String scope,
    required String durationPreset,
    int? customHours,
    required String reason,
    int? incidentId,
  }) async {
    try {
      final res = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('${ApiService.baseUrl}/admin/spam-penalties'),
        headers: _headers(json: true),
        body: jsonEncode({
          'userId': userId,
          'scope': scope,
          'durationPreset': durationPreset,
          'customHours': customHours,
          'reason': reason.trim(),
          'incidentId': incidentId,
        }),
      );
      final msg = _extractError(res.body, res.statusCode);
      return (ok: res.statusCode >= 200 && res.statusCode < 300, message: msg);
    } catch (_) {
      return (ok: false, message: 'Không thể áp dụng lệnh khóa spam.');
    }
  }
}
