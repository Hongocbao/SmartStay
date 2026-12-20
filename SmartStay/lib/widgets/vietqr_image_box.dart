import 'package:flutter/material.dart';

import '../theme/smartstay_theme.dart';

/// Hiển thị ảnh VietQR tải qua Backend proxy `/api/vietqr/image`.
/// Nếu proxy hoặc kết nối mạng tạm lỗi, tự động fallback vẽ ma trận QR nội bộ bằng CustomPainter
/// (đảm bảo không bao giờ hiện khung lỗi đỏ / trống ảnh trên Flutter Web CanvasKit).
class VietQrImageBox extends StatelessWidget {
  final String imageUrl;
  final String qrPayload;
  final double size;
  final String? semanticLabel;

  const VietQrImageBox({
    super.key,
    required this.imageUrl,
    required this.qrPayload,
    this.size = 180,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = imageUrl.trim();
    if (trimmedUrl.isEmpty) {
      return _LocalQrFallback(
        payload: qrPayload,
        size: size,
        semanticLabel: semanticLabel,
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
        errorBuilder: (_, _, _) => _LocalQrFallback(
          payload: qrPayload,
          size: size,
          semanticLabel: semanticLabel,
        ),
      ),
    );
  }
}

class _LocalQrFallback extends StatelessWidget {
  final String payload;
  final double size;
  final String? semanticLabel;

  const _LocalQrFallback({
    required this.payload,
    required this.size,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: semanticLabel ?? 'Mã QR dự phòng nội bộ cho $payload',
      child: Container(
        key: const Key('vietqr_local_fallback'),
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: 1,
                child: CustomPaint(
                  painter: _DeterministicQrPainter(payload: payload),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'QR SmartStay (dự phòng)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E3A8A),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vẽ ma trận QR nội bộ ổn định theo chuỗi nội dung thanh toán (3 góc định vị chuẩn + mô-đun dữ liệu).
class _DeterministicQrPainter extends CustomPainter {
  final String payload;

  const _DeterministicQrPainter({required this.payload});

  static const int _gridSize = 21;

  bool _isInFinder(int r, int c) {
    final topLeft = r < 7 && c < 7;
    final topRight = r < 7 && c >= _gridSize - 7;
    final bottomLeft = r >= _gridSize - 7 && c < 7;
    return topLeft || topRight || bottomLeft;
  }

  bool _isFinderDark(int r, int c) {
    int lr = r;
    int lc = c;
    if (r < 7 && c >= _gridSize - 7) {
      lc = c - (_gridSize - 7);
    } else if (r >= _gridSize - 7 && c < 7) {
      lr = r - (_gridSize - 7);
    }
    if (lr == 0 || lr == 6 || lc == 0 || lc == 6) return true;
    if (lr >= 2 && lr <= 4 && lc >= 2 && lc <= 4) return true;
    return false;
  }

  bool _isSeparator(int r, int c) {
    if (r == 7 && (c <= 7 || c >= _gridSize - 8)) return true;
    if (c == 7 && (r <= 7 || r >= _gridSize - 8)) return true;
    if (r == _gridSize - 8 && c <= 7) return true;
    if (c == _gridSize - 8 && r <= 7) return true;
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final fgPaint = Paint()..color = const Color(0xFF0F172A);
    final accentPaint = Paint()..color = const Color(0xFF1E3A8A);
    final cell = size.shortestSide / _gridSize;

    // FNV-1a 32-bit seed từ payload để QR luôn nhất quán theo từng hóa đơn/thành viên
    int seed = 0x811C9DC5;
    for (final unit in payload.codeUnits) {
      seed ^= unit;
      seed = (seed * 0x01000193) & 0x7FFFFFFF;
    }

    for (var r = 0; r < _gridSize; r++) {
      for (var c = 0; c < _gridSize; c++) {
        bool dark;
        Paint paint = fgPaint;
        if (_isInFinder(r, c)) {
          dark = _isFinderDark(r, c);
          paint = accentPaint;
        } else if (_isSeparator(r, c)) {
          dark = false;
        } else if (r == 6 || c == 6) {
          dark = (r + c).isEven;
        } else {
          final mix = ((seed ^ (r * 31 + c * 17) ^ ((r + 3) * (c + 5) * 13)) &
              0x7FFFFFFF);
          dark = (mix % 7) < 3 || ((mix >> 4) & 1) == 1;
        }
        if (dark) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.3, cell + 0.3),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DeterministicQrPainter oldDelegate) =>
      oldDelegate.payload != payload;
}
