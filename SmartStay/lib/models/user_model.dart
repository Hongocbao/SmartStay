class UserModel {
  final int userId;
  final String username;
  final String email;
  final String phone;
  final String fullName;
  final String role;
  final String? backendRole;
  final String? roomCode;
  final bool mustChangePassword;
  final String? avatarUrl;
  final ResidentProfile? residentProfile;

  UserModel({
    required this.userId,
    required this.username,
    required this.email,
    required this.phone,
    required this.fullName,
    required this.role,
    this.backendRole,
    this.roomCode,
    this.mustChangePassword = false,
    this.avatarUrl,
    this.residentProfile,
  });

  static bool isValidRoomCode(String? code) {
    final c = code?.trim() ?? '';
    return c.isNotEmpty &&
        c.toUpperCase() != 'CHUA_CO_PHONG' &&
        c != 'P.---';
  }

  String? get assignedRoomCode {
    if (isValidRoomCode(roomCode)) return roomCode!.trim();
    if (isValidRoomCode(residentProfile?.roomCode)) {
      return residentProfile!.roomCode.trim();
    }
    return null;
  }

  bool get hasAssignedRoom => assignedRoomCode != null;

  String get effectiveRoomCode => assignedRoomCode ?? 'Chưa có phòng';

  String get effectiveBackendRole {
    final canonical = (backendRole ?? '').trim();
    if (const {'Admin', 'QuanLy', 'KyThuat', 'CuDan'}.contains(canonical)) {
      return canonical;
    }
    final backendLower = canonical.toLowerCase();
    if (backendLower.contains('admin') ||
        backendLower.contains('quản trị') ||
        backendLower.contains('quan tri')) {
      return 'Admin';
    }
    if (backendLower.contains('kỹ thuật') ||
        backendLower.contains('ky thuat') ||
        backendLower.contains('kythuat')) {
      return 'KyThuat';
    }
    if (backendLower.contains('quản lý') ||
        backendLower.contains('quan ly') ||
        backendLower.contains('quanly')) {
      return 'QuanLy';
    }
    if (backendLower.contains('cư dân') ||
        backendLower.contains('cu dan') ||
        backendLower == 'resident') {
      return 'CuDan';
    }
    final roleLower = role.toLowerCase();
    final usernameLower = username.toLowerCase();
    if (roleLower.contains('quản trị') || roleLower == 'admin') {
      return 'Admin';
    }
    if (usernameLower.contains('kythuat') ||
        usernameLower == 'tech' ||
        (roleLower.contains('kỹ thuật') && !roleLower.contains('quản lý'))) {
      return 'KyThuat';
    }
    if (roleLower.contains('quản lý') ||
        roleLower == 'manager' ||
        usernameLower.contains('quanly')) {
      return 'QuanLy';
    }
    return 'CuDan';
  }

  UserModel copyWith({
    int? userId,
    String? username,
    String? email,
    String? phone,
    String? fullName,
    String? role,
    String? backendRole,
    String? roomCode,
    bool clearRoomCode = false,
    bool? mustChangePassword,
    String? avatarUrl,
    bool clearAvatar = false,
    ResidentProfile? residentProfile,
  }) {
    return UserModel(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      fullName: fullName ?? this.fullName,
      role: role ?? this.role,
      backendRole: backendRole ?? this.backendRole,
      roomCode: clearRoomCode ? null : (roomCode ?? this.roomCode),
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      residentProfile: residentProfile ?? this.residentProfile,
    );
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      userId: json['userId'] ?? 0,
      username: json['username'] ?? '',
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
      fullName: json['fullName'] ?? '',
      role: json['role'] ?? 'Cư dân',
      backendRole: json['backendRole'] as String?,
      roomCode: json['roomCode'],
      mustChangePassword: json['mustChangePassword'] ?? false,
      avatarUrl: json['avatarUrl'],
      residentProfile: json['residentProfile'] != null
          ? ResidentProfile.fromJson(json['residentProfile'])
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'username': username,
      'email': email,
      'phone': phone,
      'fullName': fullName,
      'role': role,
      'backendRole': effectiveBackendRole,
      'roomCode': roomCode,
      'mustChangePassword': mustChangePassword,
      'avatarUrl': avatarUrl,
      'residentProfile': residentProfile?.toJson(),
    };
  }
}

