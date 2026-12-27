import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/api_transport.dart';

/// Full-screen animated grid + traveling light beams + cursor-tracking glow
/// background (adapted from Lucian u226) using SmartStay's 3-tone palette:
/// Indigo (#818CF8), Teal (#2DD4BF), Violet (#A78BFA).
class SmartStayGridBackground extends StatefulWidget {
  final Widget child;

  const SmartStayGridBackground({super.key, required this.child});

  @override
  State<SmartStayGridBackground> createState() =>
      _SmartStayGridBackgroundState();
}

class _SmartStayGridBackgroundState extends State<SmartStayGridBackground>
    with SingleTickerProviderStateMixin {
  static const double _cellSize = 34.0;
  static const List<Color> _beamColors = [
    Color(0xFF818CF8), // Indigo
    Color(0xFF2DD4BF), // Teal
    Color(0xFFA78BFA), // Violet
  ];

  late final AnimationController _ticker;
  final ValueNotifier<Offset?> _pointerPos = ValueNotifier<Offset?>(null);
  final math.Random _rng = math.Random(226);
  final List<_GridBeam> _beams = [];
  Size _lastSize = Size.zero;
  double _lastElapsedSec = 0.0;
  double _spawnAcc = 0.0;

  bool get _isIosWeb {
    if (!kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.iOS) return true;
    return getPwaInstallState()['platform'] == 'ios';
  }

  @override
  void initState() {
    super.initState();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..addListener(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isWidgetTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    // Trên iOS Web/PWA, giữ nền lưới tĩnh sắc nét thay vì chạy vòng lặp 60fps CanvasKit
    // để tránh nghẽn GPU/WebGL và giữ cảm ứng mượt tức thì.
    if (disableAnimations || isWidgetTest || _isIosWeb) {
      if (_ticker.isAnimating) _ticker.stop();
    } else if (!_ticker.isAnimating) {
      _ticker.repeat();
    }
  }

  @override
  void dispose() {
    _ticker.removeListener(_onTick);
    _ticker.dispose();
    _pointerPos.dispose();
    super.dispose();
  }

  void _ensureInitialBeams(Size size) {
    if (size.isEmpty) return;
    if (_beams.isEmpty) {
      for (var i = 0; i < 4; i++) {
        final b = _createBeam(size);
        final span = b.vertical ? size.height : size.width;
        b.pos = span * (0.18 + i * 0.20);
        _beams.add(b);
      }
    }
  }

  _GridBeam _createBeam(Size size) {
    final vertical = _rng.nextBool();
    final maxLines =
        (((vertical ? size.width : size.height) / _cellSize).floor() - 1)
            .clamp(1, 200);
    final line = (1 + _rng.nextInt(maxLines)) * _cellSize;
    final dir = _rng.nextBool() ? 1.0 : -1.0;
    final start = dir > 0
        ? -64.0
        : (vertical ? size.height : size.width) + 64.0;
    return _GridBeam(
      vertical: vertical,
      line: line,
      pos: start,
      dir: dir,
      speed: 75.0 + _rng.nextDouble() * 65.0,
      length: 48.0 + _rng.nextDouble() * 44.0,
      color: _beamColors[_rng.nextInt(_beamColors.length)],
    );
  }

  void _onTick() {
    if (_lastSize.isEmpty) return;
    final nowSec = (_ticker.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    final dt = (nowSec - _lastElapsedSec).clamp(0.0, 0.05);
    _lastElapsedSec = nowSec;
    if (dt <= 0) return;

    _spawnAcc += dt;
    if (_spawnAcc > 0.65 && _beams.length < 7) {
      _spawnAcc = 0;
      _beams.add(_createBeam(_lastSize));
    }

    for (final b in _beams) {
      b.pos += b.dir * b.speed * dt;
    }
    _beams.removeWhere((b) {
      final limit = (b.vertical ? _lastSize.height : _lastSize.width) + 80;
      return b.dir > 0 ? b.pos > limit : b.pos < -80;
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (size != _lastSize && size.width > 0 && size.height > 0) {
          _lastSize = size;
          _ensureInitialBeams(size);
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // Base #07080F canvas + animated grid + beams + cursor glow
            IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_ticker, _pointerPos]),
                  builder: (context, _) {
                    return CustomPaint(
                      painter: _U226GridPainter(
                        beams: _beams,
                        pointer: _pointerPos.value,
                        cellSize: _cellSize,
                      ),
                    );
                  },
                ),
              ),
            ),
            widget.child,
          ],
        );
      },
    );

    if (_isIosWeb) {
      return content;
    }

    return MouseRegion(
      onHover: (e) => _pointerPos.value = e.localPosition,
      onExit: (_) => _pointerPos.value = null,
      child: content,
    );
  }
}

