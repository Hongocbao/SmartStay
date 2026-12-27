import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/api_transport.dart';
import '../theme/smartstay_theme.dart';

/// Hằng số URL phát hành đa nền tảng chính thức của SmartStay.
class SmartStayAppReleaseLinks {
  SmartStayAppReleaseLinks._();

  static const String webClientUrl = 'https://smartstay-client-rp4w.onrender.com';
  static const String githubReleasesUrl =
      'https://github.com/Hongocbao/SmartStay/releases/latest';
  static const String androidApkUrl =
      'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-Android.apk';
  static const String windowsZipUrl =
      'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-Windows.zip';
  static const String iosUnsignedIpaUrl =
      'https://github.com/Hongocbao/SmartStay/releases/latest/download/SmartStay-iOS-Unsigned.ipa';
}

/// Mở hộp thoại "Tải ứng dụng SmartStay" hỗ trợ Máy tính (Windows/macOS), Android (APK + PWA) và iOS (miễn phí).
Future<void> showSmartStayAppDownloadDialog(
  BuildContext context, {
  int? initialTabIndex,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => SmartStayAppDownloadDialog(initialTabIndex: initialTabIndex),
  );
}

class SmartStayAppDownloadDialog extends StatefulWidget {
  final int? initialTabIndex;

  const SmartStayAppDownloadDialog({super.key, this.initialTabIndex});

  @override
  State<SmartStayAppDownloadDialog> createState() =>
      _SmartStayAppDownloadDialogState();
}

