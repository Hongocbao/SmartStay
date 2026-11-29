import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/ticket_model.dart';
import '../services/mock_data_service.dart';
import '../services/supabase_direct_service.dart';
import '../services/api_service.dart';

class TicketProvider extends ChangeNotifier {
  final MockDataService _mock = MockDataService();
  final SupabaseDirectService _supabase = SupabaseDirectService();

  List<TicketModel> _tickets = [];
  bool _isLoading = false;

  List<TicketModel> get tickets => _tickets;
  bool get isLoading => _isLoading;

  TicketModel? get activeTicket {
    try {
      return _tickets.firstWhere(
        (t) => t.status == 'Đang sửa' || t.status == 'Chờ xử lý',
      );
    } catch (_) {
      return null;
    }
  }

  TicketProvider() {
    loadTickets();
    syncTicketsFromCloud();
  }

  void loadTickets() {
    _tickets = List.from(_mock.tickets);
    notifyListeners();
  }

  /// Đồng bộ danh sách phiếu sự cố từ Supabase (Phương án A) / Web Admin (smartstay-admin)
  Future<void> syncTicketsFromCloud() async {
    final api = ApiService();
    if (api.authToken == null || api.authToken!.isEmpty) return;
    final incidents = await api.getIncidents();
    final synced = <TicketModel>[];
    for (final item in incidents) {
      final id = (item['incidentId'] as num?)?.toInt() ?? 0;
      final code = (item['ticketCode'] ?? '').toString();
      final severity = (item['severity'] ?? 'Normal').toString();
      final normalizedStatus = (item['status'] ?? 'Open').toString();
      final status = switch (normalizedStatus) {
        'InProgress' => 'Đang sửa',
        'Resolved' => 'Hoàn thành',
        'Rejected' => 'Từ chối',
        'Spam' => 'Từ chối',
        _ => 'Chờ xử lý',
      };
      if (id <= 0 || code.isEmpty) continue;
      final rawMedia = item['mediaItems'];
      final media = rawMedia is List
          ? rawMedia
                .whereType<Map>()
                .map((entry) {
                  final data = Map<String, dynamic>.from(entry);
                  final type = (data['mediaType'] ?? '')
                      .toString()
                      .toLowerCase();
                  return TicketImageModel(
                    imageId: (data['mediaId'] as num?)?.toInt() ?? 0,
                    mediaUrl: (data['url'] ?? '').toString(),
                    imageType: type.contains('video')
                        ? 'VideoSuCo'
                        : 'TruocSuaChua',
                  );
                })
                .where((entry) => entry.mediaUrl.isNotEmpty)
                .toList()
          : <TicketImageModel>[];
      synced.add(
        TicketModel(
          ticketId: id,
          reporterUserId: (item['reporterUserId'] as num?)?.toInt(),
          ticketCode: code,
          roomCode: (item['roomCode'] ?? '').toString(),
          categoryName: (item['categoryName'] ?? 'Bảo trì').toString(),
          title: (item['title'] ?? '').toString(),
          description: (item['description'] ?? '').toString(),
          priority: severity == 'Critical'
              ? 'Khẩn cấp'
              : severity == 'Urgent'
              ? 'Cao'
              : 'Trung bình',
          status: status,
          createdAt:
              DateTime.tryParse(
                (item['createdAtUtc'] ?? '').toString(),
              )?.toLocal() ??
              DateTime.now(),
          images: media,
        ),
      );
    }
    _tickets = synced;
    notifyListeners();
  }

  TicketModel? getTicketById(int ticketId) {
    try {
      return _tickets.firstWhere((t) => t.ticketId == ticketId);
    } catch (_) {
      return null;
    }
  }