class _GridBeam {
  final bool vertical;
  final double line;
  double pos;
  final double dir;
  final double speed;
  final double length;
  final Color color;

  _GridBeam({
    required this.vertical,
    required this.line,
    required this.pos,
    required this.dir,
    required this.speed,
    required this.length,
    required this.color,
  });
}

class _U226GridPainter extends CustomPainter {
  final List<_GridBeam> beams;
  final Offset? pointer;
  final double cellSize;

  const _U226GridPainter({
    required this.beams,
    required this.pointer,
    required this.cellSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Solid deep base #07080F
    canvas.drawRect(rect, Paint()..color = const Color(0xFF07080F));

    // 2. Soft central ambient indigo glow (.u226-glow)
    final center = Offset(size.width * 0.5, size.height * 0.44);
    final ambientRadius = math.max(size.width, size.height) * 0.42;
    final ambientPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF6366F1).withValues(alpha: 0.22),
          const Color(0xFF2DD4BF).withValues(alpha: 0.05),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: ambientRadius));
    canvas.drawRect(rect, ambientPaint);

    // 3. Base 34px grid with soft radial vignette opacity
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..strokeWidth = 1.0;

    for (double x = 0; x <= size.width; x += cellSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += cellSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Vignette mask so edges fade smoothly into #07080F
    final vignetteRadius = math.max(size.width, size.height) * 0.72;
    final vignettePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.1),
        radius: 0.9,
        colors: [
          Colors.transparent,
          const Color(0xFF07080F).withValues(alpha: 0.88),
        ],
        stops: const [0.35, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: vignetteRadius));
    canvas.drawRect(rect, vignettePaint);

    // 4. Cursor-tracking illuminated grid (.u226-gl) on Web/Desktop
    if (pointer != null) {
      final p = pointer!;
      const glowRadius = 115.0;
      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: p, radius: glowRadius)),
      );
      final cursorGridPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF818CF8).withValues(alpha: 0.50),
            const Color(0xFF818CF8).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: p, radius: glowRadius))
        ..strokeWidth = 1.2;

      final minX = ((p.dx - glowRadius) / cellSize).floor() * cellSize;
      final maxX = p.dx + glowRadius;
      final minY = ((p.dy - glowRadius) / cellSize).floor() * cellSize;
      final maxY = p.dy + glowRadius;

      for (double x = minX; x <= maxX; x += cellSize) {
        canvas.drawLine(Offset(x, minY), Offset(x, maxY), cursorGridPaint);
      }
      for (double y = minY; y <= maxY; y += cellSize) {
        canvas.drawLine(Offset(minX, y), Offset(maxX, y), cursorGridPaint);
      }
      canvas.restore();
    }

    // 5. Traveling light beams with gradient tails + soft glowing head
    for (final b in beams) {
      final Offset p0 = b.vertical
          ? Offset(b.line, b.pos - b.dir * b.length)
          : Offset(b.pos - b.dir * b.length, b.line);
      final Offset p1 = b.vertical
          ? Offset(b.line, b.pos)
          : Offset(b.pos, b.line);

      final beamPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            b.color.withValues(alpha: 0.0),
            b.color.withValues(alpha: 0.72),
          ],
        ).createShader(Rect.fromPoints(p0, p1))
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(p0, p1, beamPaint);

      // Soft halo + crisp head dot
      canvas.drawCircle(
        p1,
        5.5,
        Paint()..color = b.color.withValues(alpha: 0.22),
      );
      canvas.drawCircle(
        p1,
        1.8,
        Paint()..color = b.color.withValues(alpha: 0.92),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _U226GridPainter oldDelegate) => true;
}
