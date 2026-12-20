import 'package:flutter/foundation.dart';
import '../models/chat_message_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/invoice_data_service.dart';

class AiChatProvider extends ChangeNotifier {
  final ApiService _api = ApiService();
  final InvoiceDataService _invoiceService = InvoiceDataService();

  final List<ChatMessageModel> _messages = [];
  List<String> _quickChips = [];
  bool _isTyping = false;
  bool _isBootstrapping = false;
  bool? _llmOnline;
  bool _fallbackUsed = false;
  String _llmModel = '';
  String _lastInitializedRoleMode = 'resident';
  String _lastInitializedUserKey = '';
  String _activeRoleLabel = 'Cư dân';

  List<ChatMessageModel> get messages => _messages;
  List<String> get quickChips =>
      _quickChips.isNotEmpty ? _quickChips : defaultChipsForMode(_lastInitializedRoleMode);
  bool get isTyping => _isTyping;
  bool get isBootstrapping => _isBootstrapping;
  bool get isLlmOnline => _llmOnline == true && !_fallbackUsed;
  bool get fallbackUsed => _fallbackUsed;
  String get llmModel => _llmModel;
  String get llmStatusBadgeLabel {
    if (_llmOnline == null) {
      return 'Chế độ RAG dự phòng';
    }
    if (isLlmOnline) {
      return _llmModel.isNotEmpty
          ? 'Gemini Online · $_llmModel'
          : 'Gemini Online';
    }
    return 'Chế độ RAG dự phòng';
  }
  String get activeRoleMode => _lastInitializedRoleMode;
  String get activeRoleLabel => _activeRoleLabel;

  AiChatProvider() {
    _initDefaultMessage(roleMode: 'resident');
  }

  static String resolveRoleMode({
    required bool isAdmin,
    String? explicitRoleMode,
    String? userRole,
  }) {
    if (explicitRoleMode == 'admin' ||
        explicitRoleMode == 'manager' ||
        explicitRoleMode == 'technician' ||
        explicitRoleMode == 'resident') {
      return explicitRoleMode!;
    }
    if (!isAdmin) return 'resident';
    final r = (userRole ?? '').toLowerCase();
    if (r.contains('quản trị') || r == 'admin') return 'admin';
    if (r == 'kỹ thuật viên' ||
        r == 'kythuat' ||
        (r.contains('kỹ thuật') && !r.contains('quản lý'))) {
      return 'technician';
    }
    return 'manager';
  }

  static String roleModeFromBackend(String? backendRole) {
    return switch ((backendRole ?? '').trim()) {
      'Admin' => 'admin',
      'QuanLy' => 'manager',
      'KyThuat' => 'technician',
      _ => 'resident',
    };
  }

  static String roleLabelForMode(String mode) {
    return switch (mode) {
      'admin' => 'Admin Hệ Thống',
      'manager' => 'Ban Quản Lý',
      'technician' => 'Kỹ thuật viên',
      _ => 'Cư dân',
    };
  }

  static List<String> defaultChipsForMode(String mode) {
    return switch (mode) {
      'admin' => const [
          'Tra cứu công nợ & tỷ lệ lấp đầy hiện tại',
          'Kiểm tra cấu hình VietQR hiện tại',
          'Phát thông báo toàn tòa nhà: Nhắc lịch thanh toán kỳ này',
          'Gán kỹ thuật viên cho sự cố mới nhất',
        ],
      'manager' => const [
          'Tra cứu công nợ & doanh thu hiện tại',
          'Kiểm tra cấu hình VietQR hiện tại',
          'Tổng hợp phiếu sự cố Kanban đang mở',
          'Gán kỹ thuật viên cho sự cố ưu tiên cao',
        ],
      'technician' => const [
          'Danh sách phiếu sự cố tôi cần xử lý',
          'Phiếu sự cố khẩn cấp nhất hiện tại',
          'Lịch sử bảo trì các phòng liên quan',
          'Cập nhật phiếu sự cố sang Đang xử lý',
        ],
      _ => const [
          'Giải thích chi tiết hóa đơn điện nước tháng hiện tại',
          'Trạng thái hợp đồng và phiếu sự cố phòng tôi',
          'Tạo phiếu báo sự cố mới cho phòng tôi: vòi sen bị rỉ nước',
          'Hướng dẫn thanh toán VietQR cho phòng tôi',
        ],
    };
  }