class _SmartStayAppDownloadDialogState extends State<SmartStayAppDownloadDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late Map<String, dynamic> _pwaState;
  bool _installing = false;
  bool _showIosSideloadNote = false;
  String? _statusMessage;
  bool _statusIsSuccess = false;

  @override
  void initState() {
    super.initState();
    _pwaState = getPwaInstallState();
    final initialTab = widget.initialTabIndex ?? _detectInitialTab(_pwaState);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: initialTab.clamp(0, 2),
    );
  }

  static int _detectInitialTab(Map<String, dynamic> state) {
    final p = (state['platform'] ?? '').toString().toLowerCase();
    if (p == 'android') return 1;
    if (p == 'ios') return 2;
    return 0; // Máy tính (Windows / macOS / Linux)
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  bool get _canPrompt => _pwaState['canPrompt'] == true;
  bool get _isStandalone => _pwaState['isStandalone'] == true;
  String get _detectedPlatform => (_pwaState['platform'] ?? 'other').toString();

  Future<void> _handlePwaInstall() async {
    if (_installing) return;
    setState(() {
      _installing = true;
      _statusMessage = null;
    });
    final outcome = await triggerPwaInstall();
    if (!mounted) return;
    setState(() {
      _installing = false;
      _pwaState = getPwaInstallState();
      if (outcome == 'accepted') {
        _statusIsSuccess = true;
        _statusMessage =
            'Đã cài đặt SmartStay thành công! Biểu tượng ứng dụng sẽ xuất hiện ngoài màn hình chính.';
      } else if (outcome == 'dismissed') {
        _statusIsSuccess = false;
        _statusMessage =
            'Bạn đã hủy hộp thoại cài đặt. Bạn có thể bấm lại bất cứ lúc nào.';
      } else {
        _statusIsSuccess = false;
        _statusMessage =
            'Trình duyệt hiện tại chưa bật hộp thoại 1-chạm. Hãy nhấn biểu tượng Cài đặt (⊕) ở góc phải thanh địa chỉ Chrome/Edge để cài ngay.';
      }
    });
  }

  Future<void> _copyLink(String url, String label) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() {
      _statusIsSuccess = true;
      _statusMessage = 'Đã sao chép đường dẫn $label.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = SmartStayColors.surfaceOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);

    return Dialog(
      key: const Key('smartstay_app_download_dialog'),
      backgroundColor: surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.download_for_offline_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tải ứng dụng SmartStay',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Hỗ trợ Máy tính (Windows/macOS), Android & iOS miễn phí',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('app_download_close_btn'),
                    tooltip: 'Đóng',
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
            ),

            // Platform Tabs
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: subtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(9),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                labelColor: Colors.white,
                unselectedLabelColor: ink,
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
                tabs: const [
                  Tab(
                    key: Key('download_tab_desktop'),
                    height: 38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.laptop_mac_rounded, size: 15),
                        SizedBox(width: 4),
                        Flexible(
                          child: Text('Máy tính', overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                  Tab(
                    key: Key('download_tab_android'),
                    height: 38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.android_rounded, size: 15),
                        SizedBox(width: 4),
                        Flexible(
                          child: Text('Android', overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                  Tab(
                    key: Key('download_tab_ios'),
                    height: 38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.phone_iphone_rounded, size: 15),
                        SizedBox(width: 4),
                        Flexible(
                          child: Text('iOS', overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (_statusMessage != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: _statusIsSuccess
                      ? SmartStayColors.successSoftOf(context)
                      : accentSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _statusIsSuccess
                        ? SmartStayColors.successOf(context).withValues(alpha: 0.4)
                        : accent.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _statusIsSuccess
                          ? Icons.check_circle_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 18,
                      color: _statusIsSuccess
                          ? SmartStayColors.successOf(context)
                          : accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 8),

            // Tab Contents
            Flexible(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildDesktopTab(context),
                  _buildAndroidTab(context),
                  _buildIosTab(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopTab(BuildContext context) {
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final accent = SmartStayColors.accentOf(context);
    final isDesktop =
        _detectedPlatform == 'windows' ||
        _detectedPlatform == 'macos' ||
        _detectedPlatform == 'linux';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: subtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.install_desktop_rounded, color: accent, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cài đặt ứng dụng Desktop (Windows & macOS)',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Tạo biểu tượng SmartStay trên màn hình Desktop / Start Menu / Dock, mở thành cửa sổ độc lập không thanh địa chỉ và tự động cập nhật phiên bản mới nhất.',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
                ),
                const SizedBox(height: 14),
                if (_isStandalone && isDesktop)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: SmartStayColors.successSoftOf(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 18,
                          color: SmartStayColors.successOf(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bạn đang sử dụng phiên bản ứng dụng SmartStay đã cài đặt!',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: SmartStayColors.successOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    height: 46,
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('desktop_install_pwa_btn'),
                      onPressed: _installing ? null : _handlePwaInstall,
                      icon: _installing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 19),
                      label: Text(
                        _canPrompt
                            ? 'Cài đặt SmartStay lên máy tính ngay'
                            : 'Cài đặt ứng dụng (Chrome / Edge)',
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Mẹo nhanh: Trên Chrome hoặc Edge, bạn cũng có thể bấm biểu tượng Cài đặt (⊕) ở góc phải thanh địa chỉ trang web.',
                  style: TextStyle(fontSize: 11.5, height: 1.4, color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('desktop_releases_btn'),
            onPressed: () =>
                openExternalUrl(SmartStayAppReleaseLinks.githubReleasesUrl),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
            icon: const Icon(Icons.folder_zip_outlined, size: 18),
            label: const Text('Xem gói cài đặt Windows (.zip) trên GitHub Releases'),
          ),
        ],
      ),
    );
  }

  Widget _buildAndroidTab(BuildContext context) {
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final accent = SmartStayColors.accentOf(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: subtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.android_rounded, color: SmartStayColors.successOf(context), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Ứng dụng Android chính thức (.APK)',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Tải trực tiếp tệp cài đặt SmartStay-Android.apk (đã kết nối sẵn máy chủ Render & Supabase) hoặc quét mã QR bằng điện thoại Android.',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        QrImageView(
                          key: const Key('android_apk_qr'),
                          data: SmartStayAppReleaseLinks.androidApkUrl,
                          version: QrVersions.auto,
                          size: 136,
                          backgroundColor: Colors.white,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Quét để tải SmartStay.apk',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('android_download_apk_btn'),
                    onPressed: () =>
                        openExternalUrl(SmartStayAppReleaseLinks.androidApkUrl),
                    icon: const Icon(Icons.file_download_outlined, size: 20),
                    label: const Text('Tải file SmartStay-Android.apk'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('android_install_pwa_btn'),
                    onPressed: _installing ? null : _handlePwaInstall,
                    icon: Icon(Icons.install_mobile_rounded, size: 18, color: accent),
                    label: const Text('Hoặc cài nhanh Web App (không cần tải APK)'),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Lưu ý cài APK: Sau khi tải xong, mở tệp .apk và chọn "Cho phép cài đặt từ nguồn này" nếu Android yêu cầu xác nhận bảo mật.',
                  style: TextStyle(fontSize: 11.5, height: 1.4, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIosTab(BuildContext context) {
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final accent = SmartStayColors.accentOf(context);

    Widget stepRow(String num, String title, String desc) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
            ),
            child: Text(
              num,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: TextStyle(fontSize: 12, height: 1.4, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: subtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.phone_iphone_rounded, color: accent, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cài lên iPhone / iPad — Miễn phí 100%',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Cài trực tiếp từ Safari thành ứng dụng toàn màn hình, không cần tài khoản Apple Developer (\$99/năm) và không bao giờ hết hạn chứng chỉ.',
                  style: TextStyle(fontSize: 12, height: 1.4, color: muted),
                ),
                const SizedBox(height: 12),
                stepRow(
                  '1',
                  'Mở SmartStay bằng trình duyệt Safari',
                  'Quét mã QR bên dưới bằng camera iPhone hoặc bấm Sao chép link rồi dán vào Safari.',
                ),
                stepRow(
                  '2',
                  'Chạm nút Chia sẻ (biểu tượng mũi tên lên ↑)',
                  'Nằm ở thanh công cụ phía dưới cùng trên Safari iPhone (hoặc góc trên phải trên iPad).',
                ),
                stepRow(
                  '3',
                  'Chọn "Thêm vào Màn hình chính" → bấm "Thêm"',
                  'Biểu tượng SmartStay sẽ hiện ngoài màn hình chính và mở toàn màn hình như app App Store.',
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: QrImageView(
                        key: const Key('ios_safari_qr'),
                        data: SmartStayAppReleaseLinks.webClientUrl,
                        version: QrVersions.auto,
                        size: 92,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Quét bằng camera iPhone để mở trên Safari',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: const Key('ios_copy_link_btn'),
                            onPressed: () => _copyLink(
                              SmartStayAppReleaseLinks.webClientUrl,
                              'SmartStay cho Safari',
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(42),
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text('Sao chép link Safari'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const Key('ios_sideload_toggle'),
            borderRadius: BorderRadius.circular(12),
            onTap: () =>
                setState(() => _showIosSideloadNote = !_showIosSideloadNote),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: subtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.build_circle_outlined, size: 18, color: muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tùy chọn nâng cao: Cài file .IPA miễn phí (AltStore / Sideloadly)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                      Icon(
                        _showIosSideloadNote
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 20,
                        color: muted,
                      ),
                    ],
                  ),
                  if (_showIosSideloadNote) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Nếu cần bản native .IPA miễn phí (không tốn \$99/năm), tải gói SmartStay-iOS-Unsigned.ipa từ GitHub Releases rồi ký bằng Apple ID cá nhân qua AltStore hoặc Sideloadly trên máy tính (lưu ý chứng chỉ miễn phí của Apple cần gia hạn lại mỗi 7 ngày).',
                      style: TextStyle(fontSize: 11.5, height: 1.4, color: muted),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => openExternalUrl(
                        SmartStayAppReleaseLinks.githubReleasesUrl,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(40),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Mở trang GitHub Releases'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
