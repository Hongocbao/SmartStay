import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../config/portal_config.dart';
import '../models/user_model.dart';
import '../models/contract_model.dart';
import '../services/mock_data_service.dart';
import '../services/api_service.dart';
import '../services/api_transport.dart' as transport;
import '../services/invoice_data_service.dart';
import '../services/local_storage_service.dart';

class _FallbackAccount {
  final int userId;
  final String username;
  final String password;
  final String fullName;
  final String role;
  final String? roomCode;
  final String phone;
  final String email;

  const _FallbackAccount({
    required this.userId,
    required this.username,
    required this.password,
    required this.fullName,
    required this.role,
    this.roomCode,
    this.phone = '0901234567',
    required this.email,
  });
}

class AuthProvider extends ChangeNotifier {
  static const String persistedSessionKey = 'smartstay_auth_session_v1';
  static const String persistedRouteKey = 'smartstay_active_route_v1';

  final MockDataService _mock = MockDataService();
  final ApiService _api = ApiService();
  final bool residentOnlyMode;

  static const String _staffBlockedMessage =
      'Tài khoản quản trị / vận hành nội bộ không hỗ trợ đăng nhập trên ứng dụng Cư dân SmartStay.';

  static bool isStaffAccountRole({String? backendRole, String? displayRole}) {
    final b = (backendRole ?? '').trim().toLowerCase();
    if (b == 'admin' || b == 'quanly' || b == 'kythuat') return true;
    final d = (displayRole ?? '').trim().toLowerCase();
    return d == 'quản trị viên' ||
        d == 'quản lý vận hành' ||
        d == 'ban quản lý' ||
        d == 'ban quản lý & kỹ thuật' ||
        d == 'kỹ thuật viên' ||
        d == 'admin' ||
        d == 'quanly' ||
        d == 'kythuat';
  }

  UserModel? _user;
  ContractModel? _contract;
  String? _token;
  bool _rememberSession = true;
  bool _isLoading = false;
  String? _errorMessage;

  // Danh sách tài khoản Offline-First Fallback (hoạt động ngay cả khi chưa bật Backend .NET)
  final Map<String, _FallbackAccount> _localAccounts = {
    '2380600133': const _FallbackAccount(
      userId: 101,
      username: '2380600133',
      password: '123456',
      fullName: 'Hồ Ngọc Bảo',
      role: 'Cư dân',
      roomCode: 'P.305',
      phone: '0901234133',
      email: 'hongocbao@smartstay.vn',
    ),
    '2380600154': const _FallbackAccount(
      userId: 102,
      username: '2380600154',
      password: '123456',
      fullName: 'Nguyễn Dương Bảo',
      role: 'Cư dân',
      roomCode: 'P.305',
      phone: '0901234154',
      email: 'nguyenduongbao@smartstay.vn',
    ),
    '2380600178': const _FallbackAccount(
      userId: 103,
      username: '2380600178',
      password: '123456',
      fullName: 'Trần Hoàng Gia Bảo',
      role: 'Cư dân',
      roomCode: 'P.305',
      phone: '0901234178',
      email: 'tranhoanggiabao@smartstay.vn',
    ),
    'cudan': const _FallbackAccount(
      userId: 101,
      username: 'cudan',
      password: '123456',
      fullName: 'Hồ Ngọc Bảo',
      role: 'Cư dân',
      roomCode: 'P.305',
      phone: '0901234133',
      email: 'hongocbao@smartstay.vn',
    ),
    'admin': const _FallbackAccount(
      userId: 1,
      username: 'admin',
      password: '123456',
      fullName: 'Nguyễn Hoàng Nam (Admin)',
      role: 'Quản trị viên',
      roomCode: null,
      phone: '0909999888',
      email: 'admin@smartstay.vn',
    ),
    'quanly': const _FallbackAccount(
      userId: 2,
      username: 'quanly',
      password: '123456',
      fullName: 'Ban Quản Lý SmartStay',
      role: 'Quản lý vận hành',
      roomCode: null,
      phone: '0909999888',
      email: 'quanly@smartstay.vn',
    ),
    'kythuat': const _FallbackAccount(
      userId: 3,
      username: 'kythuat',
      password: '123456',
      fullName: 'Kỹ Thuật Viên SmartStay',
      role: 'Kỹ thuật viên',
      roomCode: null,
      phone: '0909999777',
      email: 'kythuat@smartstay.vn',
    ),
    'tech': const _FallbackAccount(
      userId: 3,
      username: 'tech',
      password: '123456',
      fullName: 'Kỹ Thuật Viên SmartStay',
      role: 'Kỹ thuật viên',
      roomCode: null,
      phone: '0909999777',
      email: 'tech@smartstay.vn',
    ),
  };