  void _initDefaultMessage({
    bool isAdmin = false,
    String? roleMode,
    String? userName,
    String? roomCode,
  }) {
    final mode = resolveRoleMode(isAdmin: isAdmin, explicitRoleMode: roleMode);
    _lastInitializedRoleMode = mode;
    _activeRoleLabel = roleLabelForMode(mode);
    _quickChips = List<String>.from(defaultChipsForMode(mode));
    _lastInitializedUserKey = '${userName ?? ''}|${roomCode ?? ''}|$mode';

    final displayName = (userName != null && userName.trim().isNotEmpty)
        ? userName.trim()
        : roleLabelForMode(mode);
    final room = (roomCode != null && roomCode.trim().isNotEmpty)
        ? roomCode.trim()
        : 'phòng của bạn';

    final welcomeText = switch (mode) {
      'admin' =>
        'Xin chào $displayName! Tôi là SmartStay AI Copilot dành cho Admin Hệ Thống.\n'
            'Tôi hỗ trợ tra cứu doanh thu, công nợ, tỷ lệ lấp đầy, kiểm tra cấu hình VietQR, theo dõi Kanban sự cố và thực thi phát thông báo / gán kỹ thuật viên (có bước xác nhận).',
      'manager' =>
        'Xin chào $displayName! Tôi là SmartStay AI Copilot dành cho Ban Quản Lý.\n'
            'Tôi hỗ trợ theo dõi doanh thu, công nợ, tỷ lệ lấp đầy, VietQR, Kanban sự cố và phát thông báo / gán kỹ thuật viên (có bước xác nhận).',
      'technician' =>
        'Xin chào $displayName! Tôi là SmartStay AI Copilot dành cho Kỹ thuật viên.\n'
            'Tôi hiển thị phiếu sự cố được giao, mức độ ưu tiên, lịch sử bảo trì phòng liên quan và hỗ trợ cập nhật tiến độ sửa chữa (có bước xác nhận).',
      _ =>
        'Xin chào $displayName ($room)! Tôi là SmartStay AI Concierge dành riêng cho phòng của bạn.\n'
            'Tôi giúp giải thích chi tiết hóa đơn điện nước tháng hiện tại, tra cứu hợp đồng, theo dõi phiếu sự cố và tạo phiếu báo sự cố mới (có bước xác nhận).',
    };

    _messages.add(
      ChatMessageModel(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        content: welcomeText,
        isUser: false,
        timestamp: DateTime.now(),
      ),
    );
  }

  void syncRoleGreeting({
    required bool isAdmin,
    String? roleMode,
    String? userName,
    String? roomCode,
  }) {
    final mode = resolveRoleMode(isAdmin: isAdmin, explicitRoleMode: roleMode);
    final userKey = '${userName ?? ''}|${roomCode ?? ''}|$mode';
    if (_lastInitializedRoleMode != mode || _lastInitializedUserKey != userKey) {
      _messages.clear();
      _initDefaultMessage(
        isAdmin: isAdmin,
        roleMode: mode,
        userName: userName,
        roomCode: roomCode,
      );
      notifyListeners();
      // Đồng bộ ngầm với backend để nạp bộ chip chuẩn RBAC + lịch sử ngắn hạn
      bootstrapFromServer(
        isAdmin: isAdmin,
        roleMode: mode,
        userName: userName,
        roomCode: roomCode,
      );
    }
  }

  /// Đồng bộ vai trò thực (từ JWT), quickChips & lịch sử ngắn hạn từ GET /api/tro-ly/bootstrap
  Future<void> bootstrapFromServer({
    required bool isAdmin,
    String? roleMode,
    String? userName,
    String? roomCode,
    String? route,
    String? activeTab,
  }) async {
    if (_isBootstrapping || _api.authToken == null || _api.authToken!.isEmpty) {
      return;
    }
    _isBootstrapping = true;
    try {
      final rawResp = await _api.getAiBootstrap(
        route: route,
        activeTab: activeTab,
      );
      if (rawResp == null) return;
      final data = rawResp['data'] is Map
          ? Map<String, dynamic>.from(rawResp['data'] as Map)
          : rawResp;

      final serverMode = roleModeFromBackend(data['role']?.toString());
      _lastInitializedRoleMode = serverMode;
      _activeRoleLabel =
          (data['roleLabel']?.toString().trim().isNotEmpty ?? false)
              ? data['roleLabel'].toString()
              : roleLabelForMode(serverMode);
      if (data['llmOnline'] is bool) {
        _llmOnline = data['llmOnline'] as bool;
        _fallbackUsed = !_llmOnline!;
      }
      final bootModel = (data['llmModel'] ?? '').toString().trim();
      if (bootModel.isNotEmpty) {
        _llmModel = bootModel;
      }

      final rawChips = data['quickChips'];
      if (rawChips is List && rawChips.isNotEmpty) {
        _quickChips = rawChips.map((e) => e.toString()).toList();
      } else {
        _quickChips = List<String>.from(defaultChipsForMode(serverMode));
      }

      final rawHistory = data['history'];
      if (rawHistory is List && rawHistory.isNotEmpty) {
        _messages.clear();
        for (int i = 0; i < rawHistory.length; i++) {
          final item = rawHistory[i];
          if (item is Map) {
            final map = Map<String, dynamic>.from(item);
            final isUserMsg =
                map['role'] == 'user' || map['sender'] == 'user';
            _messages.add(
              ChatMessageModel(
                id: 'hist_${DateTime.now().millisecondsSinceEpoch}_$i',
                content: (map['content'] ?? '').toString(),
                isUser: isUserMsg,
                timestamp: DateTime.tryParse(
                      (map['timestampUtc'] ?? map['timestamp'] ?? '').toString(),
                    ) ??
                    DateTime.now(),
              ),
            );
          }
        }
      } else if (_messages.isEmpty && data['greeting'] != null) {
        _messages.add(
          ChatMessageModel(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            content: data['greeting'].toString(),
            isUser: false,
            timestamp: DateTime.now(),
          ),
        );
      }
      notifyListeners();
    } catch (e) {
      debugPrint('AiChatProvider bootstrapFromServer error: $e');
    } finally {
      _isBootstrapping = false;
    }
  }

