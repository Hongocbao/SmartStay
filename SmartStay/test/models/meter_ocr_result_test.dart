import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/models/meter_ocr_result.dart';
import 'package:smartstay/services/tiered_utility_service.dart';

void main() {
  group('MeterOcrResult strict validation & tiered billing', () {
    test('separates black integerValue and red decimalDigit for water meter', () {
      final res = MeterOcrResult.fromJson(
        {
          'isReadable': true,
          'meterType': 'water',
          'integerValue': 92,
          'decimalDigit': 4,
          'rawText': '0092.4',
          'confidence': 0.94,
          'warning': null,
          'success': true,
          'canAutoFill': true,
          'rotationDegrees': 90,
        },
        fallbackMeterType: 'water',
        previousReading: 84,
      );

      expect(res.isReadable, isTrue);
      expect(res.canAutoFill, isTrue);
      expect(res.integerValue, 92);
      expect(res.decimalDigit, 4);
      expect(res.confidencePercent, closeTo(94.0, 0.01));
      expect(res.consumption, 8);
      expect(res.isLessThanPrevious, isFalse);

      // Tính tiền nước bậc thang từ phần nguyên màu đen (8 m³ = 5*12k + 3*15k = 105,000đ)
      final calc = TieredUtilityService.calculateWater(res.consumption!.toDouble());
      expect(calc.totalAmount, 105000.0);
    });

    test('blocks auto-fill when confidence < 0.75', () {
      final res = MeterOcrResult.fromJson(
        {
          'isReadable': true,
          'meterType': 'water',
          'integerValue': 95,
          'decimalDigit': 7,
          'rawText': '0095.7',
          'confidence': 0.62,
          'warning': 'Mặt kính bị mờ hơi nước',
          'success': true,
        },
        fallbackMeterType: 'water',
        previousReading: 84,
      );

      expect(res.isReadable, isTrue);
      expect(res.isLowConfidence, isTrue);
      expect(res.canAutoFill, isFalse);
      expect(res.warning, isNotNull);
    });

    test('blocks auto-fill when isReadable is false', () {
      final res = MeterOcrResult.fromJson(
        {
          'isReadable': false,
          'meterType': 'electric',
          'integerValue': null,
          'decimalDigit': null,
          'rawText': '',
          'confidence': 0.12,
          'warning': 'Ảnh bị lóa không đọc được chữ số',
          'success': false,
        },
        fallbackMeterType: 'electric',
        previousReading: 1420,
      );

      expect(res.isReadable, isFalse);
      expect(res.canAutoFill, isFalse);
      expect(res.integerValue, isNull);
    });

    test('rejects reading below previousReading and never computes negative consumption', () {
      final res = MeterOcrResult.fromJson(
        {
          'isReadable': true,
          'meterType': 'water',
          'integerValue': 70,
          'decimalDigit': 2,
          'rawText': '0070.2',
          'confidence': 0.91,
          'warning': null,
          'success': true,
        },
        fallbackMeterType: 'water',
        previousReading: 84,
      );

      expect(res.isLessThanPrevious, isTrue);
      expect(res.canAutoFill, isFalse);
      expect(res.consumption, isNull);
      expect(res.validationError, contains('nhỏ hơn chỉ số kỳ trước'));
    });

    test('failure factory never fabricates simulated numbers', () {
      final res = MeterOcrResult.failure(
        meterType: 'water',
        warning: 'Mất kết nối AI Vision',
        errorCode: 'NETWORK_ERROR',
        previousReading: 84,
      );

      expect(res.isReadable, isFalse);
      expect(res.canAutoFill, isFalse);
      expect(res.integerValue, isNull);
      expect(res.decimalDigit, isNull);
      expect(res.confidence, 0.0);
    });
  });
}
