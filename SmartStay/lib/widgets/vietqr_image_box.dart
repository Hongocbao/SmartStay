import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../theme/smartstay_theme.dart';
import '../utils/vietqr_emvco.dart';

/// Hiển thị mã VietQR chuẩn EMVCo / NAPAS 247 sắc nét trên cả Web (CanvasKit) lẫn Mobile.
/// Ưu tiên vẽ trực tiếp bằng `qr_flutter` khi có chuỗi EMVCo hợp lệ (0 lỗi CORS, 0 lỗi SVG,
/// quét trực tiếp được trên mọi app ngân hàng VN); fallback sang ảnh PNG proxy `/api/vietqr/image?format=png`
/// hoặc vẽ `QrImageView` từ chuỗi `qrPayload` để KHÔNG BAO GIỜ hiển thị ảnh vỡ.
class VietQrImageBox extends StatelessWidget {
  final String imageUrl;
  final String qrPayload;
  final String? emvPayload;
  final double size;
  final String? semanticLabel;

  const VietQrImageBox({
    super.key,
    required this.imageUrl,
    required this.qrPayload,
    this.emvPayload,
    this.size = 180,
    this.semanticLabel,
  });

  String? get _resolvedEmvPayload {
    final explicit = (emvPayload ?? '').trim();
    if (VietQrEmvCo.isValidEmvCoPayload(explicit)) return explicit;
    final fromQrPayload = qrPayload.trim();
    if (VietQrEmvCo.isValidEmvCoPayload(fromQrPayload)) return fromQrPayload;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final validEmv = _resolvedEmvPayload;
    if (validEmv != null) {
      return _VectorQrBox(
        key: const Key('vietqr_emvco_qr'),
        data: validEmv,
        size: size,
        semanticLabel: semanticLabel ?? 'Mã VietQR chuẩn NAPAS 247',
      );
    }

    final trimmedUrl = imageUrl.trim();
    if (trimmedUrl.isEmpty) {
      return _VectorQrBox(
        key: const Key('vietqr_local_fallback'),
        data: qrPayload.trim().isNotEmpty ? qrPayload.trim() : 'SMARTSTAY-VIETQR',
        size: size,
        semanticLabel: semanticLabel ?? 'Mã QR thanh toán SmartStay',
      );
    }

    return Semantics(
      image: true,
      label: semanticLabel ?? 'Mã VietQR thanh toán $qrPayload',
      child: Image.network(
        trimmedUrl,
        width: size,
        height: size,
        fit: BoxFit.contain,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return SizedBox(
            width: size,
            height: size,
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: SmartStayColors.accentOf(context),
              ),
            ),
          );
        },
        errorBuilder: (_, _, _) => _VectorQrBox(
          key: const Key('vietqr_local_fallback'),
          data: qrPayload.trim().isNotEmpty ? qrPayload.trim() : 'SMARTSTAY-VIETQR',
          size: size,
          semanticLabel: semanticLabel ?? 'Mã QR thanh toán SmartStay',
        ),
      ),
    );
  }
}

class _VectorQrBox extends StatelessWidget {
  final String data;
  final double size;
  final String semanticLabel;

  const _VectorQrBox({
    super.key,
    required this.data,
    required this.size,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final bracketColor = SmartStayColors.accentOf(context);
    return Semantics(
      image: true,
      label: semanticLabel,
      child: CustomPaint(
        foregroundPainter: _EditorialCornerBracketPainter(color: bracketColor),
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: QrImageView(
            data: data,
            version: QrVersions.auto,
            errorCorrectionLevel: QrErrorCorrectLevel.M,
            backgroundColor: Colors.white,
            padding: const EdgeInsets.all(4),
            eyeStyle: const QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: Color(0xFF1E3A8A),
            ),
            dataModuleStyle: const QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
      ),
    );
  }
}

/// u478 (Editorial adaptation): 4 góc định vị gọn nhẹ quanh mã VietQR,
/// giữ nền trắng chuẩn dễ quét cho mọi app ngân hàng, không laser chớp nháy.
class _EditorialCornerBracketPainter extends CustomPainter {
  final Color color;

  const _EditorialCornerBracketPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    const arm = 14.0;
    const inset = 1.0;
    const r = 8.0;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(inset, arm)
        ..lineTo(inset, r)
        ..quadraticBezierTo(inset, inset, r, inset)
        ..lineTo(arm, inset),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(size.width - arm, inset)
        ..lineTo(size.width - r, inset)
        ..quadraticBezierTo(size.width - inset, inset, size.width - inset, r)
        ..lineTo(size.width - inset, arm),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(inset, size.height - arm)
        ..lineTo(inset, size.height - r)
        ..quadraticBezierTo(inset, size.height - inset, r, size.height - inset)
        ..lineTo(arm, size.height - inset),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(size.width - arm, size.height - inset)
        ..lineTo(size.width - r, size.height - inset)
        ..quadraticBezierTo(size.width - inset, size.height - inset, size.width - inset, size.height - r)
        ..lineTo(size.width - inset, size.height - arm),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _EditorialCornerBracketPainter oldDelegate) =>
      oldDelegate.color != color;
}
