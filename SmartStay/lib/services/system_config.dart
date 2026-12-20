import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'tiered_utility_service.dart';
import '../utils/vietqr_emvco.dart';

class BankOption {
  final String bin;
  final String shortName;
  final String fullName;
  const BankOption(this.bin, this.shortName, this.fullName);
}

/// Cấu hình hệ thống dùng chung (tương đương trang /HeThong/CauHinh trên Web):
/// tài khoản VietQR thụ hưởng, biểu giá điện nước bậc thang và cổng IoT.
class SystemConfig extends ChangeNotifier {
  static final SystemConfig _instance = SystemConfig._internal();
  factory SystemConfig() => _instance;
  SystemConfig._internal();

  static const List<BankOption> banks = [
    BankOption('970422', 'MBBank', 'MBBank - Ngân Hàng Quân Đội'),
    BankOption('970415', 'VietinBank', 'VietinBank - Ngân Hàng Công Thương'),
    BankOption('970436', 'Vietcombank', 'Vietcombank - Ngoại Thương Việt Nam'),
    BankOption('970407', 'Techcombank', 'Techcombank - Kỹ Thương Việt Nam'),
  ];

  // 1. Cổng thanh toán Định danh Ảo & Sandbox Học Thuật (Mặc định bật Sandbox để bảo mật STK tuyệt đối khi bảo vệ Đồ Án)
  bool isSandboxMode = true;
  String bankBin = '970422';
  String accountNumber = 'VA-SMARTSTAY-••••8899';
  String accountHolder = 'QUY NOI KHU SMARTSTAY (SANDBOX)';
  int dueDays = 10;
  String? lastError;

  // 3. Cổng IoT & Cloud
  String mqttHost = 'mqtt.smartstay.vn:1883';
  String supabaseHost = 'odasdzyuriucofavonjl.supabase.co';
  int heartbeatSeconds = 30;

  BankOption get bank =>
      banks.firstWhere((b) => b.bin == bankBin, orElse: () => banks.first);

  List<double> get electricPrices => TieredUtilityService.electricTiers
      .map((t) => (t['price'] as num).toDouble())
      .toList();

  List<double> get waterPrices => TieredUtilityService.waterTiers
      .map((t) => (t['price'] as num).toDouble())
      .toList();

  String get maskedAccountDisplay => isSandboxMode
      ? '$accountNumber (Tài khoản Định danh Ảo - Sandbox)'
      : accountNumber;

  /// Đọc cấu hình & biểu giá thật từ PostgreSQL (/api/hethong/cauhinh)
  Future<bool> loadFromBackend() async {
    final token = ApiService().authToken;
    if (token == null || token.isEmpty) return false;

    lastError = null;
    final res = await ApiService().getSystemConfig();
    if (res == null) {
      lastError = ApiService().lastErrorMessage;
      return false;
    }

    final maNh = (res['maNganHang'] ?? '').toString().trim();
    if (maNh.isNotEmpty) bankBin = maNh;
    final stk = (res['soTaiKhoanNganHang'] ?? '').toString().trim();
    if (stk.isNotEmpty) accountNumber = stk;
    final chuTk = (res['tenChuTaiKhoan'] ?? '').toString().trim();
    if (chuTk.isNotEmpty) accountHolder = chuTk;
    if (res['soNgayHanThanhToan'] is num) {
      dueDays = (res['soNgayHanThanhToan'] as num).toInt();
    }
    if (res['isSandboxMode'] is bool) {
      isSandboxMode = res['isSandboxMode'] as bool;
    }

    final rawElec = res['electricTiers'];
    if (rawElec is List) {
      for (var i = 0; i < rawElec.length && i < TieredUtilityService.electricTiers.length; i++) {
        final item = rawElec[i];
        if (item is Map && item['donGia'] is num) {
          TieredUtilityService.electricTiers[i]['price'] = (item['donGia'] as num).toDouble();
        }
      }
    }

    final rawWater = res['waterTiers'];
    if (rawWater is List) {
      for (var i = 0; i < rawWater.length && i < TieredUtilityService.waterTiers.length; i++) {
        final item = rawWater[i];
        if (item is Map && item['donGia'] is num) {
          TieredUtilityService.waterTiers[i]['price'] = (item['donGia'] as num).toDouble();
        }
      }
    }

    notifyListeners();
    return true;
  }

