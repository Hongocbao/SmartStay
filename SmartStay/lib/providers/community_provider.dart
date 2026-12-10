import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/announcement_model.dart';
import '../services/api_service.dart';
import '../services/mock_data_service.dart';
import '../services/supabase_direct_service.dart';

class CommunityProvider extends ChangeNotifier {
  final MockDataService _mock = MockDataService();
  final SupabaseDirectService _supabase = SupabaseDirectService();
  final ApiService _api = ApiService();

  List<AnnouncementModel> _announcements = [];
  List<EventModel> _events = [];

  List<AnnouncementModel> get announcements => _announcements;
  List<EventModel> get events => _events;

  CommunityProvider() {
    loadData();
    syncAnnouncementsFromCloud();
  }

  void loadData() {
    _announcements = List.from(_mock.announcements);
    _events = List.from(_mock.events);
    notifyListeners();
  }

  /// Đồng bộ Thông báo & Sự kiện thật từ Supabase (/api/community/*), fallback snapshot khi chưa đăng nhập
  Future<void> syncAnnouncementsFromCloud() async {
    final token = _api.authToken;
    if (token != null && token.isNotEmpty) {
      final serverNotices = await _api.getCommunityAnnouncements();
      if (serverNotices != null && serverNotices.isNotEmpty) {
        _announcements = serverNotices.map((item) {
          final id = (item['id'] as num?)?.toInt() ?? 0;
          return AnnouncementModel(
            announcementId: id,
            title: (item['title'] ?? '').toString(),
            content: (item['content'] ?? '').toString(),
            scope: (item['scope'] ?? 'Toàn tòa nhà').toString(),
            createdAt:
                DateTime.tryParse((item['createdAt'] ?? '').toString()) ??
                    DateTime.now(),
            isImportant: item['isImportant'] == true,
          );
        }).toList();
      }

      final serverEvents = await _api.getCommunityEvents();
      if (serverEvents != null && serverEvents.isNotEmpty) {
        _events = serverEvents.map((ev) {
          final start =
              DateTime.tryParse((ev['startTime'] ?? '').toString()) ??
                  DateTime.now().add(const Duration(days: 3));
          final end =
              DateTime.tryParse((ev['endTime'] ?? '').toString()) ??
                  start.add(const Duration(hours: 3));
          final deadline =
              DateTime.tryParse((ev['registrationDeadline'] ?? '').toString()) ??
                  start.subtract(const Duration(hours: 6));
          return EventModel(
            eventId: (ev['id'] as num?)?.toInt() ?? 0,
            title: (ev['title'] ?? '').toString(),
            description: (ev['description'] ?? '').toString(),
            location: (ev['location'] ?? '').toString(),
            startTime: start,
            endTime: end,
            registrationDeadline: deadline,
            maxParticipants: (ev['maxParticipants'] as num?)?.toInt() ?? 60,
            currentParticipants:
                (ev['currentParticipants'] as num?)?.toInt() ?? 0,
            isRegistered: ev['isRegistered'] == true,
          );
        }).toList();
      }
      notifyListeners();
      return;
    }

    final snapshot = await _supabase.fetchUnifiedSnapshot();
    if (snapshot == null) return;
    final rawList = snapshot['thongBaos'];
    if (rawList is! List || rawList.isEmpty) return;

    bool changed = false;
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = (item['maThongBao'] ?? item['MaThongBao'] ?? 0) as num;
      final title = (item['tieuDe'] ?? item['TieuDe'] ?? '').toString().trim();
      final content = (item['noiDung'] ?? item['NoiDung'] ?? '').toString().trim();
      final scope = (item['phamViNhan'] ?? item['PhamViNhan'] ?? 'Toàn tòa nhà').toString();
      final urgent = (item['laKhanCap'] ?? item['LaKhanCap']) == true;
      final createdRaw = (item['thoiDiemCongBo'] ?? item['ThoiDiemCongBo'] ?? '').toString();

      if (title.isEmpty) continue;
      final exists = _announcements.any(
        (a) => a.announcementId == id.toInt() || a.title.toLowerCase() == title.toLowerCase(),
      );
      if (!exists) {
        _announcements.insert(
          0,
          AnnouncementModel(
            announcementId: id.toInt() > 0 ? id.toInt() : DateTime.now().millisecondsSinceEpoch % 100000,
            title: title,
            content: content,
            scope: scope,
            createdAt: DateTime.tryParse(createdRaw) ?? DateTime.now(),
            isImportant: urgent,
          ),
        );
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void toggleEventRegistration(int eventId) {
    final index = _events.indexWhere((e) => e.eventId == eventId);
    if (index != -1) {
      final ev = _events[index];
      final newRegistered = !ev.isRegistered;
      final newCount = (ev.currentParticipants + (newRegistered ? 1 : -1)).clamp(0, ev.maxParticipants);

      _events[index] = ev.copyWith(
        isRegistered: newRegistered,
        currentParticipants: newCount,
      );
      notifyListeners();

      if (_api.authToken != null && _api.authToken!.isNotEmpty) {
        unawaited(_api.toggleCommunityEventRsvp(eventId).then((res) {
          if (res != null && res['success'] == true) {
            final idx = _events.indexWhere((e) => e.eventId == eventId);
            if (idx != -1) {
              _events[idx] = _events[idx].copyWith(
                isRegistered: res['isRegistered'] == true,
                currentParticipants:
                    (res['currentParticipants'] as num?)?.toInt() ?? newCount,
              );
              notifyListeners();
            }
          }
        }));
      }
    }
  }

  /// Phát sóng thông báo mới & lưu bền vững xuống bảng ThongBao trên Supabase
  void broadcastAnnouncement({
    required String title,
    required String content,
    required String scope,
    required bool isImportant,
  }) {
    final tempId = DateTime.now().millisecondsSinceEpoch % 100000;
    final newItem = AnnouncementModel(
      announcementId: tempId,
      title: title.trim(),
      content: content.trim(),
      scope: scope,
      createdAt: DateTime.now(),
      isImportant: isImportant,
    );
    _announcements.insert(0, newItem);
    notifyListeners();

    if (_api.authToken != null && _api.authToken!.isNotEmpty) {
      unawaited(
        _api
            .createCommunityAnnouncement(
              title: title.trim(),
              content: content.trim(),
              scope: scope,
              isImportant: isImportant,
            )
            .then((res) {
              final item = res?['item'];
              if (item is Map && item['id'] is num) {
                final idx = _announcements.indexWhere((a) => a.announcementId == tempId);
                if (idx != -1) {
                  _announcements[idx] = AnnouncementModel(
                    announcementId: (item['id'] as num).toInt(),
                    title: (item['title'] ?? title.trim()).toString(),
                    content: (item['content'] ?? content.trim()).toString(),
                    scope: (item['scope'] ?? scope).toString(),
                    createdAt: DateTime.tryParse((item['createdAt'] ?? '').toString()) ?? DateTime.now(),
                    isImportant: item['isImportant'] == true,
                  );
                  notifyListeners();
                }
              }
            }),
      );
    } else {
      _supabase.syncNotice(
        title: title.trim(),
        content: content.trim(),
        scope: scope,
        isImportant: isImportant,
      );
    }
  }

  void deleteAnnouncement(int announcementId) {
    _announcements.removeWhere((a) => a.announcementId == announcementId);
    notifyListeners();
    if (_api.authToken != null && _api.authToken!.isNotEmpty) {
      unawaited(_api.deleteCommunityAnnouncement(announcementId));
    }
  }

  /// Tạo sự kiện cộng đồng nội khu mới & lưu thật xuống bảng community_events
  void createEvent({
    required String title,
    required String description,
    required String location,
    required DateTime startTime,
    required int maxParticipants,
  }) {
    final tempId = DateTime.now().millisecondsSinceEpoch % 100000;
    final newEvent = EventModel(
      eventId: tempId,
      title: title.trim(),
      description: description.trim(),
      location: location.trim(),
      startTime: startTime,
      endTime: startTime.add(const Duration(hours: 3)),
      registrationDeadline: startTime.subtract(const Duration(hours: 6)),
      maxParticipants: maxParticipants,
      currentParticipants: 0,
      isRegistered: false,
    );
    _events.insert(0, newEvent);
    notifyListeners();

    if (_api.authToken != null && _api.authToken!.isNotEmpty) {
      unawaited(
        _api.createCommunityEvent({
          'title': title.trim(),
          'description': description.trim(),
          'location': location.trim(),
          'startTime': startTime.toUtc().toIso8601String(),
          'endTime': startTime.add(const Duration(hours: 3)).toUtc().toIso8601String(),
          'registrationDeadline': startTime.subtract(const Duration(hours: 6)).toUtc().toIso8601String(),
          'maxParticipants': maxParticipants,
        }).then((res) {
          final item = res?['item'];
          if (item is Map && item['id'] is num) {
            final idx = _events.indexWhere((e) => e.eventId == tempId);
            if (idx != -1) {
              _events[idx] = EventModel(
                eventId: (item['id'] as num).toInt(),
                title: (item['title'] ?? title.trim()).toString(),
                description: (item['description'] ?? description.trim()).toString(),
                location: (item['location'] ?? location.trim()).toString(),
                startTime: startTime,
                endTime: startTime.add(const Duration(hours: 3)),
                registrationDeadline: startTime.subtract(const Duration(hours: 6)),
                maxParticipants: maxParticipants,
                currentParticipants: 0,
                isRegistered: false,
              );
              notifyListeners();
            }
          }
        }),
      );
    }
  }

  /// Xuất danh sách điểm danh cư dân tham gia sự kiện (Excel/CSV)
  String exportEventAttendanceCsv(EventModel event) {
    final sb = StringBuffer();
    sb.writeln('STT,Họ và Tên Cư Dân,Phòng,Số Điện Thoại,Trạng Thái Đăng Ký,Điểm Danh');
    final sampleResidents = [
      ['1', 'Hồ Ngọc Bảo', 'P.305', '0901234567', 'Đã đăng ký', 'Có mặt'],
      ['2', 'Nguyễn Dương Bảo', 'P.201', '0902234567', 'Đã đăng ký', 'Có mặt'],
      ['3', 'Trần Hoàng Gia Bảo', 'P.401', '0903234567', 'Đã đăng ký', 'Chưa điểm danh'],
      ['4', 'Trần Văn Nam', 'P.301', '0912345678', 'Đã đăng ký', 'Có mặt'],
      ['5', 'Lê Thị Thu', 'P.103', '0934567890', 'Đã đăng ký', 'Có mặt'],
    ];
    for (final r in sampleResidents) {
      sb.writeln('${r[0]},"${r[1]}",${r[2]},${r[3]},"${r[4]}","${r[5]}"');
    }
    return sb.toString();
  }
}
