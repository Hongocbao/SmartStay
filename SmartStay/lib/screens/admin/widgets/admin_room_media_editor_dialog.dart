import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../../models/admin_models.dart';
import '../../../models/room_discovery_models.dart';
import '../../../providers/admin_provider.dart';
import '../../../providers/room_discovery_provider.dart';
import '../../../services/api_transport.dart';
import '../../../theme/smartstay_theme.dart';
import '../../../utils/provider_scope.dart';
import '../../../widgets/smartstay_delete_dialog.dart';
import '../../../widgets/smartstay_ui.dart';
import '../../../widgets/smartstay_video_player_dialog.dart';

/// Hộp thoại cho Admin/Quản lý thêm hoặc sửa thông tin phòng, gạt nhanh Mở cho thuê / Ghim Nổi Bật,
/// Upload nhiều ảnh (chọn ảnh bìa) và Quay/Upload Video Tour có xem trước âm thanh trực tiếp lên Supabase Storage.
Future<void> showAdminRoomMediaEditorDialog(
  BuildContext context, {
  RoomItemModel? room,
  RoomDiscoveryListing? initialListing,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _AdminRoomMediaEditorDialog(
      room: room,
      initialListing: initialListing,
    ),
  );
}

class _AdminRoomMediaEditorDialog extends StatefulWidget {
  final RoomItemModel? room;
  final RoomDiscoveryListing? initialListing;

  const _AdminRoomMediaEditorDialog({
    this.room,
    this.initialListing,
  });

  @override
  State<_AdminRoomMediaEditorDialog> createState() =>
      _AdminRoomMediaEditorDialogState();
}