  static String _modeLabelOf(String? mode) => switch ((mode ?? '').trim()) {
        'deep' => 'Phân tích sâu',
        'quick' => 'Tóm tắt nhanh',
        _ => 'Tự động',
      };

  /// Gửi câu hỏi lên Backend AI Copilot hợp nhất (RBAC theo JWT + PageContext + Cards + PendingAction)
  Future<void> sendMessage(
    String text, {
    UserModel? currentUser,
    bool? forceAdminMode,
    String? roleMode,
    String? adminContextSummary,
    Map<String, dynamic>? pageContext,
  }) async {
    if (text.trim().isEmpty) return;

    final isAdminMode =
        forceAdminMode ?? (currentUser != null && currentUser.role != 'Cư dân');
    final mode = resolveRoleMode(
      isAdmin: isAdminMode,
      explicitRoleMode: roleMode,
      userRole: currentUser?.role,
    );
    final roomCode = currentUser?.effectiveRoomCode ?? 'Chưa có phòng';
    final displayName = currentUser?.fullName ?? roleLabelForMode(mode);

    final userMsg = ChatMessageModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      content: text.trim(),
      isUser: true,
      timestamp: DateTime.now(),
    );

    _messages.add(userMsg);
    _isTyping = true;
    notifyListeners();

    if (adminContextSummary != null && adminContextSummary.trim().isNotEmpty) {
      await Future.delayed(const Duration(milliseconds: 250));
      _messages.add(
        ChatMessageModel(
          id: (DateTime.now().millisecondsSinceEpoch + 1).toString(),
          content: adminContextSummary.trim(),
          isUser: false,
          timestamp: DateTime.now(),
        ),
      );
      _isTyping = false;
      notifyListeners();
      return;
    }

    try {
      final res = await _api.askAiCopilot(
        text.trim(),
        pageContext: pageContext,
      );
      if (res != null) {
        final replyText = (res['traLoi'] ?? res['reply'] ?? res['message'] ?? '')
            .toString()
            .trim();
        if (replyText.isNotEmpty) {
          if (res['vaiTro'] != null) {
            _lastInitializedRoleMode = roleModeFromBackend(res['vaiTro'].toString());
          }
          if (res['roleLabel'] != null && res['roleLabel'].toString().trim().isNotEmpty) {
            _activeRoleLabel = res['roleLabel'].toString();
          }
          if (res['quickChips'] is List && (res['quickChips'] as List).isNotEmpty) {
            _quickChips = (res['quickChips'] as List).map((e) => e.toString()).toList();
          }
          final providerText = (res['provider'] ?? '').toString().trim();
          final usedFallback = res['fallbackUsed'] == true ||
              providerText.toLowerCase().contains('fallback') ||
              (providerText.isNotEmpty &&
                  !providerText.toLowerCase().contains('gemini'));
          _fallbackUsed = usedFallback;
          _llmOnline = !usedFallback;
          if (!usedFallback && providerText.isNotEmpty) {
            final match = RegExp(r'gemini-[a-z0-9.\-]+', caseSensitive: false)
                .firstMatch(providerText);
            if (match != null) {
              _llmModel = match.group(0)!;
            }
          }

          final rawCards = res['cards'];
          final parsedCards = rawCards is List
              ? rawCards
                  .whereType<Map>()
                  .map((c) => AiCardModel.fromJson(Map<String, dynamic>.from(c)))
                  .toList()
              : const <AiCardModel>[];

          final rawAction = res['pendingAction'];
          final parsedAction = rawAction is Map
              ? AiPendingActionModel.fromJson(Map<String, dynamic>.from(rawAction))
              : null;

          final appliedMode = _modeLabelOf(
            res['appliedMode']?.toString() ?? pageContext?['mode']?.toString(),
          );
          final sharedTitle = res['sharedPageTitle']?.toString().trim() ?? '';
          final metaLabel = sharedTitle.isNotEmpty
              ? '$appliedMode · Ngữ cảnh: $sharedTitle'
              : appliedMode;

          _messages.add(
            ChatMessageModel(
              id: (DateTime.now().millisecondsSinceEpoch + 1).toString(),
              content: replyText,
              isUser: false,
              timestamp: DateTime.now(),
              cards: parsedCards,
              pendingAction: parsedAction,
              metaLabel: metaLabel,
            ),
          );
          _isTyping = false;
          notifyListeners();
          return;
        }
      }
    } catch (e) {
      debugPrint('AiChatProvider sendMessage error: $e');
    }

