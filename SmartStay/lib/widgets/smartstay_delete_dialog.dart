import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/smartstay_theme.dart';

/// Hiển thị hộp thoại xác nhận xóa dùng chung toàn hệ thống SmartStay
/// (hiệu ứng mở nắp thùng rác -38°, tài liệu rơi vào và thân thùng nảy nhẹ — u436).
///
/// Trả về `true` nếu người dùng xác nhận và [onConfirm] (nếu có) thành công;
/// trả về `false` nếu người dùng bấm Hủy hoặc bấm ra ngoài.
Future<bool> showSmartStayDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'Xóa',
  String cancelText = 'Hủy',
  FutureOr<bool> Function()? onConfirm,
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: cancelText,
    barrierColor: const Color(0x750F172A),
    transitionDuration: const Duration(milliseconds: 340),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return _SmartStayDeleteDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        onConfirm: onConfirm,
      );
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      final reduceMotion = MediaQuery.disableAnimationsOf(dialogContext);
      if (reduceMotion) {
        return FadeTransition(opacity: animation, child: child);
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
  return result == true;
}

class _SmartStayDeleteDialog extends StatefulWidget {
  final String title;
  final String message;
  final String confirmText;
  final String cancelText;
  final FutureOr<bool> Function()? onConfirm;

  const _SmartStayDeleteDialog({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.cancelText,
    this.onConfirm,
  });

  @override
  State<_SmartStayDeleteDialog> createState() => _SmartStayDeleteDialogState();
}

