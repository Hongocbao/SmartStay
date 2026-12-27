import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/meter_ocr_result.dart';
import '../../providers/admin_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/invoice_provider.dart';
import '../../services/api_service.dart';
import '../../services/api_transport.dart';
import '../../services/local_storage_service.dart';
import '../../services/supabase_direct_service.dart';
import '../../services/system_config.dart';
import '../../services/tiered_utility_service.dart';
import '../../utils/formatters.dart';
import '../../utils/provider_scope.dart';
import '../../widgets/call_center_modal.dart';
import '../../widgets/smartstay_delete_dialog.dart';
import '../../widgets/smartstay_ui.dart';
import '../../widgets/smartstay_video_player_dialog.dart';
import '../../widgets/u443_payment_method_selector.dart';
import '../../widgets/vietqr_image_box.dart';
import '../../theme/smartstay_theme.dart';

class ResidentServicesScreen extends StatefulWidget {
  final int initialTab;
  final Function(int)? onNavigateTab;
  final ValueChanged<int>? onTabChanged;

  const ResidentServicesScreen({
    super.key,
    this.initialTab = 0,
    this.onNavigateTab,
    this.onTabChanged,
  });

  @override
  State<ResidentServicesScreen> createState() => _ResidentServicesScreenState();
}

class _ResidentServicesScreenState extends State<ResidentServicesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  final _guestNameController = TextEditingController();
  final _guestPhoneController = TextEditingController();
  final _splitTotalController = TextEditingController(text: '0');
  final _memberCountController = TextEditingController(text: '1');
  final _meterOldController = TextEditingController(text: '1420');
  final _meterNewController = TextEditingController(text: '1540');
  final _waterOldController = TextEditingController(text: '84');
  final _waterNewController = TextEditingController(text: '92');
  final _listingTitleController = TextEditingController();
  final _listingPriceController = TextEditingController(text: '50000');
  final _listingDescriptionController = TextEditingController();

  String _splitMethod = 'equal'; // equal, days, custom
  bool _isDoorUnlockedTemporarily = false;
  final Set<String> _claimedListings = {};

  /// Danh sách thành viên chia tiền thật của phòng (KHÔNG hardcode 3 thành viên mẫu P.305).
  final List<_RoommateShare> _roommates = [];

  final List<_GuestPass> _passes = [];

  final List<_MarketListing> _listings = [
    _MarketListing(
      'Quạt đứng Senko 3 tốc độ gió có hẹn giờ',
      'Điện gia dụng',
      120000,
      350000,
      'P.305',
      'Hồ Ngọc Bảo (P.305)',
      'Còn rất mới 95%',
      'Dùng được 4 tháng, chạy êm ru, có remote điều khiển. Pass lại do phòng đã có máy lạnh.',
      'https://images.unsplash.com/photo-1585338107529-13afc5f02586?auto=format&fit=crop&w=600&q=80',
      id: 'MKT-001',
      videoUrl: null,
      rating: 5.0,
      reviews: [
        const _MarketReview(
          reviewer: 'Minh Anh',
          room: 'P.201',
          stars: 5,
          comment: 'Quạt chạy rất êm, bạn Bảo bàn giao cẩn thận kèm remote zin!',
          time: 'Hôm qua',
        ),
      ],
    ),
    _MarketListing(
      'Combo 5 cuốn giáo trình Cấu trúc dữ liệu & Giải thuật',
      'Tặng miễn phí',
      0,
      0,
      'P.201',
      'Nguyễn Dương Bảo (P.201)',
      'TẶNG MIỄN PHÍ 0Đ',
      'Mình đã học xong môn, tặng lại cho các bạn khóa dưới cần ôn thi cuối kỳ.',
      'https://images.unsplash.com/photo-1497633762265-9d179a990aa6?auto=format&fit=crop&w=600&q=80',
      id: 'MKT-002',
      rating: 4.9,
      reviews: [
        const _MarketReview(
          reviewer: 'Khánh Linh',
          room: 'P.104',
          stars: 5,
          comment: 'Sách sạch sẽ không rách trang, cảm ơn anh nhiều!',
          time: '2 ngày trước',
        ),
      ],
    ),
    _MarketListing(
      'Ấm đun nước siêu tốc Sunhouse Inox 1.8L',
      'Điện gia dụng',
      70000,
      180000,
      'P.401',
      'Trần Hoàng Gia Bảo (P.401)',
      'Inox 304',
      'Đun sôi siêu nhanh trong 3 phút, tự ngắt điện an toàn khi sôi, còn nguyên hộp.',
      'https://images.unsplash.com/photo-1544816155-12df9643f363?auto=format&fit=crop&w=600&q=80',
      id: 'MKT-003',
      videoUrl: null,
      rating: 4.8,
      reviews: const [],
    ),
  ];

  String _guestDuration = '2 giờ';
  String _marketFilter = 'Tất cả';
  String _listingCategory = 'Điện gia dụng';

  // State cho AI Camera OCR Tự Kiểm Tra Điện Nước Cá Nhân (/CuDan/AiOcr)
  // 'electric' = Chỉ tính Điện | 'water' = Chỉ tính Nước | 'both' = Tính cả Điện & Nước
  String _ocrMode = 'both';
  String _ocrConfidence = 'Chưa quét ảnh (Gemini Vision AI)';
  String? _uploadedElectricDataUrl;
  String? _uploadedWaterDataUrl;
  MeterOcrResult? _lastElectricOcrResult;
  MeterOcrResult? _lastWaterOcrResult;
  String _electricPhotoLabel = 'Ảnh mặt đồng hồ công tơ điện';
  String _waterPhotoLabel = 'Ảnh mặt đồng hồ nước sinh hoạt';
  bool _isScanningOcr = false;
  bool _showRoiOverlay = true;
  bool _showCalculationDetail = false;
  double? _officialElectricBaseline;
  double? _officialWaterBaseline;
  DateTime? _lastOfficialReadingDate;
  String? _activeSplitPeriod;
  int _lastReportedTab = -1;
  Timer? _residentMeterSyncTimer;
  bool _isPullingMeter = false;
  DateTime? _lastLocalMeterEdit;
  final SupabaseDirectService _supabase = SupabaseDirectService();

  final List<_PersonalMeterLog> _personalMeterLogs = [];
  bool _isSavingPersonalMeterLog = false;
  SmartStayPaymentMethod _splitPaymentMethod = SmartStayPaymentMethod.vietqr;

  int _currentUserId() {
    try {
      return context.read<AuthProvider>().user?.userId ?? 0;
    } catch (_) {
      return 0;
    }
  }

  bool _hasAssignedRoom() {
    try {
      return context.read<AuthProvider>().hasAssignedRoom;
    } catch (_) {
      return false;
    }
  }

  String _effectiveRoomCode() {
    try {
      return context.read<AuthProvider>().assignedRoomCode ?? '';
    } catch (_) {
      return '';
    }
  }

  void _seedRoommatesFromAuthIfEmpty() {
    if (_roommates.isNotEmpty || !_hasAssignedRoom()) return;
    try {
      final auth = context.read<AuthProvider>();
      if (auth.roommates.isNotEmpty) {
        _roommates.addAll(
          auth.roommates.map(
            (r) => _RoommateShare(
              name: r.name,
              roleBadge: r.roleBadge,
              mssv: r.mssv,
              code: r.code,
              isPaid: r.isPaid,
              stayDays: r.stayDays,
              customRatio: r.customRatio,
            ),
          ),
        );
      } else if (auth.user != null) {
        final u = auth.user!;
        final cleanCode = u.username.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
        _roommates.add(
          _RoommateShare(
            name: u.fullName.trim().isNotEmpty ? u.fullName.trim() : u.username,
            roleBadge: 'Đại diện phòng',
            mssv: u.username,
            code: cleanCode.isEmpty ? 'TV1' : (cleanCode.length > 8 ? cleanCode.substring(cleanCode.length - 8) : cleanCode),
            isPaid: false,
            stayDays: 30,
            customRatio: 1.0,
          ),
        );
      }
    } catch (_) {}
  }

  String get _personalLogsCacheKey =>
      'smartstay_personal_meter_logs_u${_currentUserId()}';
  String get _personalInputsCacheKey =>
      'smartstay_personal_meter_inputs_u${_currentUserId()}';
  String get _splitBillCacheKey =>
      'smartstay_split_bill_v2_u${_currentUserId()}';
  String get _guestPassesCacheKey =>
      'smartstay_guest_passes_v2_u${_currentUserId()}';

  void _hydrateLocalCaches() {
    var changed = false;

    final rawInputs = LocalStorageService.getString(_personalInputsCacheKey);
    if (rawInputs != null && rawInputs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawInputs);
        if (decoded is Map) {
          final mode = (decoded['mode'] ?? '').toString().trim();
          if (mode == 'electric' || mode == 'water' || mode == 'both') {
            _ocrMode = mode;
          }
          final cachedElecOld = (decoded['electricOld'] as num?)?.round();
          if (cachedElecOld != null && cachedElecOld > 10 && _officialElectricBaseline == null) {
            _meterOldController.text = cachedElecOld.toString();
          }
          if (decoded['electricNew'] != null) {
            _meterNewController.text =
                (decoded['electricNew'] as num).round().toString();
          }
          final cachedWaterOld = (decoded['waterOld'] as num?)?.round();
          if (cachedWaterOld != null && cachedWaterOld > 1 && _officialWaterBaseline == null) {
            _waterOldController.text = cachedWaterOld.toString();
          }
          if (decoded['waterNew'] != null) {
            _waterNewController.text =
                (decoded['waterNew'] as num).round().toString();
          }
          changed = true;
        }
      } catch (_) {}
    }

    final rawLogs = LocalStorageService.getString(_personalLogsCacheKey);
    if (rawLogs != null && rawLogs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLogs);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map(
                (item) => _PersonalMeterLog.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList();
          _personalMeterLogs
            ..clear()
            ..addAll(parsed);
          changed = true;
        }
      } catch (_) {}
    }

    if (_hasAssignedRoom()) {
      final currentRoom = _effectiveRoomCode();
      final rawSplit = LocalStorageService.getString(_splitBillCacheKey);
      if (rawSplit != null && rawSplit.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawSplit);
          if (decoded is Map) {
            final cachedRoom = (decoded['roomCode'] ?? '').toString().trim();
            if (cachedRoom.isEmpty || cachedRoom == currentRoom) {
              final method = (decoded['splitMethod'] ?? '').toString().trim();
              if (method == 'equal' || method == 'days' || method == 'custom') {
                _splitMethod = method;
              }
              final members = decoded['members'];
              if (members is List && members.isNotEmpty) {
                final parsed = members
                    .whereType<Map>()
                    .map(
                      (item) => _RoommateShare.fromJson(
                        Map<String, dynamic>.from(item),
                      ),
                    )
                    .toList();
                if (parsed.isNotEmpty) {
                  _roommates
                    ..clear()
                    ..addAll(parsed);
                }
              }
              changed = true;
            }
          }
        } catch (_) {}
      }
      _seedRoommatesFromAuthIfEmpty();
    } else {
      _roommates.clear();
    }

    final rawPasses = LocalStorageService.getString(_guestPassesCacheKey);
    if (rawPasses != null && rawPasses.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPasses);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map((item) => _GuestPass.fromJson(Map<String, dynamic>.from(item)))
              .toList();
          _passes
            ..clear()
            ..addAll(parsed);
          changed = true;
        }
      } catch (_) {}
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  void _savePersonalInputsCache() {
    final payload = {
      'mode': _ocrMode,
      'electricOld': double.tryParse(_meterOldController.text) ?? 1420,
      'electricNew': double.tryParse(_meterNewController.text) ?? 1540,
      'waterOld': double.tryParse(_waterOldController.text) ?? 84,
      'waterNew': double.tryParse(_waterNewController.text) ?? 92,
    };
    LocalStorageService.writeSync(_personalInputsCacheKey, jsonEncode(payload));
  }

  void _savePersonalLogsCache() {
    final encoded = jsonEncode(
      _personalMeterLogs.map((e) => e.toJson()).toList(),
    );
    LocalStorageService.writeSync(_personalLogsCacheKey, encoded);
  }

  void _saveGuestPassesCache() {
    final encoded = jsonEncode(_passes.map((p) => p.toJson()).toList());
    LocalStorageService.writeSync(_guestPassesCacheKey, encoded);
  }

  Future<bool> _persistSplitBill({
    required double total,
    required double fixedCost,
    required double utilityCost,
    String? billingPeriod,
  }) async {
    final room = _effectiveRoomCode();
    if (room.isEmpty) return false;
    final now = DateTime.now();
    final period = (billingPeriod != null && billingPeriod.trim().isNotEmpty)
        ? billingPeriod.trim()
        : ((_activeSplitPeriod != null && _activeSplitPeriod!.trim().isNotEmpty)
              ? _activeSplitPeriod!.trim()
              : '${now.year}-${now.month.toString().padLeft(2, '0')}');
    final payload = {
      'roomCode': room,
      'billingPeriod': period,
      'invoiceCode': 'HĐ-$period-${room.replaceAll('.', '')}',
      'splitMethod': _splitMethod,
      'totalAmount': total,
      'fixedCost': fixedCost,
      'utilityCost': utilityCost,
      'members': _roommates.map((m) => m.toJson()).toList(),
    };
    LocalStorageService.writeSync(_splitBillCacheKey, jsonEncode(payload));
    final res = await ApiService().saveCurrentSplitBill(payload);
    return res != null && res['success'] == true;
  }

  Future<void> _pullPersonalMeterLogsFromBackend() async {
    final res = await ApiService().getPersonalMeterLogs();
    if (!mounted || res == null || res['success'] != true) return;

    var changed = false;
    final recentlyEdited = _lastLocalMeterEdit != null &&
        DateTime.now().difference(_lastLocalMeterEdit!).inSeconds < 3;

    final official = res['officialBaseline'];
    if (official is Map) {
      final officialElec = (official['electricReading'] as num?)?.toDouble();
      final officialWater = (official['waterReading'] as num?)?.toDouble();
      final rawDate = (official['lastInvoiceDate'] ??
              official['electricDate'] ??
              official['waterDate'] ??
              '')
          .toString()
          .trim();
      final parsedDate = rawDate.isNotEmpty ? DateTime.tryParse(rawDate) : null;
      if (parsedDate != null && _lastOfficialReadingDate != parsedDate) {
        _lastOfficialReadingDate = parsedDate;
        changed = true;
      }
      if (officialElec != null && officialElec > 0) {
        _officialElectricBaseline = officialElec;
        final roundedElec = officialElec.round().toString();
        if (_meterOldController.text != roundedElec) {
          _meterOldController.text = roundedElec;
          changed = true;
        }
        final currentNew = double.tryParse(_meterNewController.text) ?? 0;
        if (!recentlyEdited && currentNew < officialElec) {
          _meterNewController.text = (officialElec.round() + 120).toString();
          changed = true;
        }
      }
      if (officialWater != null && officialWater > 0) {
        _officialWaterBaseline = officialWater;
        final roundedWater = officialWater.round().toString();
        if (_waterOldController.text != roundedWater) {
          _waterOldController.text = roundedWater;
          changed = true;
        }
        final currentNewW = double.tryParse(_waterNewController.text) ?? 0;
        if (!recentlyEdited && currentNewW < officialWater) {
          _waterNewController.text = (officialWater.round() + 8).toString();
          changed = true;
        }
      }
    }

    // Chỉ lấy mode + chỉ số mới nhất từ sổ nháp; TUYỆT ĐỐI không ghi đè chỉ số kỳ trước
    // (đã khóa theo chỉ số chốt chính thức ChiSoSuDung/HoaDon).
    final latest = res['latestState'];
    if (!recentlyEdited && latest is Map) {
      final mode = (latest['mode'] ?? '').toString().trim();
      final elecNew = (latest['electricNew'] as num?)?.round();
      final waterNew = (latest['waterNew'] as num?)?.round();
      final lockedElecOld = _officialElectricBaseline ??
          (double.tryParse(_meterOldController.text) ?? 0);
      final lockedWaterOld = _officialWaterBaseline ??
          (double.tryParse(_waterOldController.text) ?? 0);
      if ((mode == 'electric' || mode == 'water' || mode == 'both') &&
          mode != _ocrMode) {
        _ocrMode = mode;
        changed = true;
      }
      if (elecNew != null &&
          elecNew >= lockedElecOld &&
          _meterNewController.text != '$elecNew') {
        _meterNewController.text = '$elecNew';
        changed = true;
      }
      if (waterNew != null &&
          waterNew >= lockedWaterOld &&
          _waterNewController.text != '$waterNew') {
        _waterNewController.text = '$waterNew';
        changed = true;
      }
      if (changed) {
        _savePersonalInputsCache();
      }
    }

    final rawLogs = res['logs'];
    if (rawLogs is List) {
      final parsed = rawLogs
          .whereType<Map>()
          .map((item) => _PersonalMeterLog.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      _personalMeterLogs
        ..clear()
        ..addAll(parsed);
      _savePersonalLogsCache();
      changed = true;
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  Future<void> _pullSplitBillFromBackend() async {
    if (!_hasAssignedRoom()) {
      if (_roommates.isNotEmpty && mounted) {
        setState(() => _roommates.clear());
      }
      return;
    }
    final room = _effectiveRoomCode();
    // Không truyền cứng period=2026-10 để Backend tự trả kỳ hóa đơn mới nhất của phòng
    final res = await ApiService().getCurrentSplitBill(roomCode: room);
    if (!mounted || res == null || res['success'] != true) return;
    if (res['hasRoom'] == false) {
      setState(() => _roommates.clear());
      return;
    }
    final data = res['data'];
    if (data is! Map) {
      _seedRoommatesFromAuthIfEmpty();
      if (mounted) setState(() {});
      return;
    }
    final periodFromServer =
        (res['billingPeriod'] ?? data['billingPeriod'] ?? '').toString().trim();
    if (periodFromServer.isNotEmpty) {
      _activeSplitPeriod = periodFromServer;
    }

    var changed = false;
    final method = (data['splitMethod'] ?? '').toString().trim();
    if ((method == 'equal' || method == 'days' || method == 'custom') &&
        method != _splitMethod) {
      _splitMethod = method;
      changed = true;
    }
    final rawMembers = data['members'];
    if (rawMembers is List && rawMembers.isNotEmpty) {
      final parsed = rawMembers
          .whereType<Map>()
          .map((item) => _RoommateShare.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      if (parsed.isNotEmpty) {
        _roommates
          ..clear()
          ..addAll(parsed);
        changed = true;
      }
    }
    if (changed) {
      LocalStorageService.writeSync(
        _splitBillCacheKey,
        jsonEncode({
          'roomCode': room,
          'splitMethod': _splitMethod,
          'members': _roommates.map((m) => m.toJson()).toList(),
        }),
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _pullGuestPassesFromBackend() async {
    final items = await ApiService().getGuestPasses();
    if (!mounted || items == null) return;
    _passes
      ..clear()
      ..addAll(items.map(_GuestPass.fromJson));
    _saveGuestPassesCache();
    setState(() {});
  }

  Future<void> _deletePersonalMeterLog(_PersonalMeterLog log) async {
    final confirmed = await showSmartStayDeleteDialog(
      context,
      title: 'Xóa bản ghi chỉ số cá nhân?',
      message:
          'Bản ghi "${log.dateLabel}" sẽ bị xóa vĩnh viễn khỏi Sổ theo dõi cá nhân của bạn. Thao tác này không thể hoàn tác.',
      confirmText: 'Xóa',
      cancelText: 'Hủy',
      onConfirm: () async {
        if (log.id > 0) {
          final ok = await ApiService().deletePersonalMeterLog(log.id);
          if (!ok) {
            throw Exception('Không thể xóa bản ghi lúc này. Vui lòng thử lại.');
          }
        }
        return true;
      },
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _personalMeterLogs.removeWhere(
        (item) =>
            (log.id > 0 && item.id == log.id) ||
            identical(item, log) ||
            (log.id == 0 &&
                item.dateLabel == log.dateLabel &&
                item.consumptionSummary == log.consumptionSummary),
      );
    });
    _savePersonalLogsCache();
    _showMessage('Đã xóa bản ghi khỏi Sổ theo dõi chỉ số cá nhân của bạn.');
  }

  @override
  void initState() {
    super.initState();
    final startIdx = widget.initialTab.clamp(0, 3);
    _lastReportedTab = startIdx;
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: startIdx,
    );
    _tabController.addListener(_handleTabControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _hydrateLocalCaches();
      _pullResidentMeterFromCloud();
    });
    _residentMeterSyncTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _pullResidentMeterFromCloud(),
    );
  }

  void _handleTabControllerChanged() {
    if (_tabController.indexIsChanging) return;
    final idx = _tabController.index;
    if (idx != _lastReportedTab) {
      _lastReportedTab = idx;
      widget.onTabChanged?.call(idx);
    }
  }

  Future<void> _pullResidentMeterFromCloud() async {
    if (!mounted || _isPullingMeter || !_hasAssignedRoom()) return;
    // Tránh ghi đè khi người dùng vừa gõ phím trong vòng 3 giây
    if (_lastLocalMeterEdit != null &&
        DateTime.now().difference(_lastLocalMeterEdit!).inSeconds < 3) {
      return;
    }
    _isPullingMeter = true;
    try {
      await Future.wait([
        _pullPersonalMeterLogsFromBackend(),
        _pullSplitBillFromBackend(),
        _pullGuestPassesFromBackend(),
      ]);

      final snapshot = await _supabase.fetchUnifiedSnapshot();
      if (!mounted || snapshot == null) return;

      bool changed = false;

      final cloudMarket = snapshot['choDoCu'];
      if (cloudMarket is List && cloudMarket.isNotEmpty) {
        for (final raw in cloudMarket) {
          if (raw is! Map) continue;
          final maTin = (raw['maTin'] ?? raw['MaTin'] ?? '').toString().trim();
          final title = (raw['tieuDe'] ?? raw['TieuDe'] ?? '').toString().trim();
          if (title.isEmpty) continue;
          final cat = (raw['danhMuc'] ?? raw['DanhMuc'] ?? 'electronics').toString();
          final price = (raw['giaBan'] ?? raw['GiaBan'] ?? 0) as num;
          final origPrice = (raw['giaGoc'] ?? raw['GiaGoc'] ?? 0) as num;
          final room = (raw['kyHieuPhong'] ?? raw['KyHieuPhong'] ?? 'P.305').toString();
          final seller = (raw['nguoiBan'] ?? raw['NguoiBan'] ?? 'Cư dân SmartStay').toString();
          final badge = (raw['tinhTrang'] ?? raw['TinhTrang'] ?? 'Mới đăng').toString();
          final desc = (raw['moTa'] ?? raw['MoTa'] ?? '').toString();
          final imgUrl = (raw['hinhAnhUrl'] ?? raw['HinhAnhUrl'] ?? '').toString();
          final rawVidUrl = (raw['videoUrl'] ?? raw['VideoUrl'] ?? '').toString().trim();
          final vidUrl = (rawVidUrl.isEmpty ||
                  rawVidUrl.startsWith('demo://') ||
                  rawVidUrl.contains('interactive-examples.mdn.mozilla.net/media/cc0-videos/flower') ||
                  rawVidUrl.contains('w3schools.com/html/mov_bbb.mp4'))
              ? null
              : rawVidUrl;
          final trangThai = (raw['trangThai'] ?? raw['TrangThai'] ?? 'Đang bán').toString();
          final rating = (raw['soSaoTrungBinh'] ?? raw['SoSaoTrungBinh'] ?? 5.0) as num;
          final rawReviews = raw['danhGias'] ?? raw['DanhGias'];
          final parsedReviews = <_MarketReview>[];
          if (rawReviews is List) {
            for (final rr in rawReviews) {
              if (rr is! Map) continue;
              parsedReviews.add(
                _MarketReview(
                  reviewer: (rr['nguoiDanhGia'] ?? rr['NguoiDanhGia'] ?? 'Cư dân').toString(),
                  room: (rr['kyHieuPhong'] ?? rr['KyHieuPhong'] ?? 'P.305').toString(),
                  stars: ((rr['soSao'] ?? rr['SoSao'] ?? 5) as num).toInt(),
                  comment: (rr['binhLuan'] ?? rr['BinhLuan'] ?? '').toString(),
                  time: (rr['thoiGian'] ?? rr['ThoiGian'] ?? 'Vừa xong').toString(),
                ),
              );
            }
          }

          if (trangThai == 'Đã giữ chỗ' && !_claimedListings.contains(title)) {
            _claimedListings.add(title);
            changed = true;
          }

          final existingIdx = _listings.indexWhere(
            (x) => (x.id != null && x.id == maTin) || x.title == title,
          );
          final syncedItem = _MarketListing(
            title,
            cat == 'free'
                ? 'Miễn phí 0đ'
                : (cat == 'furniture' ? 'Nội thất' : 'Điện gia dụng'),
            price.toInt(),
            origPrice.toInt(),
            room,
            seller,
            badge,
            desc,
            imgUrl.isNotEmpty ? imgUrl : _listings.first.imageUrl,
            id: maTin.isNotEmpty ? maTin : null,
            videoUrl: vidUrl,
            rating: rating.toDouble(),
            reviews: parsedReviews,
          );

          if (existingIdx == -1) {
            _listings.insert(0, syncedItem);
            changed = true;
          } else {
            _listings[existingIdx] = syncedItem;
          }
        }
      }

      if (changed && mounted) {
        setState(() {});
      }
    } finally {
      _isPullingMeter = false;
    }
  }

  Future<bool> _pushResidentMeterToCloud({
    bool saveToLog = false,
    String? summary,
    String? dateLabel,
    required double totalEstimatedCost,
  }) async {
    _lastLocalMeterEdit = DateTime.now();
    _savePersonalInputsCache();

    final elecOld = double.tryParse(_meterOldController.text) ?? 1420;
    final elecNew = double.tryParse(_meterNewController.text) ?? 1540;
    final waterOld = double.tryParse(_waterOldController.text) ?? 84;
    final waterNew = double.tryParse(_waterNewController.text) ?? 92;

    final payload = {
      'roomCode': _effectiveRoomCode(),
      'mode': _ocrMode,
      'electricOld': elecOld,
      'electricNew': elecNew,
      'waterOld': waterOld,
      'waterNew': waterNew,
      'estimatedCost': totalEstimatedCost,
      if (summary != null && summary.isNotEmpty) 'consumptionSummary': summary,
      if (dateLabel != null && dateLabel.isNotEmpty) 'note': dateLabel,
      'source': 'Flutter App/Web Cá Nhân',
      'saveToLog': saveToLog,
    };

    final res = await ApiService().savePersonalMeterLog(payload);
    if (res != null && res['success'] == true) {
      if (saveToLog && res['logs'] is List && mounted) {
        final parsed = (res['logs'] as List)
            .whereType<Map>()
            .map(
              (item) => _PersonalMeterLog.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList();
        setState(() {
          _personalMeterLogs
            ..clear()
            ..addAll(parsed);
        });
        _savePersonalLogsCache();
      }
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant ResidentServicesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.initialTab.clamp(0, 3);
    if (oldWidget.initialTab != widget.initialTab &&
        _tabController.index != target) {
      _lastReportedTab = target;
      _tabController.animateTo(target);
    }
  }

  @override
  void dispose() {
    _residentMeterSyncTimer?.cancel();
    _tabController.removeListener(_handleTabControllerChanged);
    _tabController.dispose();
    _guestNameController.dispose();
    _guestPhoneController.dispose();
    _splitTotalController.dispose();
    _memberCountController.dispose();
    _meterOldController.dispose();
    _meterNewController.dispose();
    _waterOldController.dispose();
    _waterNewController.dispose();
    _listingTitleController.dispose();
    _listingPriceController.dispose();
    _listingDescriptionController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      appBar: AppBar(
        title: Text(
          'Tiện Ích Cư Dân Thông Minh - SmartStay',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: SmartStayColors.inkOf(context)),
        ),
        backgroundColor: SmartStayColors.topbarOf(context),
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: SmartStayColors.accentOf(context),
          unselectedLabelColor: SmartStayColors.mutedInkOf(context),
          indicatorColor: SmartStayColors.accentOf(context),
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: const [
            Tab(icon: Icon(Icons.pie_chart_outline_rounded, size: 18), text: 'Chia tiền'),
            Tab(icon: Icon(Icons.speed_outlined, size: 18), text: 'Quét công tơ'),
            Tab(icon: Icon(Icons.qr_code_2_outlined, size: 18), text: 'Vé khách'),
            Tab(icon: Icon(Icons.storefront_outlined, size: 18), text: 'Chợ đồ cũ'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _KeepAliveTab(child: _buildSplitBill()),
          _KeepAliveTab(child: _buildMeterReader()),
          _KeepAliveTab(child: _buildGuestPasses()),
          _KeepAliveTab(child: _buildMarketplace()),
        ],
      ),
    );
  }

  Widget _page(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 100),
        children: children,
      );

  // ===========================================================================
  // TAB 1: CHIA TIỀN PHÒNG Ở GHÉP & ĐA MÃ VIETQR (/CuDan/ChiaTien)
  // ===========================================================================
  Widget _buildSplitBill() {
    final auth = context.watch<AuthProvider>();
    final invoiceProv = context.watch<InvoiceProvider>();
    final hasRoom = auth.hasAssignedRoom;
    final roomCode = auth.assignedRoomCode;

    if (!hasRoom || roomCode == null) {
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          SmartStayEmptyState(
            icon: Icons.pie_chart_outline_rounded,
            title: 'Bạn chưa có phòng lưu trú',
            subtitle:
                'Tính năng Chia Tiền Phòng Ở Ghép & Đa Mã VietQR chỉ khả dụng sau khi bạn đăng ký thuê phòng và được Ban Quản Lý phê duyệt hợp đồng thật.',
            actionLabel: widget.onNavigateTab != null
                ? 'Khám Phá & Thuê Phòng'
                : 'Kiểm tra lại trạng thái',
            onAction: () {
              if (widget.onNavigateTab != null) {
                widget.onNavigateTab!.call(7);
              } else {
                auth.refreshProfileFromServer();
              }
            },
          ),
        ],
      );
    }

    _seedRoommatesFromAuthIfEmpty();
    if (_roommates.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          SmartStayEmptyState(
            icon: Icons.groups_outlined,
            title: 'Chưa có danh sách thành viên phòng $roomCode',
            subtitle:
                'Danh sách thành viên chia tiền của phòng $roomCode sẽ tự động cập nhật từ hợp đồng trên Supabase.',
            actionLabel: 'Đồng bộ ngay',
            onAction: () async {
              await auth.refreshProfileFromServer();
              await _pullSplitBillFromBackend();
            },
          ),
        ],
      );
    }

    final cleanRoom = roomCode.replaceAll('.', '').toUpperCase();
    final activeInvoice = invoiceProv.currentUnpaidInvoice ??
        (invoiceProv.invoices.isNotEmpty ? invoiceProv.invoices.first : null);
    final invoiceCode = activeInvoice?.invoiceCode ??
        auth.contract?.contractCode ??
        'HĐ-$cleanRoom';
    final billingLabel = activeInvoice != null
        ? 'THÁNG ${AppFormatters.monthYear(activeInvoice.billingMonth)}'
        : 'KỲ HIỆN TẠI';

    // Lấy tiền phòng/điện/nước/dịch vụ từ hóa đơn thật (hoặc giá hợp đồng + ước tính công tơ nếu chưa xuất hóa đơn)
    final elecOld = double.tryParse(_meterOldController.text) ?? 0;
    final elecNew = double.tryParse(_meterNewController.text) ?? 0;
    final elecUsed = elecNew >= elecOld ? elecNew - elecOld : 0.0;
    final elecCost = activeInvoice != null
        ? activeInvoice.electricPrice
        : TieredUtilityService.calculateElectricity(elecUsed).totalAmount;

    final waterOld = double.tryParse(_waterOldController.text) ?? 0;
    final waterNew = double.tryParse(_waterNewController.text) ?? 0;
    final waterUsed = waterNew >= waterOld ? waterNew - waterOld : 0.0;
    final waterCost = activeInvoice != null
        ? activeInvoice.waterPrice
        : TieredUtilityService.calculateWater(waterUsed).totalAmount;

    final fixedRoomRent = activeInvoice?.roomPrice ?? auth.contract?.monthlyRent ?? 0.0;
    final commonServiceFee = activeInvoice?.servicePrice ?? 0.0;
    final fixedSharedTotal = fixedRoomRent + commonServiceFee;
    final utilityTotal = elecCost + waterCost;
    final total = activeInvoice != null
        ? activeInvoice.totalAmount
        : (fixedSharedTotal + utilityTotal);

    final members = _roommates.length;
    final totalStayDays = _roommates
        .fold<int>(0, (sum, m) => sum + m.stayDays)
        .clamp(1, 999);

    final List<int> memberAmounts = List.generate(members, (idx) {
      final m = _roommates[idx];
      if (_splitMethod == 'days') {
        final fixedPerPerson = fixedSharedTotal / members;
        final utilityByDays = utilityTotal * (m.stayDays / totalStayDays);
        return (fixedPerPerson + utilityByDays).round();
      } else if (_splitMethod == 'custom') {
        return (total * m.customRatio).round();
      } else {
        return (total / members).floor();
      }
    });
    // Cân bằng số tiền lẻ vào thành viên cuối để tổng khớp 100% hóa đơn
    final sumFirst = memberAmounts.take(members - 1).fold<int>(0, (a, b) => a + b);
    memberAmounts[members - 1] = (total.round() - sumFirst).clamp(0, total.round());

    final perPerson = (total / members).round();
    final paidCount = _roommates.where((m) => m.isPaid).length;
    final progress = _roommates.isEmpty ? 0.0 : paidCount / _roommates.length;
    double collectedAmount = 0;
    for (var i = 0; i < members; i++) {
      if (_roommates[i].isPaid) {
        collectedAmount += memberAmounts[i];
      }
    }
    final remainingAmount = (total - collectedAmount).clamp(0.0, total);

    return _page([
      // Header Card giống /CuDan/ChiaTien
      Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildPillBadge('ĐỘT PHÁ UX', const Color(0xFF4F46E5), Colors.white),
                _buildPillBadge('Co-Living Split-Bill', const Color(0xFFECFDF5), const Color(0xFF059669), borderColor: const Color(0xFFA7F3D0)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.pie_chart_rounded, color: SmartStayColors.accentOf(context), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chia Tiền Phòng Ở Ghép & Đa Mã VietQR Riêng Từng Thành Viên',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Tự động bóc tách hóa đơn tổng phòng $roomCode, sinh mã QR VietQR riêng cho từng thành viên kèm thanh tiến độ thanh toán thời gian thực',
              style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Tính lại & Lưu Cloud', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    setState(() {});
                    final synced = await _persistSplitBill(
                      total: total,
                      fixedCost: fixedSharedTotal,
                      utilityCost: utilityTotal,
                    );
                    if (!mounted) return;
                    _showMessage(
                      synced
                          ? 'Đã lưu vĩnh viễn bảng chia tiền phòng $roomCode lên Supabase PostgreSQL!'
                          : 'Đã lưu cục bộ bảng chia tiền phòng $roomCode (sẽ đồng bộ khi có mạng).',
                    );
                  },
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 16, color: Colors.white),
                  label: const Text('📷 Mở Máy Quét QR Nội Khu (Quét Thử QR)', style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                  onPressed: () {
                    final unpaidIdx = _roommates.indexWhere((r) => !r.isPaid);
                    final targetIdx = unpaidIdx != -1 ? unpaidIdx : _roommates.length - 1;
                    final targetMember = _roommates[targetIdx];
                    final targetAmount = memberAmounts[targetIdx];
                    final qrRef = '$invoiceCode $cleanRoom ${targetMember.code}';
                    final targetQr = SystemConfig().vietQrUrl(
                      amount: targetAmount.toDouble(),
                      content: qrRef,
                    );
                    final targetEmvPayload = targetMember.vietQrPayload.isNotEmpty
                        ? targetMember.vietQrPayload
                        : SystemConfig().buildVietQrPayload(
                            amount: targetAmount.toDouble(),
                            content: qrRef,
                          );
                    _showQrScannerSimulatorDialog(
                      scannerTitle: 'Máy Quét QR Thanh Toán Sandbox Nội Khu',
                      qrImageUrl: targetQr,
                      emvPayload: targetEmvPayload,
                      decodedHeader: 'ĐÃ GIẢI MÃ TOKEN QR THANH TOÁN SANDBOX',
                      decodedLines: [
                        '• Cổng xử lý: SmartStay FinTech Sandbox (Ẩn STK thật 100%)',
                        '• Tài khoản Định danh Ảo (VA): VA-$cleanRoom-${targetMember.code}',
                        '• Thành viên nộp: ${targetMember.name} (${targetMember.mssv})',
                        '• Số tiền giải mã từ QR: ${AppFormatters.currency(targetAmount.toDouble())}',
                        '• Nội dung đối soát: $qrRef',
                      ],
                      confirmButtonLabel: '✓ XÁC NHẬN THANH TOÁN QUA MÃ QR VỪA QUÉT',
                      onConfirm: () {
                        setState(() => targetMember.isPaid = true);
                        _persistSplitBill(
                          total: total,
                          fixedCost: fixedSharedTotal,
                          utilityCost: utilityTotal,
                        );
                        _showMessage(
                          '📷 Quét QR Sandbox thành công! Đã gạch nợ ${AppFormatters.currency(targetAmount.toDouble())} cho [${targetMember.name}] & lưu bền vững lên Supabase.',
                        );
                      },
                    );
                  },
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.notifications_active_rounded, size: 16, color: Colors.white),
                  label: const Text('Nhắc nhở cả phòng nộp tiền', style: TextStyle(fontSize: 12, color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5)),
                  onPressed: () {
                    _showMessage('Đã gửi thông báo nhắc nợ Push Notification kèm link QR cá nhân tới các thành viên chưa nộp phòng $roomCode!');
                  },
                ),
              ],
            ),
          ],
        ),
      ),

      // Thống kê tổng hóa đơn phòng + Thiết lập cách chia
      Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'HÓA ĐƠN $billingLabel - PHÒNG $roomCode ($members THÀNH VIÊN)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: SmartStayColors.inkOf(context)),
                  ),
                ),
                _buildPillBadge(invoiceCode, const Color(0xFFEEF2FF), const Color(0xFF4F46E5)),
              ],
            ),
            const SizedBox(height: 14),
            Builder(
              builder: (context) {
                final feeBoxes = [
                  _buildMiniFeeBox('Tiền phòng cố định', AppFormatters.currency(fixedRoomRent), const Color(0xFF0F172A)),
                  _buildMiniFeeBox('Tiền điện', AppFormatters.currency(elecCost), const Color(0xFF2563EB)),
                  _buildMiniFeeBox('Tiền nước', AppFormatters.currency(waterCost), const Color(0xFF0284C7)),
                  _buildMiniFeeBox('Dịch vụ chung', AppFormatters.currency(commonServiceFee), const Color(0xFF475569)),
                ];
                if (MediaQuery.of(context).size.width > 700) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: feeBoxes[0]),
                        const SizedBox(width: 10),
                        Expanded(child: feeBoxes[1]),
                        const SizedBox(width: 10),
                        Expanded(child: feeBoxes[2]),
                        const SizedBox(width: 10),
                        Expanded(child: feeBoxes[3]),
                      ],
                    ),
                  );
                }
                return Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: feeBoxes[0]),
                          const SizedBox(width: 10),
                          Expanded(child: feeBoxes[1]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: feeBoxes[2]),
                          const SizedBox(width: 10),
                          Expanded(child: feeBoxes[3]),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceSubtleOf(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'TIẾN ĐỘ HOÀN TẤT HÓA ĐƠN PHÒNG $roomCode:',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '$paidCount / $members Bạn đã thanh toán (${(progress * 100).toStringAsFixed(1)}%)',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: paidCount == members ? const Color(0xFF16A34A) : const Color(0xFF4F46E5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 10,
                      backgroundColor: const Color(0xFFE2E8F0),
                      color: const Color(0xFF16A34A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text('Đã thu: ${AppFormatters.currency(collectedAmount)}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: SmartStayColors.successOf(context))),
                      Text('Tổng hóa đơn: ${AppFormatters.currency(total)}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: SmartStayColors.dangerOf(context))),
                      Text('Còn thiếu: ${AppFormatters.currency(remainingAmount)}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: SmartStayColors.warningOf(context))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _splitMethod,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Phương thức phân bổ tiền',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(value: 'equal', child: Text('Chia đều $members thành viên')),
                      const DropdownMenuItem(value: 'days', child: Text('Chia theo số ngày ở thực tế')),
                      const DropdownMenuItem(value: 'custom', child: Text('Tùy chỉnh tỷ lệ cá nhân')),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _splitMethod = v);
                      _persistSplitBill(
                        total: total,
                        fixedCost: fixedSharedTotal,
                        utilityCost: utilityTotal,
                      );
                      if (v == 'days') {
                        _showMessage('Đã chuyển & lưu chế độ tính theo số ngày ở thực tế lên Supabase.');
                      } else if (v == 'custom') {
                        _showMessage('Đã chuyển & lưu chế độ tùy chỉnh tỷ lệ cá nhân lên Supabase.');
                      } else {
                        _showMessage('Đã chuyển & lưu chế độ chia đều $members thành viên lên Supabase.');
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: SmartStayColors.dangerSoftOf(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    children: [
                      Text('Mỗi bạn đóng:', style: TextStyle(fontSize: 10, color: SmartStayColors.mutedInkOf(context))),
                      Text(
                        AppFormatters.currency(perPerson.toDouble()),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: SmartStayColors.dangerOf(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      // Chọn Phương thức thanh toán cho Chia Tiền Phòng Ở Ghép (u443)
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Phương thức thanh toán chia phòng',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: SmartStayColors.inkOf(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _splitPaymentMethod == SmartStayPaymentMethod.cash
                  ? 'Các thành viên nộp tiền mặt trực tiếp tại Văn phòng Ban Quản lý (08:00 - 20:00) theo số tiền từng người bên dưới.'
                  : 'Đang chọn: ${_splitPaymentMethod.label}. Quét mã hoặc chuyển đúng nội dung tham chiếu từng thành viên.',
              style: TextStyle(
                fontSize: 12,
                color: SmartStayColors.mutedInkOf(context),
              ),
            ),
            const SizedBox(height: 12),
            U443PaymentMethodSelector(
              selected: _splitPaymentMethod,
              onChanged: (method) =>
                  setState(() => _splitPaymentMethod = method),
            ),
          ],
        ),
      ),

      // Danh sách thành viên thật & Mã VietQR động riêng biệt
      LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 760;
          final cards = _roommates.asMap().entries.map((entry) {
            final idx = entry.key;
            final m = entry.value;
            final shareAmount = memberAmounts[idx];
            final memberQrRef = '$invoiceCode $cleanRoom ${m.code}';
            final qrUrl = SystemConfig().vietQrUrl(
              amount: shareAmount.toDouble(),
              content: memberQrRef,
            );
            final memberEmvPayload = m.vietQrPayload.isNotEmpty
                ? m.vietQrPayload
                : SystemConfig().buildVietQrPayload(
                    amount: shareAmount.toDouble(),
                    content: memberQrRef,
                  );

            return Container(
              width: isWide
                  ? (constraints.maxWidth - (members > 1 ? 24 : 0)) /
                      members.clamp(1, 3)
                  : double.infinity,
              margin: EdgeInsets.only(bottom: isWide ? 0 : 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: m.isPaid
                    ? SmartStayColors.surfaceOf(context)
                    : SmartStayColors.warningSoftOf(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: m.isPaid
                      ? SmartStayColors.successOf(context).withValues(alpha: 0.45)
                      : SmartStayColors.warningOf(context).withValues(alpha: 0.7),
                  width: m.isPaid ? 1 : 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildPillBadge(
                              m.roleBadge,
                              idx == 0 ? const Color(0xFF4F46E5) : const Color(0xFFF1F5F9),
                              idx == 0 ? Colors.white : const Color(0xFF475569),
                            ),
                            const SizedBox(height: 4),
                            Text(m.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context))),
                            Text('Tài khoản: ${m.mssv}', style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context))),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildPillBadge(
                        m.isPaid ? '✓ Đã nộp' : '⏳ Chưa nộp',
                        m.isPaid ? const Color(0xFF16A34A) : const Color(0xFFF59E0B),
                        m.isPaid ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceSubtleOf(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Column(
                      children: [
                        Text('Số tiền cần đóng:', style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context))),
                        Text(
                          AppFormatters.currency(shareAmount.toDouble()),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: m.isPaid ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                          ),
                        ),
                        Text('Cú pháp: $memberQrRef', style: TextStyle(fontSize: 10, color: SmartStayColors.mutedInkOf(context))),
                        if (_splitMethod == 'days') ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              InkWell(
                                onTap: () {
                                  if (m.stayDays > 1) {
                                    setState(() => m.stayDays -= 1);
                                    _persistSplitBill(
                                      total: total,
                                      fixedCost: fixedSharedTotal,
                                      utilityCost: utilityTotal,
                                    );
                                  }
                                },
                                child: Icon(Icons.remove_circle_outline, size: 16, color: SmartStayColors.accentOf(context)),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Text(
                                  'Ở thực tế: ${m.stayDays}/30 ngày',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: SmartStayColors.accentOf(context)),
                                ),
                              ),
                              InkWell(
                                onTap: () {
                                  if (m.stayDays < 30) {
                                    setState(() => m.stayDays += 1);
                                    _persistSplitBill(
                                      total: total,
                                      fixedCost: fixedSharedTotal,
                                      utilityCost: utilityTotal,
                                    );
                                  }
                                },
                                child: Icon(Icons.add_circle_outline, size: 16, color: SmartStayColors.accentOf(context)),
                              ),
                            ],
                          ),
                        ] else if (_splitMethod == 'custom') ...[
                          const SizedBox(height: 4),
                          Text(
                            'Tỷ lệ thỏa thuận: ${(m.customRatio * 100).round()}% tổng hóa đơn',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF7C3AED)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: InkWell(
                      onTap: () {
                        _showQrScannerSimulatorDialog(
                          scannerTitle: 'Máy Quét QR Thanh Toán — ${m.name}',
                          qrImageUrl: qrUrl,
                          emvPayload: memberEmvPayload,
                          decodedHeader: 'ĐÃ QUÉT & GIẢI MÃ QR TOKEN CỦA ${m.name.toUpperCase()}',
                          decodedLines: [
                            '• Cổng xử lý: SmartStay FinTech Sandbox (Bảo mật STK 100%)',
                            '• Tài khoản Định danh Ảo: VA-$cleanRoom-${m.code}',
                            '• Thành viên: ${m.name} (${m.roleBadge})',
                            '• Số tiền trong QR: ${AppFormatters.currency(shareAmount.toDouble())}',
                            '• Nội dung tham chiếu: $memberQrRef',
                          ],
                          confirmButtonLabel: m.isPaid
                              ? '✓ MÃ QR NÀY ĐÃ ĐỐI SOÁT HOÀN TẤT (ĐÓNG)'
                              : '✓ XÁC NHẬN THANH TOÁN QUA MÃ QR VỪA QUÉT',
                          onConfirm: () {
                            if (!m.isPaid) {
                              setState(() => m.isPaid = true);
                              _persistSplitBill(
                                total: total,
                                fixedCost: fixedSharedTotal,
                                utilityCost: utilityTotal,
                              );
                              _showMessage(
                                '📷 Quét QR Sandbox thành công! ${m.name} đã hoàn tất nộp ${AppFormatters.currency(shareAmount.toDouble())} & đã lưu lên Supabase.',
                              );
                            }
                          },
                        );
                      },
                      child: Column(
                        children: [
                          VietQrImageBox(
                            imageUrl: qrUrl,
                            qrPayload: '$memberQrRef|$shareAmount',
                            emvPayload: memberEmvPayload,
                            size: 155,
                            semanticLabel: 'Mã VietQR thanh toán của ${m.name}',
                          ),
                          const SizedBox(height: 6),
                          Text(
                            m.isPaid
                                ? '🛡️ TK Định danh Ảo: VA-$cleanRoom-${m.code} (Chạm vào QR để quét kiểm tra)'
                                : '📷 Chạm vào mã QR này để mở Máy Quét QR Giả Lập',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: m.isPaid ? const Color(0xFF16A34A) : const Color(0xFF1D4ED8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: m.isPaid
                        ? OutlinedButton.icon(
                            onPressed: null,
                            icon: Icon(Icons.verified_rounded, size: 15, color: SmartStayColors.successOf(context)),
                            label: Text('Đã Đối Soát Qua Cổng Sandbox', style: TextStyle(fontSize: 11, color: SmartStayColors.successOf(context))),
                          )
                        : ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                            icon: const Icon(Icons.check_circle_outline, size: 15, color: Colors.white),
                            label: const Text('⚡ Giả Lập Thanh Toán Sandbox 1 Chạm', style: TextStyle(fontSize: 11, color: Colors.white)),
                            onPressed: () {
                              setState(() => m.isPaid = true);
                              _persistSplitBill(
                                total: total,
                                fixedCost: fixedSharedTotal,
                                utilityCost: utilityTotal,
                              );
                              _showMessage('Đã xác nhận ${m.name} nộp ${AppFormatters.currency(shareAmount.toDouble())} qua TK Định danh Ảo (VA-$cleanRoom-${m.code}) & lưu bền vững lên Supabase!');
                            },
                          ),
                  ),
                ],
              ),
            );
          }).toList();

          return isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: cards,
                )
              : Column(children: cards);
        },
      ),
    ]);
  }

  // ===========================================================================
  // TAB 3: VÉ KHÁCH VÃNG LAI & KHÓA THÔNG MINH IOT (/CuDan/GuestPass)
  // ===========================================================================
  Widget _buildGuestPasses() {
    final admin = context.watch<AdminProvider>();
    final activeRoom = _effectiveRoomCode().isNotEmpty ? _effectiveRoomCode() : 'P.305';

    return _page([
      _buildSectionHeaderCard(
        badges: [
          _buildPillBadge('DIGITAL KEYLESS', const Color(0xFF16A34A), Colors.white),
          _buildPillBadge('Smart IoT Pass', const Color(0xFFEEF2FF), const Color(0xFF4F46E5)),
        ],
        title: 'Cấp Mã Khách Vãng Lai & Vé Điện Tử Tạm Thời (Digital Guest Pass)',
        subtitle:
            'Cư dân $activeRoom tự tạo mã QR hoặc mã PIN tạm thời có giới hạn giờ cho bạn bè/người thân đến thăm. Hệ thống tự động ghi nhật ký ra vào bảo đảm an ninh.',
        actionButton: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5)),
          icon: const Icon(Icons.add, size: 16, color: Colors.white),
          label: const Text('Tạo Vé Khách Mới', style: TextStyle(fontSize: 12, color: Colors.white)),
          onPressed: _showCreateGuestPassDialog,
        ),
      ),

      // Khóa Cửa Căn Hộ + Danh sách vé khách
      Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.door_front_door_rounded, color: SmartStayColors.accentOf(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Khóa Cửa Căn Hộ $activeRoom',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceSubtleOf(context),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Column(
                children: [
                  Icon(
                    _isDoorUnlockedTemporarily
                        ? Icons.lock_open_rounded
                        : Icons.lock_rounded,
                    size: 42,
                    color: _isDoorUnlockedTemporarily
                        ? const Color(0xFFF59E0B)
                        : const Color(0xFF16A34A),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isDoorUnlockedTemporarily
                        ? '🔓 LOCK-A-305 (ĐANG MỞ CỬA — Tự khóa chốt sau 5 giây)'
                        : '🔒 LOCK-A-305 (Trạng Thái: Đang Khóa An Toàn)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: _isDoorUnlockedTemporarily
                          ? const Color(0xFFD97706)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                  Text('Mức pin: 92% (Tốt) • WiFi: Mạnh', style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context))),
                  const SizedBox(height: 6),
                  _buildPillBadge('Mã PIN Thường Trực: 305888', const Color(0xFFECFDF5), const Color(0xFF059669)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: Icon(Icons.lock_open_rounded, color: SmartStayColors.successOf(context)),
                label: Text(
                  _isDoorUnlockedTemporarily
                      ? 'Cửa Đang Mở (Sẽ tự khóa sau 5 giây...)'
                      : 'Mở Cửa Ngay Từ Xa (Remote Unlock)',
                  style: TextStyle(color: SmartStayColors.successOf(context), fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(side: BorderSide(color: SmartStayColors.successOf(context).withValues(alpha: 0.65))),
                onPressed: admin.isLoading || _isDoorUnlockedTemporarily
                    ? null
                    : () async {
                        await admin.remoteUnlockRoom(activeRoom);
                        if (!mounted) return;
                        setState(() => _isDoorUnlockedTemporarily = true);
                        _showMessage('Đã gửi lệnh mở khóa qua giao thức MQTT tới khóa phòng $activeRoom! Khóa sẽ tự động chốt lại sau 5 giây.');
                        Future.delayed(const Duration(seconds: 5), () {
                          if (mounted) {
                            setState(() => _isDoorUnlockedTemporarily = false);
                          }
                        });
                      },
              ),
            ),
          ],
        ),
      ),

      // Danh sách vé khách đang có hiệu lực
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '🎫 Mã Khách Vãng Lai Đang Có Hiệu Lực (${_passes.length} Vé)',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Tự động hủy khi hết hạn',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ..._passes.map((pass) {
              final cleanRoomCode = activeRoom.replaceAll('.', '').toUpperCase();
              final qrPayload = 'SMARTSTAY_GUEST_PASS_${cleanRoomCode}_${pass.pin}';
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceSubtleOf(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: SmartStayColors.borderOf(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildPillBadge(pass.duration, const Color(0xFF16A34A), Colors.white),
                              const SizedBox(height: 4),
                              Text(pass.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          icon: Icon(Icons.cancel_outlined, size: 14, color: SmartStayColors.dangerOf(context)),
                          label: Text('Hủy vé', style: TextStyle(fontSize: 11, color: SmartStayColors.dangerOf(context))),
                          style: OutlinedButton.styleFrom(side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45))),
                          onPressed: () async {
                            setState(() => _passes.remove(pass));
                            _saveGuestPassesCache();
                            if (pass.passCode.isNotEmpty) {
                              await ApiService().revokeGuestPass(pass.passCode);
                            }
                            if (!mounted) return;
                            _showMessage('Đã hủy vé của [${pass.name}] trên hệ thống Supabase! Cổng sảnh sẽ từ chối mã này.');
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('Mã PIN cửa sảnh: #${pass.pin}',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: SmartStayColors.accentOf(context))),
                    const SizedBox(height: 10),
                    Center(
                      child: InkWell(
                        onTap: () {
                          _showQrScannerSimulatorDialog(
                            scannerTitle: 'Đầu Đọc QR Cổng An Ninh Sảnh A (IoT Gate)',
                            qrImageUrl: '',
                            decodedHeader: 'XÁC THỰC MÃ QR VÉ KHÁCH VÃNG LAI HỢP LỆ',
                            decodedLines: [
                              '• Khách ghé thăm: ${pass.name}',
                              '• Phòng mời: Căn hộ $activeRoom',
                              '• Mã PIN định danh: #${pass.pin}',
                              '• Loại hiệu lực: ${pass.duration}',
                              '• Trạng thái cổng từ: CHO PHÉP MỞ CỬA SẢNH A',
                            ],
                            confirmButtonLabel: '🔓 XÁC NHẬN QUÉT QR & MỞ CỔNG CHO KHÁCH',
                            onConfirm: () async {
                              final isSingleUse = pass.duration.contains('1 lần');
                              if (isSingleUse) {
                                setState(() => _passes.remove(pass));
                                _saveGuestPassesCache();
                              }
                              if (pass.passCode.isNotEmpty) {
                                await ApiService().useGuestPass(pass.passCode);
                              }
                              if (!mounted) return;
                              if (isSingleUse) {
                                _showMessage(
                                  '📷 Đầu đọc QR Sảnh A đã mở cửa cho [${pass.name}]! Vé 1 lần đã được đánh dấu đã dùng trên Supabase.',
                                );
                              } else {
                                _showMessage(
                                  '📷 Đầu đọc QR Sảnh A đã xác thực mã QR #${pass.pin} và lưu nhật ký mở cổng cho [${pass.name}]!',
                                );
                              }
                            },
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: SmartStayColors.surfaceOf(context),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: SmartStayColors.borderOf(context)),
                          ),
                          child: Column(
                            children: [
                              VietQrImageBox(
                                imageUrl: '',
                                qrPayload: qrPayload,
                                size: 110,
                                semanticLabel: 'Mã QR vé khách ${pass.name}',
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '📷 Chạm vào QR để giả lập Quét tại Cổng Sảnh A',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: SmartStayColors.accentOf(context)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F766E),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 14),
                            label: const Text('Quét Thử QR Cổng Sảnh', style: TextStyle(fontSize: 11)),
                            onPressed: () {
                              _showQrScannerSimulatorDialog(
                                scannerTitle: 'Đầu Đọc QR Cổng An Ninh Sảnh A (IoT Gate)',
                                qrImageUrl: '',
                                decodedHeader: 'XÁC THỰC MÃ QR VÉ KHÁCH VÃNG LAI HỢP LỆ',
                                decodedLines: [
                                  '• Khách ghé thăm: ${pass.name}',
                                  '• Phòng mời: Căn hộ $activeRoom',
                                  '• Mã PIN định danh: #${pass.pin}',
                                  '• Loại hiệu lực: ${pass.duration}',
                                  '• Trạng thái cổng từ: CHO PHÉP MỞ CỬA SẢNH A',
                                ],
                                confirmButtonLabel: '🔓 XÁC NHẬN QUÉT QR & MỞ CỔNG CHO KHÁCH',
                                onConfirm: () async {
                                  final isSingleUse = pass.duration.contains('1 lần');
                                  if (isSingleUse) {
                                    setState(() => _passes.remove(pass));
                                    _saveGuestPassesCache();
                                  }
                                  if (pass.passCode.isNotEmpty) {
                                    await ApiService().useGuestPass(pass.passCode);
                                  }
                                  if (!mounted) return;
                                  if (isSingleUse) {
                                    _showMessage(
                                      '📷 Đầu đọc QR Sảnh A đã mở cửa cho [${pass.name}]! Vé 1 lần đã được đánh dấu đã dùng trên Supabase.',
                                    );
                                  } else {
                                    _showMessage(
                                      '📷 Đầu đọc QR Sảnh A đã xác thực mã QR #${pass.pin} và lưu nhật ký mở cổng cho [${pass.name}]!',
                                    );
                                  }
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.share_rounded, size: 14),
                            label: const Text('Gửi link Zalo/SMS', style: TextStyle(fontSize: 11)),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: 'https://smartstay.vn/pass?room=$cleanRoomCode&pin=${pass.pin}'),
                              );
                              _showMessage('Đã sao chép link chia sẻ vé khách cho [${pass.name}]!');
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    ]);
  }

  void _showQrScannerSimulatorDialog({
    required String scannerTitle,
    required String qrImageUrl,
    String? emvPayload,
    required String decodedHeader,
    required List<String> decodedLines,
    required String confirmButtonLabel,
    required VoidCallback onConfirm,
  }) {
    bool isScanningLaser = true;
    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            if (isScanningLaser) {
              Future.delayed(const Duration(milliseconds: 650), () {
                if (ctx.mounted && isScanningLaser) {
                  setDialogState(() => isScanningLaser = false);
                }
              });
            }
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 0),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.qr_code_scanner_rounded,
                          color: SmartStayColors.successOf(context),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            scannerTitle,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(dialogCtx),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Khung ngắm Camera Quét QR (Viewfinder)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: SmartStayColors.surfaceOf(context),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isScanningLaser
                                        ? const Color(0xFFEF4444)
                                        : const Color(0xFF22C55E),
                                    width: 3,
                                  ),
                                ),
                                child: VietQrImageBox(
                                  imageUrl: qrImageUrl,
                                  qrPayload: '$scannerTitle|$decodedHeader',
                                  emvPayload: emvPayload,
                                  size: 150,
                                  semanticLabel: scannerTitle,
                                ),
                              ),
                              if (isScanningLaser)
                                Container(
                                  width: 165,
                                  height: 3,
                                  color: const Color(0xFFEF4444),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (isScanningLaser)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFFBBF24),
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF4ADE80),
                                  size: 16,
                                ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isScanningLaser
                                      ? 'Camera đang quét & giải mã QR Token...'
                                      : '✓ Đã quét và giải mã QR thành công (100%)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isScanningLaser
                                        ? const Color(0xFFFBBF24)
                                        : const Color(0xFF4ADE80),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Kết quả giải mã từ mã QR
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: SmartStayColors.successSoftOf(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: SmartStayColors.successOf(context).withValues(alpha: 0.40)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            decodedHeader,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(height: 6),
                          ...decodedLines.map(
                            (line) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                line,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: SmartStayColors.inkOf(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Đóng'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.verified_rounded, size: 16),
                  label: Text(
                    confirmButtonLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: isScanningLaser
                      ? null
                      : () {
                          Navigator.pop(dialogCtx);
                          onConfirm();
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showCreateGuestPassDialog() {
    _guestNameController.clear();
    _guestPhoneController.clear();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Tạo Mã Vé Khách Ghé Thăm Mới', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _guestNameController,
                decoration: const InputDecoration(
                  labelText: 'Tên khách ghé thăm hoặc đơn vị',
                  hintText: 'Ví dụ: Nguyễn Văn Cường (Bạn thân)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _guestPhoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Số điện thoại khách'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _guestDuration,
                decoration: const InputDecoration(labelText: 'Thời hạn hiệu lực của vé'),
                items: const [
                  DropdownMenuItem(value: '2 giờ', child: Text('2 giờ (Bạn bè ghé chơi)')),
                  DropdownMenuItem(value: '1 lần duy nhất', child: Text('1 lần duy nhất (Shipper)')),
                  DropdownMenuItem(value: 'Trong ngày (Hết 23:59)', child: Text('Trong ngày (Hết 23:59)')),
                  DropdownMenuItem(value: '3 ngày cuối tuần', child: Text('3 ngày cuối tuần')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => _guestDuration = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Hủy')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5)),
              icon: const Icon(Icons.qr_code_rounded, size: 16, color: Colors.white),
              label: const Text('Tạo Vé & Sinh Mã QR', style: TextStyle(color: Colors.white)),
              onPressed: () async {
                final name = _guestNameController.text.trim().isEmpty
                    ? 'Khách ghé thăm ${_effectiveRoomCode()}'
                    : _guestNameController.text.trim();
                final phone = _guestPhoneController.text.trim();
                final fallbackPin =
                    (1000 + DateTime.now().millisecondsSinceEpoch % 9000).toString();
                final fallbackCode =
                    'GP-${DateTime.now().millisecondsSinceEpoch % 90000}';
                final res = await ApiService().createGuestPass({
                  'roomCode': _effectiveRoomCode(),
                  'guestName': name,
                  'guestPhone': phone,
                  'durationLabel': _guestDuration,
                  'singleUse': _guestDuration.contains('1 lần'),
                });
                final item = res != null && res['item'] is Map
                    ? Map<String, dynamic>.from(res['item'] as Map)
                    : null;
                final newPass = item != null
                    ? _GuestPass.fromJson(item)
                    : _GuestPass(
                        name,
                        phone,
                        _guestDuration,
                        fallbackPin,
                        passCode: fallbackCode,
                      );
                if (!mounted) return;
                setState(() {
                  _passes.insert(0, newPass);
                });
                _saveGuestPassesCache();
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                _showMessage(
                  item != null
                      ? 'Đã tạo & lưu vĩnh viễn vé khách [$name] (PIN #${newPass.pin}) lên Supabase PostgreSQL!'
                      : 'Đã tạo vé khách [$name] (PIN #${newPass.pin}) & lưu cục bộ.',
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 3: AI CAMERA TỰ KIỂM TRA & DỰ TOÁN ĐIỆN NƯỚC CÁ NHÂN (/CuDan/AiOcr)
  // Cư dân chụp/tải ảnh công tơ Điện, Nước hoặc Cả Hai -> Tính từ kỳ thanh toán
  // trước đến ảnh mới chụp -> Thông báo số ký điện (kWh) / khối nước (m³) +
  // Xem chi tiết cách tính bậc thang lũy tiến (Riêng tư cho cư dân, KHÔNG gửi Admin)
  // ===========================================================================
  Widget _buildMeterReader() {
    final includeElectric = _ocrMode == 'electric' || _ocrMode == 'both';
    final includeWater = _ocrMode == 'water' || _ocrMode == 'both';

    final elecOld = double.tryParse(_meterOldController.text) ?? 1420;
    final elecNew = double.tryParse(_meterNewController.text) ?? 1540;
    final elecInvalid = includeElectric && elecNew < elecOld;
    final elecConsumption =
        includeElectric && !elecInvalid ? elecNew - elecOld : 0.0;

    final waterOld = double.tryParse(_waterOldController.text) ?? 84;
    final waterNew = double.tryParse(_waterNewController.text) ?? 92;
    final waterInvalid = includeWater && waterNew < waterOld;
    final waterConsumption =
        includeWater && !waterInvalid ? waterNew - waterOld : 0.0;
    final hasReadingError = elecInvalid || waterInvalid;

    final elecResult = TieredUtilityService.calculateElectricity(elecConsumption);
    final waterResult = TieredUtilityService.calculateWater(waterConsumption);

    final totalEstimatedCost = hasReadingError
        ? 0.0
        : (includeElectric ? elecResult.totalAmount : 0.0) +
            (includeWater ? waterResult.totalAmount : 0.0);

    final invoiceProv = context.watch<InvoiceProvider>();
    final latestInvoice = invoiceProv.invoices.isNotEmpty
        ? invoiceProv.invoices.first
        : null;
    final baselineDate = _lastOfficialReadingDate ??
        latestInvoice?.issueDate ??
        latestInvoice?.billingMonth;
    final baselineDateLabel = baselineDate != null
        ? '${baselineDate.day.toString().padLeft(2, '0')}/${baselineDate.month.toString().padLeft(2, '0')}'
        : 'kỳ trước';
    final baselineFullDateLabel = baselineDate != null
        ? '${baselineDate.day.toString().padLeft(2, '0')}/${baselineDate.month.toString().padLeft(2, '0')}/${baselineDate.year}'
        : 'kỳ hóa đơn gần nhất';
    final rawDiffDays = baselineDate != null
        ? DateTime.now().difference(baselineDate).inDays
        : DateTime.now().day;
    final days = (rawDiffDays <= 0 ? DateTime.now().day : rawDiffDays).clamp(1, 31);
    final dailyElec = elecConsumption / days;
    final dailyWater = waterConsumption / days;
    final projected30DayElec = dailyElec * 30;
    final projected30DayWater = dailyWater * 30;
    final projected30DayCost =
        (includeElectric
            ? TieredUtilityService.calculateElectricity(projected30DayElec)
                .totalAmount
            : 0.0) +
        (includeWater
            ? TieredUtilityService.calculateWater(projected30DayWater)
                .totalAmount
            : 0.0);
    final ocrMemberCount = _roommates.isNotEmpty ? _roommates.length : 1;
    final perMemberCost = totalEstimatedCost / ocrMemberCount;
    final ocrRoomDisplay =
        _hasAssignedRoom() ? _effectiveRoomCode() : 'Cá nhân';

    final elecAnomaly = includeElectric && elecConsumption > 115.0 * 1.3;
    final waterAnomaly = includeWater && waterConsumption > 7.5 * 1.3;
    final hasAnomaly = elecAnomaly || waterAnomaly;

    void selectMode(String mode) {
      setState(() {
        _ocrMode = mode;
        _showRoiOverlay = true;
        if (mode == 'electric') {
          _ocrConfidence = 'Chế độ: Chỉ quét Công Tơ Điện (Gemini Vision)';
        } else if (mode == 'water') {
          _ocrConfidence = 'Chế độ: Chỉ quét Đồng Hồ Nước (Gemini Vision)';
        } else {
          _ocrConfidence = 'Chế độ: Quét cả Điện & Nước (Gemini Vision)';
        }
      });
      _pushResidentMeterToCloud(totalEstimatedCost: totalEstimatedCost);
      final modeText = mode == 'electric'
          ? 'Chỉ tính tiền Điện'
          : mode == 'water'
              ? 'Chỉ tính tiền Nước'
              : 'Tính gộp cả Điện & Nước';
      _showMessage(
        'Đã chuyển sang chế độ [$modeText]. Vui lòng chụp hoặc tải ảnh công tơ thật để AI Vision đọc chỉ số!',
      );
    }

    Future<void> runRealAiOcrScan() async {
      final hasElecPhoto = includeElectric && _uploadedElectricDataUrl != null;
      final hasWaterPhoto = includeWater && _uploadedWaterDataUrl != null;
      if (!hasElecPhoto && !hasWaterPhoto) {
        _showMessage(
          '⚠️ Vui lòng chụp hoặc tải lên ảnh công tơ thật trước khi bấm Quét AI OCR (hệ thống không tạo số mô phỏng).',
        );
        return;
      }

      setState(() {
        _isScanningOcr = true;
        _showRoiOverlay = true;
        _ocrConfidence = 'Đang gửi ảnh lên Gemini Vision AI (Backend)...';
      });

      final api = ApiService();
      final warnings = <String>[];
      var updatedAny = false;
      var scannedConfidence = '';

      if (hasElecPhoto) {
        final elecOldVal = int.tryParse(_meterOldController.text.trim()) ?? 1420;
        final eRes = await api.analyzeMeterOcr(
          dataUrl: _uploadedElectricDataUrl!,
          meterType: 'electric',
          previousReading: elecOldVal,
        );
        _lastElectricOcrResult = eRes;
        if (eRes.canAutoFill && eRes.integerValue != null) {
          _meterNewController.text = '${eRes.integerValue}';
          _lastLocalMeterEdit = DateTime.now();
          updatedAny = true;
          scannedConfidence =
              '${eRes.confidencePercent.toStringAsFixed(1)}% (${eRes.provider})';
        } else {
          warnings.add('Điện: ${eRes.displayMessage}');
          if (scannedConfidence.isEmpty) {
            scannedConfidence = eRes.isLowConfidence
                ? 'Độ tin cậy thấp: ${eRes.confidencePercent.toStringAsFixed(1)}% (< 75%)'
                : 'Không đọc được ảnh Điện — vui lòng chụp lại hoặc nhập tay';
          }
        }
      }

      if (hasWaterPhoto) {
        final waterOldVal = int.tryParse(_waterOldController.text.trim()) ?? 84;
        final wRes = await api.analyzeMeterOcr(
          dataUrl: _uploadedWaterDataUrl!,
          meterType: 'water',
          previousReading: waterOldVal,
        );
        _lastWaterOcrResult = wRes;
        if (wRes.canAutoFill && wRes.integerValue != null) {
          _waterNewController.text = '${wRes.integerValue}';
          _lastLocalMeterEdit = DateTime.now();
          updatedAny = true;
          if (scannedConfidence.isEmpty || !scannedConfidence.contains('%')) {
            scannedConfidence =
                '${wRes.confidencePercent.toStringAsFixed(1)}% (${wRes.provider})';
          }
        } else {
          warnings.add('Nước: ${wRes.displayMessage}');
          if (scannedConfidence.isEmpty) {
            scannedConfidence = wRes.isLowConfidence
                ? 'Độ tin cậy thấp: ${wRes.confidencePercent.toStringAsFixed(1)}% (< 75%)'
                : 'Không đọc được ảnh Nước — vui lòng chụp lại hoặc nhập tay';
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _isScanningOcr = false;
        if (updatedAny) _showCalculationDetail = true;
        _ocrConfidence = scannedConfidence.isNotEmpty
            ? scannedConfidence
            : 'Chưa đọc được ảnh — vui lòng chụp lại hoặc nhập tay';
      });

      if (updatedAny) {
        final updatedElecOld = double.tryParse(_meterOldController.text) ?? 1420;
        final updatedElecNew = double.tryParse(_meterNewController.text) ?? 1540;
        final updatedElecUsed = includeElectric && updatedElecNew >= updatedElecOld
            ? updatedElecNew - updatedElecOld
            : 0.0;
        final updatedElecRes =
            TieredUtilityService.calculateElectricity(updatedElecUsed);

        final updatedWaterOld = double.tryParse(_waterOldController.text) ?? 84;
        final updatedWaterNew = double.tryParse(_waterNewController.text) ?? 92;
        final updatedWaterUsed =
            includeWater && updatedWaterNew >= updatedWaterOld
                ? updatedWaterNew - updatedWaterOld
                : 0.0;
        final updatedWaterRes =
            TieredUtilityService.calculateWater(updatedWaterUsed);
        final updatedTotal = (includeElectric ? updatedElecRes.totalAmount : 0.0) +
            (includeWater ? updatedWaterRes.totalAmount : 0.0);

        _pushResidentMeterToCloud(totalEstimatedCost: updatedTotal);

        if (warnings.isEmpty) {
          final summaryParts = <String>[];
          if (includeElectric) {
            summaryParts.add(
              '${updatedElecUsed.toStringAsFixed(0)} kWh = ${AppFormatters.currency(updatedElecRes.totalAmount)}',
            );
          }
          if (includeWater) {
            summaryParts.add(
              '${updatedWaterUsed.toStringAsFixed(0)} m³ = ${AppFormatters.currency(updatedWaterRes.totalAmount)}',
            );
          }
          _showMessage(
            '✅ Gemini Vision đã đọc chính xác: ${summaryParts.join(' & ')} • Tổng tạm tính: ${AppFormatters.currency(updatedTotal)}.',
          );
          return;
        }
      }

      if (warnings.isNotEmpty) {
        _showMessage('⚠️ ${warnings.join(' | ')}');
      }
    }

    return _page([
      // 1. Header Card + Cam kết Riêng Tư Cư Dân
      Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildPillBadge(
                  'TỰ KIỂM TRA & DỰ TOÁN CÁ NHÂN',
                  const Color(0xFFDC2626),
                  Colors.white,
                ),
                _buildPillBadge(
                  'Gemini Vision AI OCR (Backend)',
                  const Color(0xFFEFF6FF),
                  const Color(0xFF2563EB),
                  borderColor: const Color(0xFFBFDBFE),
                ),
                _buildPillBadge(
                  '🔒 Riêng tư 100% • KHÔNG gửi về Admin',
                  const Color(0xFFECFDF5),
                  const Color(0xFF047857),
                  borderColor: const Color(0xFFA7F3D0),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.camera_alt_rounded, color: SmartStayColors.dangerOf(context), size: 24),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chụp / Tải Ảnh Công Tơ — Tự Tính Tiền Điện Nước Tạm Tính Tháng Này',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: SmartStayColors.inkOf(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Bạn có thể chụp hoặc tải lên ảnh công tơ Điện, đồng hồ Nước hoặc cả hai bất kỳ lúc nào trong tháng. AI sẽ tự động trừ đi chỉ số lần thanh toán trước để báo ngay bạn đã xài hết bao nhiêu ký điện (kWh), bao nhiêu khối nước (m³) và số tiền tương ứng để chủ động chi tiêu.',
              style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context), height: 1.4),
            ),
            const SizedBox(height: 14),

            // Bộ chọn 3 chế độ theo ảnh cư dân cung cấp
            Text(
              'CHỌN LOẠI ẢNH CÔNG TƠ BẠN MUỐN CHỤP / TẢI LÊN ĐỂ TÍNH TIỀN:',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: SmartStayColors.secondaryInkOf(context),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _buildModeSelectorButton(
                  mode: 'electric',
                  icon: Icons.bolt_rounded,
                  label: '⚡ Chỉ tính Điện (1 ảnh)',
                  activeColor: const Color(0xFF2563EB),
                  onTap: () => selectMode('electric'),
                ),
                _buildModeSelectorButton(
                  mode: 'water',
                  icon: Icons.water_drop_rounded,
                  label: '💧 Chỉ tính Nước (1 ảnh)',
                  activeColor: const Color(0xFF0284C7),
                  onTap: () => selectMode('water'),
                ),
                _buildModeSelectorButton(
                  mode: 'both',
                  icon: Icons.auto_awesome_motion_rounded,
                  label: '⚡+💧 Tính cả Điện & Nước (2 ảnh)',
                  activeColor: const Color(0xFF7C3AED),
                  onTap: () => selectMode('both'),
                ),
              ],
            ),
          ],
        ),
      ),

      // 2. BANNER THÔNG BÁO KẾT QUẢ TIÊU THỤ THÁNG NÀY CHO NGƯỜI DÙNG BIẾT TRƯỚC
      Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E3A8A).withValues(alpha: 0.18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xFFFBBF24),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'THÔNG BÁO KẾT QUẢ TẠM TÍNH CHO BẠN (TỪ KỲ THANH TOÁN TRƯỚC $baselineDateLabel ĐẾN HÔM NAY)',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF93C5FD),
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasReadingError
                            ? '⚠️ Lỗi chỉ số: Chỉ số mới nhỏ hơn kỳ trước — vui lòng kiểm tra lại!'
                            : _ocrMode == 'electric'
                                ? 'Tháng này phòng bạn đã dùng ${elecConsumption.toStringAsFixed(0)} ký điện (kWh)'
                                : _ocrMode == 'water'
                                    ? 'Tháng này phòng bạn đã dùng ${waterConsumption.toStringAsFixed(0)} khối nước (m³)'
                                    : 'Tháng này phòng bạn đã dùng ${elecConsumption.toStringAsFixed(0)} ký điện (kWh) & ${waterConsumption.toStringAsFixed(0)} khối nước (m³)',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'TỔNG TIỀN TẠM TÍNH',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
                      Text(
                        hasReadingError
                            ? 'Chờ sửa chỉ số'
                            : AppFormatters.currency(totalEstimatedCost),
                        style: TextStyle(
                          fontSize: hasReadingError ? 15 : 20,
                          fontWeight: FontWeight.bold,
                          color: hasReadingError
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFF38BDF8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                if (includeElectric)
                  _buildNotificationStatChip(
                    icon: Icons.bolt_rounded,
                    iconColor: const Color(0xFFFBBF24),
                    title: 'Tiêu thụ Điện (${elecOld.toInt()} → ${elecNew.toInt()})',
                    value:
                        '${elecConsumption.toStringAsFixed(0)} kWh (ký điện) • ${AppFormatters.currency(elecResult.totalAmount)}',
                  ),
                if (includeWater)
                  _buildNotificationStatChip(
                    icon: Icons.water_drop_rounded,
                    iconColor: const Color(0xFF38BDF8),
                    title: 'Tiêu thụ Nước (${waterOld.toInt()} → ${waterNew.toInt()})',
                    value:
                        '${waterConsumption.toStringAsFixed(0)} m³ (khối nước) • ${AppFormatters.currency(waterResult.totalAmount)}',
                  ),
                if (ocrMemberCount > 1)
                  _buildNotificationStatChip(
                    icon: Icons.groups_rounded,
                    iconColor: const Color(0xFF4ADE80),
                    title: 'Chia $ocrMemberCount thành viên ($ocrRoomDisplay)',
                    value: '~${AppFormatters.currency(perMemberCost)} / người',
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(
                      _showCalculationDetail
                          ? Icons.visibility_off_rounded
                          : Icons.receipt_long_rounded,
                      size: 18,
                    ),
                    label: Text(
                      _showCalculationDetail
                          ? 'ẨN BẢNG CHI TIẾT CÁCH TÍNH TIỀN'
                          : '📊 XEM CHI TIẾT CÁCH TÍNH TIỀN & BẢNG LŨY TIẾN BẬC THANG',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _showCalculationDetail = !_showCalculationDetail;
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      // 3. BẢNG XEM CHI TIẾT CÁCH TÍNH (HIỂN THỊ KHI CƯ DÂN BẤM "XEM CHI TIẾT CÁCH TÍNH")
      if (_showCalculationDetail)
        Container(
          padding: const EdgeInsets.all(18),
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: SmartStayColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF3B82F6), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.calculate_rounded, color: SmartStayColors.accentOf(context), size: 22),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Diễn Giải Chi Tiết Cách Tính Tiền Điện / Nước Cho Cư Dân',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildPillBadge(
                    'Đúng biểu giá bậc thang hiện hành',
                    const Color(0xFFEFF6FF),
                    const Color(0xFF1D4ED8),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Công thức gốc: Sản lượng tiêu thụ = [Chỉ số mới trên ảnh vừa chụp/tải lên] − [Chỉ số chốt ở kỳ thanh toán hóa đơn lần trước ($baselineFullDateLabel)]. Sau đó nhân theo từng bậc thang lũy tiến:',
                style: TextStyle(fontSize: 12, color: SmartStayColors.secondaryInkOf(context)),
              ),
              const SizedBox(height: 14),

              if (includeElectric) ...[
                _buildTierBreakdownSection(
                  title:
                      '⚡ 1. Chi Tiết Cách Tính Tiền Điện (${elecNew.toInt()} − ${elecOld.toInt()} = ${elecConsumption.toStringAsFixed(0)} kWh / ký điện)',
                  unitLabel: 'kWh',
                  result: elecResult,
                  accentColor: const Color(0xFF2563EB),
                ),
                const SizedBox(height: 14),
              ],

              if (includeWater) ...[
                _buildTierBreakdownSection(
                  title:
                      '💧 ${includeElectric ? '2.' : '1.'} Chi Tiết Cách Tính Tiền Nước (${waterNew.toInt()} − ${waterOld.toInt()} = ${waterConsumption.toStringAsFixed(0)} m³ / khối nước)',
                  unitLabel: 'm³',
                  result: waterResult,
                  accentColor: const Color(0xFF0284C7),
                ),
                const SizedBox(height: 14),
              ],

              // Dự báo cuối tháng & Chia đầu người thực tế đời sống
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceSubtleOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SmartStayColors.borderOf(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '💡 PHÂN TÍCH ĐỜI SỐNG THỰC TẾ & DỰ BÁO ĐẾN CUỐI THÁNG (30 NGÀY):',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '• Số ngày tính từ lần thanh toán trước ($baselineDateLabel) đến ảnh chụp hôm nay: $days ngày.\n'
                      '${includeElectric ? '• Trung bình mỗi ngày phòng bạn xài: ${dailyElec.toStringAsFixed(1)} kWh/ngày → Dự kiến đủ 30 ngày sẽ hết khoảng ${projected30DayElec.toStringAsFixed(0)} kWh.\n' : ''}'
                      '${includeWater ? '• Trung bình mỗi ngày phòng bạn xài: ${dailyWater.toStringAsFixed(2)} m³/ngày → Dự kiến đủ 30 ngày sẽ hết khoảng ${projected30DayWater.toStringAsFixed(1)} m³.\n' : ''}'
                      '• Ước tính tổng tiền cuối tháng (nếu giữ nguyên thói quen sử dụng): ${AppFormatters.currency(projected30DayCost)}${ocrMemberCount > 1 ? ' (Chia $ocrMemberCount thành viên ≈ ${AppFormatters.currency(projected30DayCost / ocrMemberCount)}/người)' : ''}.\n'
                      '• Mẹo tiết kiệm: Hạn chế bật máy lạnh dưới 25°C và tắt bình nóng lạnh sau khi tắm giúp giảm ~18% tiền điện bậc 3 & bậc 4.',
                      style: TextStyle(
                        fontSize: 12,
                        color: SmartStayColors.secondaryInkOf(context),
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

      // 4. Hai Cột: Cột Trái (Chụp/Tải Ảnh Công Tơ Điện / Nước) & Cột Phải (Nhập/Chỉnh Chỉ Số & Lưu Sổ Cá Nhân)
      LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 720;

          final leftCameraCard = Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.image_rounded, color: SmartStayColors.accentOf(context), size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Ảnh Chụp / Tải Lên Từ Điện Thoại Cư Dân',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: SmartStayColors.inkOf(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildPillBadge(
                      _ocrMode == 'both' ? '2 Ảnh (Điện + Nước)' : '1 Ảnh công tơ',
                      const Color(0xFFF1F5F9),
                      const Color(0xFF334155),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Khung ảnh Công Tơ Điện (hiển thị khi chọn Chỉ Điện hoặc Cả Hai)
                if (includeElectric)
                  _buildMeterPhotoUploadBox(
                    title: '⚡ Ảnh Công Tơ Điện (Đơn vị: kWh - ký/chữ điện)',
                    meterType: 'electric',
                    customDataUrl: _uploadedElectricDataUrl,
                    photoLabel: _electricPhotoLabel,
                    readingValueText: '${elecNew.toInt()}',
                    unitLabel: 'kWh',
                    accentColor: const Color(0xFF2563EB),
                    onCaptureOrUpload: () => _handlePickMeterPhoto('electric'),
                    onResetPhoto: _uploadedElectricDataUrl == null
                        ? null
                        : () {
                            setState(() {
                              _uploadedElectricDataUrl = null;
                              _electricPhotoLabel =
                                  'Ảnh mặt đồng hồ công tơ điện';
                            });
                          },
                  ),

                if (includeElectric && includeWater) const SizedBox(height: 12),

                // Khung ảnh Đồng Hồ Nước (hiển thị khi chọn Chỉ Nước hoặc Cả Hai)
                if (includeWater)
                  _buildMeterPhotoUploadBox(
                    title: '💧 Ảnh Đồng Hồ Nước (Đơn vị: m³ - khối nước)',
                    meterType: 'water',
                    customDataUrl: _uploadedWaterDataUrl,
                    photoLabel: _waterPhotoLabel,
                    readingValueText: '${waterNew.toInt()}',
                    unitLabel: 'm³',
                    accentColor: const Color(0xFF0284C7),
                    onCaptureOrUpload: () => _handlePickMeterPhoto('water'),
                    onResetPhoto: _uploadedWaterDataUrl == null
                        ? null
                        : () {
                            setState(() {
                              _uploadedWaterDataUrl = null;
                              _waterPhotoLabel =
                                  'Ảnh mặt đồng hồ nước sinh hoạt';
                            });
                          },
                  ),

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: _isScanningOcr
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.document_scanner_rounded, size: 18),
                    label: Text(
                      _isScanningOcr
                          ? 'AI ĐANG ĐỌC CHỈ SỐ TRÊN ẢNH & TÍNH TIỀN...'
                          : '🔍 QUÉT AI OCR & BÁO KẾT QUẢ TIỀN TẠM TÍNH NGAY',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _isScanningOcr ? null : runRealAiOcrScan,
                  ),
                ),
              ],
            ),
          );

          final rightResultCard = Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: SmartStayColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SmartStayColors.borderOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.fact_check_rounded, color: SmartStayColors.successOf(context), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Bảng Đối Chiếu Chỉ Số Từ Lần Thanh Toán Trước Đến Nay',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: SmartStayColors.surfaceSubtleOf(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: SmartStayColors.borderOf(context)),
                  ),
                  child: Column(
                    children: [
                      _buildComparisonRow(
                        label: 'CHẾ ĐỘ ĐANG TÍNH:',
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                        trailing: _buildPillBadge(
                          _ocrMode == 'electric'
                              ? '⚡ Chỉ tính Điện'
                              : _ocrMode == 'water'
                                  ? '💧 Chỉ tính Nước'
                                  : '⚡+💧 Tính cả Điện & Nước',
                          const Color(0xFF2563EB),
                          Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildComparisonRow(
                        label: 'ĐỘ TIN CẬY AI (CONFIDENCE):',
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.mutedInkOf(context),
                        ),
                        trailing: _buildPillBadge(
                          _ocrConfidence,
                          const Color(0xFFECFDF5),
                          const Color(0xFF059669),
                        ),
                      ),
                      if (includeElectric && _lastElectricOcrResult != null) ...[
                        const SizedBox(height: 10),
                        _buildOcrStructuredResultBanner(
                          label: '⚡ Kết quả AI đọc Công tơ Điện',
                          result: _lastElectricOcrResult!,
                        ),
                      ],
                      if (includeWater && _lastWaterOcrResult != null) ...[
                        const SizedBox(height: 10),
                        _buildOcrStructuredResultBanner(
                          label: '💧 Kết quả AI đọc Đồng hồ Nước',
                          result: _lastWaterOcrResult!,
                        ),
                      ],
                      if (includeElectric) ...[
                        const Divider(height: 18),
                        _buildComparisonRow(
                          label: '⚡ ĐIỆN (Kỳ trước → Ảnh mới chụp):',
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.secondaryInkOf(context),
                          ),
                          trailing: Text(
                            '${Formatters.formatNumber(elecOld.round())} → ${Formatters.formatNumber(elecNew.round())} kWh',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        _buildComparisonRow(
                          label: '   → Đã tiêu thụ Điện tháng này:',
                          labelStyle: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                          trailing: Text(
                            elecInvalid
                                ? '⚠️ Lỗi: Chỉ số mới < cũ'
                                : '${elecConsumption.toStringAsFixed(0)} ký điện (${AppFormatters.currency(elecResult.totalAmount)})',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: elecInvalid
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ],
                      if (includeWater) ...[
                        const Divider(height: 18),
                        _buildComparisonRow(
                          label: '💧 NƯỚC (Kỳ trước → Ảnh mới chụp):',
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.secondaryInkOf(context),
                          ),
                          trailing: Text(
                            '${Formatters.formatNumber(waterOld.round())} → ${Formatters.formatNumber(waterNew.round())} m³',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: SmartStayColors.inkOf(context),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        _buildComparisonRow(
                          label: '   → Đã tiêu thụ Nước tháng này:',
                          labelStyle: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                          trailing: Text(
                            waterInvalid
                                ? '⚠️ Lỗi: Chỉ số mới < cũ'
                                : '${waterConsumption.toStringAsFixed(0)} khối nước (${AppFormatters.currency(waterResult.totalAmount)})',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: waterInvalid
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF0284C7),
                            ),
                          ),
                        ),
                      ],
                      const Divider(height: 20),
                      _buildComparisonRow(
                        label: 'TỔNG TIỀN TẠM TÍNH ĐẾN HÔM NAY:',
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.dangerOf(context),
                        ),
                        trailing: Text(
                          hasReadingError
                              ? 'Không hợp lệ'
                              : AppFormatters.currency(totalEstimatedCost),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.dangerOf(context),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: (hasReadingError || totalEstimatedCost <= 0)
                              ? null
                              : () => _showDynamicOcrVietQrModal(
                                    amount: totalEstimatedCost,
                                    elecUsed: elecConsumption,
                                    waterUsed: waterConsumption,
                                  ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                          label: const Text(
                            'Xuất Hóa Đơn & Mã VietQR Động (Tự động đối soát)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Ô chỉnh sửa nhanh chỉ số nếu ảnh chụp bị mờ hoặc muốn thử nghiệm
                Text(
                  'TÙY CHỈNH CHỈ SỐ (NẾU MUỐN TỰ NHẬP HOẶC KIỂM THỬ THÊM):',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: SmartStayColors.mutedInkOf(context),
                  ),
                ),
                const SizedBox(height: 8),
                if (includeElectric)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('meter_electric_old_field'),
                            controller: _meterOldController,
                            readOnly: true,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Điện kỳ trước (kWh)',
                              helperText: 'Chỉ số chốt từ hệ thống',
                              isDense: true,
                              filled: true,
                              fillColor: SmartStayColors.surfaceSubtleOf(context),
                              suffixIcon: Tooltip(
                                message: 'Chỉ số kỳ trước chốt từ DB (chỉ đọc)',
                                child: Icon(
                                  Icons.lock_outline_rounded,
                                  size: 16,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: const Key('meter_electric_new_field'),
                            controller: _meterNewController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Điện ảnh mới chụp (kWh)',
                              isDense: true,
                              errorText: elecNew < elecOld
                                  ? 'Phải ≥ ${elecOld.round()} kWh'
                                  : null,
                              border: const OutlineInputBorder(),
                            ),
                            onChanged: (_) {
                              setState(() {});
                              _pushResidentMeterToCloud(
                                totalEstimatedCost: totalEstimatedCost,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                if (includeWater)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('meter_water_old_field'),
                            controller: _waterOldController,
                            readOnly: true,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Nước kỳ trước (m³)',
                              helperText: 'Chỉ số chốt từ hệ thống',
                              isDense: true,
                              filled: true,
                              fillColor: SmartStayColors.surfaceSubtleOf(context),
                              suffixIcon: Tooltip(
                                message: 'Chỉ số kỳ trước chốt từ DB (chỉ đọc)',
                                child: Icon(
                                  Icons.lock_outline_rounded,
                                  size: 16,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            key: const Key('meter_water_new_field'),
                            controller: _waterNewController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Nước ảnh mới chụp (m³)',
                              isDense: true,
                              errorText: waterNew < waterOld
                                  ? 'Phải ≥ ${waterOld.round()} m³'
                                  : null,
                              border: const OutlineInputBorder(),
                            ),
                            onChanged: (_) {
                              setState(() {});
                              _pushResidentMeterToCloud(
                                totalEstimatedCost: totalEstimatedCost,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                // Cảnh báo đỏ tức thì nếu nhập nhầm Chỉ số mới < Chỉ số kỳ trước (Đồng hồ không quay ngược)
                if ((includeElectric && elecNew < elecOld) ||
                    (includeWater && waterNew < waterOld))
                  Container(
                    key: const Key('meter_reverse_warning'),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: SmartStayColors.dangerSoftOf(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: SmartStayColors.dangerOf(context).withValues(alpha: 0.55),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: SmartStayColors.dangerOf(context),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Cảnh báo quay ngược công tơ: Chỉ số mới nhỏ hơn chỉ số kỳ trước! Đồng hồ điện/nước chạy lũy kế một chiều — vui lòng kiểm tra lại số vừa nhập.',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: SmartStayColors.dangerOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Cảnh báo mức tiêu thụ so với trung bình
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: hasAnomaly
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFD1FAE5).withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        hasAnomaly
                            ? Icons.warning_amber_rounded
                            : Icons.verified_user_outlined,
                        color: hasAnomaly
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF047857),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          hasAnomaly
                              ? 'Cảnh báo cho bạn: Lượng tiêu thụ hiện cao hơn >30% so với trung bình tháng trước. Hãy kiểm tra vòi nước rò rỉ hoặc thiết bị điện công suất lớn!'
                              : 'Mức tiêu thụ ổn định so với mức sử dụng thông thường (${_hasAssignedRoom() ? "phòng $ocrRoomDisplay" : "chế độ tự kiểm tra cá nhân"}).',
                          style: TextStyle(
                            fontSize: 11,
                            color: hasAnomaly
                                ? const Color(0xFF991B1B)
                                : const Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Cam kết không gửi về Admin & Nút Lưu vào Sổ theo dõi cá nhân
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: SmartStayColors.infoSoftOf(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline_rounded, size: 16, color: SmartStayColors.accentOf(context)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chế độ riêng tư: Kết quả này chỉ hiện để bạn biết trước số tiền, KHÔNG gửi về Admin / Ban Quản Lý.',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: SmartStayColors.infoOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: SmartStayColors.accentOf(context),
                          side: BorderSide(color: SmartStayColors.accentOf(context).withValues(alpha: 0.65)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.calculate_outlined, size: 17),
                        label: Text(
                          _showCalculationDetail
                              ? 'Ẩn chi tiết cách tính'
                              : 'Xem chi tiết cách tính',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        onPressed: () {
                          setState(() {
                            _showCalculationDetail = !_showCalculationDetail;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.bookmark_added_rounded, size: 17),
                        label: const Text(
                          'Lưu Sổ cá nhân của tôi',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        onPressed: _isSavingPersonalMeterLog
                            ? null
                            : () async {
                                if ((includeElectric && elecNew < elecOld) ||
                                    (includeWater && waterNew < waterOld)) {
                                  _showMessage(
                                    '⚠️ Chỉ số mới không được nhỏ hơn chỉ số kỳ trước. Vui lòng kiểm tra lại trước khi lưu sổ cá nhân.',
                                  );
                                  return;
                                }
                                final modeLabel = _ocrMode == 'electric'
                                    ? 'Chỉ tính Điện'
                                    : _ocrMode == 'water'
                                        ? 'Chỉ tính Nước'
                                        : 'Điện + Nước';
                                final summary = _ocrMode == 'electric'
                                    ? '${elecConsumption.toStringAsFixed(0)} kWh điện'
                                    : _ocrMode == 'water'
                                        ? '${waterConsumption.toStringAsFixed(0)} m³ nước'
                                        : '${elecConsumption.toStringAsFixed(0)} kWh điện • ${waterConsumption.toStringAsFixed(0)} m³ nước';
                                final now = DateTime.now();
                                final localDateLabel =
                                    '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

                                setState(() {
                                  _isSavingPersonalMeterLog = true;
                                  _personalMeterLogs.insert(
                                    0,
                                    _PersonalMeterLog(
                                      id: 0,
                                      dateLabel: localDateLabel,
                                      modeLabel: modeLabel,
                                      consumptionSummary: summary,
                                      estimatedCost: totalEstimatedCost,
                                      electricOld: elecOld,
                                      electricNew: elecNew,
                                      waterOld: waterOld,
                                      waterNew: waterNew,
                                    ),
                                  );
                                });
                                _savePersonalLogsCache();

                                final synced = await _pushResidentMeterToCloud(
                                  saveToLog: true,
                                  summary: summary,
                                  dateLabel: 'Tự kiểm tra cá nhân',
                                  totalEstimatedCost: totalEstimatedCost,
                                );
                                if (!mounted) return;
                                setState(() => _isSavingPersonalMeterLog = false);
                                _showMessage(
                                  synced
                                      ? '📌 Đã lưu bền vững (${AppFormatters.currency(totalEstimatedCost)}) vào Sổ cá nhân trên Supabase PostgreSQL — Riêng tư 100%, KHÔNG gửi Admin!'
                                      : '📌 Đã lưu (${AppFormatters.currency(totalEstimatedCost)}) vào bộ nhớ cục bộ trên thiết bị (sẽ đồng bộ lên tài khoản riêng khi có mạng).',
                                );
                              },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: leftCameraCard),
                const SizedBox(width: 16),
                Expanded(child: rightResultCard),
              ],
            );
          }
          return Column(
            children: [
              leftCameraCard,
              const SizedBox(height: 16),
              rightResultCard,
            ],
          );
        },
      ),

      const SizedBox(height: 16),

      // 5. SỔ THEO DÕI ĐIỆN NƯỚC CÁ NHÂN CỦA CƯ DÂN (LỊCH SỬ TỰ CHỤP KIỂM TRA)
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: SmartStayColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SmartStayColors.borderOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.history_edu_rounded, color: SmartStayColors.successOf(context), size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Sổ Theo Dõi Chỉ Số Cá Nhân Của Bạn (Riêng Tư • Lưu Vĩnh Viễn)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: SmartStayColors.inkOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _buildPillBadge(
                  '${_personalMeterLogs.length} lần tự kiểm tra',
                  const Color(0xFFF0FDFA),
                  const Color(0xFF0F766E),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_personalMeterLogs.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceSubtleOf(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: SmartStayColors.borderOf(context)),
                ),
                child: Text(
                  'Chưa có bản ghi tự kiểm tra nào. Hãy quét hoặc nhập chỉ số rồi bấm "Lưu Sổ cá nhân của tôi" — dữ liệu sẽ được giữ nguyên sau khi tải lại trang hoặc mở lại app (chỉ riêng tài khoản của bạn thấy).',
                  style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                ),
              )
            else
              ..._personalMeterLogs.map(
                (log) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: SmartStayColors.surfaceSubtleOf(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: SmartStayColors.borderOf(context)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              log.dateLabel,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: SmartStayColors.inkOf(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${log.modeLabel} • Tiêu thụ: ${log.consumptionSummary}',
                              style: TextStyle(
                                fontSize: 11,
                                color: SmartStayColors.mutedInkOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        AppFormatters.currency(log.estimatedCost),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: SmartStayColors.successOf(context),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Xóa bản ghi cá nhân này',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 19,
                          color: SmartStayColors.dangerOf(context),
                        ),
                        onPressed: () => _deletePersonalMeterLog(log),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ]);
  }

  Widget _buildModeSelectorButton({
    required String mode,
    required IconData icon,
    required String label,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    final isSelected = _ocrMode == mode;
    final isDark = SmartStayColors.isDark(context);
    final inactiveIconColor = isDark ? SmartStayColors.accentTextDark : activeColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor
              : SmartStayColors.surfaceSubtleOf(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? activeColor
                : SmartStayColors.borderOf(context),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.white : inactiveIconColor,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : SmartStayColors.inkOf(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationStatChip({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 10, color: Color(0xFFCBD5E1)),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Uint8List? _decodeDataUrlBytes(String? dataUrl) {
    if (dataUrl == null || dataUrl.isEmpty) return null;
    final commaIndex = dataUrl.indexOf(',');
    if (commaIndex < 0 || commaIndex + 1 >= dataUrl.length) return null;
    try {
      return base64Decode(dataUrl.substring(commaIndex + 1));
    } catch (_) {
      return null;
    }
  }

  Widget _buildOcrStructuredResultBanner({
    required String label,
    required MeterOcrResult result,
  }) {
    final isOk = result.canAutoFill;
    final isWarn = !isOk && result.isReadable && !result.isLessThanPrevious;
    final bgColor = isOk
        ? const Color(0xFFECFDF5)
        : isWarn
            ? const Color(0xFFFFFBEB)
            : const Color(0xFFFEF2F2);
    final borderColor = isOk
        ? const Color(0xFFA7F3D0)
        : isWarn
            ? const Color(0xFFFDE68A)
            : const Color(0xFFFECACA);
    final titleColor = isOk
        ? const Color(0xFF065F46)
        : isWarn
            ? const Color(0xFF92400E)
            : const Color(0xFF991B1B);
    final unit = result.unitLabel;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isOk
                    ? Icons.verified_rounded
                    : Icons.warning_amber_rounded,
                size: 16,
                color: titleColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: titleColor,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: SmartStayColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  'Độ tin cậy: ${result.confidencePercent.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (result.integerValue != null)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Số đen (phần nguyên): ${result.integerValue} $unit',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (result.decimalDigit != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Số đỏ thập phân: ,${result.decimalDigit} (không tính tiền)',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                if (result.rawText.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Text(
                      'Raw: ${result.rawText}${result.rotationDegrees != null && result.rotationDegrees != 0 ? ' • Xoay ${result.rotationDegrees}°' : ''}',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: SmartStayColors.secondaryInkOf(context),
                      ),
                    ),
                  ),
              ],
            ),
          if (!isOk || result.warning != null) ...[
            const SizedBox(height: 6),
            Text(
              result.displayMessage,
              style: TextStyle(
                fontSize: 11,
                color: titleColor,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _handlePickMeterPhoto(String meterType) async {
    final picked = await pickImageFile();
    if (!mounted || picked == null) return;

    final isElec = meterType == 'electric';
    final bytes = _decodeDataUrlBytes(picked.dataUrl);
    final oldVal = int.tryParse(
          isElec ? _meterOldController.text.trim() : _waterOldController.text.trim(),
        ) ??
        (isElec ? 1420 : 84);

    setState(() {
      if (isElec) {
        _uploadedElectricDataUrl = picked.dataUrl;
        _electricPhotoLabel = picked.fileName;
      } else {
        _uploadedWaterDataUrl = picked.dataUrl;
        _waterPhotoLabel = picked.fileName;
      }
      _isScanningOcr = true;
      _showRoiOverlay = true;
      _ocrConfidence = 'Đang gửi "${picked.fileName}" tới Gemini Vision AI...';
    });

    final nav = Navigator.of(context, rootNavigator: true);
    var loaderOpen = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                const CircularProgressIndicator(strokeWidth: 3),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Gemini Vision AI đang phân tích ảnh "${picked.fileName}" (tự xử lý góc xoay & tách số đen/đỏ)...',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ).whenComplete(() {
        loaderOpen = false;
      }),
    );

    MeterOcrResult ocrRes;
    try {
      ocrRes = await ApiService().analyzeMeterOcr(
        dataUrl: picked.dataUrl,
        meterType: meterType,
        previousReading: oldVal,
      );
    } finally {
      if (mounted && loaderOpen && nav.canPop()) {
        nav.pop();
      }
    }

    if (!mounted) return;
    setState(() {
      _isScanningOcr = false;
      if (isElec) {
        _lastElectricOcrResult = ocrRes;
      } else {
        _lastWaterOcrResult = ocrRes;
      }
      _ocrConfidence = ocrRes.canAutoFill
          ? '${ocrRes.confidencePercent.toStringAsFixed(1)}% (${ocrRes.provider})'
          : ocrRes.isLowConfidence
              ? 'Độ tin cậy thấp: ${ocrRes.confidencePercent.toStringAsFixed(1)}% (< 75%)'
              : (ocrRes.isLessThanPrevious
                  ? 'Lỗi: Chỉ số mới < kỳ trước (${ocrRes.confidencePercent.toStringAsFixed(1)}%)'
                  : 'Không đọc được ảnh — vui lòng chụp lại hoặc nhập tay');
    });

    await _showMeterOcrConfirmDialog(
      meterType: meterType,
      ocrResult: ocrRes,
      photoName: picked.fileName,
      imageBytes: bytes,
    );
  }

  Future<void> _showMeterOcrConfirmDialog({
    required String meterType,
    required MeterOcrResult ocrResult,
    required String photoName,
    required Uint8List? imageBytes,
  }) async {
    final isElec = meterType == 'electric';
    final unit = isElec ? 'kWh' : 'm³';
    final accentColor =
        isElec ? const Color(0xFF4F46E5) : const Color(0xFF0284C7);
    final oldVal = double.tryParse(
          isElec ? _meterOldController.text : _waterOldController.text,
        ) ??
        (isElec ? 1420 : 84);

    // CHỈ tự điền khi isReadable == true && confidence >= 0.75 && !isLessThanPrevious.
    // Tuyệt đối KHÔNG điền số không tin cậy hay số mô phỏng!
    final confirmController = TextEditingController(
      text: (ocrResult.canAutoFill && ocrResult.integerValue != null)
          ? '${ocrResult.integerValue}'
          : '',
    );

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final typedInt = int.tryParse(confirmController.text.trim());
          final isBelowPrevious = typedInt != null && typedInt < oldVal.toInt();
          final isInputValid = typedInt != null && !isBelowPrevious;
          final used = isInputValid ? (typedInt - oldVal.toInt()).toDouble() : 0.0;
          final cost = isInputValid
              ? (isElec
                  ? TieredUtilityService.calculateElectricity(used).totalAmount
                  : TieredUtilityService.calculateWater(used).totalAmount)
              : 0.0;

          final isOk = ocrResult.canAutoFill;
          final isWarnOnly = !isOk && ocrResult.isReadable && !ocrResult.isLessThanPrevious;

          return AlertDialog(
            title: Text(
              isElec
                  ? '⚡ Kết quả AI đọc Công Tơ Điện'
                  : '💧 Kết quả AI đọc Đồng Hồ Nước',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (imageBytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        imageBytes,
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isOk
                          ? const Color(0xFFF0FDF4)
                          : isWarnOnly
                              ? const Color(0xFFFFFBEB)
                              : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isOk
                            ? const Color(0xFFBBF7D0)
                            : isWarnOnly
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFFFECACA),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          isOk
                              ? Icons.verified_rounded
                              : Icons.warning_amber_rounded,
                          size: 18,
                          color: isOk
                              ? const Color(0xFF15803D)
                              : isWarnOnly
                                  ? const Color(0xFFB45309)
                                  : const Color(0xFFB91C1C),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isOk
                                ? 'Gemini Vision đọc ảnh "$photoName" thành công (Độ tin cậy thực tế: ${ocrResult.confidencePercent.toStringAsFixed(1)}%).'
                                : ocrResult.displayMessage,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isOk
                                  ? const Color(0xFF166534)
                                  : isWarnOnly
                                      ? const Color(0xFF92400E)
                                      : const Color(0xFF991B1B),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (ocrResult.integerValue != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Phần nguyên (Đen): ${ocrResult.integerValue} $unit',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      if (ocrResult.decimalDigit != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Số đỏ thập phân: ,${ocrResult.decimalDigit} (không tính tiền)',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: SmartStayColors.infoSoftOf(context),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          'Độ tin cậy: ${ocrResult.confidencePercent.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: SmartStayColors.accentOf(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Chỉ số phần nguyên tính tiền ($unit)',
                      hintText: ocrResult.canAutoFill
                          ? null
                          : 'Nhập tay phần số màu đen trên đồng hồ',
                      helperText:
                          'Chỉ số kỳ trước: ${oldVal.toInt()} $unit (chỉ nhập phần nguyên, bỏ số đỏ)',
                      errorText: isBelowPrevious
                          ? 'Chỉ số mới ($typedInt $unit) nhỏ hơn kỳ trước (${oldVal.toInt()} $unit)!'
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isBelowPrevious
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isBelowPrevious
                            ? const Color(0xFFFECACA)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: isInputValid
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tiêu thụ tạm tính: ${used.toStringAsFixed(0)} $unit',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: SmartStayColors.secondaryInkOf(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tiền ${isElec ? 'điện' : 'nước'} bậc thang tạm tính: ${AppFormatters.currency(cost)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            isBelowPrevious
                                ? '⚠️ Không thể tính tiền: chỉ số mới đang nhỏ hơn chỉ số kỳ trước (${oldVal.toInt()} $unit).'
                                : 'Chưa có chỉ số hợp lệ để tính tiền. Vui lòng chụp lại ảnh rõ nét hoặc nhập tay phần số màu đen ở trên.',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isBelowPrevious
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Đóng / Chụp lại'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  minimumSize: const Size(44, 44),
                ),
                icon: const Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: Colors.white,
                ),
                label: const Text(
                  'Xác nhận & Tính tiền',
                  style: TextStyle(color: Colors.white),
                ),
                onPressed: !isInputValid
                    ? null
                    : () {
                        final finalVal = typedInt;
                        setState(() {
                          _lastLocalMeterEdit = DateTime.now();
                          if (isElec) {
                            _meterNewController.text = '$finalVal';
                          } else {
                            _waterNewController.text = '$finalVal';
                          }
                          _showCalculationDetail = true;
                          _showRoiOverlay = true;
                          _ocrConfidence = ocrResult.canAutoFill &&
                                  ocrResult.integerValue == finalVal
                              ? '${ocrResult.confidencePercent.toStringAsFixed(1)}% (${ocrResult.provider})'
                              : 'Đã xác nhận thủ công từ ảnh ($finalVal $unit)';
                        });

                        final includeElectric =
                            _ocrMode == 'electric' || _ocrMode == 'both';
                        final includeWater =
                            _ocrMode == 'water' || _ocrMode == 'both';
                        final elecOld =
                            double.tryParse(_meterOldController.text) ?? 1420;
                        final elecNew =
                            double.tryParse(_meterNewController.text) ?? 1540;
                        final waterOld =
                            double.tryParse(_waterOldController.text) ?? 84;
                        final waterNew =
                            double.tryParse(_waterNewController.text) ?? 92;
                        final elecUsed =
                            includeElectric && elecNew >= elecOld
                                ? elecNew - elecOld
                                : 0.0;
                        final waterUsed =
                            includeWater && waterNew >= waterOld
                                ? waterNew - waterOld
                                : 0.0;
                        final totalEstimatedCost = (includeElectric
                                ? TieredUtilityService.calculateElectricity(
                                        elecUsed)
                                    .totalAmount
                                : 0.0) +
                            (includeWater
                                ? TieredUtilityService.calculateWater(waterUsed)
                                    .totalAmount
                                : 0.0);

                        _pushResidentMeterToCloud(
                          totalEstimatedCost: totalEstimatedCost,
                        );
                        Navigator.pop(dialogCtx);
                        _showMessage(
                          'Đã cập nhật chỉ số ${isElec ? "Công Tơ Điện" : "Đồng Hồ Nước"}: $finalVal $unit • Tổng tiền tạm tính hiện tại: ${AppFormatters.currency(totalEstimatedCost)}.',
                        );
                      },
              ),
            ],
          );
        },
      ),
    );
    confirmController.dispose();
  }

  Future<void> _showDynamicOcrVietQrModal({
    required double amount,
    required double elecUsed,
    required double waterUsed,
  }) async {
    final auth = context.read<AuthProvider>();
    final room = auth.assignedRoomCode ?? 'CANHAN';
    final cleanRoom = room.replaceAll('.', '').toUpperCase();
    final intAmount = amount.round();
    final refCode = 'SSOCR$cleanRoom${DateTime.now().millisecondsSinceEpoch % 10000}';
    final qrUrl = SystemConfig().vietQrUrl(
      amount: intAmount.toDouble(),
      content: '$refCode THANH TOAN DIEN NUOC',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.qr_code_2_rounded, color: SmartStayColors.accentOf(context)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'VietQR Động • $room',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: SmartStayColors.infoSoftOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SmartStayColors.infoOf(context).withValues(alpha: 0.35)),
                ),
                child: Column(
                  children: [
                    Text(
                      AppFormatters.currency(amount),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: SmartStayColors.accentOf(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Điện: ${elecUsed.toStringAsFixed(0)} kWh • Nước: ${waterUsed.toStringAsFixed(0)} m³',
                      style: TextStyle(fontSize: 11.5, color: SmartStayColors.secondaryInkOf(context)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Mã đối soát tự động: $refCode',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.successOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: VietQrImageBox(
                  imageUrl: qrUrl,
                  qrPayload: '$refCode|$intAmount',
                  emvPayload: SystemConfig().buildVietQrPayload(
                    amount: amount,
                    content: refCode,
                  ),
                  size: 220,
                  semanticLabel: 'Mã VietQR động $room',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _pushResidentMeterToCloud(totalEstimatedCost: amount);
              if (mounted) {
                _showMessage(
                  '✅ Đã gửi yêu cầu đối soát VietQR ($refCode) kèm ảnh chỉ số công tơ!',
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.verified_rounded, size: 17),
            label: const Text('Đã chuyển khoản & Đối soát'),
          ),
        ],
      ),
    );
  }

  Widget _buildDigitalMeterMockDisplay({
    required String meterType,
    required String readingValueText,
    required String unitLabel,
    required String photoLabel,
    required Color accentColor,
    required double height,
  }) {
    final isElec = meterType == 'electric';
    final paddedDigits = readingValueText.padLeft(5, '0');
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isElec
              ? const [Color(0xFF0F172A), Color(0xFF1E293B)]
              : const [Color(0xFF0C4A6E), Color(0xFF0369A1)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isElec ? Icons.electric_meter_rounded : Icons.water_drop_rounded,
                color: Colors.white70,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  photoLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isElec ? 'SMART METER 220V' : 'DN15 FLOW METER',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isElec
                      ? const Color(0xFF14532D)
                      : const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < paddedDigits.length; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isElec
                              ? const Color(0xFF166534)
                              : (i == paddedDigits.length - 1
                                  ? const Color(0xFFB91C1C)
                                  : const Color(0xFF1E293B)),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white24, width: 0.7),
                        ),
                        child: Text(
                          paddedDigits[i],
                          style: const TextStyle(
                            color: Color(0xFFECFDF5),
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(
                      unitLabel,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Text(
                  'Chế độ mô phỏng số • Bấm nút dưới để tải ảnh thật',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white60, fontSize: 9.5),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$readingValueText $unitLabel',
                style: const TextStyle(
                  color: Color(0xFF86EFAC),
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMarketplaceImage(String imageUrl, {double height = 170}) {
    if (imageUrl.startsWith('data:image')) {
      final bytes = _decodeDataUrlBytes(imageUrl);
      if (bytes != null) {
        return Image.memory(
          bytes,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
        );
      }
    }
    return Image.network(
      imageUrl,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        height: 140,
        color: SmartStayColors.surfaceSubtleOf(context),
        child: const Center(child: Icon(Icons.shopping_bag_outlined, size: 48)),
      ),
    );
  }

  Widget _buildMeterPhotoUploadBox({
    required String title,
    required String meterType,
    required String? customDataUrl,
    required String photoLabel,
    required String readingValueText,
    required String unitLabel,
    required Color accentColor,
    required VoidCallback onCaptureOrUpload,
    VoidCallback? onResetPhoto,
  }) {
    final readingBadge = '$readingValueText $unitLabel';
    final previewHeight = _ocrMode == 'both' ? 140.0 : 195.0;
    final customBytes = _decodeDataUrlBytes(customDataUrl);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceSubtleOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _buildPillBadge(
                'AI đọc: $readingBadge',
                accentColor,
                Colors.white,
              ),
              if (onResetPhoto != null) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: onResetPhoto,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: SmartStayColors.mutedInkOf(context),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Stack(
            alignment: Alignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: customBytes != null
                    ? Image.memory(
                        customBytes,
                        height: previewHeight,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            _buildDigitalMeterMockDisplay(
                          meterType: meterType,
                          readingValueText: readingValueText,
                          unitLabel: unitLabel,
                          photoLabel: photoLabel,
                          accentColor: accentColor,
                          height: previewHeight,
                        ),
                      )
                    : _buildDigitalMeterMockDisplay(
                        meterType: meterType,
                        readingValueText: readingValueText,
                        unitLabel: unitLabel,
                        photoLabel: photoLabel,
                        accentColor: accentColor,
                        height: previewHeight,
                      ),
              ),
              if (_showRoiOverlay && customBytes != null)
                Container(
                  width: 190,
                  height: 74,
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFEF4444), width: 2),
                    borderRadius: BorderRadius.circular(10),
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                  ),
                  alignment: Alignment.topLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(7),
                        bottomRight: Radius.circular(7),
                      ),
                    ),
                    child: Text(
                      'ROI AI: $readingBadge',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Builder(
              builder: (context) {
                final effectiveAccent = SmartStayColors.isDark(context)
                    ? SmartStayColors.accentTextDark
                    : accentColor;
                return OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: effectiveAccent,
                    side: BorderSide(
                      color: effectiveAccent.withValues(alpha: 0.75),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 15),
                  label: Text(
                    customBytes != null
                        ? 'Đổi ảnh mới ($photoLabel)'
                        : 'Chụp ảnh mới / Tải ảnh từ máy lên',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: onCaptureOrUpload,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTierBreakdownSection({
    required String title,
    required String unitLabel,
    required CalculationResult result,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: accentColor,
            ),
          ),
          const SizedBox(height: 8),
          if (result.tiers.isEmpty)
            Text(
              'Chưa phát sinh sản lượng tiêu thụ (Chỉ số mới ≤ Chỉ số kỳ trước).',
              style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
            )
          else
            ...result.tiers.map(
              (tier) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '• ${tier.tierName}: ${tier.quantity.toStringAsFixed(0)} $unitLabel × ${Formatters.formatNumber(tier.unitPrice.round())} đ',
                        style: TextStyle(
                          fontSize: 12,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                    ),
                    Text(
                      AppFormatters.currency(tier.totalAmount),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Cộng thành tiền (${result.totalQuantity.toStringAsFixed(0)} $unitLabel):',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: SmartStayColors.inkOf(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  AppFormatters.currency(result.totalAmount),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 4: CHỢ TRAO ĐỔI ĐỒ CŨ SINH VIÊN (/CuDan/ChoDoCu)
  // ===========================================================================
  Widget _buildMarketplace() {
    final visible = _listings
        .where((item) => _marketFilter == 'Tất cả' || item.category == _marketFilter)
        .toList();

    return _page([
      _buildSectionHeaderCard(
        badges: [
          _buildPillBadge('ECO-COMMUNITY', const Color(0xFF16A34A), Colors.white),
          _buildPillBadge('Nội Khu Co-Living', const Color(0xFFEEF2FF), const Color(0xFF4F46E5)),
        ],
        title: 'Sàn Trao Đổi Đồ Dùng & Đồ Cũ Sinh Viên (Eco-Marketplace)',
        subtitle:
            'Nơi cư dân các phòng pass lại đồ gia dụng, bàn học, quạt, giáo trình còn mới với giá rẻ hoặc tặng miễn phí (0đ). 100% người bán là cư dân đã xác minh.',
        actionButton: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5)),
          icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
          label: const Text('Đăng Bán / Tặng Đồ Cũ', style: TextStyle(fontSize: 12, color: Colors.white)),
          onPressed: _showCreateListing,
        ),
      ),

      // Bộ lọc danh mục
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _buildFilterChip('Tất cả', 'Tất cả (${_listings.length} món)'),
          _buildFilterChip('Tặng miễn phí', '🎁 Tặng miễn phí (0đ)'),
          _buildFilterChip('Điện gia dụng', 'Thiết bị điện gia dụng'),
          _buildFilterChip('Bàn ghế & sách', 'Bàn ghế & Giáo trình'),
        ],
      ),
      const SizedBox(height: 16),

      if (visible.isEmpty) _emptyState('Chưa có món đồ trong danh mục này.'),
      ...visible.map((item) {
        final isFree = item.price == 0;
        final hasVideo = item.videoUrl != null && item.videoUrl!.isNotEmpty;
        final avgRating = item.reviews.isEmpty
            ? item.rating
            : item.reviews.fold<int>(0, (sum, r) => sum + r.stars) /
                item.reviews.length;
        final latestReview = item.reviews.isNotEmpty ? item.reviews.first : null;
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: SmartStayColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isFree ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
              width: isFree ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  _buildMarketplaceImage(item.imageUrl),
                  Positioned(
                    top: 10,
                    left: 10,
                    child: _buildPillBadge(
                      isFree ? 'TẶNG MIỄN PHÍ 0Đ' : 'Phòng ${item.room}',
                      isFree ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                      Colors.white,
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: _buildPillBadge(
                      isFree ? 'Phòng ${item.room}' : item.conditionBadge,
                      const Color(0xFFECFDF5),
                      const Color(0xFF059669),
                    ),
                  ),
                  if (hasVideo)
                    Positioned(
                      bottom: 10,
                      right: 10,
                      child: InkWell(
                        onTap: () =>
                            _showVideoPreviewDialog(item.title, item.videoUrl!),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_circle_fill_rounded,
                                color: Colors.redAccent,
                                size: 16,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Xem Video',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ...List.generate(5, (i) {
                          return Icon(
                            i < avgRating.round()
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 16,
                            color: const Color(0xFFF59E0B),
                          );
                        }),
                        const SizedBox(width: 4),
                        Text(
                          avgRating.toStringAsFixed(1),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: SmartStayColors.inkOf(context),
                          ),
                        ),
                        Text(
                          '(${item.reviews.length} đánh giá)',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SmartStayColors.mutedInkOf(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.description,
                      style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                    ),
                    if (latestReview != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: SmartStayColors.surfaceSubtleOf(context),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: SmartStayColors.borderOf(context)),
                        ),
                        child: Text(
                          '💬 ${latestReview.reviewer} (${latestReview.room}): "${latestReview.comment}"',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SmartStayColors.secondaryInkOf(context),
                          ),
                        ),
                      ),
                    ],
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isFree ? 'Giá trao đổi:' : 'Giá pass lại:',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: SmartStayColors.mutedInkOf(context),
                                ),
                              ),
                              Wrap(
                                spacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    isFree
                                        ? '0 VNĐ (Miễn Phí)'
                                        : AppFormatters.currency(
                                            item.price.toDouble(),
                                          ),
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: isFree
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFFDC2626),
                                    ),
                                  ),
                                  if (!isFree && item.originalPrice > 0)
                                    Text(
                                      AppFormatters.currency(
                                        item.originalPrice.toDouble(),
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: SmartStayColors.mutedInkOf(context),
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            backgroundColor: _claimedListings.contains(item.title)
                                ? const Color(0xFF64748B)
                                : const Color(0xFF16A34A),
                          ),
                          icon: Icon(
                            _claimedListings.contains(item.title)
                                ? Icons.check_circle_rounded
                                : (isFree
                                    ? Icons.card_giftcard_rounded
                                    : Icons.add_shopping_cart_rounded),
                            size: 15,
                            color: Colors.white,
                          ),
                          label: Text(
                            _claimedListings.contains(item.title)
                                ? '✓ Đã Giữ Chỗ'
                                : (isFree ? 'Xin Nhận' : 'Nhắn Mua'),
                            style: const TextStyle(fontSize: 12, color: Colors.white),
                          ),
                          onPressed: _claimedListings.contains(item.title)
                              ? null
                              : () async {
                                  final auth = context.read<AuthProvider>();
                                  final claimer =
                                      '${auth.user?.fullName ?? 'Cư dân'} (${auth.user?.effectiveRoomCode ?? 'P.305'})';
                                  setState(() => _claimedListings.add(item.title));
                                  await _supabase.claimMarketplaceItem(
                                    maTin: item.id ?? item.title,
                                    claimerName: claimer,
                                  );
                                  if (!mounted) return;
                                  _showMessage(
                                    isFree
                                        ? 'Đã đặt giữ chỗ nhận miễn phí "${item.title}" từ bạn ${item.sellerName} (Đã lưu Supabase)!'
                                        : 'Đã đặt giữ chỗ & lưu đơn "${item.title}" lên Supabase!',
                                  );
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _showMarketplaceReviewDialog(item),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                          ),
                          icon: Icon(
                            Icons.star_rate_rounded,
                            size: 17,
                            color: SmartStayColors.warningOf(context),
                          ),
                          label: Text(
                            'Đánh giá & Bình luận',
                            style: TextStyle(
                              fontSize: 12,
                              color: SmartStayColors.warningOf(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => showSmartStayCallModal(
                            context,
                            initialTargetRole: 'CuDan',
                            initialTargetName: item.sellerName,
                            initialVideo: true,
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            side: BorderSide(color: SmartStayColors.accentOf(context).withValues(alpha: 0.65)),
                          ),
                          icon: Icon(
                            Icons.videocam_rounded,
                            size: 17,
                            color: SmartStayColors.accentOf(context),
                          ),
                          label: Text(
                            'Gọi / Video',
                            style: TextStyle(
                              fontSize: 12,
                              color: SmartStayColors.accentOf(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (hasVideo)
                          OutlinedButton.icon(
                            onPressed: () =>
                                _showVideoPreviewDialog(item.title, item.videoUrl!),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.65)),
                            ),
                            icon: Icon(
                              Icons.play_circle_outline_rounded,
                              size: 17,
                              color: SmartStayColors.dangerOf(context),
                            ),
                            label: Text(
                              'Xem Video',
                              style: TextStyle(
                                fontSize: 12,
                                color: SmartStayColors.dangerOf(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    ]);
  }

  Widget _buildFilterChip(String value, String label) {
    final selected = _marketFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: const Color(0xFF4F46E5),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        color: selected ? Colors.white : SmartStayColors.secondaryInkOf(context),
      ),
      onSelected: (_) => setState(() => _marketFilter = value),
    );
  }

  Future<void> _showVideoPreviewDialog(String title, String videoUrl) async {
    await showSmartStayVideoPlayerDialog(
      context,
      title: title,
      videoUrl: videoUrl,
    );
  }

  Future<void> _showMarketplaceReviewDialog(_MarketListing item) async {
    int selectedStars = 5;
    final commentCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            'Đánh giá: ${item.title}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (item.reviews.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Chưa có bình luận nào. Hãy để lại đánh giá đầu tiên!',
                      style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                    ),
                  )
                else
                  ...item.reviews.map(
                    (rev) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SmartStayColors.surfaceSubtleOf(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: SmartStayColors.borderOf(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${rev.reviewer} (${rev.room})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${'★' * rev.stars} • ${rev.time}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: SmartStayColors.warningOf(context),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(rev.comment, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                const Divider(),
                const Text(
                  'Chọn số sao của bạn:',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: List.generate(5, (i) {
                    final star = i + 1;
                    return InkWell(
                      onTap: () => setDialogState(() => selectedStars = star),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          star <= selectedStars
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          color: const Color(0xFFF59E0B),
                          size: 30,
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: commentCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Bình luận chi tiết *',
                    hintText: 'Đồ còn mới, đúng mô tả, người bán thân thiện...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Đóng'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.send_rounded, size: 15, color: Colors.white),
              label: const Text('Gửi Đánh Giá', style: TextStyle(color: Colors.white)),
              onPressed: () async {
                final text = commentCtrl.text.trim();
                if (text.isEmpty) return;
                final auth = context.read<AuthProvider>();
                final reviewer = auth.user?.fullName ?? 'Hồ Ngọc Bảo';
                final room = auth.user?.effectiveRoomCode ?? 'P.305';
                final idx = _listings.indexOf(item);
                if (idx >= 0) {
                  final updatedReviews = [
                    _MarketReview(
                      reviewer: reviewer,
                      room: room,
                      stars: selectedStars,
                      comment: text,
                      time: 'Vừa xong',
                    ),
                    ...item.reviews,
                  ];
                  final newAvg = updatedReviews.fold<int>(0, (s, r) => s + r.stars) /
                      updatedReviews.length;
                  setState(() {
                    _listings[idx] = item.copyWith(
                      rating: newAvg,
                      reviews: updatedReviews,
                    );
                  });
                }
                if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                _showMessage('Đã gửi đánh giá $selectedStars sao & bình luận chi tiết!');
                await ApiService().postSyncMarketplaceReview({
                  'MaTin': item.id ?? 'MKT-001',
                  'MaPhong': 3,
                  'MaCuDan': 1,
                  'TieuDeFallback': item.title,
                  'NguoiDanhGia': reviewer,
                  'KyHieuPhong': room,
                  'SoSao': selectedStars,
                  'BinhLuan': text,
                });
              },
            ),
          ],
        ),
      ),
    );
    commentCtrl.dispose();
  }

  Future<void> _showCreateListing() async {
    _listingTitleController.clear();
    _listingDescriptionController.clear();
    _listingPriceController.text = '50000';
    _listingCategory = 'Điện gia dụng';
    String? pickedDataUrl;
    String? uploadedImageUrl;
    String? pickedFileName;
    String? pickedVideoUrl;
    String? pickedVideoName;
    bool uploadingImage = false;
    bool uploadingVideo = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final previewBytes = _decodeDataUrlBytes(pickedDataUrl);
          return AlertDialog(
            title: const Text(
              'Đăng Đồ Cũ Kèm Ảnh & Video',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _listingTitleController,
                    decoration: const InputDecoration(
                      labelText: 'Tên đồ dùng cần pass',
                      hintText: 'Ví dụ: Bàn học gấp gọn thông minh',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _listingCategory,
                    decoration: const InputDecoration(labelText: 'Danh mục'),
                    items: const [
                      DropdownMenuItem(value: 'Điện gia dụng', child: Text('Đồ điện gia dụng')),
                      DropdownMenuItem(value: 'Bàn ghế & sách', child: Text('Bàn ghế & Giáo trình')),
                      DropdownMenuItem(value: 'Tặng miễn phí', child: Text('Tặng miễn phí (0đ)')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setDialogState(() {
                          _listingCategory = v;
                          if (v == 'Tặng miễn phí') _listingPriceController.text = '0';
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _listingPriceController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Giá thanh lý (VNĐ)'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _listingDescriptionController,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Mô tả tình trạng món đồ'),
                  ),
                  const SizedBox(height: 12),
                  if (previewBytes != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        previewBytes,
                        height: 120,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: uploadingImage
                        ? null
                        : () async {
                            final picked = await pickMediaFile(
                              acceptVideo: false,
                              useCamera: false,
                            );
                            if (picked == null || !dialogCtx.mounted) return;
                            setDialogState(() {
                              uploadingImage = true;
                              pickedDataUrl = picked.dataUrl;
                              pickedFileName = picked.fileName;
                            });
                            final bytes = picked.bytes ??
                                _decodeDataUrlBytes(picked.dataUrl);
                            String? cloudUrl;
                            if (bytes != null && bytes.isNotEmpty) {
                              cloudUrl = await _supabase.uploadMediaBytes(
                                bytes: bytes,
                                fileName: picked.fileName,
                                contentType: picked.mimeType,
                                folder: 'marketplace',
                              );
                            }
                            if (!dialogCtx.mounted) return;
                            setDialogState(() {
                              uploadingImage = false;
                              uploadedImageUrl = cloudUrl;
                            });
                          },
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    icon: uploadingImage
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_photo_alternate_outlined, size: 17),
                    label: Text(
                      uploadingImage
                          ? 'Đang tải ảnh lên Cloud...'
                          : (pickedFileName == null
                              ? 'Chụp / Tải ảnh sản phẩm'
                              : 'Đổi ảnh ($pickedFileName)'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (pickedVideoUrl != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SmartStayColors.dangerSoftOf(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.videocam_rounded, color: SmartStayColors.dangerOf(context), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Đã gắn Video: ${pickedVideoName ?? 'Clip sản phẩm HD'}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (uploadingVideo)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Đang tải Video thật lên Supabase Storage...',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: uploadingVideo
                            ? null
                            : () async {
                                final picked = await pickMediaFile(
                                  acceptVideo: true,
                                  useCamera: true,
                                );
                                if (picked == null || !dialogCtx.mounted) return;
                                setDialogState(() {
                                  uploadingVideo = true;
                                  pickedVideoName = picked.fileName;
                                });
                                String? uploadedUrl;
                                if (picked.bytes != null) {
                                  uploadedUrl = await _supabase.uploadMediaBytes(
                                    bytes: picked.bytes!,
                                    fileName: picked.fileName,
                                    contentType: picked.mimeType,
                                    folder: 'marketplace-videos',
                                  );
                                }
                                if (!dialogCtx.mounted) return;
                                setDialogState(() {
                                  uploadingVideo = false;
                                  pickedVideoUrl = uploadedUrl ?? picked.dataUrl;
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          side: BorderSide(color: SmartStayColors.dangerOf(context).withValues(alpha: 0.65)),
                        ),
                        icon: Icon(Icons.videocam_rounded, size: 17, color: SmartStayColors.dangerOf(context)),
                        label: Text(
                          'Quay Video Camera',
                          style: TextStyle(fontSize: 12, color: SmartStayColors.dangerOf(context)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: uploadingVideo
                            ? null
                            : () async {
                                final picked = await pickMediaFile(
                                  acceptVideo: true,
                                  useCamera: false,
                                );
                                if (picked == null || !dialogCtx.mounted) return;
                                setDialogState(() {
                                  uploadingVideo = true;
                                  pickedVideoName = picked.fileName;
                                });
                                String? uploadedUrl;
                                if (picked.bytes != null) {
                                  uploadedUrl = await _supabase.uploadMediaBytes(
                                    bytes: picked.bytes!,
                                    fileName: picked.fileName,
                                    contentType: picked.mimeType,
                                    folder: 'marketplace-videos',
                                  );
                                }
                                if (!dialogCtx.mounted) return;
                                setDialogState(() {
                                  uploadingVideo = false;
                                  pickedVideoUrl = uploadedUrl ?? picked.dataUrl;
                                });
                              },
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                        icon: Icon(Icons.video_library_rounded, size: 17, color: SmartStayColors.accentOf(context)),
                        label: Text(
                          'Chọn Video từ máy',
                          style: TextStyle(fontSize: 12, color: SmartStayColors.accentOf(context)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Hủy')),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  minimumSize: const Size(0, 44),
                ),
                icon: const Icon(Icons.sell_rounded, size: 15, color: Colors.white),
                label: const Text('Đăng Lên Chợ Cư Dân', style: TextStyle(color: Colors.white)),
                onPressed: (uploadingImage || uploadingVideo)
                    ? null
                    : () async {
                  final title = _listingTitleController.text.trim();
                  final desc = _listingDescriptionController.text.trim();
                  final price = int.tryParse(_listingPriceController.text.replaceAll('.', '')) ?? 0;
                  if (title.isEmpty) return;

                  final auth = context.read<AuthProvider>();
                  final room = auth.user?.effectiveRoomCode ?? 'P.305';
                  final seller = '${auth.user?.fullName ?? 'Hồ Ngọc Bảo'} ($room)';
                  final effectiveImg = uploadedImageUrl ??
                      pickedDataUrl ??
                      'https://images.unsplash.com/photo-1518455027359-f3f8164ba6bd?auto=format&fit=crop&w=600&q=80';
                  final effectiveDesc = desc.isEmpty
                      ? 'Còn mới tốt, liên hệ nhận tại sảnh tòa nhà.'
                      : desc;
                  final newId = 'MKT-${DateTime.now().millisecondsSinceEpoch % 9000 + 1000}';

                  setState(() {
                    _listings.insert(
                      0,
                      _MarketListing(
                        title,
                        _listingCategory,
                        price,
                        0,
                        room,
                        seller,
                        'Mới đăng',
                        effectiveDesc,
                        effectiveImg,
                        id: newId,
                        videoUrl: pickedVideoUrl,
                      ),
                    );
                  });
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  _showMessage('Đã đăng món đồ "$title" lên sàn trao đổi nội khu!');

                  await ApiService().postSyncMarketplaceItem({
                    'MaTin': newId,
                    'MaPhong': 3,
                    'MaCuDanBan': 1,
                    'TieuDe': title,
                    'DanhMuc': _listingCategory == 'Tặng miễn phí'
                        ? 'free'
                        : (_listingCategory == 'Bàn ghế & sách' ? 'study' : 'electronics'),
                    'GiaBan': price,
                    'GiaGoc': price > 0 ? (price * 1.8).round() : 0,
                    'KyHieuPhong': room,
                    'NguoiBan': seller,
                    'TinhTrang': 'Mới đăng',
                    'MoTa': effectiveDesc,
                    'HinhAnhUrl': effectiveImg,
                    'VideoUrl': pickedVideoUrl,
                  });
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeaderCard({
    required List<Widget> badges,
    required String title,
    required String subtitle,
    required Widget actionButton,
  }) {
    final isCompact = MediaQuery.of(context).size.width < 600;
    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 8, runSpacing: 6, children: badges),
        const SizedBox(height: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: SmartStayColors.inkOf(context),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: isCompact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoColumn,
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: actionButton),
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: infoColumn),
                const SizedBox(width: 12),
                actionButton,
              ],
            ),
    );
  }

  Widget _buildComparisonRow({
    required String label,
    required TextStyle labelStyle,
    required Widget trailing,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: labelStyle)),
        const SizedBox(width: 8),
        Flexible(child: trailing),
      ],
    );
  }

  Widget _buildPillBadge(String text, Color bg, Color fg, {Color? borderColor}) {
    final isDark = SmartStayColors.isDark(context);
    Color effectiveBg = bg;
    Color effectiveFg = fg;
    Color? effectiveBorder = borderColor;

    // Trong Dark Mode, tự động chuyển các badge nền pastel sáng sang nền tối mờ + chữ sáng tương phản >= 6:1
    if (isDark && bg.computeLuminance() > 0.55) {
      effectiveFg = Color.lerp(fg, Colors.white, 0.58) ?? SmartStayColors.textPrimaryDark;
      effectiveBg = effectiveFg.withValues(alpha: 0.16);
      effectiveBorder = borderColor != null
          ? effectiveFg.withValues(alpha: 0.42)
          : null;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(20),
        border: effectiveBorder != null
            ? Border.all(color: effectiveBorder)
            : null,
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: effectiveFg,
        ),
      ),
    );
  }

  Widget _buildMiniFeeBox(String label, String value, Color valueColor) {
    final isDark = SmartStayColors.isDark(context);
    final effectiveValueColor = (isDark && valueColor.computeLuminance() < 0.22)
        ? (Color.lerp(valueColor, Colors.white, 0.55) ?? SmartStayColors.textPrimaryDark)
        : valueColor;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceSubtleOf(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SmartStayColors.borderOf(context)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)), textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: effectiveValueColor)),
        ],
      ),
    );
  }

  Widget _emptyState(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(text, style: TextStyle(color: SmartStayColors.mutedInkOf(context))),
        ),
      );
}

class _KeepAliveTab extends StatefulWidget {
  final Widget child;
  const _KeepAliveTab({required this.child});

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _RoommateShare {
  final String name;
  final String roleBadge;
  final String mssv;
  final String code;
  final String vietQrPayload;
  bool isPaid;
  int stayDays;
  double customRatio;

  _RoommateShare({
    required this.name,
    required this.roleBadge,
    required this.mssv,
    required this.code,
    this.vietQrPayload = '',
    required this.isPaid,
    this.stayDays = 30,
    this.customRatio = 0.333,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'roleBadge': roleBadge,
    'mssv': mssv,
    'code': code,
    if (vietQrPayload.isNotEmpty) 'vietQrPayload': vietQrPayload,
    'isPaid': isPaid,
    'stayDays': stayDays,
    'customRatio': customRatio,
  };

  factory _RoommateShare.fromJson(Map<String, dynamic> json) => _RoommateShare(
    name: (json['name'] ?? 'Thành viên').toString(),
    roleBadge: (json['roleBadge'] ?? 'Thành viên').toString(),
    mssv: (json['mssv'] ?? '').toString(),
    code: (json['code'] ?? 'MEM').toString(),
    vietQrPayload: (json['vietQrPayload'] ?? '').toString(),
    isPaid: json['isPaid'] == true,
    stayDays: (json['stayDays'] as num?)?.toInt() ?? 30,
    customRatio: (json['customRatio'] as num?)?.toDouble() ?? 0.333,
  );
}

class _GuestPass {
  final String name;
  final String phone;
  final String duration;
  final String pin;
  final String passCode;

  const _GuestPass(
    this.name,
    this.phone,
    this.duration,
    this.pin, {
    this.passCode = '',
  });

  Map<String, dynamic> toJson() => {
    'passCode': passCode,
    'guestName': name,
    'guestPhone': phone,
    'durationLabel': duration,
    'pinCode': pin,
  };

  factory _GuestPass.fromJson(Map<String, dynamic> json) {
    final rawPin = (json['pinCode'] ?? json['pin'] ?? '0000')
        .toString()
        .replaceAll('#', '')
        .trim();
    return _GuestPass(
      (json['guestName'] ?? json['name'] ?? 'Khách').toString(),
      (json['guestPhone'] ?? json['phone'] ?? '').toString(),
      (json['durationLabel'] ?? json['duration'] ?? '2 giờ').toString(),
      rawPin.isEmpty ? '0000' : rawPin,
      passCode: (json['passCode'] ?? '').toString(),
    );
  }
}

class _MarketReview {
  final String reviewer;
  final String room;
  final int stars;
  final String comment;
  final String time;

  const _MarketReview({
    required this.reviewer,
    required this.room,
    required this.stars,
    required this.comment,
    required this.time,
  });
}

class _MarketListing {
  final String? id;
  final String title;
  final String category;
  final int price;
  final int originalPrice;
  final String room;
  final String sellerName;
  final String conditionBadge;
  final String description;
  final String imageUrl;
  final String? videoUrl;
  final double rating;
  final List<_MarketReview> reviews;

  const _MarketListing(
    this.title,
    this.category,
    this.price,
    this.originalPrice,
    this.room,
    this.sellerName,
    this.conditionBadge,
    this.description,
    this.imageUrl, {
    this.id,
    this.videoUrl,
    this.rating = 5.0,
    this.reviews = const [],
  });

  _MarketListing copyWith({
    double? rating,
    List<_MarketReview>? reviews,
    String? videoUrl,
  }) {
    return _MarketListing(
      title,
      category,
      price,
      originalPrice,
      room,
      sellerName,
      conditionBadge,
      description,
      imageUrl,
      id: id,
      videoUrl: videoUrl ?? this.videoUrl,
      rating: rating ?? this.rating,
      reviews: reviews ?? this.reviews,
    );
  }
}

class _PersonalMeterLog {
  final int id;
  final String dateLabel;
  final String modeLabel;
  final String consumptionSummary;
  final double estimatedCost;
  final double electricOld;
  final double electricNew;
  final double waterOld;
  final double waterNew;

  const _PersonalMeterLog({
    this.id = 0,
    required this.dateLabel,
    required this.modeLabel,
    required this.consumptionSummary,
    required this.estimatedCost,
    this.electricOld = 0,
    this.electricNew = 0,
    this.waterOld = 0,
    this.waterNew = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'dateLabel': dateLabel,
    'modeLabel': modeLabel,
    'consumptionSummary': consumptionSummary,
    'estimatedCost': estimatedCost,
    'electricOld': electricOld,
    'electricNew': electricNew,
    'waterOld': waterOld,
    'waterNew': waterNew,
  };

  factory _PersonalMeterLog.fromJson(Map<String, dynamic> json) {
    final mode = (json['mode'] ?? '').toString().toLowerCase();
    final modeLabel = (json['modeLabel'] ?? '').toString().trim().isNotEmpty
        ? json['modeLabel'].toString()
        : (mode == 'electric'
              ? 'Chỉ tính Điện'
              : mode == 'water'
              ? 'Chỉ tính Nước'
              : 'Điện + Nước');
    return _PersonalMeterLog(
      id: (json['id'] as num?)?.toInt() ?? 0,
      dateLabel: (json['dateLabel'] ?? 'Đã lưu').toString(),
      modeLabel: modeLabel,
      consumptionSummary: (json['consumptionSummary'] ?? '').toString(),
      estimatedCost: (json['estimatedCost'] as num?)?.toDouble() ?? 0.0,
      electricOld: (json['electricOld'] as num?)?.toDouble() ?? 0.0,
      electricNew: (json['electricNew'] as num?)?.toDouble() ?? 0.0,
      waterOld: (json['waterOld'] as num?)?.toDouble() ?? 0.0,
      waterNew: (json['waterNew'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
