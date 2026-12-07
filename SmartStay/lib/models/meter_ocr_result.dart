/// Kết quả chuẩn hóa từ Backend Gemini Vision OCR (/api/ocr/read-meter).
/// Khớp chặt JSON schema:
/// { isReadable, meterType, integerValue, decimalDigit, rawText, confidence, warning }
class MeterOcrResult {
  static const double minAutoFillConfidence = 0.75;

  final bool isReadable;
  final String meterType; // 'electric' | 'water'
  final int? integerValue;
  final int? decimalDigit;
  final String rawText;

  /// Độ tin cậy thực tế chuẩn hóa trong khoảng [0.0, 1.0].
  final double confidence;
  final String? warning;

  final bool success;
  final bool canAutoFill;
  final bool isLessThanPrevious;
  final int? previousReading;
  final int? consumption;
  final String? validationError;
  final String? errorCode;
  final String provider;
  final String? meterStyle;
  final int? rotationDegrees;

  const MeterOcrResult({
    required this.isReadable,
    required this.meterType,
    required this.integerValue,
    required this.decimalDigit,
    required this.rawText,
    required this.confidence,
    required this.warning,
    required this.success,
    required this.canAutoFill,
    required this.isLessThanPrevious,
    this.previousReading,
    this.consumption,
    this.validationError,
    this.errorCode,
    this.provider = 'Gemini Vision',
    this.meterStyle,
    this.rotationDegrees,
  });

  /// Phần trăm độ tin cậy thực tế (0.0 -> 100.0).
  double get confidencePercent => (confidence * 100.0).clamp(0.0, 100.0);

  bool get isLowConfidence => isReadable && confidence < minAutoFillConfidence;

  String get unitLabel => meterType == 'water' ? 'm³' : 'kWh';

  String get displayMessage =>
      validationError ??
      warning ??
      (canAutoFill && integerValue != null
          ? 'Đã đọc phần nguyên màu đen: $integerValue $unitLabel'
          : 'Không thể đọc rõ chỉ số trên ảnh. Vui lòng chụp lại rõ mặt số hoặc tự nhập tại ô "Tùy chỉnh chỉ số".');

  factory MeterOcrResult.fromJson(
    Map<String, dynamic> json, {
    required String fallbackMeterType,
    int? previousReading,
  }) {
    final rawType = (json['meterType'] ?? fallbackMeterType).toString().toLowerCase();
    final meterType = rawType == 'water' ? 'water' : 'electric';

    final intVal = _parseNullableInt(json['integerValue']);
    var decVal = _parseNullableInt(json['decimalDigit']);
    if (decVal != null && (decVal < 0 || decVal > 9)) {
      decVal = int.tryParse(decVal.abs().toString().substring(0, 1));
    }

    var conf = _parseDouble(json['confidence']);
    if (conf > 1.0 && conf <= 100.0) {
      conf = conf / 100.0;
    }
    conf = conf.clamp(0.0, 1.0);

    final isReadable = json['isReadable'] == true && intVal != null && intVal >= 0;
    final prev = previousReading ?? _parseNullableInt(json['previousReading']);
    final isBelowPrev =
        json['isLessThanPrevious'] == true ||
        (prev != null && intVal != null && intVal < prev);

    final rawWarning = _nonEmptyString(json['warning']);
    final rawValError = _nonEmptyString(json['validationError']);
    final errorCode = _nonEmptyString(json['errorCode']);
    final unit = meterType == 'water' ? 'm³' : 'kWh';

    String? effectiveValidationError = rawValError;
    String? effectiveWarning = rawWarning;

    if (!isReadable) {
      effectiveWarning ??=
          'Không đọc rõ mặt đồng hồ. Vui lòng chụp lại gần, đủ sáng hoặc nhập tay ở ô "Tùy chỉnh chỉ số".';
      effectiveValidationError ??= effectiveWarning;
    } else if (isBelowPrev && prev != null) {
      effectiveValidationError ??=
          'Chỉ số mới AI đọc được ($intVal $unit) nhỏ hơn chỉ số kỳ trước ($prev $unit). Đồng hồ chạy lũy kế một chiều, không thể tính số âm — vui lòng kiểm tra lại!';
      effectiveWarning ??= effectiveValidationError;
    } else if (conf < minAutoFillConfidence) {
      final pct = (conf * 100.0).toStringAsFixed(1);
      effectiveValidationError ??=
          'Độ tin cậy AI thấp ($pct% < 75%). Hệ thống không tự điền để tránh tính sai — vui lòng chụp lại hoặc chỉnh tay tại ô "Tùy chỉnh chỉ số".';
      effectiveWarning ??= effectiveValidationError;
    }

    final canAutoFill =
        isReadable &&
        conf >= minAutoFillConfidence &&
        !isBelowPrev &&
        json['canAutoFill'] != false;

    final consumption =
        (prev != null && intVal != null && !isBelowPrev) ? (intVal - prev) : null;

    return MeterOcrResult(
      isReadable: isReadable,
      meterType: meterType,
      integerValue: isReadable ? intVal : null,
      decimalDigit: isReadable ? decVal : null,
      rawText: (json['rawText'] ?? '').toString().trim(),
      confidence: conf,
      warning: effectiveWarning,
      success: json['success'] == true && isReadable,
      canAutoFill: canAutoFill,
      isLessThanPrevious: isBelowPrev,
      previousReading: prev,
      consumption: consumption,
      validationError: effectiveValidationError,
      errorCode: errorCode,
      provider: _nonEmptyString(json['provider']) ?? 'Gemini Vision',
      meterStyle: _nonEmptyString(json['meterStyle']),
      rotationDegrees: _parseNullableInt(json['rotationDegrees']),
    );
  }

  factory MeterOcrResult.failure({
    required String meterType,
    required String warning,
    String errorCode = 'OCR_FAILED',
    int? previousReading,
  }) {
    final cleanType = meterType.toLowerCase() == 'water' ? 'water' : 'electric';
    return MeterOcrResult(
      isReadable: false,
      meterType: cleanType,
      integerValue: null,
      decimalDigit: null,
      rawText: '',
      confidence: 0.0,
      warning: warning,
      success: false,
      canAutoFill: false,
      isLessThanPrevious: false,
      previousReading: previousReading,
      consumption: null,
      validationError: warning,
      errorCode: errorCode,
      provider: 'Gemini Vision',
    );
  }

  static int? _parseNullableInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num && v.isFinite) return v.toInt();
    return int.tryParse(v.toString().trim());
  }

  static double _parseDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num && v.isFinite) return v.toDouble();
    return double.tryParse(v.toString().trim().replaceAll('%', '')) ?? 0.0;
  }

  static String? _nonEmptyString(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }
}