class _AdminRoomMediaEditorDialogState
    extends State<_AdminRoomMediaEditorDialog> {
  static const List<String> _presetAmenities = [
    'Khóa vân tay IoT',
    'Máy lạnh Inverter',
    'Ban công riêng',
    'Wi-Fi 6 tốc độ cao',
    'Kệ bếp & Tủ lạnh',
    'Bàn học rộng',
    'Giặt sấy miễn phí',
    'View thành phố',
    'Hầm giữ xe 24/7',
    'Smart TV 4K',
    'Full nội thất',
  ];

  late final TextEditingController _roomCodeCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _roomTypeCtrl;
  late final TextEditingController _floorCtrl;
  late final TextEditingController _capacityCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _areaCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _customAmenityCtrl;

  late String _status;
  late bool _isOpenForRent;
  late bool _isFeatured;
  late List<String> _selectedAmenities;
  late List<String> _imageUrls;
  String? _videoTourUrl;

  bool _uploadingPhoto = false;
  bool _uploadingVideo = false;
  bool _saving = false;

  VideoPlayerController? _previewController;
  bool _previewInitializing = false;
  bool _previewMuted = false;
  String? _previewError;
  int _loadedRoomId = 0;

  bool get _isCreatingNew => widget.room == null && widget.initialListing == null;

  @override
  void initState() {
    super.initState();
    final discovery = context.read<RoomDiscoveryProvider>();
    final RoomDiscoveryListing? existing = widget.initialListing ??
        (widget.room != null
            ? discovery.findByRoomCode(widget.room!.roomCode)
            : null);

    _loadedRoomId = existing?.roomId ?? widget.room?.roomId ?? 0;
    final initialCode = existing?.roomCode ?? widget.room?.roomCode ?? '';
    final initialType =
        existing?.roomType ?? widget.room?.roomType ?? 'Studio SmartStay';
    final initialFloor = existing?.floor ?? widget.room?.floor ?? 3;
    final initialCap = existing?.capacity ?? widget.room?.capacity ?? 2;

    _roomCodeCtrl = TextEditingController(text: initialCode);
    _titleCtrl = TextEditingController(
      text: existing?.title ??
          (initialCode.isNotEmpty ? 'Căn hộ $initialCode • $initialType' : ''),
    );
    _roomTypeCtrl = TextEditingController(text: initialType);
    _floorCtrl = TextEditingController(text: '$initialFloor');
    _capacityCtrl = TextEditingController(text: '$initialCap');
    _priceCtrl = TextEditingController(
      text: (existing?.rentPrice ?? widget.room?.rentPrice ?? 3800000)
          .round()
          .toString(),
    );
    _areaCtrl = TextEditingController(
      text: (existing?.area ?? widget.room?.area ?? 28.0).toStringAsFixed(1),
    );
    _descCtrl = TextEditingController(
      text: existing?.description ??
          'Không gian hiện đại chuẩn SmartStay, ánh sáng tự nhiên, an ninh khóa vân tay IoT 24/7.',
    );
    _customAmenityCtrl = TextEditingController();

    _status = existing?.status ?? widget.room?.status ?? 'Trống';
    _isOpenForRent = existing?.isOpenForRent ?? (_status == 'Trống');
    _isFeatured = existing?.isFeatured ?? false;
    _selectedAmenities = List<String>.from(
      existing?.amenities ??
          const ['Khóa vân tay IoT', 'Máy lạnh Inverter', 'Wi-Fi 6 tốc độ cao'],
    );
    _imageUrls = List<String>.from(
      existing?.imageUrls ??
          const [
            'https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=900&q=80',
          ],
    );
    _videoTourUrl = existing?.videoTourUrl;

    if (_videoTourUrl != null && _videoTourUrl!.trim().isNotEmpty) {
      _initVideoPreview(_videoTourUrl!);
    }
  }

  @override
  void dispose() {
    _disposePreviewController();
    _roomCodeCtrl.dispose();
    _titleCtrl.dispose();
    _roomTypeCtrl.dispose();
    _floorCtrl.dispose();
    _capacityCtrl.dispose();
    _priceCtrl.dispose();
    _areaCtrl.dispose();
    _descCtrl.dispose();
    _customAmenityCtrl.dispose();
    super.dispose();
  }

  void _disposePreviewController() {
    _previewController?.removeListener(_onPreviewTick);
    _previewController?.dispose();
    _previewController = null;
  }

  void _onPreviewTick() {
    if (mounted) setState(() {});
  }

  Future<void> _initVideoPreview(String url) async {
    final trimmed = url.trim();
    _disposePreviewController();
    if (trimmed.isEmpty) {
      if (mounted) {
        setState(() {
          _previewInitializing = false;
          _previewError = null;
        });
      }
      return;
    }

    setState(() {
      _previewInitializing = true;
      _previewError = null;
    });

    try {
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(trimmed));
      _previewController = ctrl;
      ctrl.addListener(_onPreviewTick);
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(1.0);
      _previewMuted = false;
      if (!mounted) return;
      setState(() => _previewInitializing = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _previewInitializing = false;
        _previewError = 'Không xem trước được luồng video trực tiếp: $e';
      });
    }
  }

  Uint8List? _extractBytesFromPicked(PickedImageFile picked) {
    if (picked.bytes != null && picked.bytes!.isNotEmpty) return picked.bytes;
    final raw = picked.dataUrl;
    if (raw.startsWith('data:') && raw.contains(';base64,')) {
      try {
        return base64Decode(raw.split(';base64,').last);
      } catch (_) {}
    }
    return null;
  }

  Future<void> _pickAndUploadMultiplePhotos() async {
    final pickedList = await pickMultipleImageFiles();
    if (pickedList.isEmpty || !mounted) return;
    setState(() => _uploadingPhoto = true);

    int uploadedOk = 0;
    try {
      final discovery = context.read<RoomDiscoveryProvider>();
      for (final picked in pickedList) {
        final bytes = _extractBytesFromPicked(picked);
        String? url;
        if (bytes != null) {
          url = await discovery.uploadRoomMedia(
            bytes: bytes,
            fileName: picked.fileName,
            contentType: picked.mimeType,
            isVideo: false,
          );
        }
        if (!mounted) return;
        final finalUrl = (url != null && url.isNotEmpty) ? url : picked.dataUrl;
        if (url != null) uploadedOk++;
        setState(() {
          if (!_imageUrls.contains(finalUrl)) {
            _imageUrls.add(finalUrl);
          }
        });
      }
      if (!mounted) return;
      showSmartStayToast(
        context,
        uploadedOk > 0
            ? 'Đã tải $uploadedOk/${pickedList.length} ảnh lên Supabase Storage!'
            : 'Đã gắn ${pickedList.length} ảnh vào phòng.',
        isSuccess: true,
      );
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _captureSinglePhotoFromCamera() async {
    final picked = await pickMediaFile(acceptVideo: false, useCamera: true);
    if (picked == null || !mounted) return;
    setState(() => _uploadingPhoto = true);
    try {
      final bytes = _extractBytesFromPicked(picked);
      String? url;
      if (bytes != null) {
        url = await context.read<RoomDiscoveryProvider>().uploadRoomMedia(
              bytes: bytes,
              fileName: picked.fileName,
              contentType: picked.mimeType,
              isVideo: false,
            );
      }
      if (!mounted) return;
      final finalUrl = (url != null && url.isNotEmpty) ? url : picked.dataUrl;
      setState(() {
        if (!_imageUrls.contains(finalUrl)) {
          _imageUrls.insert(0, finalUrl);
        }
      });
      showSmartStayToast(
        context,
        url != null
            ? 'Đã chụp & tải ảnh lên Supabase Storage!'
            : 'Đã chụp & gắn ảnh bìa phòng.',
        isSuccess: true,
      );
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _pickAndUploadVideo({required bool useCamera}) async {
    final picked = useCamera
        ? await recordVideoFromCamera()
        : await pickMediaFile(acceptVideo: true, useCamera: false);
    if (picked == null || !mounted) return;
    setState(() => _uploadingVideo = true);

    try {
      final bytes = _extractBytesFromPicked(picked);
      String? url;
      if (bytes != null) {
        url = await context.read<RoomDiscoveryProvider>().uploadRoomMedia(
              bytes: bytes,
              fileName: picked.fileName,
              contentType: picked.mimeType,
              isVideo: true,
            );
      }
      if (!mounted) return;
      final resolved = (url != null && url.isNotEmpty) ? url : picked.dataUrl;
      setState(() => _videoTourUrl = resolved);
      await _initVideoPreview(resolved);
      if (!mounted) return;
      showSmartStayToast(
        context,
        url != null
            ? 'Đã tải Video Tour "${picked.fileName}" lên Supabase Storage thành công!'
            : 'Đã gắn Video Tour cục bộ để xem trước.',
        isSuccess: url != null,
        isError: url == null,
      );
    } finally {
      if (mounted) setState(() => _uploadingVideo = false);
    }
  }

  Future<void> _save() async {
    final rawCode = _roomCodeCtrl.text.trim().toUpperCase();
    if (rawCode.isEmpty) {
      showSmartStayToast(context, 'Vui lòng nhập Mã phòng (VD: P.301).', isError: true);
      return;
    }
    final cleanCode = rawCode.startsWith('P.') ? rawCode : 'P.$rawCode';

    setState(() => _saving = true);
    final discovery = context.read<RoomDiscoveryProvider>();
    final admin = context.read<AdminProvider>();

    final parsedPrice =
        double.tryParse(_priceCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
            3800000;
    final parsedArea =
        double.tryParse(_areaCtrl.text.replaceAll(',', '.')) ?? 28.0;
    final parsedFloor = int.tryParse(_floorCtrl.text.trim()) ?? 3;
    final parsedCap = int.tryParse(_capacityCtrl.text.trim()) ?? 2;
    final cleanType = _roomTypeCtrl.text.trim().isEmpty
        ? 'Studio SmartStay'
        : _roomTypeCtrl.text.trim();

    final RoomDiscoveryListing? saved = await discovery.saveRoomListing(
      roomId: _loadedRoomId,
      roomCode: cleanCode,
      title: _titleCtrl.text,
      roomType: cleanType,
      floor: parsedFloor,
      area: parsedArea,
      capacity: parsedCap,
      rentPrice: parsedPrice,
      status: _status,
      description: _descCtrl.text,
      amenities: _selectedAmenities,
      isOpenForRent: _isOpenForRent,
      isFeatured: _isFeatured,
      imageUrls: _imageUrls,
      videoTourUrl: _videoTourUrl,
    );

    admin.updateRoomDetails(
      roomCode: cleanCode,
      rentPrice: parsedPrice,
      area: parsedArea,
      capacity: parsedCap,
      roomType: cleanType,
      status: _status,
    );

    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.pop(context);
    showSmartStayToast(
      context,
      saved != null
          ? 'Đã cập nhật & đồng bộ Real-time phòng $cleanCode lên toàn hệ thống!'
          : 'Đã lưu cập nhật phòng $cleanCode.',
      isSuccess: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor =
        isDark ? SmartStayColors.surfaceDark : SmartStayColors.surfaceLight;
    final borderColor =
        isDark ? SmartStayColors.borderDark : SmartStayColors.borderLight;
    final textPrimary =
        isDark ? SmartStayColors.textPrimaryDark : SmartStayColors.textPrimaryLight;
    final textSecondary =
        isDark ? SmartStayColors.textSecondaryDark : SmartStayColors.textSecondaryLight;
    final size = MediaQuery.of(context).size;

    return Dialog(
      backgroundColor: surfaceColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: size.width > 720 ? 680 : size.width - 24,
          maxHeight: size.height * 0.92,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF4F46E5)],
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.photo_camera_front_rounded,
                      color: Colors.white, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isCreatingNew
                              ? 'Đăng Phòng Mới, Ảnh & Video Tour'
                              : 'Quản lý Tin Đăng & Video Tour • ${_roomCodeCtrl.text}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const Text(
                          'Lưu vĩnh viễn trên Supabase & đồng bộ Real-time tới Cư dân',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Switch Mở cho thuê & Ghim Phòng Nổi Bật
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : SmartStayColors.primaryLight,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: SmartStayColors.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Mở cho thuê (Hiển thị trên trang Khám phá)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              'Tự động cập nhật số lượng phòng mở thuê bên Cư dân',
                              style: TextStyle(fontSize: 11.5, color: textSecondary),
                            ),
                            activeThumbColor: SmartStayColors.primary,
                            value: _isOpenForRent,
                            onChanged: (v) => setState(() => _isOpenForRent = v),
                          ),
                          Divider(height: 1, color: borderColor),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Ghim Phòng Nổi Bật (Xem nhiều & Đề xuất)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              'Ưu tiên hiển thị lên mục Phòng nổi bật phía Cư dân',
                              style: TextStyle(fontSize: 11.5, color: textSecondary),
                            ),
                            activeThumbColor: SmartStayColors.warning,
                            value: _isFeatured,
                            onChanged: (v) => setState(() => _isFeatured = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _roomCodeCtrl,
                            readOnly: !_isCreatingNew,
                            decoration: const InputDecoration(
                              labelText: 'Mã phòng * (VD: P.301)',
                              prefixIcon: Icon(Icons.meeting_room_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _roomTypeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Loại phòng',
                              prefixIcon: Icon(Icons.category_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: _titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tiêu đề hiển thị cho thuê *',
                        prefixIcon: Icon(Icons.title_rounded),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Giá thuê/tháng',
                              prefixIcon: Icon(Icons.payments_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _floorCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Tầng',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _areaCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Diện tích m²',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _capacityCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Người',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: const InputDecoration(
                        labelText: 'Trạng thái phòng',
                        prefixIcon: Icon(Icons.door_front_door_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Trống', child: Text('Trống (Sẵn sàng đón khách)')),
                        DropdownMenuItem(value: 'Đã đặt', child: Text('Đã đặt (Đang giữ chỗ)')),
                        DropdownMenuItem(value: 'Đang ở', child: Text('Đang ở')),
                        DropdownMenuItem(value: 'Bảo trì', child: Text('Bảo trì')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _status = v;
                            if (v == 'Trống') _isOpenForRent = true;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: _descCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả chi tiết căn hộ',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Tiện nghi nổi bật
                    Text(
                      'Tiện ích phòng',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _presetAmenities.map((item) {
                        final selected = _selectedAmenities.contains(item);
                        return FilterChip(
                          label: Text(item, style: const TextStyle(fontSize: 11.5)),
                          selected: selected,
                          selectedColor:
                              SmartStayColors.primary.withValues(alpha: 0.2),
                          checkmarkColor: SmartStayColors.primary,
                          onSelected: (val) {
                            setState(() {
                              if (val) {
                                _selectedAmenities.add(item);
                              } else {
                                _selectedAmenities.remove(item);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _customAmenityCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Thêm tiện ích khác (VD: Bồn tắm, Lò vi sóng)...',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () {
                            final txt = _customAmenityCtrl.text.trim();
                            if (txt.isEmpty) return;
                            setState(() {
                              if (!_selectedAmenities.contains(txt)) {
                                _selectedAmenities.add(txt);
                              }
                              _customAmenityCtrl.clear();
                            });
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          child: const Text('Thêm'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Thư viện nhiều ảnh & Đổi ảnh bìa
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Thư viện Ảnh phòng (${_imageUrls.length} ảnh • Ảnh đầu là bìa)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        if (_uploadingPhoto)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_imageUrls.isNotEmpty)
                      SizedBox(
                        height: 108,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _imageUrls.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (_, idx) {
                            final url = _imageUrls[idx];
                            final isCover = idx == 0;
                            return Container(
                              width: 132,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isCover ? SmartStayColors.primary : borderColor,
                                  width: isCover ? 2 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.network(
                                    url,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: borderColor,
                                      child: const Icon(Icons.image_outlined),
                                    ),
                                  ),
                                  if (isCover)
                                    Positioned(
                                      top: 5,
                                      left: 5,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: SmartStayColors.primary,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Ảnh bìa',
                                          style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    )
                                  else
                                    Positioned(
                                      bottom: 5,
                                      left: 5,
                                      child: InkWell(
                                        onTap: () {
                                          setState(() {
                                            final item = _imageUrls.removeAt(idx);
                                            _imageUrls.insert(0, item);
                                          });
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.72),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            'Đặt bìa',
                                            style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: InkWell(
                                      onTap: () => setState(() => _imageUrls.removeAt(idx)),
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.7),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _uploadingPhoto ? null : _pickAndUploadMultiplePhotos,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                          icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
                          label: const Text('Chọn nhiều ảnh (Supabase)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _uploadingPhoto ? null : _captureSinglePhotoFromCamera,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
                          label: const Text('Chụp ảnh trực tiếp'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Quay / Upload Video Tour + Khung xem trước có âm thanh ngay trong Dialog
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Video Tour Thực Tế (Có âm thanh)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        if (_uploadingVideo)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _uploadingVideo
                              ? null
                              : () => _pickAndUploadVideo(useCamera: true),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            foregroundColor: SmartStayColors.primary,
                            side: const BorderSide(color: SmartStayColors.primary),
                          ),
                          icon: const Icon(Icons.videocam_rounded, size: 18),
                          label: const Text('Quay Video Tour Camera'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _uploadingVideo
                              ? null
                              : () => _pickAndUploadVideo(useCamera: false),
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                          icon: const Icon(Icons.video_library_rounded, size: 18),
                          label: const Text('Chọn Video (.mp4/.webm)'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    if (_videoTourUrl != null && _videoTourUrl!.trim().isNotEmpty) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: SmartStayColors.success.withValues(alpha: 0.6),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            AspectRatio(
                              aspectRatio: (_previewController != null &&
                                      _previewController!.value.isInitialized)
                                  ? (_previewController!.value.aspectRatio > 0
                                      ? _previewController!.value.aspectRatio
                                      : 16 / 9)
                                  : 16 / 9,
                              child: _previewInitializing
                                  ? const Center(
                                      child: CircularProgressIndicator(color: Colors.white),
                                    )
                                  : (_previewError != null
                                      ? Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Text(
                                              _previewError!,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                                            ),
                                          ),
                                        )
                                      : (_previewController != null &&
                                              _previewController!.value.isInitialized)
                                          ? VideoPlayer(_previewController!)
                                          : const SizedBox.shrink()),
                            ),
                            Container(
                              color: const Color(0xFF0F172A),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              child: Row(
                                children: [
                                  IconButton(
                                    tooltip: _previewController?.value.isPlaying == true ? 'Tạm dừng' : 'Phát thử có tiếng',
                                    icon: Icon(
                                      _previewController?.value.isPlaying == true
                                          ? Icons.pause_circle_filled_rounded
                                          : Icons.play_circle_filled_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                    onPressed: () {
                                      final ctrl = _previewController;
                                      if (ctrl == null || !ctrl.value.isInitialized) return;
                                      if (ctrl.value.isPlaying) {
                                        ctrl.pause();
                                      } else {
                                        ctrl.setVolume(_previewMuted ? 0.0 : 1.0);
                                        ctrl.play();
                                      }
                                      setState(() {});
                                    },
                                  ),
                                  IconButton(
                                    tooltip: _previewMuted ? 'Bật âm thanh' : 'Tắt âm thanh',
                                    icon: Icon(
                                      _previewMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                      color: _previewMuted ? Colors.amber : const Color(0xFF34D399),
                                    ),
                                    onPressed: () {
                                      final ctrl = _previewController;
                                      _previewMuted = !_previewMuted;
                                      ctrl?.setVolume(_previewMuted ? 0.0 : 1.0);
                                      setState(() {});
                                    },
                                  ),
                                  Expanded(
                                    child: Text(
                                      _videoTourUrl!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => showSmartStayVideoPlayerDialog(
                                      context,
                                      title: _roomCodeCtrl.text.isEmpty ? 'Preview' : _roomCodeCtrl.text,
                                      videoUrl: _videoTourUrl!,
                                      headerPrefix: 'Video Tour phòng',
                                    ),
                                    child: const Text('Phóng to', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12)),
                                  ),
                                  IconButton(
                                    tooltip: 'Xóa Video Tour',
                                    icon: const Icon(Icons.delete_outline_rounded, color: SmartStayColors.danger),
                                    onPressed: () async {
                                      await showSmartStayDeleteDialog(
                                        context,
                                        title: 'Xóa Video Tour phòng này?',
                                        message:
                                            'Video Tour sẽ bị gỡ khỏi tin đăng phòng. Bạn cần lưu thay đổi để cập nhật lên hệ thống.',
                                        confirmText: 'Xóa Video',
                                        cancelText: 'Hủy',
                                        onConfirm: () {
                                          _disposePreviewController();
                                          if (mounted) {
                                            setState(() => _videoTourUrl = null);
                                          }
                                          return true;
                                        },
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: borderColor)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: (_saving || _uploadingPhoto || _uploadingVideo)
                        ? null
                        : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SmartStayColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cloud_done_rounded, size: 18),
                    label: Text(
                      _saving ? 'Đang lưu...' : 'Lưu & Đồng Bộ Real-time',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
