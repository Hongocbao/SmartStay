import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartstay/services/local_storage_service.dart';
import 'package:smartstay/theme/smartstay_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetForTest();
    await LocalStorageService.init();
  });

  group('Persistence Upgrade — LocalStorageService & ThemeController', () {
    test('LocalStorageService preserves saved data across simulated restart', () async {
      await LocalStorageService.setString('smartstay_test_key', 'persisted_value');
      expect(LocalStorageService.getString('smartstay_test_key'), 'persisted_value');

      // Mô phỏng đóng & mở lại App (xóa RAM mirror, khởi tạo lại từ SharedPreferences)
      LocalStorageService.resetForTest();
      await LocalStorageService.init();

      expect(LocalStorageService.getString('smartstay_test_key'), 'persisted_value');
    });

    test('ThemeController persists Dark Mode across F5 / app restart', () async {
      final firstSession = ThemeController();
      expect(firstSession.isDark, isFalse);

      firstSession.toggle();
      expect(firstSession.isDark, isTrue);

      // Chờ async SharedPreferences ghi xong
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Mô phỏng F5 / khởi động lại App
      LocalStorageService.resetForTest();
      await LocalStorageService.init();
      final restartedSession = ThemeController();

      expect(restartedSession.mode, ThemeMode.dark);
      expect(restartedSession.isDark, isTrue);

      restartedSession.setMode(ThemeMode.light);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      LocalStorageService.resetForTest();
      await LocalStorageService.init();
      final thirdSession = ThemeController();
      expect(thirdSession.mode, ThemeMode.light);
    });

    test('Personal meter logs cache is isolated per userId and survives restart', () async {
      final user101Logs = [
        {
          'id': 501,
          'dateLabel': '10/12/2026 21:30',
          'modeLabel': 'Điện + Nước',
          'consumptionSummary': '120 kWh điện • 8 m³ nước',
          'estimatedCost': 285000.0,
        },
      ];

      await LocalStorageService.setString(
        'smartstay_personal_meter_logs_u101',
        jsonEncode(user101Logs),
      );

      // Simulate restart
      LocalStorageService.resetForTest();
      await LocalStorageService.init();

      final rawUser101 = LocalStorageService.getString(
        'smartstay_personal_meter_logs_u101',
      );
      final rawUser202 = LocalStorageService.getString(
        'smartstay_personal_meter_logs_u202',
      );

      expect(rawUser101, isNotNull);
      expect(rawUser202, isNull);

      final decoded = jsonDecode(rawUser101!) as List<dynamic>;
      expect(decoded, hasLength(1));
      expect((decoded.first as Map)['estimatedCost'], 285000.0);
    });

    test('Split bill cache preserves splitMethod and member payment state across restart', () async {
      final splitState = {
        'roomCode': 'P.305',
        'splitMethod': 'days',
        'members': [
          {'name': 'Hồ Ngọc Bảo', 'code': 'BAO1', 'isPaid': true, 'stayDays': 30},
          {'name': 'Nguyễn Dương Bảo', 'code': 'BAO2', 'isPaid': true, 'stayDays': 28},
          {'name': 'Trần Hoàng Gia Bảo', 'code': 'BAO3', 'isPaid': true, 'stayDays': 20},
        ],
      };

      await LocalStorageService.setString(
        'smartstay_split_bill_v2_u101',
        jsonEncode(splitState),
      );

      LocalStorageService.resetForTest();
      await LocalStorageService.init();

      final raw = LocalStorageService.getString('smartstay_split_bill_v2_u101');
      expect(raw, isNotNull);
      final parsed = jsonDecode(raw!) as Map<String, dynamic>;
      expect(parsed['splitMethod'], 'days');
      final members = parsed['members'] as List<dynamic>;
      expect(members.every((m) => (m as Map)['isPaid'] == true), isTrue);
    });
  });
}