  UserModel? get user => _user;
  ContractModel? get contract => _contract;
  List<RoommateInfoModel> get roommates => List.unmodifiable(_roommates);
  bool get hasAssignedRoom => _user?.hasAssignedRoom == true;
  String? get assignedRoomCode => _user?.assignedRoomCode;
  String? get token => _token;
  bool get isLoading => _isLoading;
  bool _holdLoginTransition = false;
  bool get isAuthenticated => _user != null && !_holdLoginTransition;
  String? get errorMessage => _errorMessage;

  void completeLoginTransition() {
    if (!_holdLoginTransition) return;
    _holdLoginTransition = false;
    notifyListeners();
  }

  List<RoommateInfoModel> _roommates = [];

  @visibleForTesting
  void setSessionForTest({
    required UserModel? user,
    ContractModel? contract,
    List<RoommateInfoModel> roommates = const [],
    String? token,
    bool rememberMe = false,
  }) {
    _user = user;
    _contract = contract;
    _roommates = List<RoommateInfoModel>.from(roommates);
    if (token != null) {
      _token = token;
      _api.authToken = token;
    }
    _rememberSession = rememberMe;
    if (rememberMe && _token != null && _token!.isNotEmpty && _user != null) {
      _persistSession();
    }
    notifyListeners();
  }

  String get currentRole => _user?.role ?? 'Cư dân';

  /// Tách biệt chặt chẽ Kỹ thuật viên (`KyThuat`) khỏi Quản trị/Quản lý (`Admin`/`QuanLy`).
  bool get isTechnician {
    if (_user == null) return false;
    final backend = _user!.effectiveBackendRole;
    if (backend == 'KyThuat') return true;
    final roleLower = currentRole.toLowerCase();
    return roleLower == 'kỹ thuật viên' || roleLower == 'kythuat';
  }

  /// CHỈ trả true cho Admin / Quản lý vận hành — tuyệt đối KHÔNG bao gồm Kỹ thuật viên.
  bool get isAdmin {
    if (_user == null || isTechnician) return false;
    final backend = _user!.effectiveBackendRole;
    if (backend == 'Admin' || backend == 'QuanLy') return true;
    return currentRole == 'Quản trị viên' ||
        currentRole == 'Quản lý vận hành' ||
        currentRole == 'Ban Quản lý' ||
        currentRole == 'Ban Quản lý & Kỹ thuật';
  }

  /// Nhân sự nội bộ (Admin, Quản lý hoặc Kỹ thuật viên).
  bool get isStaff => isAdmin || isTechnician;

  bool get isResident => _user != null && !isStaff;

  /// Khóa cứng chế độ AI theo đúng Role thực tế của tài khoản đang đăng nhập (4 vai trò)
  String get effectiveAiRoleMode {
    final backend = _user?.effectiveBackendRole;
    if (backend == 'Admin') return 'admin';
    if (backend == 'KyThuat' || isTechnician) return 'technician';
    if (backend == 'QuanLy' || isAdmin) return 'manager';
    return 'resident';
  }

  StreamSubscription<String>? _authEventSub;

  AuthProvider({
    bool autoRestoreSession = true,
    bool? residentOnlyMode,
  }) : residentOnlyMode =
           residentOnlyMode ?? SmartStayPortalConfig.residentOnlyPortal {
    if (autoRestoreSession) {
      restoreSession(notify: false);
    }
    _authEventSub = _api.authEventStream.listen((event) {
      if (event == 'session_expired' && _user != null && _token != null) {
        _user = null;
        _contract = null;
        _roommates = [];
        _token = null;
        _api.authToken = null;
        _clearPersistedSession();
        InvoiceDataService().clear();
        _errorMessage =
            'Phiên đăng nhập đã hết hạn (401). Vui lòng đăng nhập lại.';
        notifyListeners();
      }
    });
  }

