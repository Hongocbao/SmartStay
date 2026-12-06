import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/models/user_model.dart';
import 'package:smartstay/services/api_service.dart';

void main() {
  group('UserModel role routing & profile persistence', () {
    test('maps canonical and Vietnamese roles to backend call roles', () {
      final admin = UserModel(
        userId: 1,
        username: 'admin',
        email: 'admin@smartstay.vn',
        phone: '0909999888',
        fullName: 'Admin',
        role: 'Quản trị viên',
        backendRole: 'Admin',
      );
      final manager = UserModel(
        userId: 2,
        username: 'quanly',
        email: 'quanly@smartstay.vn',
        phone: '0909999888',
        fullName: 'Ban Quản Lý',
        role: 'Ban Quản lý & Kỹ thuật',
        backendRole: 'QuanLy',
      );
      final tech = UserModel(
        userId: 3,
        username: 'kythuat',
        email: 'kythuat@smartstay.vn',
        phone: '0909999777',
        fullName: 'Kỹ Thuật',
        role: 'Ban Quản lý & Kỹ thuật',
        backendRole: 'KyThuat',
      );
      final prospect = UserModel(
        userId: 200,
        username: 'khachmoi',
        email: 'khachmoi@smartstay.vn',
        phone: '0911222333',
        fullName: 'Khách Mới',
        role: 'Cư dân',
        roomCode: null,
      );

      expect(admin.effectiveBackendRole, equals('Admin'));
      expect(manager.effectiveBackendRole, equals('QuanLy'));
      expect(tech.effectiveBackendRole, equals('KyThuat'));
      expect(prospect.effectiveBackendRole, equals('CuDan'));
      expect(prospect.roomCode, isNull);
    });

    test('preserves and clears avatarUrl across copyWith and JSON round-trip', () {
      final user = UserModel(
        userId: 101,
        username: '2380600133',
        email: 'bao@smartstay.vn',
        phone: '0901234133',
        fullName: 'Hồ Ngọc Bảo',
        role: 'Cư dân',
        backendRole: 'CuDan',
        roomCode: 'P.305',
        avatarUrl: 'preset:indigo',
      );

      final roundTripped = UserModel.fromJson(user.toJson());
      expect(roundTripped.avatarUrl, equals('preset:indigo'));
      expect(roundTripped.roomCode, equals('P.305'));
      expect(roundTripped.effectiveBackendRole, equals('CuDan'));

      final cleared = roundTripped.copyWith(clearAvatar: true);
      expect(cleared.avatarUrl, isNull);
    });
  });

  group('ApiService secure call credentials & signaling guards', () {
    late ApiService api;

    setUp(() {
      api = ApiService();
      api.setSecureCallCredentials(null, null);
    });

    test('baseUrl does not end with trailing slash', () {
      expect(ApiService.baseUrl.endsWith('/'), isFalse);
      expect(ApiService.baseUrl, contains('/api'));
    });

    test('blocks signaling when session credentials are not set', () async {
      final posted = await api.postSecureCallSignal('webrtc_offer', {
        'type': 'offer',
        'sdp': 'v=0',
      });
      final polled = await api.pollSecureCallSignals('CS-MISSING', 0);

      expect(posted, isFalse);
      expect(polled, isEmpty);
    });

    test('stores and clears secure call session credentials cleanly', () {
      api.setSecureCallCredentials('CS-123456', 'secret-token');
      expect(api.secureCallSessionId, equals('CS-123456'));
      expect(api.secureCallChannelToken, equals('secret-token'));

      api.setSecureCallCredentials(null, null);
      expect(api.secureCallSessionId, isNull);
      expect(api.secureCallChannelToken, isNull);
    });
  });
}
