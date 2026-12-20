import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/invoice_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/invoice_data_service.dart';

class InvoiceProvider extends ChangeNotifier {
  final InvoiceDataService _dataService = InvoiceDataService();

  bool _isLoading = false;
  String? _errorMessage;
  String? _activeRoomCode;
  bool _isStaffMode = false;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String? get activeRoomCode => _activeRoomCode;
  bool get hasAssignedRoom => UserModel.isValidRoomCode(_activeRoomCode);

  /// Chỉ trả về hóa đơn của đúng phòng cư dân (tuyệt đối KHÔNG fallback sang allInvoices hay P.305),
  /// đồng thời khử trùng ở tầng UI theo MaHoaDon.
  List<InvoiceModel> get invoices {
    if (_isStaffMode) {
      return InvoiceDataService.deduplicateInvoices(_dataService.allInvoices);
    }
    if (!hasAssignedRoom) {
      return const [];
    }
    return InvoiceDataService.deduplicateInvoices(
      _dataService.getInvoicesForRoom(_activeRoomCode!),
    );
  }

  InvoiceModel? get currentUnpaidInvoice {
    try {
      return invoices.firstWhere((inv) => !inv.isFullyPaid);
    } catch (_) {
      return null;
    }
  }

  InvoiceProvider() {
    _dataService.addListener(_onDataServiceChanged);
  }

  void _onDataServiceChanged() {
    notifyListeners();
  }

  @override
  void dispose() {
    _dataService.removeListener(_onDataServiceChanged);
    super.dispose();
  }

  void loadInvoices() {
    final token = ApiService().authToken;
    if (token != null && token.isNotEmpty && (_isStaffMode || hasAssignedRoom)) {
      unawaited(syncFromBackend());
    }
    notifyListeners();
  }

  Future<bool> syncFromBackend() async {
    if (!_isStaffMode && !hasAssignedRoom) {
      _dataService.clear();
      notifyListeners();
      return false;
    }
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final ok = await _dataService.syncFromBackend();
    if (!ok) {
      _errorMessage = _dataService.lastSyncError;
    }

    _isLoading = false;
    notifyListeners();
    return ok;
  }

  void setActiveRoom(String? roomCode, {bool isStaff = false}) {
    final normalized = UserModel.isValidRoomCode(roomCode)
        ? roomCode!.trim()
        : null;
    if (_activeRoomCode != normalized || _isStaffMode != isStaff) {
      _activeRoomCode = normalized;
      _isStaffMode = isStaff;
      if (!isStaff && normalized == null) {
        _dataService.clear();
      }
      notifyListeners();
    }
  }

  Future<void> syncForUser(UserModel? user) async {
    if (user == null) {
      _activeRoomCode = null;
      _isStaffMode = false;
      _dataService.clear();
      notifyListeners();
      return;
    }
    final isStaff = user.effectiveBackendRole != 'CuDan';
    setActiveRoom(user.assignedRoomCode, isStaff: isStaff);
    if (isStaff || hasAssignedRoom) {
      await syncFromBackend();
    } else {
      _dataService.clear();
      notifyListeners();
    }
  }

  InvoiceModel? getInvoiceById(int id) {
    return _dataService.getInvoiceById(id);
  }

  /// Cư dân gửi biên lai: gọi thật POST /api/hoadon/{id}/xac-nhan-thanh-toan và đồng bộ lại từ CSDL
  Future<bool> submitPaymentReceipt({
    required int invoiceId,
    required double amount,
    required String receiptImageUrl,
    String? note,
    String? transactionCode,
    String paymentMethod = 'vietqr',
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    bool success = false;
    final token = ApiService().authToken;
    if (token != null && token.isNotEmpty) {
      success = await ApiService().submitPaymentConfirmation(
        invoiceId,
        amount,
        receiptImageUrl,
        note,
        transactionCode: transactionCode,
        paymentMethod: paymentMethod,
      );
      if (success) {
        await _dataService.syncFromBackend();
      } else {
        _errorMessage = ApiService().lastErrorMessage ??
            'Không thể gửi biên lai lên máy chủ SmartStay.';
      }
    } else {
      success = _dataService.submitReceipt(
        invoiceId: invoiceId,
        amount: amount,
        receiptImageUrl: receiptImageUrl,
        note: note,
      );
    }

    _isLoading = false;
    notifyListeners();
    return success;
  }
}
