/// Hợp đồng lưu trú do Ban Quản lý quản trị (tương đương trang /HopDong/Index trên Web).
class ManagedContractModel {
  final int? contractId;
  final String contractCode;
  final int roomId;
  final String roomCode;
  final String residentName;
  final String residentPhone;
  final String nationalId;
  final DateTime startDate;
  final DateTime endDate;
  final double monthlyRent;
  final double depositAmount;
  final String status; // Đang hiệu lực, Bản nháp, Đã thanh lý
  final bool isSigned;

  const ManagedContractModel({
    this.contractId,
    required this.contractCode,
    required this.roomId,
    required this.roomCode,
    required this.residentName,
    required this.residentPhone,
    this.nationalId = '',
    required this.startDate,
    required this.endDate,
    required this.monthlyRent,
    required this.depositAmount,
    this.status = 'Đang hiệu lực',
    this.isSigned = true,
  });

  factory ManagedContractModel.fromJson(Map<String, dynamic> json) {
    final startStr = (json['ngayBatDau'] ?? json['startDate'] ?? '').toString();
    final endStr = (json['ngayKetThuc'] ?? json['endDate'] ?? '').toString();
    final startDt = DateTime.tryParse(startStr) ?? DateTime.now();
    final endDt = DateTime.tryParse(endStr) ??
        DateTime(startDt.year + 1, startDt.month, startDt.day);
    final statusStr = (json['trangThai'] ?? json['status'] ?? 'Đang hiệu lực').toString();

    return ManagedContractModel(
      contractId: (json['maHopDong'] ?? json['contractId']) is num
          ? ((json['maHopDong'] ?? json['contractId']) as num).toInt()
          : null,
      contractCode: (json['soHopDong'] ?? json['contractCode'] ?? '').toString(),
      roomId: (json['maPhong'] ?? json['roomId'] ?? 0) is num
          ? ((json['maPhong'] ?? json['roomId']) as num).toInt()
          : 0,
      roomCode: (json['kyHieuPhong'] ?? json['roomCode'] ?? 'P.---').toString(),
      residentName: (json['residentName'] ?? json['hoTenCuDan'] ?? 'Cư dân').toString(),
      residentPhone: (json['residentPhone'] ?? json['soDienThoai'] ?? '').toString(),
      nationalId: (json['nationalId'] ?? json['soCanCuoc'] ?? '').toString(),
      startDate: startDt,
      endDate: endDt,
      monthlyRent: (json['tienThueHangThang'] ?? json['monthlyRent'] ?? 0) is num
          ? ((json['tienThueHangThang'] ?? json['monthlyRent']) as num).toDouble()
          : 0.0,
      depositAmount: (json['tienDatCoc'] ?? json['depositAmount'] ?? 0) is num
          ? ((json['tienDatCoc'] ?? json['depositAmount']) as num).toDouble()
          : 0.0,
      status: statusStr,
      isSigned: statusStr != 'Bản nháp',
    );
  }

  int get durationMonths =>
      (endDate.year - startDate.year) * 12 + endDate.month - startDate.month;

  int get daysRemaining => endDate.difference(DateTime.now()).inDays;

  bool get isActive => status == 'Đang hiệu lực';

  /// Còn ≤ 30 ngày là sắp hết hạn (khớp nhãn "Sắp hết hạn" trên Web).
  bool get isExpiringSoon => isActive && daysRemaining <= 30;

  String get displayStatus {
    if (!isActive) return status;
    if (daysRemaining < 0) return 'Quá hạn';
    if (isExpiringSoon) return 'Sắp hết hạn';
    return 'Đang hiệu lực';
  }

  ManagedContractModel copyWith({
    int? contractId,
    DateTime? endDate,
    double? monthlyRent,
    String? status,
  }) {
    return ManagedContractModel(
      contractId: contractId ?? this.contractId,
      contractCode: contractCode,
      roomId: roomId,
      roomCode: roomCode,
      residentName: residentName,
      residentPhone: residentPhone,
      nationalId: nationalId,
      startDate: startDate,
      endDate: endDate ?? this.endDate,
      monthlyRent: monthlyRent ?? this.monthlyRent,
      depositAmount: depositAmount,
      status: status ?? this.status,
      isSigned: isSigned,
    );
  }
}