class ResidentProfile {
  final int residentId;
  final String roomCode;
  final String buildingName;
  final int floorNumber;
  final DateTime? dateOfBirth;
  final String gender;
  final String idCardNumber;
  final String permanentAddress;
  final String emergencyContactName;
  final String emergencyContactPhone;

  ResidentProfile({
    required this.residentId,
    required this.roomCode,
    required this.buildingName,
    required this.floorNumber,
    this.dateOfBirth,
    required this.gender,
    required this.idCardNumber,
    required this.permanentAddress,
    required this.emergencyContactName,
    required this.emergencyContactPhone,
  });

  ResidentProfile copyWith({
    int? residentId,
    String? roomCode,
    String? buildingName,
    int? floorNumber,
    DateTime? dateOfBirth,
    bool clearDateOfBirth = false,
    String? gender,
    String? idCardNumber,
    String? permanentAddress,
    String? emergencyContactName,
    String? emergencyContactPhone,
  }) {
    return ResidentProfile(
      residentId: residentId ?? this.residentId,
      roomCode: roomCode ?? this.roomCode,
      buildingName: buildingName ?? this.buildingName,
      floorNumber: floorNumber ?? this.floorNumber,
      dateOfBirth: clearDateOfBirth ? null : (dateOfBirth ?? this.dateOfBirth),
      gender: gender ?? this.gender,
      idCardNumber: idCardNumber ?? this.idCardNumber,
      permanentAddress: permanentAddress ?? this.permanentAddress,
      emergencyContactName: emergencyContactName ?? this.emergencyContactName,
      emergencyContactPhone:
          emergencyContactPhone ?? this.emergencyContactPhone,
    );
  }

  factory ResidentProfile.fromJson(Map<String, dynamic> json) {
    final rawDob = (json['dateOfBirth'] ?? '').toString().trim();
    return ResidentProfile(
      residentId: (json['residentId'] as num?)?.toInt() ?? 0,
      roomCode: (json['roomCode'] ?? '').toString(),
      buildingName: (json['buildingName'] ?? '').toString(),
      floorNumber: (json['floorNumber'] as num?)?.toInt() ?? 0,
      dateOfBirth: rawDob.isEmpty ? null : DateTime.tryParse(rawDob),
      gender: (json['gender'] ?? '').toString(),
      idCardNumber: (json['idCardNumber'] ?? '').toString(),
      permanentAddress: (json['permanentAddress'] ?? '').toString(),
      emergencyContactName: (json['emergencyContactName'] ?? '').toString(),
      emergencyContactPhone: (json['emergencyContactPhone'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'residentId': residentId,
      'roomCode': roomCode,
      'buildingName': buildingName,
      'floorNumber': floorNumber,
      'dateOfBirth': dateOfBirth?.toIso8601String(),
      'gender': gender,
      'idCardNumber': idCardNumber,
      'permanentAddress': permanentAddress,
      'emergencyContactName': emergencyContactName,
      'emergencyContactPhone': emergencyContactPhone,
    };
  }
}

class RoommateInfoModel {
  final int userId;
  final String name;
  final String roleBadge;
  final String mssv;
  final String code;
  final String phone;
  final bool isPaid;
  final int stayDays;
  final double customRatio;

  const RoommateInfoModel({
    this.userId = 0,
    required this.name,
    required this.roleBadge,
    required this.mssv,
    required this.code,
    this.phone = '',
    this.isPaid = false,
    this.stayDays = 30,
    this.customRatio = 1.0,
  });

  factory RoommateInfoModel.fromJson(Map<String, dynamic> json) =>
      RoommateInfoModel(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        name: (json['name'] ?? 'Thành viên').toString(),
        roleBadge: (json['roleBadge'] ?? 'Thành viên').toString(),
        mssv: (json['mssv'] ?? '').toString(),
        code: (json['code'] ?? 'TV').toString(),
        phone: (json['phone'] ?? '').toString(),
        isPaid: json['isPaid'] == true,
        stayDays: (json['stayDays'] as num?)?.toInt() ?? 30,
        customRatio: (json['customRatio'] as num?)?.toDouble() ?? 1.0,
      );

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'name': name,
    'roleBadge': roleBadge,
    'mssv': mssv,
    'code': code,
    'phone': phone,
    'isPaid': isPaid,
    'stayDays': stayDays,
    'customRatio': customRatio,
  };
}