  /// Tạo phiếu sự cố mới (loại bỏ dữ liệu tĩnh cố định)
  Future<bool> createTicket({
    required String categoryName,
    required String title,
    required String description,
    required String priority,
    String? roomCode,
    String? authorName,
    String? imageUrl,
    String? videoUrl,
    Uint8List? imageBytes,
    Uint8List? videoBytes,
    String? imageFileName,
    String? videoFileName,
    String? imageContentType,
    String? videoContentType,
  }) async {
    _isLoading = true;
    notifyListeners();

    final api = ApiService();
    if (api.authToken == null || api.authToken!.isEmpty) {
      _isLoading = false;
      notifyListeners();
      return false;
    }

    final severity = priority == 'Khẩn cấp'
        ? 'Critical'
        : priority == 'Cao'
        ? 'Urgent'
        : 'Normal';
    var persistedImageUrl = imageUrl;
    var persistedVideoUrl = videoUrl;
    if (imageBytes != null && imageBytes.isNotEmpty) {
      persistedImageUrl = await api.uploadIncidentMedia(
        base64Data: base64Encode(imageBytes),
        fileName: imageFileName ?? 'incident-image.jpg',
        contentType: imageContentType ?? 'image/jpeg',
      );
      if (persistedImageUrl == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
    } else if (persistedImageUrl?.startsWith('data:') == true) {
      final match = RegExp(
        r'^data:([^;]+);base64,(.+)$',
        dotAll: true,
      ).firstMatch(persistedImageUrl!);
      if (match == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
      persistedImageUrl = await api.uploadIncidentMedia(
        base64Data: match.group(2)!,
        fileName: imageFileName ?? 'incident-image.jpg',
        contentType: match.group(1)!,
      );
      if (persistedImageUrl == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
    }
    if (videoBytes != null && videoBytes.isNotEmpty) {
      persistedVideoUrl = await api.uploadIncidentMedia(
        base64Data: base64Encode(videoBytes),
        fileName: videoFileName ?? 'incident-video.mp4',
        contentType: videoContentType ?? 'video/mp4',
      );
      if (persistedVideoUrl == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
    } else if (persistedVideoUrl?.startsWith('data:') == true) {
      final match = RegExp(
        r'^data:([^;]+);base64,(.+)$',
        dotAll: true,
      ).firstMatch(persistedVideoUrl!);
      if (match == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
      persistedVideoUrl = await api.uploadIncidentMedia(
        base64Data: match.group(2)!,
        fileName: videoFileName ?? 'incident-video.mp4',
        contentType: match.group(1)!,
      );
      if (persistedVideoUrl == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }
    } else if (persistedVideoUrl != null &&
        !persistedVideoUrl.startsWith('https://')) {
      _isLoading = false;
      notifyListeners();
      return false;
    }

    final response = await api.createIncident(
      title: title,
      description: description,
      severity: severity,
      imageUrl: persistedImageUrl,
      videoUrl: persistedVideoUrl,
    );
    final data = response?['data'];
    if (response?['success'] != true || data is! Map) {
      _isLoading = false;
      notifyListeners();
      return false;
    }

    final effectiveRoom = (roomCode != null && roomCode.isNotEmpty)
        ? roomCode
        : 'P.305';
    final effectiveAuthor = (authorName != null && authorName.isNotEmpty)
        ? authorName
        : 'Cư dân';
    final newTicketId = (data['incidentId'] as num?)?.toInt() ?? 0;
    if (newTicketId <= 0) {
      _isLoading = false;
      notifyListeners();
      return false;
    }
    final now = DateTime.now();
    final mediaList = <TicketImageModel>[
      if (persistedImageUrl != null && persistedImageUrl.isNotEmpty)
        TicketImageModel(
          imageId: DateTime.now().millisecondsSinceEpoch % 1000,
          mediaUrl: persistedImageUrl,
          imageType: 'TruocSuaChua',
        ),
      if (persistedVideoUrl != null && persistedVideoUrl.isNotEmpty)
        TicketImageModel(
          imageId: (DateTime.now().millisecondsSinceEpoch % 1000) + 1,
          mediaUrl: persistedVideoUrl,
          imageType: 'VideoSuCo',
        ),
    ];

    final newTicket = TicketModel(
      ticketId: newTicketId,
      reporterUserId: (data['reporterUserId'] as num?)?.toInt(),
      ticketCode: (data['ticketCode'] ?? '').toString(),
      roomCode: (data['roomCode'] ?? effectiveRoom).toString(),
      categoryName: (data['categoryName'] ?? categoryName).toString(),
      technicianName: null, // Ban Quản lý sẽ phân công sau
      title: title,
      description: description,
      priority: (data['severity'] ?? severity) == 'Critical'
          ? 'Khẩn cấp'
          : (data['severity'] ?? severity) == 'Urgent'
          ? 'Cao'
          : 'Trung bình',
      status: 'Chờ xử lý',
      createdAt: now,
      images: mediaList,
      comments: const [],
      activityLogs: [
        TicketActivityLogModel(
          logId: 1,
          action: 'Tạo phiếu sự cố',
          actorName: effectiveAuthor,
          note: 'Mức độ ưu tiên: $priority',
          timestamp: now,
        ),
      ],
    );

    _tickets.insert(0, newTicket);
    _isLoading = false;
    notifyListeners();
    return true;
  }

  Future<bool> loadComments(int ticketId) async {
    final api = ApiService();
    final rows = await api.getIncidentComments(ticketId);
    if (api.lastErrorMessage != null) return false;
    final index = _tickets.indexWhere((ticket) => ticket.ticketId == ticketId);
    if (index < 0) return false;
    final parsed = rows
        .map(
          (row) => TicketCommentModel(
            commentId: (row['commentId'] as num?)?.toInt() ?? 0,
            authorName: (row['authorName'] ?? '').toString(),
            content: (row['content'] ?? '').toString(),
            createdAt:
                DateTime.tryParse(
                  (row['createdAt'] ?? '').toString(),
                )?.toLocal() ??
                DateTime.now(),
            isFromResident: row['isFromResident'] == true,
          ),
        )
        .toList();
    _tickets[index] = _tickets[index].copyWith(comments: parsed);
    notifyListeners();
    return true;
  }

  Future<bool> addComment(
    int ticketId,
    String content, {
    String? authorName,
    bool isResident = true,
  }) async {
    final response = await ApiService().postIncidentComment(
      ticketId,
      content.trim(),
    );
    final data = response?['data'];
    if (response?['success'] != true || data is! Map) return false;
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final newComment = TicketCommentModel(
        commentId: (data['commentId'] as num?)?.toInt() ?? 0,
        authorName: (data['authorName'] ?? '').toString(),
        content: (data['content'] ?? '').toString(),
        createdAt:
            DateTime.tryParse(
              (data['createdAt'] ?? '').toString(),
            )?.toLocal() ??
            DateTime.now(),
        isFromResident: data['isFromResident'] == true,
      );

      final updatedComments = List<TicketCommentModel>.from(t.comments)
        ..add(newComment);
      _tickets[index] = t.copyWith(comments: updatedComments);
      notifyListeners();
    }
    return true;
  }

  Future<void> rateTicket(int ticketId, int rating, String comment) async {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final log = TicketActivityLogModel(
        logId: DateTime.now().millisecondsSinceEpoch % 10000,
        action: 'Đánh giá chất lượng',
        actorName: 'Cư dân',
        note: 'Đã chấm $rating★: $comment',
        timestamp: DateTime.now(),
      );

      _tickets[index] = t.copyWith(
        rating: rating,
        ratingComment: comment,
        activityLogs: List<TicketActivityLogModel>.from(t.activityLogs)
          ..add(log),
      );
      notifyListeners();
    }
  }

  /// Phân công kỹ thuật viên (Đúng đặc tả: Giữ nguyên "Chờ xử lý", KHÔNG tự ý chuyển sang "Đang sửa")
  void assignTechnician(
    int ticketId,
    String techName, {
    String assignerName = 'Quản lý vận hành',
  }) {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final log = TicketActivityLogModel(
        logId: DateTime.now().millisecondsSinceEpoch % 10000,
        action: 'Phân công kỹ thuật viên',
        actorName: assignerName,
        note: 'Đã giao phụ trách cho KTV $techName',
        timestamp: DateTime.now(),
      );

      _tickets[index] = t.copyWith(
        technicianName: techName,
        // Giữ nguyên trạng thái Chờ xử lý cho đến khi KTV có mặt bấm Bắt đầu
        activityLogs: List<TicketActivityLogModel>.from(t.activityLogs)
          ..add(log),
      );
      notifyListeners();
      _supabase.syncTicket(
        ticketCode: t.ticketCode,
        roomCode: t.roomCode,
        title: t.title,
        description: '${t.description} (KTV: $techName)',
        priority: t.priority,
        status: t.status,
      );
    }
  }

  /// Kỹ thuật viên bấm Bắt đầu sửa chữa (Chuyển sang "Đang sửa" và ghi nhận audit log)
  void startRepair(int ticketId, {String? technicianName}) {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final actor = technicianName ?? t.technicianName ?? 'Kỹ thuật viên';
      final log = TicketActivityLogModel(
        logId: DateTime.now().millisecondsSinceEpoch % 10000,
        action: 'Bắt đầu sửa chữa',
        actorName: actor,
        note: 'Kỹ thuật viên đã có mặt tại hiện trường và bắt đầu xử lý sự cố',
        timestamp: DateTime.now(),
      );

      _tickets[index] = t.copyWith(
        status: 'Đang sửa',
        activityLogs: List<TicketActivityLogModel>.from(t.activityLogs)
          ..add(log),
      );
      notifyListeners();
      _supabase.syncTicket(
        ticketCode: t.ticketCode,
        roomCode: t.roomCode,
        title: t.title,
        description: t.description,
        priority: t.priority,
        status: 'Đang sửa',
      );
    }
  }

  /// Kỹ thuật viên / Quản lý bấm Hoàn thành (Cập nhật vật tư, thời gian hoàn thành & ghi log)
  void completeRepair(
    int ticketId, {
    double? materialCost,
    String? note,
    String? technicianName,
  }) {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final actor = technicianName ?? t.technicianName ?? 'Kỹ thuật viên';
      final log = TicketActivityLogModel(
        logId: DateTime.now().millisecondsSinceEpoch % 10000,
        action: 'Hoàn thành sửa chữa',
        actorName: actor,
        note:
            note ??
            (materialCost != null && materialCost > 0
                ? 'Đã thay thế linh kiện (Chi phí vật tư: ${materialCost.round()} đ)'
                : 'Đã khắc phục xong sự cố, nghiệm thu tốt'),
        timestamp: DateTime.now(),
      );

      _tickets[index] = t.copyWith(
        status: 'Hoàn thành',
        completedAt: DateTime.now(),
        materialCost: materialCost ?? 0.0,
        activityLogs: List<TicketActivityLogModel>.from(t.activityLogs)
          ..add(log),
      );
      notifyListeners();
      _supabase.syncTicket(
        ticketCode: t.ticketCode,
        roomCode: t.roomCode,
        title: t.title,
        description: t.description,
        priority: t.priority,
        status: 'Hoàn thành',
      );
    }
  }

  /// Cập nhật trạng thái trực tiếp
  void applyIncidentStatus(int ticketId, String status) {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index < 0) return;
    _tickets[index] = _tickets[index].copyWith(status: status);
    notifyListeners();
  }

  void updateTicketStatus(
    int ticketId,
    String newStatus, {
    String actorName = 'Hệ thống',
    String? note,
  }) {
    final index = _tickets.indexWhere((t) => t.ticketId == ticketId);
    if (index != -1) {
      final t = _tickets[index];
      final log = TicketActivityLogModel(
        logId: DateTime.now().millisecondsSinceEpoch % 10000,
        action: 'Chuyển trạng thái sang $newStatus',
        actorName: actorName,
        note: note,
        timestamp: DateTime.now(),
      );

      _tickets[index] = t.copyWith(
        status: newStatus,
        completedAt: newStatus == 'Hoàn thành' ? DateTime.now() : t.completedAt,
        activityLogs: List<TicketActivityLogModel>.from(t.activityLogs)
          ..add(log),
      );
      notifyListeners();
      _supabase.syncTicket(
        ticketCode: t.ticketCode,
        roomCode: t.roomCode,
        title: t.title,
        description: t.description,
        priority: t.priority,
        status: newStatus,
      );
    }
  }
}
