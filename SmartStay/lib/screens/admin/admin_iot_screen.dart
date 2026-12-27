import 'package:flutter/material.dart';
import '../../utils/provider_scope.dart';
import '../../providers/admin_provider.dart';
import '../../utils/formatters.dart';
import '../../theme/smartstay_theme.dart';
import '../../widgets/smartstay_lucian_widgets.dart';

class AdminIotScreen extends StatelessWidget {
  const AdminIotScreen({super.key});

  void _showSlideUnlockSheet(BuildContext context, AdminProvider admin, String roomCode, int battery) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final surface = SmartStayColors.surfaceOf(dialogCtx);
        final border = SmartStayColors.borderOf(dialogCtx);
        final ink = SmartStayColors.inkOf(dialogCtx);
        final muted = SmartStayColors.mutedInkOf(dialogCtx);
        return Dialog(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: SmartStayColors.accentSoftOf(dialogCtx),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.lock_open_rounded, color: SmartStayColors.accentOf(dialogCtx), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Mở khóa cửa $roomCode',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
                            ),
                            Text(
                              'Pin khóa $battery% · Ghi nhật ký thao tác quản trị',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                        icon: Icon(Icons.close_rounded, color: muted, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Kéo thanh trượt sang phải để tránh mở khóa nhầm. Lệnh sẽ được gửi tức thời qua IoT Gateway.',
                    style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
                  ),
                  const SizedBox(height: 18),
                  SmartStaySlideToConfirm(
                    label: 'Trượt để mở khóa $roomCode',
                    confirmedLabel: 'Đã gửi lệnh mở khóa $roomCode',
                    onConfirmed: () {
                      admin.remoteUnlockRoom(roomCode);
                      Future<void>.delayed(const Duration(milliseconds: 800), () {
                        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Đã gửi lệnh mở khóa từ xa cho phòng $roomCode.')),
                          );
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      child: Text('Hủy', style: TextStyle(color: muted)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final rooms = admin.rooms;
    final accessLogs = admin.accessLogs;

    final lowBatteryLocks = rooms.where((r) => r.smartLockBattery < 80).toList();

    return Scaffold(
      backgroundColor: SmartStayColors.canvasOf(context),
      appBar: AppBar(
        title: Text(
          'Khóa Thông Minh IoT & Kiểm Soát Cửa',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: SmartStayColors.inkOf(context)),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status overview card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: SmartStayColors.infoSoftOf(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.router_rounded, color: SmartStayColors.accentOf(context), size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cổng Kết Nối IoT Gateway',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Mạng Zigbee 3.0 / WiFi 2.4GHz • 20 Khóa Online',
                          style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: SmartStayColors.successSoftOf(context),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle)),
                        const SizedBox(width: 4),
                        Text('ONLINE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: SmartStayColors.successOf(context))),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (lowBatteryLocks.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: SmartStayColors.warningSoftOf(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: SmartStayColors.warningOf(context).withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.battery_alert_rounded, color: SmartStayColors.warningOf(context), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Cảnh báo: Có ${lowBatteryLocks.length} khóa pin dưới 80% (${lowBatteryLocks.map((l) => l.roomCode).join(', ')}). Cần sạc hoặc thay pin dự phòng.',
                        style: TextStyle(fontSize: 11, color: SmartStayColors.warningOf(context)),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            // Danh sách các phòng và nút mở khóa từ xa
            Text(
              'Danh Sách Khóa Thông Minh Theo Phòng',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
            ),
            const SizedBox(height: 10),

            SizedBox(
              height: 146,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: rooms.length,
                separatorBuilder: (context, index) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final room = rooms[index];
                  return Container(
                    width: 152,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: SmartStayColors.surfaceOf(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: SmartStayColors.borderOf(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              room.roomCode,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: SmartStayColors.inkOf(context),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            Row(
                              children: [
                                Icon(
                                  room.smartLockBattery > 80 ? Icons.battery_full_rounded : Icons.battery_3_bar_rounded,
                                  size: 14,
                                  color: room.smartLockBattery > 80
                                      ? SmartStayColors.successOf(context)
                                      : SmartStayColors.warningOf(context),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '${room.smartLockBattery}%',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: SmartStayColors.mutedInkOf(context),
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Text(
                          room.status,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: room.status == 'Đang ở'
                                ? SmartStayColors.infoOf(context)
                                : SmartStayColors.mutedInkOf(context),
                          ),
                        ),
                        SizedBox(
                          width: double.infinity,
                          height: 40,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: SmartStayColors.accentFillOf(context),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                            ),
                            onPressed: () => _showSlideUnlockSheet(
                              context,
                              admin,
                              room.roomCode,
                              room.smartLockBattery,
                            ),
                            icon: const Icon(Icons.lock_open_rounded, size: 14),
                            label: const Text('Mở khóa', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 24),

            // Access Log
            Text(
              'Nhật Ký Quẹt Thẻ / Vân Tay Mới Nhất',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
            ),
            const SizedBox(height: 10),

            Container(
              decoration: BoxDecoration(
                color: SmartStayColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: SmartStayColors.borderOf(context)),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: accessLogs.length,
                separatorBuilder: (context, index) => Divider(height: 1, color: SmartStayColors.dividerOf(context)),
                itemBuilder: (context, index) {
                  final log = accessLogs[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: log.isSuccess
                            ? SmartStayColors.successSoftOf(context)
                            : SmartStayColors.dangerSoftOf(context),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        log.isSuccess ? Icons.lock_open_rounded : Icons.lock_rounded,
                        size: 18,
                        color: log.isSuccess
                            ? SmartStayColors.successOf(context)
                            : SmartStayColors.dangerOf(context),
                      ),
                    ),
                    title: Text(
                      '${log.roomCode} • ${log.personName}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: SmartStayColors.inkOf(context)),
                    ),
                    subtitle: Text(
                      'Phương thức: ${log.method} • ${log.isSuccess ? "Mở khóa thành công" : "Truy cập bị từ chối"}',
                      style: TextStyle(
                        fontSize: 11,
                        color: log.isSuccess
                            ? SmartStayColors.mutedInkOf(context)
                            : SmartStayColors.dangerOf(context),
                      ),
                    ),
                    trailing: Text(
                      Formatters.formatTime(log.timestamp),
                      style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context)),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