class _SmartStayDeleteDialogState extends State<_SmartStayDeleteDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _busy = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleConfirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final Future<void> animFuture = reduceMotion
        ? Future<void>.delayed(const Duration(milliseconds: 120))
        : _controller.forward(from: 0);

    if (widget.onConfirm == null) {
      await animFuture;
      if (mounted) Navigator.of(context).pop(true);
      return;
    }

    try {
      final results = await Future.wait<dynamic>([
        Future<bool>.sync(() async => await widget.onConfirm!()),
        animFuture,
      ]);
      final ok = results[0] == true;
      if (!ok) {
        throw Exception('Không thể hoàn tất thao tác. Vui lòng thử lại.');
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      _controller.reset();
      final raw = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        _busy = false;
        _errorText = raw.isNotEmpty
            ? raw
            : 'Có lỗi xảy ra khi thực hiện thao tác. Vui lòng thử lại.';
      });
    }
  }

  void _handleCancel() {
    if (_busy) return;
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = SmartStayColors.surfaceOf(context);
    final border = SmartStayColors.borderOf(context);
    final textPrimary = SmartStayColors.inkOf(context);
    final textSecondary = SmartStayColors.mutedInkOf(context);
    final dangerBg = isDark
        ? const Color(0xFFE11D48)
        : const Color(0xFFD9304A);
    final dangerTileBg = isDark
        ? const Color(0x29FB7185)
        : const Color(0x1FD9304A);
    final dangerInk = isDark
        ? const Color(0xFFFB7185)
        : const Color(0xFFD9304A);

    return PopScope(
      canPop: !_busy,
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Semantics(
            namesRoute: true,
            scopesRoute: true,
            explicitChildNodes: true,
            label: widget.title,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 336, minWidth: 280),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.22),
                      blurRadius: 44,
                      offset: const Offset(0, 22),
                      spreadRadius: -14,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) {
                        final t = _controller.value;
                        final tileDy = _evalTileDy(t);
                        return Transform.translate(
                          offset: Offset(0, tileDy),
                          child: Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: dangerTileBg,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Center(
                              child: SizedBox(
                                width: 38,
                                height: 38,
                                child: CustomPaint(
                                  painter: _U436TrashPainter(
                                    progress: t,
                                    strokeColor: dangerInk,
                                    docFillColor: surface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.message,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: textSecondary,
                      ),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: dangerTileBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: dangerInk.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Text(
                          _errorText!,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: dangerInk,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              onPressed: _busy ? null : _handleCancel,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: textPrimary,
                                side: BorderSide(color: border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(widget.cancelText),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: ElevatedButton(
                              onPressed: _busy ? null : _handleConfirm,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: dangerBg,
                                disabledBackgroundColor:
                                    dangerBg.withValues(alpha: 0.82),
                                foregroundColor: Colors.white,
                                disabledForegroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(widget.confirmText),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _evalTileDy(double t) {
    if (t <= 0.74) return 0.0;
    if (t <= 0.80) return _lerp(0.0, 2.0, (t - 0.74) / 0.06);
    if (t <= 0.90) return _lerp(2.0, -1.0, (t - 0.80) / 0.10);
    return _lerp(-1.0, 0.0, (t - 0.90) / 0.10);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);
}

/// CustomPainter tái hiện chính xác SVG u436 (viewBox 0 0 32 32):
/// nắp thùng rác xoay -38° -> +7° -> 0°, tờ tài liệu rơi vào miệng thùng,
/// và thân thùng rác nảy đàn hồi (scaleX/scaleY).
class _U436TrashPainter extends CustomPainter {
  final double progress;
  final Color strokeColor;
  final Color docFillColor;

  const _U436TrashPainter({
    required this.progress,
    required this.strokeColor,
    required this.docFillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 32.0;
    final sy = size.height / 32.0;

    canvas.save();
    canvas.scale(sx, sy);

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 1. Falling Document (clipped to above trash mouth y <= 10.5)
    final docOpacity = _evalDocOpacity(progress);
    if (docOpacity > 0.01) {
      final docDy = _evalDocDy(progress);
      final docRotDeg = _evalDocRot(progress);
      canvas.save();
      canvas.clipRect(const Rect.fromLTWH(-10, -30, 52, 40.5));
      canvas.translate(16.5, 4.0 + docDy);
      canvas.rotate(docRotDeg * math.pi / 180.0);
      canvas.translate(-16.5, -4.0);

      final docPath = Path()
        ..moveTo(12.5, -1.5)
        ..lineTo(17.5, -1.5)
        ..lineTo(20.5, 1.5)
        ..lineTo(20.5, 9.5)
        ..lineTo(12.5, 9.5)
        ..close();

      final docFill = Paint()
        ..color = docFillColor.withValues(alpha: docOpacity)
        ..style = PaintingStyle.fill;
      final docStroke = Paint()
        ..color = strokeColor.withValues(alpha: docOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(docPath, docFill);
      canvas.drawPath(docPath, docStroke);

      final linePaint = Paint()
        ..color = strokeColor.withValues(alpha: docOpacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(14.5, 3.5), const Offset(18.0, 3.5), linePaint);
      canvas.drawLine(const Offset(14.5, 6.0), const Offset(18.0, 6.0), linePaint);
      canvas.restore();
    }

    // 2. Lid (rotates around pivot (6, 9.5))
    final lidAngleDeg = _evalLidAngle(progress);
    canvas.save();
    canvas.translate(6.0, 9.5);
    canvas.rotate(lidAngleDeg * math.pi / 180.0);
    canvas.translate(-6.0, -9.5);

    canvas.drawLine(const Offset(5.5, 9.5), const Offset(26.5, 9.5), strokePaint);
    final handlePath = Path()
      ..moveTo(12.5, 9.0)
      ..lineTo(12.5, 7.0)
      ..arcToPoint(
        const Offset(14.0, 5.5),
        radius: const Radius.circular(1.5),
      )
      ..lineTo(18.0, 5.5)
      ..arcToPoint(
        const Offset(19.5, 7.0),
        radius: const Radius.circular(1.5),
      )
      ..lineTo(19.5, 9.0);
    canvas.drawPath(handlePath, strokePaint);
    canvas.restore();

    // 3. Body (scales around bottom-center pivot (16, 27))
    final bodyScale = _evalBodyScale(progress);
    canvas.save();
    canvas.translate(16.0, 27.0);
    canvas.scale(bodyScale.$1, bodyScale.$2);
    canvas.translate(-16.0, -27.0);

    final bodyPath = Path()
      ..moveTo(8.0, 10.5)
      ..lineTo(9.3, 25.1)
      ..quadraticBezierTo(9.5, 27.3, 11.7, 27.3)
      ..lineTo(20.3, 27.3)
      ..quadraticBezierTo(22.5, 27.3, 22.7, 25.1)
      ..lineTo(24.0, 10.5);
    canvas.drawPath(bodyPath, strokePaint);
    canvas.drawLine(const Offset(13.5, 15.0), const Offset(13.5, 22.5), strokePaint);
    canvas.drawLine(const Offset(18.5, 15.0), const Offset(18.5, 22.5), strokePaint);
    canvas.restore();

    canvas.restore();
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t.clamp(0.0, 1.0);

  static double _evalLidAngle(double t) {
    if (t <= 0.0) return 0.0;
    if (t <= 0.22) {
      final k = Curves.easeOutBack.transform((t / 0.22).clamp(0.0, 1.0));
      return _lerp(0.0, -38.0, k);
    }
    if (t <= 0.58) return -38.0;
    if (t <= 0.74) {
      final k = Curves.easeInOut.transform(((t - 0.58) / 0.16).clamp(0.0, 1.0));
      return _lerp(-38.0, 7.0, k);
    }
    if (t <= 0.86) {
      final k = Curves.easeOut.transform(((t - 0.74) / 0.12).clamp(0.0, 1.0));
      return _lerp(7.0, 0.0, k);
    }
    return 0.0;
  }

  static double _evalDocOpacity(double t) {
    if (t <= 0.14) return 0.0;
    if (t <= 0.26) return ((t - 0.14) / 0.12).clamp(0.0, 1.0);
    return 1.0;
  }

  static double _evalDocDy(double t) {
    if (t <= 0.14) return -14.0;
    if (t <= 0.26) return _lerp(-14.0, -12.0, (t - 0.14) / 0.12);
    if (t <= 0.52) {
      final k = Curves.easeIn.transform(((t - 0.26) / 0.26).clamp(0.0, 1.0));
      return _lerp(-12.0, 9.0, k);
    }
    if (t <= 0.60) return _lerp(9.0, 14.0, (t - 0.52) / 0.08);
    return 14.0;
  }

  static double _evalDocRot(double t) {
    if (t <= 0.14) return -8.0;
    if (t <= 0.26) return _lerp(-8.0, -4.0, (t - 0.14) / 0.12);
    if (t <= 0.52) return _lerp(-4.0, 0.0, (t - 0.26) / 0.26);
    return 0.0;
  }

  static (double, double) _evalBodyScale(double t) {
    if (t <= 0.72) return (1.0, 1.0);
    if (t <= 0.80) {
      final k = (t - 0.72) / 0.08;
      return (_lerp(1.0, 1.07, k), _lerp(1.0, 0.90, k));
    }
    if (t <= 0.90) {
      final k = (t - 0.80) / 0.10;
      return (_lerp(1.07, 0.97, k), _lerp(0.90, 1.04, k));
    }
    final k = (t - 0.90) / 0.10;
    return (_lerp(0.97, 1.0, k), _lerp(1.04, 1.0, k));
  }

  @override
  bool shouldRepaint(covariant _U436TrashPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.strokeColor != strokeColor ||
        oldDelegate.docFillColor != docFillColor;
  }
}