  /// Lưu cấu hình xuống Supabase PostgreSQL (/api/hethong/cauhinh)
  Future<bool> saveToBackend({
    bool? isSandboxMode,
    required String bankBin,
    required String accountNumber,
    required String accountHolder,
    required List<double> electricPrices,
    required List<double> waterPrices,
    required String mqttHost,
    required String supabaseHost,
    required int heartbeatSeconds,
  }) async {
    lastError = null;
    final token = ApiService().authToken;
    if (token != null && token.isNotEmpty) {
      final res = await ApiService().updateSystemConfig({
        'BankBin': bankBin,
        'AccountNumber': accountNumber.trim(),
        'AccountHolder': accountHolder.trim().toUpperCase(),
        'DueDays': dueDays,
        'ElectricPrices': electricPrices,
        'WaterPrices': waterPrices,
      });
      if (res == null || res['success'] != true) {
        lastError = ApiService().lastErrorMessage ??
            'Không thể lưu cấu hình lên cơ sở dữ liệu Supabase.';
        notifyListeners();
        return false;
      }
    }

    save(
      isSandboxMode: isSandboxMode,
      bankBin: bankBin,
      accountNumber: accountNumber,
      accountHolder: accountHolder,
      electricPrices: electricPrices,
      waterPrices: waterPrices,
      mqttHost: mqttHost,
      supabaseHost: supabaseHost,
      heartbeatSeconds: heartbeatSeconds,
    );
    return true;
  }

  /// Luôn sinh URL ảnh VietQR đi qua Backend proxy `/api/vietqr/image` (theo `ApiService.baseUrl`)
  /// để vượt CORS CanvasKit trên Flutter Web và không bao giờ gọi trực tiếp tới host ngoài.
  String vietQrUrl({required double amount, required String content}) {
    final base = ApiService.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final cleanBin = bankBin.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final effectiveBin = cleanBin.isEmpty ? '970422' : cleanBin;

    final rawAcc = isSandboxMode
        ? '000088990001'
        : accountNumber.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    final effectiveAcc = rawAcc.isEmpty ? '000088990001' : rawAcc;

    final uri = Uri.parse('$base/vietqr/image').replace(
      queryParameters: {
        'bin': effectiveBin,
        'account': effectiveAcc,
        'template': 'compact2',
        'format': 'png',
        if (amount.round() > 0) 'amount': amount.round().toString(),
        if (content.trim().isNotEmpty) 'addInfo': content.trim(),
        if (accountHolder.trim().isNotEmpty) 'accountName': accountHolder.trim(),
      },
    );
    return uri.toString();
  }

  /// Sinh chuỗi EMVCo / VietQR NAPAS 247 chuẩn (kèm CRC-16/CCITT-FALSE) để vẽ trực tiếp bằng qr_flutter.
  String buildVietQrPayload({required double amount, required String content}) {
    final rawAcc = isSandboxMode
        ? '000088990001'
        : accountNumber.trim().replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final effectiveAcc = rawAcc.isEmpty ? '000088990001' : rawAcc;
    return VietQrEmvCo.buildPayload(
      bankBin: bankBin,
      accountNumber: effectiveAcc,
      amount: amount,
      addInfo: content,
    );
  }

  /// Chuẩn hóa URL QR từ hóa đơn server: giữ nguyên nếu đã là proxy `/vietqr/image`,
  /// ngược lại định tuyến qua proxy `/api/vietqr/image` của Backend.
  String resolveProxyQrUrl(
    String? existingUrl, {
    required double amount,
    required String content,
  }) {
    final trimmed = (existingUrl ?? '').trim();
    if (trimmed.isNotEmpty) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed != null &&
          parsed.hasScheme &&
          parsed.path.toLowerCase().contains('/vietqr/image')) {
        return trimmed;
      }
    }
    return vietQrUrl(amount: amount, content: content);
  }

  void save({
    bool? isSandboxMode,
    required String bankBin,
    required String accountNumber,
    required String accountHolder,
    required List<double> electricPrices,
    required List<double> waterPrices,
    required String mqttHost,
    required String supabaseHost,
    required int heartbeatSeconds,
  }) {
    if (isSandboxMode != null) {
      this.isSandboxMode = isSandboxMode;
    }
    this.bankBin = bankBin;
    this.accountNumber = accountNumber.trim();
    this.accountHolder = accountHolder.trim().toUpperCase();
    for (var i = 0; i < electricPrices.length && i < TieredUtilityService.electricTiers.length; i++) {
      TieredUtilityService.electricTiers[i]['price'] = electricPrices[i];
    }
    for (var i = 0; i < waterPrices.length && i < TieredUtilityService.waterTiers.length; i++) {
      TieredUtilityService.waterTiers[i]['price'] = waterPrices[i];
    }
    this.mqttHost = mqttHost.trim();
    this.supabaseHost = supabaseHost.trim();
    this.heartbeatSeconds = heartbeatSeconds;
    notifyListeners();
  }
}
