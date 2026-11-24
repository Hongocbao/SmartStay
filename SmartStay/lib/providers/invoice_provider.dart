import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/invoice_model.dart';
import '../services/api_service.dart';
import '../services/invoice_data_service.dart';

class InvoiceProvider extends ChangeNotifier {
  final InvoiceDataService _dataService = InvoiceDataService();

  bool _isLoading = false;
  String? _errorMessage;
  String _activeRoomCode = 'P.305';

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  List<InvoiceModel> get invoices {
    final list = _dataService.getInvoicesForRoom(_activeRoomCode);
    return list.isNotEmpty ? list : _dataService.allInvoices;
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
    if (token != null && token.isNotEmpty) {
      unawaited(syncFromBackend());
    }
    notifyListeners();
  }

  Future<bool> syncFromBackend() async {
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

  void setActiveRoom(String roomCode) {
    if (_activeRoomCode != roomCode) {
      _activeRoomCode = roomCode;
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
