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
    return Semantics(
      image: true,
      label: semanticLabel,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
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
    );
  }
}