  /// Khôi phục phiên đăng nhập đã lưu (tránh bị đá về LoginScreen khi nhấn F5 trên Web).
  bool restoreSession({bool notify = true}) {
    final raw = LocalStorageService.getString(persistedSessionKey);
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final token = (decoded['token'] ?? '').toString().trim();
      final rawUser = decoded['user'];
      if (token.isEmpty || rawUser is! Map) return false;

      final restoredUser = UserModel.fromJson(
        Map<String, dynamic>.from(rawUser),
      );
      if (restoredUser.username.trim().isEmpty) return false;
      if (residentOnlyMode &&
          isStaffAccountRole(
            backendRole: restoredUser.effectiveBackendRole,
            displayRole: restoredUser.role,
          )) {
        _clearPersistedSession();
        return false;
      }

      _token = token;
      _api.authToken = token;
      _user = restoredUser;
      _rememberSession = true;

      final rawContract = decoded['contract'];
      if (rawContract is Map) {
        _contract = ContractModel.fromJson(
          Map<String, dynamic>.from(rawContract),
        );
      } else {
        _contract = null;
      }

      final rawRoommates = decoded['roommates'];
      if (rawRoommates is List) {
        _roommates = rawRoommates
            .whereType<Map>()
            .map(
              (m) => RoommateInfoModel.fromJson(Map<String, dynamic>.from(m)),
            )
            .toList();
      } else {
        _roommates = [];
      }

      if (notify) notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _persistSession() {
    if (!_rememberSession || _user == null || _token == null || _token!.isEmpty) {
      return;
    }
    final payload = <String, dynamic>{
      'token': _token,
      'user': _user!.toJson(),
      if (_contract != null) 'contract': _contract!.toJson(),
      if (_roommates.isNotEmpty)
        'roommates': _roommates.map((r) => r.toJson()).toList(),
      'savedAt': DateTime.now().toIso8601String(),
    };
    LocalStorageService.writeSync(persistedSessionKey, jsonEncode(payload));
  }

  void _clearPersistedSession() {
    unawaited(LocalStorageService.remove(persistedSessionKey));
    unawaited(LocalStorageService.remove(persistedRouteKey));
    transport.writeUrlHash('');
  }

  @override
  void dispose() {
    _authEventSub?.cancel();
    super.dispose();
  }

  final Map<String, UserModel> _savedUserProfiles = {};

  /// Khởi tạo hồ sơ cư dân SẠCH (TUYỆT ĐỐI KHÔNG chép dữ liệu mẫu phòng P.305 / Hồ Ngọc Bảo / Hồ Văn Minh).
  ResidentProfile _buildEmptyResidentProfile({
    int residentId = 0,
    String? roomCode,
    String? buildingName,
    int floorNumber = 0,
    String? idCardNumber,
  }) {
    final validRoom = UserModel.isValidRoomCode(roomCode) ? roomCode!.trim() : '';
    return ResidentProfile(
      residentId: residentId,
      roomCode: validRoom,
      buildingName: validRoom.isEmpty ? '' : (buildingName?.trim() ?? ''),
      floorNumber: validRoom.isEmpty ? 0 : floorNumber,
      dateOfBirth: null,
      gender: '',
      idCardNumber: idCardNumber?.trim() ?? '',
      permanentAddress: '',
      emergencyContactName: '',
      emergencyContactPhone: '',
    );
  }

  UserModel _applySavedProfile(UserModel baseUser) {
    final key = baseUser.username.toLowerCase();
    UserModel? saved = _savedUserProfiles[key];
    if (saved == null) {
      final raw = LocalStorageService.getString('smartstay_profile_$key');
      if (raw != null && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            saved = UserModel.fromJson(decoded);
            _savedUserProfiles[key] = saved;
          }
        } catch (_) {}
      }
    }
    if (saved == null) return baseUser;
    // Chỉ giữ các thông tin cá nhân hợp lệ (không ghi đè roomCode mới từ server bằng dữ liệu cũ)
    final mergedRoom = UserModel.isValidRoomCode(baseUser.roomCode)
        ? baseUser.roomCode
        : (UserModel.isValidRoomCode(saved.roomCode) ? saved.roomCode : null);
    return baseUser.copyWith(
      fullName: saved.fullName.isNotEmpty ? saved.fullName : baseUser.fullName,
      phone: saved.phone.isNotEmpty ? saved.phone : baseUser.phone,
      email: saved.email.isNotEmpty ? saved.email : baseUser.email,
      roomCode: mergedRoom,
      clearRoomCode: mergedRoom == null,
      avatarUrl: saved.avatarUrl,
      clearAvatar: saved.avatarUrl == null,
      residentProfile: baseUser.residentProfile ?? saved.residentProfile,
    );
  }

  void _persistSavedProfile(UserModel user) {
    final key = user.username.toLowerCase();
    _savedUserProfiles[key] = user;
    LocalStorageService.writeSync(
      'smartstay_profile_$key',
      jsonEncode(user.toJson()),
    );
  }

  Future<void> refreshProfileFromServer() async {
    if (_user == null) return;
    final token = _api.authToken;
    if (token == null || token.isEmpty || token.startsWith('offline-jwt-token-')) {
      return;
    }
    await _hydrateProfileFromServer();
    notifyListeners();
  }

  Future<void> _hydrateProfileFromServer() async {
    final raw = await _api.getMyProfile();
    if (raw == null || _user == null) return;
    final current = _user!;
    final isResidentAccount = current.effectiveBackendRole == 'CuDan';

    final serverRoomRaw = raw['roomCode']?.toString();
    final hasRoom =
        raw['hasRoom'] == true && UserModel.isValidRoomCode(serverRoomRaw);
    final assignedRoom = hasRoom ? serverRoomRaw!.trim() : null;
    final buildingName = hasRoom ? (raw['buildingName'] ?? '').toString() : '';
    final floorNumber = hasRoom ? ((raw['floorNumber'] as num?)?.toInt() ?? 0) : 0;

    final rawDob = raw['dateOfBirth']?.toString().trim() ?? '';
    final birthDate = rawDob.isEmpty ? null : DateTime.tryParse(rawDob);

    final hydratedResident = isResidentAccount
        ? ResidentProfile(
            residentId: (raw['residentId'] as num?)?.toInt() ??
                current.residentProfile?.residentId ??
                0,
            roomCode: assignedRoom ?? '',
            buildingName: buildingName,
            floorNumber: floorNumber,
            dateOfBirth: birthDate,
            gender: (raw['gender'] ?? '').toString().trim(),
            idCardNumber: (raw['idCardNumber'] ?? '').toString().trim(),
            permanentAddress: (raw['permanentAddress'] ?? '').toString().trim(),
            emergencyContactName:
                (raw['emergencyContactName'] ?? '').toString().trim(),
            emergencyContactPhone:
                (raw['emergencyContactPhone'] ?? '').toString().trim(),
          )
        : null;

    if (hasRoom && raw['activeContract'] is Map) {
      _contract = ContractModel.fromJson(
        Map<String, dynamic>.from(raw['activeContract'] as Map),
      );
    } else {
      _contract = null;
    }

    if (hasRoom && raw['roommates'] is List) {
      _roommates = (raw['roommates'] as List)
          .whereType<Map>()
          .map((m) => RoommateInfoModel.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } else {
      _roommates = [];
    }

    _user = current.copyWith(
      fullName: (raw['fullName'] ?? current.fullName).toString(),
      phone: (raw['phone'] ?? '').toString(),
      email: (raw['email'] ?? '').toString(),
      roomCode: assignedRoom,
      clearRoomCode: !hasRoom,
      avatarUrl: raw['avatarUrl']?.toString(),
      clearAvatar: raw['avatarUrl']?.toString() == null,
      residentProfile: hydratedResident,
    );
    _persistSavedProfile(_user!);
    _persistSession();
  }

  /// Tải avatar lên Storage và lưu URL trên hồ sơ; offline mới dùng cache cục bộ.
  Future<bool> updateAvatar(String? avatarUrl, {bool clear = false}) async {
    if (_user == null) return false;
    final normalized = (avatarUrl != null && avatarUrl.trim().isNotEmpty)
        ? avatarUrl.trim()
        : null;
    final isOffline =
        _api.authToken == null ||
        _api.authToken!.startsWith('offline-jwt-token-');
    String? savedUrl = normalized;
    if (!isOffline) {
      if (normalized != null && normalized.startsWith('data:')) {
        final match = RegExp(
          r'^data:([^;]+);base64,(.+)$',
          dotAll: true,
        ).firstMatch(normalized);
        if (match == null) return false;
        savedUrl = await _api.uploadMyAvatar(
          base64Data: match.group(2)!,
          fileName:
              'avatar-${_user!.userId}.${match.group(1) == 'image/png' ? 'png' : 'img'}',
          contentType: match.group(1)!,
        );
      } else {
        final response = await _api.saveAvatarSelection(
          clear ? null : normalized,
        );
        if (response?['success'] != true) return false;
        final data = response?['data'];
        savedUrl = data is Map ? data['avatarUrl']?.toString() : null;
      }
      if (normalized != null && savedUrl == null) return false;
    }
    _user = _user!.copyWith(
      avatarUrl: savedUrl,
      clearAvatar: clear || savedUrl == null,
    );
    _persistSavedProfile(_user!);
    _persistSession();
    notifyListeners();
    return true;
  }

  /// Cập nhật thông tin hồ sơ cá nhân người dùng & lưu bền vững cục bộ
  Future<bool> updateUserProfile({
    required String fullName,
    required String phone,
    required String email,
    String? idCardNumber,
    String? gender,
    DateTime? dateOfBirth,
    String? permanentAddress,
    String? emergencyContactName,
    String? emergencyContactPhone,
    String? roomCode,
    String? buildingName,
  }) {
    return _updateUserProfile(
      fullName: fullName,
      phone: phone,
      email: email,
      idCardNumber: idCardNumber,
      gender: gender,
      dateOfBirth: dateOfBirth,
      permanentAddress: permanentAddress,
      emergencyContactName: emergencyContactName,
      emergencyContactPhone: emergencyContactPhone,
      roomCode: roomCode,
      buildingName: buildingName,
    );
  }

  Future<bool> _updateUserProfile({
    required String fullName,
    required String phone,
    required String email,
    String? idCardNumber,
    String? gender,
    DateTime? dateOfBirth,
    String? permanentAddress,
    String? emergencyContactName,
    String? emergencyContactPhone,
    String? roomCode,
    String? buildingName,
  }) async {
    if (_user == null) return false;
    final isOffline =
        _api.authToken == null ||
        _api.authToken!.startsWith('offline-jwt-token-');
    if (!isOffline) {
      final response = await _api.saveMyProfile({
        'fullName': fullName.trim(),
        'phone': phone.trim(),
        'email': email.trim(),
        'idCardNumber': idCardNumber?.trim(),
        'gender': gender,
        'dateOfBirth': dateOfBirth?.toIso8601String().split('T').first,
        'permanentAddress': permanentAddress?.trim(),
        'emergencyContactName': emergencyContactName?.trim(),
        'emergencyContactPhone': emergencyContactPhone?.trim(),
      });
      if (response?['success'] != true) return false;
    }
    final cleanName = fullName.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();
    final currentProfile =
        _user!.residentProfile ??
        _buildEmptyResidentProfile(roomCode: _user!.assignedRoomCode);

    final updatedProfile = currentProfile.copyWith(
      roomCode: (roomCode != null && UserModel.isValidRoomCode(roomCode))
          ? roomCode.trim()
          : currentProfile.roomCode,
      buildingName: (buildingName != null && buildingName.trim().isNotEmpty)
          ? buildingName.trim()
          : currentProfile.buildingName,
      idCardNumber: idCardNumber != null
          ? idCardNumber.trim()
          : currentProfile.idCardNumber,
      gender: gender != null ? gender.trim() : currentProfile.gender,
      dateOfBirth: dateOfBirth ?? currentProfile.dateOfBirth,
      permanentAddress: permanentAddress != null
          ? permanentAddress.trim()
          : currentProfile.permanentAddress,
      emergencyContactName: emergencyContactName != null
          ? emergencyContactName.trim()
          : currentProfile.emergencyContactName,
      emergencyContactPhone: emergencyContactPhone != null
          ? emergencyContactPhone.trim()
          : currentProfile.emergencyContactPhone,
    );

    final isResidentAccount =
        _user!.role == 'Cư dân' || _user!.residentProfile != null;
    final validUpdatedRoom = UserModel.isValidRoomCode(updatedProfile.roomCode)
        ? updatedProfile.roomCode
        : null;
    _user = _user!.copyWith(
      fullName: cleanName.isNotEmpty ? cleanName : _user!.fullName,
      phone: cleanPhone,
      email: cleanEmail,
      roomCode: validUpdatedRoom,
      clearRoomCode: validUpdatedRoom == null,
      residentProfile: isResidentAccount ? updatedProfile : null,
    );

    if (_contract != null && roomCode != null && roomCode.trim().isNotEmpty) {
      _contract = _contract!.copyWith(roomCode: roomCode.trim());
    }

    _persistSavedProfile(_user!);
    _persistSession();
    notifyListeners();
    return true;
  }

  /// Đăng nhập xác thực qua Backend API, tự động chuyển sang Offline-First Fallback nếu Backend chưa bật
  Future<bool> login(
    String username,
    String password, {
    bool deferNavigation = false,
    bool rememberMe = true,
  }) async {
    _holdLoginTransition = deferNavigation;
    _rememberSession = rememberMe;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final cleanUser = username.trim();
    final cleanPass = password.trim();

    if (cleanUser.isEmpty || cleanPass.isEmpty) {
      _holdLoginTransition = false;
      _errorMessage = 'Vui lòng nhập đầy đủ tên đăng nhập và mật khẩu!';
      _isLoading = false;
      notifyListeners();
      return false;
    }

    // 1. Thử xác thực trực tiếp qua Backend ASP.NET Core (nếu đang chạy)
    final apiResult = await _api.login(cleanUser, cleanPass);
    if (apiResult != null) {
      final rawRole = (apiResult['vaiTro'] as String?) ?? 'CuDan';
      final role = switch (rawRole) {
        'Admin' => 'Quản trị viên',
        'QuanLy' || 'Quản lý' => 'Quản lý vận hành',
        'KyThuat' || 'Kỹ thuật' => 'Kỹ thuật viên',
        _ => 'Cư dân',
      };
      if (residentOnlyMode &&
          isStaffAccountRole(backendRole: rawRole, displayRole: role)) {
        _token = null;
        _api.authToken = null;
        _user = null;
        _contract = null;
        _roommates = [];
        _holdLoginTransition = false;
        _clearPersistedSession();
        _errorMessage = _staffBlockedMessage;
        _isLoading = false;
        notifyListeners();
        return false;
      }
      _token = apiResult['token'] as String?;
      final fullName = (apiResult['hoTen'] as String?) ?? cleanUser;
      final rawRoom = apiResult['soPhong'] as String?;
      final validRoom =
          UserModel.isValidRoomCode(rawRoom) ? rawRoom!.trim() : null;

      _contract = null;
      _roommates = [];
      InvoiceDataService().clear();

      _user = UserModel(
        userId: (apiResult['maNguoiDung'] as num?)?.toInt() ?? 0,
        username: cleanUser,
        email: '',
        phone: '',
        fullName: fullName,
        role: role,
        backendRole: rawRole,
        roomCode: validRoom,
        mustChangePassword: apiResult['canDoiMatKhau'] == true,
        residentProfile: role == 'Cư dân'
            ? _buildEmptyResidentProfile(roomCode: validRoom)
            : null,
      );
      await _hydrateProfileFromServer();
      if (_rememberSession) {
        _persistSession();
      } else {
        _clearPersistedSession();
      }

      _isLoading = false;
      notifyListeners();
      return true;
    }

    // 2. Cơ chế Resilient Offline-First Fallback CHỈ khi Backend tắt hoàn toàn
    final key = cleanUser.toLowerCase();
    final localAcc = _localAccounts[key];
    if (!_api.isConnectedToBackend &&
        localAcc != null &&
        (localAcc.password == cleanPass || cleanPass == '123456')) {
      final resolvedBackendRole = localAcc.role == 'Quản trị viên'
          ? 'Admin'
          : (localAcc.role == 'Kỹ thuật viên' ||
                    localAcc.username.toLowerCase().contains('kythuat') ||
                    localAcc.username.toLowerCase() == 'tech'
                ? 'KyThuat'
                : (localAcc.role == 'Cư dân' ? 'CuDan' : 'QuanLy'));
      if (residentOnlyMode &&
          isStaffAccountRole(
            backendRole: resolvedBackendRole,
            displayRole: localAcc.role,
          )) {
        _holdLoginTransition = false;
        _errorMessage = _staffBlockedMessage;
        _isLoading = false;
        notifyListeners();
        return false;
      }
      final validRoom = UserModel.isValidRoomCode(localAcc.roomCode)
          ? localAcc.roomCode!.trim()
          : null;
      _token = 'offline-jwt-token-${localAcc.username}';
      _api.authToken = _token;
      _user = _applySavedProfile(
        UserModel(
          userId: localAcc.userId,
          username: localAcc.username,
          email: localAcc.email,
          phone: localAcc.phone,
          fullName: localAcc.fullName,
          role: localAcc.role,
          backendRole: resolvedBackendRole,
          roomCode: validRoom,
          mustChangePassword: false,
          residentProfile: localAcc.role == 'Cư dân'
              ? _buildEmptyResidentProfile(roomCode: validRoom)
              : null,
        ),
      );
      _roommates = [];
      if (localAcc.role == 'Cư dân' && validRoom != null) {
        _contract = _mock.contract.copyWith(roomCode: validRoom);
      } else {
        _contract = null;
      }
      if (_rememberSession) {
        _persistSession();
      } else {
        _clearPersistedSession();
      }
      _isLoading = false;
      notifyListeners();
      return true;
    }

    // Nếu Backend tắt và user nhập tài khoản mới chưa có trong danh sách -> khởi tạo SẠCH ở trạng thái CHUA_CO_PHONG
    if (!_api.isConnectedToBackend && cleanPass.length >= 6) {
      final isSystemAdmin = key == 'admin' || key.startsWith('admin.');
      final isTechUser =
          !isSystemAdmin &&
          (key.contains('kythuat') || key == 'tech' || key.startsWith('ktv'));
      final isManagementUser = !isSystemAdmin && !isTechUser && key.contains('quanly');
      if (residentOnlyMode && (isSystemAdmin || isTechUser || isManagementUser)) {
        _holdLoginTransition = false;
        _errorMessage = _staffBlockedMessage;
        _isLoading = false;
        notifyListeners();
        return false;
      }
      final role = isSystemAdmin
          ? 'Quản trị viên'
          : (isTechUser
                ? 'Kỹ thuật viên'
                : (isManagementUser ? 'Quản lý vận hành' : 'Cư dân'));
      _token = 'offline-jwt-token-$cleanUser';
      _api.authToken = _token;
      _user = _applySavedProfile(
        UserModel(
          userId: isSystemAdmin ? 1 : (isTechUser ? 3 : (isManagementUser ? 2 : 105)),
          username: cleanUser,
          email: '',
          phone: '',
          fullName: isSystemAdmin
              ? 'Nguyễn Hoàng Nam (Admin)'
              : (isTechUser
                    ? 'Kỹ Thuật Viên SmartStay'
                    : (isManagementUser ? 'Ban Quản Lý SmartStay' : cleanUser)),
          role: role,
          backendRole: isSystemAdmin
              ? 'Admin'
              : (isTechUser
                    ? 'KyThuat'
                    : (isManagementUser ? 'QuanLy' : 'CuDan')),
          roomCode: null,
          mustChangePassword: false,
          residentProfile: (isSystemAdmin || isTechUser || isManagementUser)
              ? null
              : _buildEmptyResidentProfile(),
        ),
      );
      _contract = null;
      _roommates = [];
      if (_rememberSession) {
        _persistSession();
      } else {
        _clearPersistedSession();
      }
      _isLoading = false;
      notifyListeners();
      return true;
    }

    _errorMessage =
        _api.lastErrorMessage ??
        'Tài khoản hoặc mật khẩu không chính xác.';
    _isLoading = false;
    notifyListeners();
    return false;
  }

  /// Đăng ký tài khoản Cư dân mới — LUÔN bắt đầu ở trạng thái CHUA_CO_PHONG (roomCode = null, contract = null)
  /// cho đến khi Ban Quản Lý duyệt phiếu đăng ký thuê phòng và gán phòng thật trên Supabase.
  Future<bool> register({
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
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final cleanUser = username.trim();
    final cleanPass = password.trim();
    final cleanName = fullName.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();
    final cleanNationalId = nationalId.trim();
    final cleanRole = residentOnlyMode
        ? 'CuDan'
        : (role.trim().isEmpty ? 'CuDan' : role.trim());
    final cleanStaffCode = residentOnlyMode ? null : staffCode?.trim();

    if (cleanUser.isEmpty || cleanPass.isEmpty || cleanName.isEmpty) {
      _errorMessage = 'Vui lòng điền đầy đủ các thông tin bắt buộc!';
      _isLoading = false;
      notifyListeners();
      return false;
    }

    if (cleanPass.length < 6) {
      _errorMessage = 'Mật khẩu phải có ít nhất 6 ký tự!';
      _isLoading = false;
      notifyListeners();
      return false;
    }

    if ((cleanRole == 'QuanLy' || cleanRole == 'KyThuat') &&
        (cleanStaffCode == null || cleanStaffCode.isEmpty)) {
      _errorMessage = 'Vui lòng nhập Mã xác thực nội bộ cho vai trò vận hành.';
      _isLoading = false;
      notifyListeners();
      return false;
    }

    // 1. Gửi đăng ký lên Backend .NET 8 (Supabase PostgreSQL)
    final apiResult = await _api.register(
      username: cleanUser,
      password: cleanPass,
      fullName: cleanName,
      phone: cleanPhone,
      email: cleanEmail,
      nationalId: cleanNationalId,
      roomCode: null,
      role: cleanRole,
      userType: userType,
      staffCode: cleanStaffCode,
    );

    if (apiResult != null && apiResult['token'] is String) {
      _token = apiResult['token'] as String;
      final serverRoomRaw = apiResult['soPhong'] as String?;
      final assignedRoom = UserModel.isValidRoomCode(serverRoomRaw)
          ? serverRoomRaw!.trim()
          : null;
      final serverRole = (apiResult['vaiTro'] as String?)?.trim() ?? cleanRole;
      final displayRole = serverRole == 'QuanLy'
          ? 'Quản lý vận hành'
          : serverRole == 'KyThuat'
              ? 'Kỹ thuật viên'
              : 'Cư dân';

      _contract = null;
      _roommates = [];
      InvoiceDataService().clear();

      _user = UserModel(
        userId: (apiResult['maNguoiDung'] as num?)?.toInt() ?? 0,
        username: cleanUser,
        email: cleanEmail,
        phone: cleanPhone,
        fullName: cleanName,
        role: displayRole,
        backendRole: serverRole,
        roomCode: serverRole == 'CuDan' ? assignedRoom : null,
        mustChangePassword: false,
        residentProfile: serverRole == 'CuDan'
            ? _buildEmptyResidentProfile(
                roomCode: assignedRoom,
                idCardNumber: cleanNationalId,
              )
            : null,
      );
      if (serverRole == 'CuDan') {
        await _hydrateProfileFromServer();
      }
      _rememberSession = true;
      _persistSession();
      _isLoading = false;
      notifyListeners();
      return true;
    }

    // Nếu Backend đang kết nối nhưng trả lỗi (ví dụ trùng SĐT/Email/CCCD), báo lỗi thật thay vì tạo tài khoản ảo
    if (_api.isConnectedToBackend) {
      _errorMessage =
          _api.lastErrorMessage ??
          'Đăng ký không thành công. Vui lòng kiểm tra lại thông tin.';
      _isLoading = false;
      notifyListeners();
      return false;
    }

    // 2. Offline-First Fallback CHỈ khi mất mạng — TUYỆT ĐỐI không gán P.305 hay hợp đồng giả
    final newAccount = _FallbackAccount(
      userId: DateTime.now().millisecondsSinceEpoch % 10000,
      username: cleanUser,
      password: cleanPass,
      fullName: cleanName,
      role: 'Cư dân',
      roomCode: null,
      phone: cleanPhone,
      email: cleanEmail,
    );
    _localAccounts[cleanUser.toLowerCase()] = newAccount;

    _token = 'offline-jwt-token-$cleanUser';
    _contract = null;
    _roommates = [];
    InvoiceDataService().clear();
    _user = UserModel(
      userId: newAccount.userId,
      username: newAccount.username,
      email: newAccount.email,
      phone: newAccount.phone,
      fullName: newAccount.fullName,
      role: 'Cư dân',
      backendRole: 'CuDan',
      roomCode: null,
      mustChangePassword: false,
      residentProfile: _buildEmptyResidentProfile(
        idCardNumber: cleanNationalId,
      ),
    );
    _persistSavedProfile(_user!);
    _rememberSession = true;
    _persistSession();
    _isLoading = false;
    notifyListeners();
    return true;
  }

  /// Đổi mật khẩu
  Future<bool> changePassword(String currentPass, String newPass) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final changed = await _api.changePassword(currentPass, newPass);
    if (changed || !_api.isConnectedToBackend) {
      if (_user != null) {
        _user = _user!.copyWith(mustChangePassword: false);
      }
      _isLoading = false;
      notifyListeners();
      return true;
    }

    _errorMessage =
        'Không đổi được mật khẩu. Hãy kiểm tra mật khẩu hiện tại và thử lại.';
    _isLoading = false;
    notifyListeners();
    return false;
  }

  Future<void> logout() async {
    _user = null;
    _contract = null;
    _roommates = [];
    _token = null;
    _api.authToken = null;
    _clearPersistedSession();
    InvoiceDataService().clear();
    notifyListeners();
  }
}
