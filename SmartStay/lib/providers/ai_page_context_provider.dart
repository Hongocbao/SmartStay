import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../services/local_storage_service.dart';

class AiSelectedEntity {
  final String type; // room | invoice | incident | booking | contract
  final String code;
  final String label;

  const AiSelectedEntity({
    required this.type,
    required this.code,
    this.label = '',
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'code': code,
        if (label.isNotEmpty) 'label': label,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiSelectedEntity &&
          type == other.type &&
          code == other.code &&
          label == other.label;

  @override
  int get hashCode => Object.hash(type, code, label);
}

class AiVisibleMetric {
  final String label;
  final String value;

  const AiVisibleMetric({required this.label, required this.value});

  Map<String, dynamic> toJson() => {'label': label, 'value': value};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiVisibleMetric && label == other.label && value == other.value;

  @override
  int get hashCode => Object.hash(label, value);
}

class AiMentionOption {
  final String tag;
  final String label;
  final String category;

  const AiMentionOption({
    required this.tag,
    required this.label,
    required this.category,
  });
}

class AiPageContextSnapshot {
  final String route;
  final String pageTitle;
  final String activeTab;
  final Map<String, String> activeFilters;
  final AiSelectedEntity? selectedEntity;
  final List<AiVisibleMetric> visibleMetrics;
  final bool isPrivateScreen;

  const AiPageContextSnapshot({
    this.route = '/Home/Index',
    this.pageTitle = 'Tổng quan',
    this.activeTab = '',
    this.activeFilters = const {},
    this.selectedEntity,
    this.visibleMetrics = const [],
    this.isPrivateScreen = false,
  });

  String get fingerprint => jsonEncode({
        'r': route,
        't': pageTitle,
        'tab': activeTab,
        'f': activeFilters,
        'e': selectedEntity?.toJson(),
        'm': visibleMetrics.map((e) => e.toJson()).toList(),
        'p': isPrivateScreen,
      });
}

/// Theo dõi tự động màn hình/tab/phòng/đối tượng đang xem trên Flutter (Web & Mobile)
/// để gửi kèm `pageContext` (< 2KB JSON, ẩn tuyệt đối mật khẩu/token/social_chat)
/// lên `POST /api/tro-ly/chat` và tự đổi 3 câu hỏi gợi ý theo đúng ngữ cảnh.
class AiPageContextProvider extends ChangeNotifier {
  static const int _maxJsonBytes = 1980;
  static const String _kModeStorageKey = 'smartstay_ai_answer_mode_v1';
  static const String _kDockedStorageKey = 'smartstay_ai_docked_panel_v1';

  static final RegExp _sensitiveKeyRe = RegExp(
    r'(password|passwd|pwd|secret|token|apikey|api_key|bearer|jwt|authorization|cookie|credential|antiforgery|private_key|social_chat|socialchat)',
    caseSensitive: false,
  );
  static final RegExp _secretValueRe = RegExp(
    r'(Bearer\s+[A-Za-z0-9\-._~+/]+=*|eyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}|AIza[0-9A-Za-z\-_]{20,}|AQ\.[0-9A-Za-z\-_.]{12,}|sb_secret_[0-9A-Za-z\-_]+)',
    caseSensitive: false,
  );

  AiPageContextSnapshot _snapshot = const AiPageContextSnapshot();
  AiSelectedEntity? _detailEntityOverride;
  bool _sharePageContext = true;
  String _mode = 'auto'; // auto | deep | quick
  bool _isPanelOpen = false;
  bool _useDockedSidePanel = true;
  final List<String> _attachedMentions = [];
  String _lastFingerprint = '';

  AiPageContextProvider() {
    final savedMode = LocalStorageService.getString(_kModeStorageKey);
    if (savedMode == 'auto' || savedMode == 'deep' || savedMode == 'quick') {
      _mode = savedMode!;
    }
    final savedDock = LocalStorageService.getString(_kDockedStorageKey);
    if (savedDock == '0') {
      _useDockedSidePanel = false;
    }
  }

  AiPageContextSnapshot get snapshot => _snapshot;
  AiSelectedEntity? get activeSelectedEntity =>
      _snapshot.isPrivateScreen ? null : (_detailEntityOverride ?? _snapshot.selectedEntity);
  bool get sharePageContext => _sharePageContext && !_snapshot.isPrivateScreen;
  bool get rawSharePreference => _sharePageContext;
  String get mode => _mode;
  bool get isPanelOpen => _isPanelOpen;
  bool get useDockedSidePanel => _useDockedSidePanel;
  List<String> get attachedMentions => List.unmodifiable(_attachedMentions);

  static String modeLabel(String mode) => switch (mode) {
        'deep' => 'Phân tích sâu',
        'quick' => 'Chỉ tóm tắt nhanh',
        _ => 'Tự động',
      };

  static String _cleanText(String? raw, int maxLen) {
    if (raw == null || raw.trim().isEmpty) return '';
    var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(_secretValueRe, '[REDACTED]');
    if (s.length > maxLen) {
      s = '${s.substring(0, maxLen - 1).trim()}…';
    }
    return s;
  }

  static bool _isSensitive(String text) =>
      text.isNotEmpty && _sensitiveKeyRe.hasMatch(text);

  static bool _isPrivateRoute(String route) {
    final lower = route.toLowerCase();
    return lower.contains('social_chat') ||
        lower.contains('/social') ||
        lower.contains('nhan-tin');
  }

  void updateScreenContext({
    required String route,
    required String pageTitle,
    String activeTab = '',
    Map<String, String> activeFilters = const {},
    AiSelectedEntity? selectedEntity,
    List<AiVisibleMetric> visibleMetrics = const [],
    bool isPrivateScreen = false,
  }) {
    final privateFlag = isPrivateScreen || _isPrivateRoute(route);
    final safeFilters = <String, String>{};
    if (!privateFlag) {
      for (final entry in activeFilters.entries.take(6)) {
        final k = _cleanText(entry.key, 32);
        final v = _cleanText(entry.value, 60);
        if (k.isEmpty || v.isEmpty || _isSensitive(k) || _isSensitive(v)) continue;
        safeFilters[k] = v;
      }
    }

    final safeMetrics = <AiVisibleMetric>[];
    if (!privateFlag) {
      for (final m in visibleMetrics.take(8)) {
        final l = _cleanText(m.label, 44);
        final v = _cleanText(m.value, 56);
        if (l.isEmpty || v.isEmpty || _isSensitive(l) || _isSensitive(v)) continue;
        safeMetrics.add(AiVisibleMetric(label: l, value: v));
      }
    }

    AiSelectedEntity? safeEntity;
    if (!privateFlag && selectedEntity != null) {
      final t = _cleanText(selectedEntity.type, 24).toLowerCase();
      final c = _cleanText(selectedEntity.code, 40);
      final l = _cleanText(selectedEntity.label, 72);
      if (c.isNotEmpty && !_isSensitive(t) && !_isSensitive(c) && !_isSensitive(l)) {
        safeEntity = AiSelectedEntity(type: t, code: c, label: l);
      }
    }

    final next = AiPageContextSnapshot(
      route: privateFlag ? '' : _cleanText(route, 110),
      pageTitle: privateFlag ? '' : _cleanText(pageTitle, 80),
      activeTab: privateFlag ? '' : _cleanText(activeTab, 48),
      activeFilters: safeFilters,
      selectedEntity: safeEntity,
      visibleMetrics: safeMetrics,
      isPrivateScreen: privateFlag,
    );

    final fp = next.fingerprint;
    if (fp == _lastFingerprint) return;
    _lastFingerprint = fp;
    _snapshot = next;
    // Khi chuyển sang màn hình tin nhắn riêng tư, tự động đóng panel để không che nút Gửi
    if (privateFlag && _isPanelOpen) {
      _isPanelOpen = false;
    }
    notifyListeners();
  }

  void setSelectedEntity(AiSelectedEntity? entity) {
    if (_snapshot.isPrivateScreen) return;
    if (entity == _detailEntityOverride) return;
    if (entity == null) {
      _detailEntityOverride = null;
      notifyListeners();
      return;
    }
    final t = _cleanText(entity.type, 24).toLowerCase();
    final c = _cleanText(entity.code, 40);
    final l = _cleanText(entity.label, 72);
    if (c.isEmpty || _isSensitive(t) || _isSensitive(c) || _isSensitive(l)) return;
    _detailEntityOverride = AiSelectedEntity(type: t, code: c, label: l);
    notifyListeners();
  }

  void clearSelectedEntity([String? expectedCode]) {
    if (_detailEntityOverride == null) return;
    if (expectedCode != null && _detailEntityOverride!.code != expectedCode) return;
    _detailEntityOverride = null;
    notifyListeners();
  }

  void setSharePageContext(bool value) {
    if (_sharePageContext == value) return;
    _sharePageContext = value;
    notifyListeners();
  }

  void setMode(String nextMode) {
    final normalized = (nextMode == 'deep' || nextMode == 'quick') ? nextMode : 'auto';
    if (_mode == normalized) return;
    _mode = normalized;
    LocalStorageService.setString(_kModeStorageKey, normalized);
    notifyListeners();
  }

  void setPanelOpen(bool open) {
    if (_snapshot.isPrivateScreen && open) return;
    if (_isPanelOpen == open) return;
    _isPanelOpen = open;
    notifyListeners();
  }

  void togglePanelOpen() => setPanelOpen(!_isPanelOpen);

  void setUseDockedSidePanel(bool docked) {
    if (_useDockedSidePanel == docked) return;
    _useDockedSidePanel = docked;
    LocalStorageService.setString(_kDockedStorageKey, docked ? '1' : '0');
    notifyListeners();
  }

  void toggleDockedSidePanel() => setUseDockedSidePanel(!_useDockedSidePanel);

  void addMention(String rawTag) {
    var tag = _cleanText(rawTag, 34);
    if (tag.isEmpty || _isSensitive(tag)) return;
    if (!tag.startsWith('@')) tag = '@$tag';
    if (_attachedMentions.any((m) => m.toLowerCase() == tag.toLowerCase())) return;
    if (_attachedMentions.length >= 6) return;
    _attachedMentions.add(tag);
    notifyListeners();
  }

  void removeMention(String tag) {
    if (_attachedMentions.remove(tag)) {
      notifyListeners();
    }
  }

  void clearMentions() {
    if (_attachedMentions.isEmpty) return;
    _attachedMentions.clear();
    notifyListeners();
  }

  /// Tạo payload JSON gọn < 2KB để gửi kèm lên `POST /api/tro-ly/chat`.
  Map<String, dynamic> buildApiPayload({List<String>? extraMentions}) {
    final mentions = <String>[
      ..._attachedMentions,
      ...?extraMentions,
    ].where((m) => m.isNotEmpty && !_isSensitive(m)).toSet().take(8).toList();

    if (!sharePageContext || _snapshot.isPrivateScreen) {
      return {
        'route': '',
        'pageTitle': '',
        'activeTab': '',
        'activeFilters': <String, String>{},
        'selectedEntity': null,
        'visibleMetrics': const <Map<String, dynamic>>[],
        'sharePageContext': false,
        'mode': _mode,
        'mentions': mentions,
      };
    }

    final filters = Map<String, String>.from(_snapshot.activeFilters);
    final metrics = _snapshot.visibleMetrics.map((m) => m.toJson()).toList();
    final entity = activeSelectedEntity?.toJson();

    final payload = <String, dynamic>{
      'route': _snapshot.route,
      'pageTitle': _snapshot.pageTitle,
      'activeTab': _snapshot.activeTab,
      'activeFilters': filters,
      'selectedEntity': entity,
      'visibleMetrics': metrics,
      'sharePageContext': true,
      'mode': _mode,
      'mentions': mentions,
    };

    // Đảm bảo kích thước UTF-8 JSON luôn < 2KB
    while (metrics.isNotEmpty && utf8.encode(jsonEncode(payload)).length > _maxJsonBytes) {
      metrics.removeLast();
    }
    final filterKeys = filters.keys.toList();
    while (filterKeys.isNotEmpty && utf8.encode(jsonEncode(payload)).length > _maxJsonBytes) {
      filters.remove(filterKeys.removeLast());
    }
    return payload;
  }

  /// Trả về đúng 3 gợi ý câu hỏi sát ngữ cảnh trang hiện tại & vai trò người dùng.
  List<String> quickSuggestionsForCurrentPage(
    String roleMode, {
    bool hasRoom = true,
  }) {
    final r = _snapshot.route.toLowerCase();
    final tab = _snapshot.activeTab.toLowerCase();
    final entity = activeSelectedEntity;

    if (roleMode == 'admin' || roleMode == 'manager') {
      if (r.contains('/suco') || r.contains('/kanban')) {
        return const [
          'Sự cố nào sắp hoặc đã quá hạn SLA?',
          'Đề xuất phân công KTV cho phiếu khẩn cấp',
          'Tóm tắt tình hình sửa chữa theo tòa nhà',
        ];
      }
      if (r.contains('/hoadon') || r.contains('/finance')) {
        return const [
          'Liệt kê hóa đơn chưa thu/quá hạn',
          'Giải thích phòng có tiền điện cao bất thường',
          'Tóm tắt tiến độ đối soát VietQR',
        ];
      }
      if (r.contains('/phong/sodo') ||
          r.contains('/phong/quanlydangphong') ||
          r.contains('/admin/rooms') ||
          r.contains('/admin/publishing')) {
        final isBookings = tab.contains('duyệt') || tab.contains('booking');
        return [
          'Thống kê phòng trống & giường ở ghép còn chỗ',
          'Tóm tắt phiếu đăng ký đang chờ duyệt',
          isBookings
              ? 'Ưu tiên duyệt các phiếu DKP đang chờ theo ngày vào ở'
              : 'Phân tích tỷ lệ lấp đầy & phòng đang bảo trì',
        ];
      }
      if (r.contains('/hopdong') || r.contains('/contracts')) {
        return const [
          'Liệt kê hợp đồng sắp hết hạn trong 30 ngày',
          'Thống kê phòng đang thuê và tiền cọc hiện tại',
          'Tóm tắt tình hình cư dân và công nợ đi kèm',
        ];
      }
      if (r.contains('/cauhinh') || r.contains('/config')) {
        return const [
          'Kiểm tra cấu hình VietQR & tài khoản ngân hàng',
          'Tóm tắt biểu giá điện nước bậc thang hiện hành',
          'Kiểm tra hạn thanh toán & trạng thái vận hành',
        ];
      }
      return const [
        'Phân tích danh sách sự cố cần xử lý gấp',
        'Tổng hợp các chỉ số vận hành chính',
        'Giải thích cơ cấu doanh thu & công nợ',
      ];
    }

    if (roleMode == 'technician') {
      return const [
        'Sự cố nào được giao cho tôi sắp hoặc quá hạn SLA?',
        'Tóm tắt lịch sử bảo trì các phòng đang mở sự cố',
        'Cập nhật phiếu sự cố sang Đang xử lý',
      ];
    }

    // Cư dân (chỉ gợi ý dữ liệu thuộc phòng của cư dân hoặc phòng trống công khai ở Khám phá)
    if (r.contains('/discovery') || !hasRoom) {
      return const [
        'Thống kê phòng trống & giường ở ghép đang mở thuê',
        'So sánh các mức giá phòng trống hiện có',
        'Hướng dẫn quy trình đăng ký thuê phòng & duyệt phiếu',
      ];
    }
    if (r.contains('/invoices') || r.contains('/hoadon')) {
      final invHint = (entity != null && entity.type == 'invoice')
          ? 'Giải thích chi tiết hóa đơn ${entity.code} của phòng tôi'
          : 'Giải thích chi tiết hóa đơn điện nước tháng này của phòng tôi';
      return [
        invHint,
        'So sánh tiền điện nước phòng tôi với biểu giá bậc thang',
        'Hướng dẫn thanh toán VietQR cho hóa đơn chưa thu',
      ];
    }
    if (r.contains('/tickets') || r.contains('/suco')) {
      return const [
        'Trạng thái các phiếu sự cố phòng tôi hiện tại',
        'Tạo phiếu báo sự cố mới cho phòng tôi',
        'Phiếu sự cố phòng tôi dự kiến xử lý trong bao lâu?',
      ];
    }
    if (r.contains('/services') || r.contains('meter') || r.contains('split')) {
      return const [
        'Ước tính tiền điện nước bậc thang từ chỉ số gần nhất của tôi',
        'So sánh chỉ số điện nước phòng tôi với kỳ hóa đơn trước',
        'Gợi ý cách chia tiền phòng và điện nước cho phòng tôi',
      ];
    }
    return const [
      'Giải thích chi tiết hóa đơn điện nước tháng này',
      'Trạng thái các phiếu sự cố phòng tôi',
      'Thông tin hợp đồng thuê phòng của tôi',
    ];
  }

  /// Danh mục gợi ý thẻ `@` nhanh theo đúng phân quyền RBAC.
  List<AiMentionOption> mentionOptionsForCurrentPage(
    String roleMode, {
    String? ownRoomCode,
    bool hasRoom = true,
  }) {
    final options = <AiMentionOption>[];
    final seen = <String>{};

    void add(String tag, String label, String cat) {
      final normalized = tag.startsWith('@') ? tag : '@$tag';
      if (seen.add(normalized.toLowerCase())) {
        options.add(AiMentionOption(tag: normalized, label: label, category: cat));
      }
    }

    final entity = activeSelectedEntity;
    if (entity != null && entity.code.isNotEmpty) {
      final canAdd = roleMode == 'admin' ||
          roleMode == 'manager' ||
          (roleMode == 'technician' && entity.type == 'incident') ||
          (roleMode == 'resident' &&
              (entity.type == 'invoice' ||
                  entity.type == 'incident' ||
                  (ownRoomCode != null &&
                      entity.code.toLowerCase() == ownRoomCode.toLowerCase())));
      if (canAdd) {
        add('@${entity.code}', 'Đang xem: ${entity.label.isNotEmpty ? entity.label : entity.code}', 'Đang xem');
      }
    }

    if (roleMode == 'admin' || roleMode == 'manager') {
      add('@P.305', 'Tra cứu nhanh phòng P.305', 'Phòng');
      add('@SuCo', 'Hàng đợi sự cố Kanban & SLA', 'Phân hệ');
      add('@HoaDon', 'Hóa đơn, công nợ & VietQR', 'Phân hệ');
      add('@Phong', 'Sơ đồ phòng & giường ở ghép', 'Phân hệ');
      add('@CauHinh', 'Cấu hình VietQR & biểu giá', 'Phân hệ');
      add('@DKP', 'Phiếu đăng ký phòng chờ duyệt', 'Phân hệ');
    } else if (roleMode == 'technician') {
      add('@SuCo', 'Phiếu sự cố được giao & SLA', 'Nhiệm vụ');
      add('@Phong', 'Lịch sử bảo trì thiết bị phòng', 'Nhiệm vụ');
    } else {
      if (hasRoom && ownRoomCode != null && ownRoomCode.trim().isNotEmpty) {
        add('@${ownRoomCode.trim()}', 'Dữ liệu phòng của bạn', 'Phòng tôi');
      }
      if (hasRoom) {
        add('@HoaDon', 'Hóa đơn điện nước phòng tôi', 'Cá nhân');
        add('@SuCo', 'Phiếu sự cố phòng tôi', 'Cá nhân');
        add('@ChiSo', 'Sổ ghi chỉ số điện nước cá nhân', 'Cá nhân');
        add('@HopDong', 'Hợp đồng lưu trú của tôi', 'Cá nhân');
      }
      add('@KhamPha', 'Phòng trống & giường ở ghép đang mở', 'Công khai');
    }

    return options;
  }
}