    // Fallback cục bộ theo đúng 4 vai trò khi không kết nối được server
    _fallbackUsed = true;
    _llmOnline = false;
    await Future.delayed(const Duration(milliseconds: 350));

    final reply = switch (mode) {
      'admin' => _generateAdminResponse(text.trim(), displayName),
      'manager' => _generateManagerResponse(text.trim(), displayName),
      'technician' => _generateTechnicianResponse(text.trim(), displayName),
      _ => _generateContextualResponse(text.trim(), roomCode, displayName),
    };

    _messages.add(
      ChatMessageModel(
        id: (DateTime.now().millisecondsSinceEpoch + 1).toString(),
        content: reply,
        isUser: false,
        timestamp: DateTime.now(),
      ),
    );
    _isTyping = false;
    notifyListeners();
  }

  /// Xác nhận thực thi thao tác ghi dữ liệu do AI đề xuất (POST /api/tro-ly/actions/{id}/confirm)
  Future<bool> confirmPendingAction(String messageId) async {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return false;
    final action = _messages[idx].pendingAction;
    if (action == null || action.status != 'pending') return false;

    _messages[idx] = _messages[idx].copyWith(
      pendingAction: action.copyWith(status: 'executing'),
    );
    notifyListeners();

    final res = await _api.confirmAiAction(action.actionId);
    final ok = res != null && res['success'] == true;
    final statusMsg = (res?['message'] ??
            (ok
                ? 'Đã thực thi thành công.'
                : (_api.lastErrorMessage ?? 'Không thể thực thi thao tác.')))
        .toString();

    _messages[idx] = _messages[idx].copyWith(
      pendingAction: action.copyWith(
        status: ok ? 'confirmed' : 'pending',
        resultMessage: statusMsg,
      ),
    );

    if (ok) {
      final replyText = (res['traLoi'] ?? statusMsg).toString();
      final rawCards = res['cards'];
      final parsedCards = rawCards is List
          ? rawCards
              .whereType<Map>()
              .map((c) => AiCardModel.fromJson(Map<String, dynamic>.from(c)))
              .toList()
          : const <AiCardModel>[];
      _messages.add(
        ChatMessageModel(
          id: (DateTime.now().millisecondsSinceEpoch + 2).toString(),
          content: replyText,
          isUser: false,
          timestamp: DateTime.now(),
          cards: parsedCards,
        ),
      );
    }

    notifyListeners();
    return ok;
  }

  /// Hủy thao tác ghi dữ liệu đang chờ xác nhận
  void cancelPendingAction(String messageId) {
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0) return;
    final action = _messages[idx].pendingAction;
    if (action == null || action.status != 'pending') return;

    _messages[idx] = _messages[idx].copyWith(
      pendingAction: action.copyWith(
        status: 'cancelled',
        resultMessage: 'Đã hủy thao tác theo yêu cầu của bạn.',
      ),
    );
    notifyListeners();
  }

  String _normalizeVi(String input) {
    var s = input.toLowerCase().trim();
    const map = <String, String>{
      'á': 'a', 'à': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ă': 'a', 'ắ': 'a', 'ằ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
      'â': 'a', 'ấ': 'a', 'ầ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
      'đ': 'd',
      'é': 'e', 'è': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ê': 'e', 'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
      'í': 'i', 'ì': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ó': 'o', 'ò': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ô': 'o', 'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
      'ơ': 'o', 'ớ': 'o', 'ờ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
      'ú': 'u', 'ù': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ư': 'u', 'ứ': 'u', 'ừ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
      'ý': 'y', 'ỳ': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
    };
    map.forEach((k, v) {
      s = s.replaceAll(k, v);
    });
    return s;
  }

  bool _matchesAny(String raw, List<String> keywords) {
    final q = raw.toLowerCase();
    final qn = _normalizeVi(raw);
    for (final kw in keywords) {
      if (q.contains(kw.toLowerCase()) || qn.contains(_normalizeVi(kw))) {
        return true;
      }
    }
    return false;
  }

  String _generateAdminResponse(String query, String adminName) {
    if (_matchesAny(query, ['doanh thu', 'công nợ', 'hóa đơn', 'tài chính', 'lấp đầy'])) {
      return '📊 (Chế độ ngoại tuyến) Báo cáo nhanh cho $adminName:\n'
          '• Vui lòng đảm bảo kết nối máy chủ SmartStay để đồng bộ số liệu doanh thu, công nợ và VietQR trực tiếp từ Supabase.';
    }
    return '🤖 SmartStay AI Copilot ($adminName) đang ở chế độ ngoại tuyến.\n'
        'Hãy thử lại khi kết nối máy chủ ổn định để thực thi tra cứu công nợ, kiểm tra VietQR, phát thông báo hoặc gán kỹ thuật viên.';
  }

  String _generateManagerResponse(String query, String managerName) {
    return '🏢 SmartStay AI Điều Hành ($managerName) đang ở chế độ ngoại tuyến.\n'
        'Vui lòng kết nối máy chủ để tra cứu công nợ, Kanban sự cố, VietQR và xác nhận các lệnh điều hành.';
  }

  String _generateTechnicianResponse(String query, String techName) {
    if (_matchesAny(query, ['doanh thu', 'công nợ', 'hóa đơn', 'hợp đồng', 'tiền thuê', 'tài chính', 'vietqr'])) {
      return '🔒 Quyền Kỹ thuật viên không được phép truy cập dữ liệu tài chính, hóa đơn hoặc hợp đồng cư dân.\n'
          'Bạn có thể hỏi về phiếu sự cố được giao, mức độ ưu tiên hoặc lịch sử bảo trì phòng liên quan.';
    }
    return '🔧 SmartStay AI Kỹ thuật ($techName) đang ở chế độ ngoại tuyến.\n'
        'Vui lòng kết nối máy chủ để xem phiếu sự cố được giao và cập nhật tiến độ sửa chữa.';
  }

  String _generateContextualResponse(String query, String roomCode, String residentName) {
    if (_matchesAny(query, ['doanh thu', 'tổng công nợ', 'tỷ lệ lấp đầy', 'tất cả phòng'])) {
      return '🔒 Tài khoản Cư dân không có quyền xem dữ liệu tài chính hoặc thông tin các phòng khác. Tôi chỉ hỗ trợ thông tin thuộc phòng $roomCode.';
    }
    final roomInvoices = _invoiceService.getInvoicesForRoom(roomCode);
    final latestInvoice = roomInvoices.isNotEmpty ? roomInvoices.first : null;

    if (_matchesAny(query, ['hóa đơn', 'tiền điện', 'tiền nước', 'bậc thang', 'tại sao'])) {
      if (latestInvoice != null) {
        return 'Chào $residentName, theo dữ liệu phòng $roomCode kỳ ${latestInvoice.invoiceCode}:\n'
            '• Tổng tiền: ${latestInvoice.totalAmount.round()} đ (Điện: ${latestInvoice.electricPrice.round()} đ, Nước: ${latestInvoice.waterPrice.round()} đ).';
      }
    }
    return 'Trợ lý AI SmartStay luôn sẵn sàng hỗ trợ cư dân phòng $roomCode! Hãy kết nối máy chủ để xem hóa đơn chi tiết hoặc tạo phiếu sự cố có xác nhận.';
  }

  Future<void> clearChat({
    bool isAdmin = false,
    String? roleMode,
    String? userName,
    String? roomCode,
  }) async {
    if (_api.authToken != null && _api.authToken!.isNotEmpty) {
      await _api.clearAiHistory();
    }
    _messages.clear();
    _initDefaultMessage(
      isAdmin: isAdmin,
      roleMode: roleMode ?? _lastInitializedRoleMode,
      userName: userName,
      roomCode: roomCode,
    );
    notifyListeners();
  }
}
