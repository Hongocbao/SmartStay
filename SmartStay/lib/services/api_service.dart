import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/meter_ocr_result.dart';
import 'api_transport.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  // Override at build time for Render with --dart-define=API_BASE_URL=https://.../api.
  // Local defaults remain useful for the emulator and local web development.
  static String get baseUrl {
    const configuredBaseUrl = String.fromEnvironment('API_BASE_URL');
    if (configuredBaseUrl.isNotEmpty) {
      return configuredBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    }
    if (kIsWeb) return 'http://localhost:5096/api';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5096/api';
    }
    return 'http://localhost:5096/api';
  }

  String? authToken;
  bool isConnectedToBackend = false;
  bool sessionExpired = false;
  String? lastErrorMessage;

  final StreamController<String> _authEventController =
      StreamController<String>.broadcast();
  Stream<String> get authEventStream => _authEventController.stream;

  void _handleUnauthorized(String endpoint) {
    authToken = null;
    sessionExpired = true;
    lastErrorMessage =
        'Phiên đăng nhập đã hết hạn (401). Vui lòng đăng nhập lại.';
    debugPrint('ApiService 401 Unauthorized on $endpoint');
    if (!_authEventController.isClosed) {
      _authEventController.add('session_expired');
    }
  }

  static final String callClientId =
      'flt-${DateTime.now().millisecondsSinceEpoch % 1000000}-${DateTime.now().microsecond}';

  /// Helper thực hiện POST request an toàn đa nền tảng (có xử lý 401 & timeout)
  Future<Map<String, dynamic>?> _post(
    String endpoint,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    try {
      lastErrorMessage = null;
      final headers = <String, String>{'content-type': 'application/json'};
      if (authToken != null) {
        headers['authorization'] = 'Bearer $authToken';
      }
      final response = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: headers,
        body: jsonEncode(body),
        timeout: timeout,
      );

      if (response.statusCode == 401 && endpoint != '/auth/dang-nhap') {
        isConnectedToBackend = true;
        _handleUnauthorized(endpoint);
        return null;
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        isConnectedToBackend = true;
        sessionExpired = false;
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      isConnectedToBackend = true;
      lastErrorMessage = _extractErrorMessage(
        response.body,
        response.statusCode,
      );
      return null;
    } on TimeoutException catch (e) {
      isConnectedToBackend = false;
      lastErrorMessage = 'Kết nối quá thời gian chờ. Vui lòng thử lại.';
      debugPrint('ApiService._post timeout on $endpoint: $e');
      return null;
    } catch (e) {
      isConnectedToBackend = false;
      lastErrorMessage = 'Không thể kết nối đến máy chủ.';
      debugPrint('ApiService._post error on $endpoint: $e');
      return null;
    }
  }

  /// Helper thực hiện GET request (tự động retry 1 lần khi timeout/mạng chập chờn & xử lý 401)
  Future<dynamic> _get(
    String endpoint, {
    int maxRetries = 1,
    Map<String, String> extraHeaders = const {},
  }) async {
    lastErrorMessage = null;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final headers = <String, String>{};
        headers.addAll(extraHeaders);
        if (authToken != null) {
          headers['authorization'] = 'Bearer $authToken';
        }
        final response = await sendApiRequest(
          method: 'GET',
          uri: Uri.parse('$baseUrl$endpoint'),
          headers: headers,
        );

        if (response.statusCode == 401) {
          isConnectedToBackend = true;
          _handleUnauthorized(endpoint);
          return null;
        }
        if (response.statusCode >= 200 && response.statusCode < 300) {
          isConnectedToBackend = true;
          sessionExpired = false;
          return jsonDecode(response.body);
        }
        isConnectedToBackend = true;
        lastErrorMessage = _extractErrorMessage(
          response.body,
          response.statusCode,
        );
        return null;
      } on TimeoutException {
        isConnectedToBackend = false;
        lastErrorMessage = 'Kết nối quá thời gian chờ.';
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        return null;
      } catch (e) {
        isConnectedToBackend = false;
        lastErrorMessage = 'Mất kết nối mạng.';
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        return null;
      }
    }
    return null;
  }

  /// Kiểm tra trạng thái Backend .NET 8 (Health Check)
  Future<bool> checkBackendHealth() async {
    try {
      final response = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('${baseUrl.replaceFirst('/api', '')}/api/health'),
        headers: const {},
      );
      isConnectedToBackend = response.statusCode == 200;
      return isConnectedToBackend;
    } catch (_) {
      isConnectedToBackend = false;
      return false;
    }
  }

  /// Đăng nhập thật qua Backend API (khớp AuthController .NET)
  Future<Map<String, dynamic>?> login(String username, String password) async {
    final res = await _post('/auth/dang-nhap', {
      'TenDangNhap': username,
      'MatKhau': password,
    });

    if (res != null && res.containsKey('token')) {
      authToken = res['token'];
      return res;
    }
    return null;
  }

  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final result = await _put('/auth/doi-mat-khau', {
      'MatKhauHienTai': currentPassword,
      'MatKhauMoi': newPassword,
    });
    return result?['success'] == true;
  }

  Future<Map<String, dynamic>?> _put(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      lastErrorMessage = null;
      final headers = <String, String>{
        'content-type': 'application/json',
        if (authToken != null) 'authorization': 'Bearer $authToken',
      };
      final response = await sendApiRequest(
        method: 'PUT',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: headers,
        body: jsonEncode(body),
      );
      isConnectedToBackend = true;
      if (response.statusCode == 401) {
        _handleUnauthorized(endpoint);
        return null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        lastErrorMessage = _extractErrorMessage(
          response.body,
          response.statusCode,
        );
        return null;
      }
      sessionExpired = false;
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (error) {
      isConnectedToBackend = false;
      lastErrorMessage = 'Không thể kết nối đến máy chủ.';
      debugPrint('ApiService._put error on $endpoint: $error');
      return null;
    }
  }

  Future<Map<String, dynamic>?> _patch(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      lastErrorMessage = null;
      final response = await sendApiRequest(
        method: 'PATCH',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: {
          'content-type': 'application/json',
          if (authToken != null) 'authorization': 'Bearer $authToken',
        },
        body: jsonEncode(body),
      );
      if (response.statusCode == 401) {
        _handleUnauthorized(endpoint);
        return null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        lastErrorMessage = _extractErrorMessage(
          response.body,
          response.statusCode,
        );
        return null;
      }
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      lastErrorMessage = 'Không thể cập nhật trạng thái sự cố.';
      return null;
    }
  }

  String _extractErrorMessage(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['message'] != null) {
        return decoded['message'].toString();
      }
    } catch (_) {}
    return 'Lỗi máy chủ ($statusCode)';
  }

  /// Đăng ký tài khoản cư dân mới qua Backend API
  Future<Map<String, dynamic>?> register({
    required String username,
    required String password,
    required String fullName,
    required String phone,
    required String email,
    required String nationalId,
    String? roomCode,
    String role = 'CuDan',
    String userType = 'SinhVien',
    String? staffCode,
  }) async {
    final cleanRoom = roomCode?.trim() ?? '';
    final effectiveRoom =
        (cleanRoom.isEmpty || cleanRoom.toUpperCase() == 'CHUA_CO_PHONG')
        ? null
        : cleanRoom;
    final res = await _post('/auth/dang-ky', {
      'TenDangNhap': username,
      'MatKhau': password,
      'HoTen': fullName,
      'SoDienThoai': phone,
      'Email': email,
      'SoCanCuoc': nationalId,
      'SoPhong': effectiveRoom,
      'VaiTro': role,
      'LoaiNguoiDung': userType,
      if (staffCode != null && staffCode.trim().isNotEmpty)
        'MaXacThucNoiBo': staffCode.trim(),
    });

    if (res != null && res.containsKey('token')) {
      authToken = res['token'];
      return res;
    }
    return res;
  }

  /// Helper thực hiện DELETE request an toàn đa nền tảng
  Future<Map<String, dynamic>?> _delete(
    String endpoint, {
    Duration? timeout,
  }) async {
    try {
      lastErrorMessage = null;
      final headers = <String, String>{};
      if (authToken != null) {
        headers['authorization'] = 'Bearer $authToken';
      }
      final response = await sendApiRequest(
        method: 'DELETE',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: headers,
        timeout: timeout,
      );
      if (response.statusCode == 401) {
        isConnectedToBackend = true;
        _handleUnauthorized(endpoint);
        return null;
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        isConnectedToBackend = true;
        sessionExpired = false;
        if (response.body.trim().isEmpty) return {'success': true};
        final decoded = jsonDecode(response.body);
        return decoded is Map<String, dynamic> ? decoded : {'success': true};
      }
      isConnectedToBackend = true;
      lastErrorMessage = _extractErrorMessage(
        response.body,
        response.statusCode,
      );
      return null;
    } catch (e) {
      debugPrint('ApiService._delete error on $endpoint: $e');
      return null;
    }
  }

  /// Bootstrap AI Copilot (lấy vai trò thực từ JWT, bộ chip gợi ý theo trang & lịch sử phiên ngắn hạn)
  Future<Map<String, dynamic>?> getAiBootstrap({
    String? route,
    String? activeTab,
  }) async {
    final params = <String, String>{};
    if (route != null && route.trim().isNotEmpty) params['route'] = route.trim();
    if (activeTab != null && activeTab.trim().isNotEmpty) {
      params['activeTab'] = activeTab.trim();
    }
    final qs = params.isEmpty
        ? ''
        : '?${params.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    final res = await _get('/tro-ly/bootstrap$qs', maxRetries: 0);
    return res is Map<String, dynamic> ? res : null;
  }

  /// Chat AI Copilot hợp nhất (hỗ trợ pageContext, mode, mentions + trả về traLoi, cards, pendingAction, quickChips, vaiTro)
  Future<Map<String, dynamic>?> askAiCopilot(
    String question, {
    Map<String, dynamic>? pageContext,
  }) async {
    final body = <String, dynamic>{
      'TinNhan': question,
      'PageContext': ?pageContext,
    };
    return _post(
      '/tro-ly/chat',
      body,
      timeout: const Duration(seconds: 26),
    );
  }

  /// Xác nhận thực thi tool ghi dữ liệu do AI Copilot đề xuất
  Future<Map<String, dynamic>?> confirmAiAction(String actionId) async {
    final encoded = Uri.encodeComponent(actionId);
    return _post(
      '/tro-ly/actions/$encoded/confirm',
      const {},
      timeout: const Duration(seconds: 15),
    );
  }

  /// Xóa lịch sử hội thoại ngắn hạn trên server cho phiên hiện tại
  Future<bool> clearAiHistory() async {
    final res = await _delete('/tro-ly/history');
    return res != null;
  }

  /// Chat trợ lý ảo AI qua Backend RAG (.NET TroLyAiController)
  Future<String?> askAi(
    String question, {
    String? role,
    String? roomCode,
  }) async {
    final res = await askAiCopilot(question);
    if (res != null) {
      if (res['traLoi'] != null && res['traLoi'].toString().isNotEmpty) {
        return res['traLoi'].toString();
      }
      if (res['reply'] != null && res['reply'].toString().isNotEmpty) {
        return res['reply'].toString();
      }
      if (res['message'] != null && res['message'].toString().isNotEmpty) {
        return res['message'].toString();
      }
      if (res['data'] != null && res['data'].toString().isNotEmpty) {
        return res['data'].toString();
      }
    }
    return null;
  }

  /// Lấy sơ đồ phòng thực tế từ cơ sở dữ liệu SQL Server
  Future<List<dynamic>?> getRoomMatrix() async {
    final res = await _get('/phong/so-do-tang');
    if (res is List) return res;
    return null;
  }

  /// Gửi xác nhận thanh toán sang Backend
  Future<bool> submitPaymentConfirmation(
    int invoiceId,
    double amount,
    String receiptUrl,
    String? note, {
    String? transactionCode,
    String paymentMethod = 'vietqr',
  }) async {
    final res = await _post('/hoadon/$invoiceId/xac-nhan-thanh-toan', {
      'SoTien': amount,
      'DuongDanBienLai': receiptUrl,
      'PhuongThucThanhToan': paymentMethod,
      'PaymentMethod': paymentMethod,
      if (transactionCode != null && transactionCode.trim().isNotEmpty)
        'MaGiaoDich': transactionCode.trim(),
      'GhiChu': note ?? 'Cư dân gửi thanh toán qua SmartStay',
    });
    return res != null && res['success'] == true;
  }

  /// Lấy số liệu Dashboard tổng hợp (1 nguồn dữ liệu duy nhất từ /api/dashboard/summary)
  Future<Map<String, dynamic>?> getDashboardSummary({
    String building = 'all',
  }) async {
    final q = Uri.encodeQueryComponent(building);
    final res = await _get('/dashboard/summary?building=$q');
    return res is Map<String, dynamic> ? res : null;
  }

  /// Lấy danh sách hóa đơn thật từ PostgreSQL (/api/hoadon)
  Future<Map<String, dynamic>?> getInvoices({String? status}) async {
    final ep = (status == null || status.isEmpty || status == 'all')
        ? '/hoadon'
        : '/hoadon?status=${Uri.encodeQueryComponent(status)}';
    final res = await _get(ep);
    return res is Map<String, dynamic> ? res : null;
  }

  /// Ban quản lý / Admin duyệt biên lai hóa đơn (/api/hoadon/{id}/duyet-thanh-toan)
  Future<Map<String, dynamic>?> approveInvoicePayment(
    int invoiceId, {
    String? note,
  }) => _post('/hoadon/$invoiceId/duyet-thanh-toan', {'GhiChu': ?note});

  /// Ban quản lý / Admin từ chối biên lai hóa đơn (/api/hoadon/{id}/tu-choi-thanh-toan)
  Future<Map<String, dynamic>?> rejectInvoicePayment(
    int invoiceId,
    String reason,
  ) => _post('/hoadon/$invoiceId/tu-choi-thanh-toan', {'LyDo': reason});

  /// Phát hành / cập nhật hóa đơn bậc thang hàng loạt xuống PostgreSQL
  Future<Map<String, dynamic>?> generateBatchInvoices({
    int? year,
    int? month,
    List<Map<String, dynamic>>? rows,
  }) => _post('/hoadon/phat-hanh-hang-loat', {
    'Nam': ?year,
    'Thang': ?month,
    'Rows': ?rows,
  });

  /// Lấy danh sách hợp đồng lưu trú & phòng từ PostgreSQL (/api/hopdong)
  Future<Map<String, dynamic>?> getContracts({
    String? status,
    String? search,
  }) async {
    final params = <String, String>{};
    if (status != null && status.isNotEmpty && status != 'all') {
      params['status'] = status;
    }
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    final query = params.isEmpty
        ? ''
        : '?${Uri(queryParameters: params).query}';
    final res = await _get('/hopdong$query');
    return res is Map<String, dynamic> ? res : null;
  }

  /// Tạo hợp đồng lưu trú mới (/api/hopdong)
  Future<Map<String, dynamic>?> createContract(Map<String, dynamic> payload) =>
      _post('/hopdong', payload);

  /// Gia hạn hợp đồng thêm tháng (/api/hopdong/{id}/gia-han)
  Future<Map<String, dynamic>?> renewContract(
    int contractId, {
    int additionalMonths = 12,
  }) => _post('/hopdong/$contractId/gia-han', {
    'AdditionalMonths': additionalMonths,
  });

  /// Kích hoạt bản nháp hợp đồng sang Đang hiệu lực (/api/hopdong/{id}/kich-hoat)
  Future<Map<String, dynamic>?> activateContract(int contractId) =>
      _post('/hopdong/$contractId/kich-hoat', {});

  /// Lấy cấu hình hệ thống & biểu giá bậc thang (/api/hethong/cauhinh)
  Future<Map<String, dynamic>?> getSystemConfig() async {
    final res = await _get('/hethong/cauhinh');
    return res is Map<String, dynamic> ? res : null;
  }

  /// Cập nhật cấu hình hệ thống & biểu giá bậc thang (/api/hethong/cauhinh)
  Future<Map<String, dynamic>?> updateSystemConfig(
    Map<String, dynamic> payload,
  ) => _put('/hethong/cauhinh', payload);

  /// Lấy snapshot đồng bộ realtime (phòng, sự cố, chợ đồ cũ, cuộc gọi)
  Future<Map<String, dynamic>?> getSyncSnapshot() async {
    final res = await _get('/sync/snapshot');
    return res is Map<String, dynamic> ? res : null;
  }

  /// Đồng bộ phiếu sự cố (kèm ảnh & video) lên bảng Kanban
  Future<Map<String, dynamic>?> postSyncTicket(Map<String, dynamic> payload) =>
      _post('/sync/su-co', payload);

  /// Đăng bán đồ cũ kèm ảnh & video lên Chợ Cư Dân
  Future<Map<String, dynamic>?> postSyncMarketplaceItem(
    Map<String, dynamic> payload,
  ) => _post('/sync/cho-do-cu', payload);

  /// Gửi đánh giá sao & bình luận chi tiết cho món đồ Chợ Cư Dân
  Future<Map<String, dynamic>?> postSyncMarketplaceReview(
    Map<String, dynamic> payload,
  ) => _post('/sync/cho-do-cu/danh-gia', payload);

  /// Lưu lịch sử cuộc gọi thoại / Video Call giữa Cư dân, Quản lý & Admin
  Future<Map<String, dynamic>?> postSyncCallLog(Map<String, dynamic> payload) =>
      _post('/sync/cuoc-goi', payload);

  Future<Map<String, dynamic>?> createIncident({
    required String title,
    required String description,
    required String severity,
    String? imageUrl,
    String? videoUrl,
  }) => _post('/incidents', {
    'title': title,
    'description': description,
    'severity': severity,
    if (imageUrl != null && imageUrl.startsWith('http')) 'imageUrl': imageUrl,
    if (videoUrl != null && videoUrl.startsWith('http')) 'videoUrl': videoUrl,
  });

  Future<String?> uploadIncidentMedia({
    required String base64Data,
    required String fileName,
    required String contentType,
  }) async {
    final response = await _post('/sync/upload-media', {
      'base64Data': base64Data,
      'fileName': fileName,
      'contentType': contentType,
      'folder': 'incident-media',
    }, timeout: const Duration(seconds: 45));
    final url = response?['publicUrl']?.toString();
    return response?['success'] == true &&
            url != null &&
            url.startsWith('https://')
        ? url
        : null;
  }

  Future<
    ({bool success, List<Map<String, dynamic>> data, String? errorMessage})
  >
  fetchIncidentComments(int incidentId, {String? ticketCode}) async {
    final normalizedCode = ticketCode?.trim() ?? '';
    final endpoint = incidentId > 0
        ? '/incidents/$incidentId/comments'
        : (normalizedCode.isNotEmpty
              ? '/incidents/by-code/${Uri.encodeComponent(normalizedCode)}/comments'
              : '');
    if (endpoint.isEmpty) {
      return (
        success: false,
        data: const <Map<String, dynamic>>[],
        errorMessage: 'Không xác định được mã sự cố.',
      );
    }

    try {
      final headers = <String, String>{};
      if (authToken != null && authToken!.isNotEmpty) {
        headers['authorization'] = 'Bearer $authToken';
      }
      final response = await sendApiRequest(
        method: 'GET',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: headers,
      );

      if (response.statusCode == 401) {
        isConnectedToBackend = true;
        _handleUnauthorized(endpoint);
        return (
          success: false,
          data: const <Map<String, dynamic>>[],
          errorMessage:
              'Phiên đăng nhập đã hết hạn (401). Vui lòng đăng nhập lại.',
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        isConnectedToBackend = true;
        sessionExpired = false;
        final decoded = jsonDecode(response.body);
        final rawList = decoded is Map
            ? (decoded['data'] ?? decoded['Data'])
            : (decoded is List ? decoded : null);
        if (rawList is List) {
          final parsed = rawList
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
          return (success: true, data: parsed, errorMessage: null);
        }
        return (
          success: true,
          data: const <Map<String, dynamic>>[],
          errorMessage: null,
        );
      }

      isConnectedToBackend = true;
      final err = _extractErrorMessage(response.body, response.statusCode);
      lastErrorMessage = err;
      return (
        success: false,
        data: const <Map<String, dynamic>>[],
        errorMessage: err,
      );
    } on TimeoutException catch (e) {
      isConnectedToBackend = false;
      const err = 'Kết nối tải tin nhắn quá thời gian chờ. Vui lòng thử lại.';
      lastErrorMessage = err;
      debugPrint('ApiService.fetchIncidentComments timeout on $endpoint: $e');
      return (
        success: false,
        data: const <Map<String, dynamic>>[],
        errorMessage: err,
      );
    } catch (e) {
      isConnectedToBackend = false;
      const err = 'Không thể kết nối máy chủ để tải tin nhắn trao đổi.';
      lastErrorMessage = err;
      debugPrint('ApiService.fetchIncidentComments error on $endpoint: $e');
      return (
        success: false,
        data: const <Map<String, dynamic>>[],
        errorMessage: err,
      );
    }
  }

  Future<({bool success, Map<String, dynamic>? data, String? errorMessage})>
  submitIncidentComment(
    int incidentId,
    String content, {
    String? ticketCode,
  }) async {
    final normalizedCode = ticketCode?.trim() ?? '';
    final endpoint = incidentId > 0
        ? '/incidents/$incidentId/comments'
        : (normalizedCode.isNotEmpty
              ? '/incidents/by-code/${Uri.encodeComponent(normalizedCode)}/comments'
              : '');
    if (endpoint.isEmpty) {
      return (
        success: false,
        data: null,
        errorMessage: 'Không xác định được mã sự cố.',
      );
    }

    try {
      final headers = <String, String>{'content-type': 'application/json'};
      if (authToken != null && authToken!.isNotEmpty) {
        headers['authorization'] = 'Bearer $authToken';
      }
      final response = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('$baseUrl$endpoint'),
        headers: headers,
        body: jsonEncode({'content': content}),
      );

      if (response.statusCode == 401) {
        isConnectedToBackend = true;
        _handleUnauthorized(endpoint);
        return (
          success: false,
          data: null,
          errorMessage:
              'Phiên đăng nhập đã hết hạn (401). Vui lòng đăng nhập lại.',
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        isConnectedToBackend = true;
        sessionExpired = false;
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final ok = decoded['success'] == true || decoded['Success'] == true;
          final rawData = decoded['data'] ?? decoded['Data'];
          if (ok && rawData is Map) {
            return (
              success: true,
              data: Map<String, dynamic>.from(rawData),
              errorMessage: null,
            );
          }
          final msg = (decoded['message'] ?? decoded['Message'])?.toString();
          return (
            success: false,
            data: null,
            errorMessage: msg ?? 'Máy chủ không xác nhận đã lưu tin nhắn.',
          );
        }
        return (
          success: false,
          data: null,
          errorMessage: 'Dữ liệu phản hồi từ máy chủ không hợp lệ.',
        );
      }

      isConnectedToBackend = true;
      final err = _extractErrorMessage(response.body, response.statusCode);
      lastErrorMessage = err;
      return (success: false, data: null, errorMessage: err);
    } on TimeoutException catch (e) {
      isConnectedToBackend = false;
      const err = 'Gửi tin nhắn quá thời gian chờ. Vui lòng thử lại.';
      lastErrorMessage = err;
      debugPrint('ApiService.submitIncidentComment timeout on $endpoint: $e');
      return (success: false, data: null, errorMessage: err);
    } catch (e) {
      isConnectedToBackend = false;
      const err = 'Không thể kết nối máy chủ để gửi tin nhắn.';
      lastErrorMessage = err;
      debugPrint('ApiService.submitIncidentComment error on $endpoint: $e');
      return (success: false, data: null, errorMessage: err);
    }
  }

  Future<List<Map<String, dynamic>>> getIncidentComments(int incidentId) async {
    final result = await fetchIncidentComments(incidentId);
    return result.data;
  }

  Future<Map<String, dynamic>?> postIncidentComment(
    int incidentId,
    String content,
  ) async {
    final result = await submitIncidentComment(incidentId, content);
    if (!result.success || result.data == null) return null;
    return {'success': true, 'data': result.data};
  }

  Future<Map<String, dynamic>?> getMyProfile() async {
    final response = await _get('/profile/me');
    return response is Map<String, dynamic>
        ? response['data'] as Map<String, dynamic>?
        : null;
  }

  Future<Map<String, dynamic>?> saveMyProfile(Map<String, dynamic> profile) =>
      _put('/profile/me', profile);

  Future<Map<String, dynamic>?> saveAvatarSelection(String? avatarUrl) =>
      _put('/profile/me/avatar', {'avatarUrl': avatarUrl});

  Future<String?> uploadMyAvatar({
    required String base64Data,
    required String fileName,
    required String contentType,
  }) async {
    final response = await _post('/profile/me/avatar', {
      'base64Data': base64Data,
      'fileName': fileName,
      'contentType': contentType,
    }, timeout: const Duration(seconds: 45));
    final data = response?['data'];
    final url = data is Map ? data['avatarUrl']?.toString() : null;
    return response?['success'] == true ? url : null;
  }

  Future<List<Map<String, dynamic>>> getIncidents() async {
    final response = await _get('/incidents');
    final data = response is Map ? response['data'] : null;
    return data is List
        ? data
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : const [];
  }

  Future<Map<String, dynamic>?> updateIncidentStatus({
    required int incidentId,
    required String status,
    bool isFalseAlarm = false,
    String? reason,
    int blockReporterMinutes = 0,
  }) => _patch('/incidents/$incidentId/status', {
    'status': status,
    'isFalseAlarm': isFalseAlarm,
    'reason': ?reason,
    'penalizeReporter': isFalseAlarm,
    'blockReporterMinutes': blockReporterMinutes,
  });

  Future<Map<String, dynamic>?> manageCallRestriction({
    required int userId,
    required bool restricted,
    int? blockMinutes,
    String? reason,
  }) => _put('/calls/restrictions/$userId', {
    'isCallRestricted': restricted,
    'blockMinutes': ?blockMinutes,
    'reason': ?reason,
    'clearFlag': !restricted,
  });

  Future<Map<String, dynamic>?> initiateIncidentCall({
    int? incidentId,
    String callPurpose = 'Maintenance',
    String? contextType,
    String? contextId,
    int? roomId,
    int? buildingId,
    int? targetUserId,
    int? socialRoomId,
    required String targetRole,
    required String callMode,
    String? note,
  }) => _post('/calls/initiate', {
    if (incidentId != null && incidentId > 0) 'incidentId': incidentId,
    'callPurpose': callPurpose,
    if (contextType != null && contextType.isNotEmpty)
      'contextType': contextType,
    if (contextId != null && contextId.isNotEmpty) 'contextId': contextId,
    if (roomId != null && roomId > 0) 'roomId': roomId,
    if (buildingId != null && buildingId > 0) 'buildingId': buildingId,
    if (targetUserId != null && targetUserId > 0) 'targetUserId': targetUserId,
    if (socialRoomId != null && socialRoomId > 0) 'socialRoomId': socialRoomId,
    'targetRole': targetRole,
    'callMode': callMode,
    if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
  });

  /// Lấy lịch sử cuộc gọi đã cô lập theo ngữ cảnh (incident | booking | social_chat) và mã phiếu/phòng.
  /// Trả về `null` khi lỗi HTTP/mạng để caller chủ động áp dụng backoff (tránh spam polling).
  Future<List<Map<String, dynamic>>?> getCallHistoryOrNull({
    required String contextType,
    String? contextId,
  }) async {
    final qs = Uri(
      queryParameters: {
        'contextType': contextType,
        if (contextId != null && contextId.trim().isNotEmpty)
          'contextId': contextId.trim(),
      },
    ).query;
    final res = await _get('/calls/history?$qs', maxRetries: 0);
    if (res == null) return null;
    final data = res['data'];
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> getCallHistory({
    required String contextType,
    String? contextId,
  }) async {
    return (await getCallHistoryOrNull(
          contextType: contextType,
          contextId: contextId,
        )) ??
        const [];
  }

  Future<Map<String, dynamic>?> acceptIncidentCall(String sessionId) =>
      _post('/calls/$sessionId/accept', const {});

  Future<Map<String, dynamic>?> rejectIncidentCall(String sessionId) =>
      _post('/calls/$sessionId/reject', const {'reason': 'Từ chối cuộc gọi'});

  Future<Map<String, dynamic>?> endIncidentCall(
    String sessionId, {
    String? reason,
  }) =>
      _post('/calls/$sessionId/end', {'reason': reason ?? 'Kết thúc cuộc gọi'});

  Future<List<Map<String, dynamic>>> getActiveIncidentCalls() async {
    final response = await _get('/calls/active');
    final data = response is Map ? response['data'] : null;
    return data is List
        ? data
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : const [];
  }

  String? secureCallSessionId;
  String? secureCallChannelToken;
  void setSecureCallCredentials(String? sessionId, String? channelToken) {
    secureCallSessionId = sessionId;
    secureCallChannelToken = channelToken;
  }

  Future<bool> postSecureCallSignal(
    String signalType,
    Map<String, dynamic> payload,
  ) async {
    final sessionId = secureCallSessionId;
    final token = secureCallChannelToken;
    if (sessionId == null || token == null) return false;
    final response = await _post('/calls/$sessionId/signals', {
      'sessionId': sessionId,
      'channelToken': token,
      'signalType': signalType,
      'payload': payload,
    });
    return response?['success'] == true;
  }

  Future<List<Map<String, dynamic>>> pollSecureCallSignals(
    String sessionId,
    int afterId,
  ) async {
    final token = secureCallChannelToken;
    if (token == null) return const [];
    final response = await _get(
      '/calls/$sessionId/signals?afterId=$afterId',
      maxRetries: 0,
      extraHeaders: {'X-Call-Channel-Token': token},
    );
    final data = response is Map ? response['data'] : null;
    return data is List
        ? data
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : const [];
  }

  /// Phân tích ảnh công tơ điện / đồng hồ nước trực tiếp bằng Gemini Vision ở Backend.
  /// TUYỆT ĐỐI KHÔNG fallback về Tesseract hay số giả lập/random.
  Future<MeterOcrResult> analyzeMeterOcr({
    required String dataUrl,
    required String meterType,
    required int previousReading,
  }) async {
    final cleanType = meterType.toLowerCase() == 'water' ? 'water' : 'electric';
    try {
      lastErrorMessage = null;
      final headers = <String, String>{'content-type': 'application/json'};
      if (authToken != null && authToken!.isNotEmpty) {
        headers['authorization'] = 'Bearer $authToken';
      }

      final response = await sendApiRequest(
        method: 'POST',
        uri: Uri.parse('$baseUrl/ocr/read-meter'),
        headers: headers,
        body: jsonEncode({
          'ImageBase64': dataUrl,
          'MeterType': cleanType,
          'PreviousReading': previousReading,
        }),
        timeout: const Duration(seconds: 32),
      );

      if (response.statusCode == 401) {
        isConnectedToBackend = true;
        _handleUnauthorized('/ocr/read-meter');
        return MeterOcrResult.failure(
          meterType: cleanType,
          previousReading: previousReading,
          errorCode: 'UNAUTHORIZED',
          warning:
              'Phiên đăng nhập đã hết hạn (401). Vui lòng đăng nhập lại để quét ảnh bằng AI Vision OCR.',
        );
      }

      Map<String, dynamic>? decoded;
      try {
        final obj = jsonDecode(response.body);
        if (obj is Map) {
          decoded = Map<String, dynamic>.from(obj);
        }
      } catch (_) {}

      isConnectedToBackend = true;
      if (decoded != null &&
          (decoded.containsKey('isReadable') || decoded.containsKey('warning'))) {
        return MeterOcrResult.fromJson(
          decoded,
          fallbackMeterType: cleanType,
          previousReading: previousReading,
        );
      }

      final serverMsg = decoded?['message']?.toString().trim();
      return MeterOcrResult.failure(
        meterType: cleanType,
        previousReading: previousReading,
        errorCode: 'HTTP_${response.statusCode}',
        warning: (serverMsg != null && serverMsg.isNotEmpty)
            ? serverMsg
            : 'Máy chủ AI Vision không đọc được ảnh (HTTP ${response.statusCode}). Vui lòng chụp lại hoặc nhập tay ở ô "Tùy chỉnh chỉ số".',
      );
    } on TimeoutException {
      isConnectedToBackend = false;
      return MeterOcrResult.failure(
        meterType: cleanType,
        previousReading: previousReading,
        errorCode: 'TIMEOUT',
        warning:
            'Kết nối tới dịch vụ AI Vision bị quá thời gian chờ. Vui lòng thử chụp lại hoặc nhập tay ở ô "Tùy chỉnh chỉ số".',
      );
    } catch (e) {
      isConnectedToBackend = false;
      debugPrint('ApiService.analyzeMeterOcr error: $e');
      return MeterOcrResult.failure(
        meterType: cleanType,
        previousReading: previousReading,
        errorCode: 'NETWORK_ERROR',
        warning:
            'Mất kết nối tới máy chủ AI Vision OCR. Không thể nhận diện tự động — vui lòng thử lại hoặc nhập tay ở ô "Tùy chỉnh chỉ số".',
      );
    }
  }

  // ===========================================================================
  // LƯU TRỮ BỀN VỮNG TOÀN HỆ THỐNG (SUPABASE POSTGRESQL)
  // ===========================================================================

  /// 1. Sổ theo dõi chỉ số điện nước cá nhân (RIÊNG TƯ 100% theo userId JWT — KHÔNG gửi Admin)
  Future<Map<String, dynamic>?> getPersonalMeterLogs() async {
    final res = await _get('/personal-meter-logs', maxRetries: 1);
    return res is Map<String, dynamic> ? res : null;
  }

  Future<Map<String, dynamic>?> savePersonalMeterLog(
    Map<String, dynamic> payload,
  ) => _post('/personal-meter-logs', payload);

  Future<bool> deletePersonalMeterLog(int logId) async {
    final res = await _delete('/personal-meter-logs/$logId');
    return res != null && res['success'] == true;
  }

  /// Tạo endpoint chia tiền phòng (không hardcode `2026-10`; nếu bỏ trống `period`, backend tự chọn kỳ hóa đơn mới nhất).
  static String buildCurrentSplitBillEndpoint({
    String? roomCode,
    String? period,
  }) {
    final qs = <String>[];
    if (period != null && period.trim().isNotEmpty) {
      qs.add('period=${Uri.encodeQueryComponent(period.trim())}');
    }
    if (roomCode != null && roomCode.trim().isNotEmpty) {
      qs.add('roomCode=${Uri.encodeQueryComponent(roomCode.trim())}');
    }
    return qs.isEmpty
        ? '/split-bills/current'
        : '/split-bills/current?${qs.join('&')}';
  }

  /// 2. Bảng chia tiền phòng ở ghép (đồng bộ Web & Flutter)
  Future<Map<String, dynamic>?> getCurrentSplitBill({
    String? roomCode,
    String? period,
  }) async {
    final endpoint = buildCurrentSplitBillEndpoint(
      roomCode: roomCode,
      period: period,
    );
    final res = await _get(endpoint, maxRetries: 1);
    return res is Map<String, dynamic> ? res : null;
  }

  Future<Map<String, dynamic>?> saveCurrentSplitBill(
    Map<String, dynamic> payload,
  ) => _post('/split-bills/current', payload);

  /// 3. Thông báo & Sự kiện cộng đồng + RSVP
  Future<List<Map<String, dynamic>>?> getCommunityAnnouncements() async {
    final res = await _get('/community/announcements', maxRetries: 1);
    if (res is Map && res['items'] is List) {
      return (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  Future<Map<String, dynamic>?> createCommunityAnnouncement({
    required String title,
    required String content,
    required String scope,
    required bool isImportant,
  }) => _post('/community/announcements', {
    'title': title,
    'content': content,
    'scope': scope,
    'isImportant': isImportant,
  });

  Future<bool> deleteCommunityAnnouncement(int id) async {
    final res = await _delete('/community/announcements/$id');
    return res != null && res['success'] == true;
  }

  Future<List<Map<String, dynamic>>?> getCommunityEvents() async {
    final res = await _get('/community/events', maxRetries: 1);
    if (res is Map && res['items'] is List) {
      return (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  Future<Map<String, dynamic>?> createCommunityEvent(
    Map<String, dynamic> payload,
  ) => _post('/community/events', payload);

  Future<Map<String, dynamic>?> toggleCommunityEventRsvp(int eventId) =>
      _post('/community/events/$eventId/toggle-rsvp', const {});

  /// 4. Vé khách vãng lai (Guest Pass)
  Future<List<Map<String, dynamic>>?> getGuestPasses() async {
    final res = await _get('/guest-passes', maxRetries: 1);
    if (res is Map && res['items'] is List) {
      return (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  Future<Map<String, dynamic>?> createGuestPass(Map<String, dynamic> payload) =>
      _post('/guest-passes', payload);

  Future<bool> revokeGuestPass(String passCode) async {
    final res = await _delete('/guest-passes/${Uri.encodeComponent(passCode)}');
    return res != null && res['success'] == true;
  }

  Future<bool> useGuestPass(String passCode) async {
    final res = await _post(
      '/guest-passes/${Uri.encodeComponent(passCode)}/use',
      const {},
    );
    return res != null && res['success'] == true;
  }

  /// 5. Đánh giá chất lượng xử lý sự cố (lưu PhieuSuCo.DanhGia)
  Future<Map<String, dynamic>?> rateIncident({
    required int incidentId,
    required int rating,
    required String comment,
  }) => _post('/incidents/$incidentId/rate', {
    'rating': rating,
    'comment': comment,
  });

  /// 6. Ghi chỉ số điện/nước chính thức của phòng từ Admin (lưu ChiSoSuDung)
  Future<Map<String, dynamic>?> recordRoomMeter({
    required String roomCode,
    required num electricReading,
    required num waterReading,
    String? note,
  }) => _post('/phong/${Uri.encodeComponent(roomCode)}/chi-so', {
    'electricReading': electricReading,
    'waterReading': waterReading,
    'note': ?note,
  });

  /// 7. Nhật ký mở khóa thông minh IoT từ xa
  Future<List<Map<String, dynamic>>?> getIotAccessLogs() async {
    final res = await _get('/iot/access-logs', maxRetries: 1);
    if (res is Map && res['items'] is List) {
      return (res['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return null;
  }

  Future<Map<String, dynamic>?> logIotUnlock({
    required String roomCode,
    String? method,
    String? note,
  }) => _post('/iot/unlock', {
    'roomCode': roomCode,
    'method': ?method,
    'note': ?note,
  });

  /// 8. Check-out & Thanh lý hợp đồng bền vững
  Future<Map<String, dynamic>?> checkoutContract(
    Map<String, dynamic> payload,
  ) => _post('/hopdong/checkout', payload);
}
