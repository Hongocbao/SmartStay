import 'package:flutter/material.dart';
import '../ai_chat/ai_chat_screen.dart';
import '../resident_services/resident_services_screen.dart';
import '../../theme/smartstay_theme.dart';

class BreakthroughFeaturesModal {
  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _BreakthroughBottomSheet(),
    );
  }
}

class _BreakthroughBottomSheet extends StatelessWidget {
  const _BreakthroughBottomSheet();

  void _openTab(BuildContext context, int index) {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResidentServicesScreen(initialTab: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SmartStayColors.surfaceOf(context),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: SmartStayColors.infoSoftOf(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.rocket_launch_rounded, color: SmartStayColors.accentOf(context)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '5 Tính Năng Đột Phá Công Nghệ 2026',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: SmartStayColors.inkOf(context),
                        ),
                      ),
                      Text(
                        'Chạm vào từng tính năng để mở và trải nghiệm trực tiếp trên App',
                        style: TextStyle(fontSize: 12, color: SmartStayColors.mutedInkOf(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _buildItem(
              context,
              icon: Icons.pie_chart_rounded,
              color: const Color(0xFF2563EB),
              tag: 'FINTECH & SPLIT VIETQR',
              title: 'Chia Tiền Phòng & Đa Mã VietQR Riêng',
              desc: 'Tự động bóc tách hóa đơn P.305 cho 3 bạn ở ghép, sinh 3 mã QR Napas 247 riêng kèm thanh tiến độ thu nhóm.',
              onTap: () => _openTab(context, 0),
            ),
            _buildItem(
              context,
              icon: Icons.camera_alt_rounded,
              color: const Color(0xFFEF4444),
              tag: 'AI COMPUTER VISION',
              title: 'AI Camera Quét Công Tơ Điện Nước (OCR)',
              desc: 'Nhận diện trực tiếp bằng Gemini Vision API trên Backend (tự xoay 90°/180°/270°, tách số đen/số đỏ & kiểm tra độ tin cậy ≥ 75%).',
              onTap: () => _openTab(context, 1),
            ),
            _buildItem(
              context,
              icon: Icons.smart_toy_rounded,
              color: const Color(0xFF8B5CF6),
              tag: 'GEMINI RAG 24/7',
              title: 'Trợ Lý Ảo AI Concierge Đa Nhiệm',
              desc: 'Giải đáp biểu giá điện nước bậc thang, tra cứu công nợ VietQR và hỗ trợ quy định lưu trú 24/7.',
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AiChatScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String tag,
    required String title,
    required String desc,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: SmartStayColors.surfaceSubtleOf(context),
            border: Border.all(color: SmartStayColors.borderOf(context)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: SmartStayColors.inkOf(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      desc,
                      style: TextStyle(fontSize: 11, color: SmartStayColors.mutedInkOf(context), height: 1.3),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: SmartStayColors.mutedInkOf(context)),
            ],
          ),
        ),
      ),
    );
  }
}
