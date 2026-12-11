import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/smartstay_theme.dart';

String _formatVndShort(double amount) {
  if (amount.abs() >= 1000000) {
    final tr = amount / 1000000.0;
    final txt = tr.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
    return '$txt tr';
  }
  if (amount.abs() >= 1000) {
    return '${(amount / 1000).round()}k';
  }
  return '${amount.round()} đ';
}

String _formatVndFull(double amount) {
  final rounded = amount.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < rounded.length; i++) {
    final posFromRight = rounded.length - i;
    buf.write(rounded[i]);
    if (posFromRight > 1 && posFromRight % 3 == 1) {
      buf.write('.');
    }
  }
  return '${buf.toString()} đ';
}

/// Dữ liệu 1 tab trong biểu đồ xu hướng u098.
class U098TrendMetric {
  final String tabLabel;
  final String title;
  final List<double> values;
  final List<String> xLabels;
  final String unitSuffix;
  final int decimals;
  final String subtitle;

  const U098TrendMetric({
    required this.tabLabel,
    required this.title,
    required this.values,
    required this.xLabels,
    required this.unitSuffix,
    this.decimals = 1,
    required this.subtitle,
  });

  double get latest => values.isEmpty ? 0.0 : values.last;

  double get deltaPercent {
    if (values.length < 2) return 0.0;
    final prev = values[values.length - 2];
    final cur = values.last;
    if (prev == 0) return cur > 0 ? 100.0 : 0.0;
    return ((cur - prev) / prev.abs()) * 100.0;
  }

  String formatValue(double v) {
    final numPart = decimals == 0
        ? v.round().toString()
        : v.toStringAsFixed(decimals);
    return '$numPart$unitSuffix';
  }
}

/// Biểu đồ đường + Số lăn 3 tab (tái hiện Lucian u098) nối dữ liệu thật, không random.
class U098TrendSparklineCard extends StatefulWidget {
  final List<U098TrendMetric> metrics;
  final Widget? trailingHeader;

  const U098TrendSparklineCard({
    super.key,
    required this.metrics,
    this.trailingHeader,
  });

  @override
  State<U098TrendSparklineCard> createState() => _U098TrendSparklineCardState();
}

class _U098TrendSparklineCardState extends State<U098TrendSparklineCard> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final safeIdx = _selectedTab.clamp(0, widget.metrics.length - 1);
    final metric = widget.metrics[safeIdx];
    final surface = SmartStayColors.surfaceOf(context);
    final surfaceSubtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    const mint = Color(0xFF10B981);
    final danger = SmartStayColors.dangerOf(context);
    final delta = metric.deltaPercent;
    final isDown = delta < 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: mint,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  metric.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SmartStayColors.secondaryInkOf(context),
                  ),
                ),
              ),
              if (widget.trailingHeader != null) ...[
                const SizedBox(width: 8),
                widget.trailingHeader!,
              ],
            ],
          ),
          const SizedBox(height: 10),

          // Animated rolling primary number
          TweenAnimationBuilder<double>(
            key: ValueKey('u098_num_$safeIdx'),
            tween: Tween<double>(begin: 0, end: metric.latest),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (context, val, _) {
              return Text(
                metric.formatValue(val),
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.0,
                  color: ink,
                  fontFeatures: SmartStayTypography.tabularFeatures,
                ),
              );
            },
          ),
          const SizedBox(height: 4),

          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isDown ? danger : mint).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isDown
                          ? Icons.arrow_drop_down_rounded
                          : Icons.arrow_drop_up_rounded,
                      size: 16,
                      color: isDown ? danger : mint,
                    ),
                    Text(
                      '${delta.abs().toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: isDown ? danger : mint,
                        fontFeatures: SmartStayTypography.tabularFeatures,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                metric.subtitle,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Sparkline area chart
          SizedBox(
            width: double.infinity,
            height: 126,
            child: TweenAnimationBuilder<double>(
              key: ValueKey('u098_spark_${safeIdx}_${metric.values.length}'),
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) {
                return CustomPaint(
                  painter: _U098SparkPainter(
                    values: metric.values,
                    progress: progress,
                    accent: accent,
                    surface: surface,
                  ),
                );
              },
            ),
          ),
          if (metric.xLabels.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: metric.xLabels
                  .map(
                    (lb) => Text(
                      lb,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: muted,
                        fontFeatures: SmartStayTypography.tabularFeatures,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),

          // 3 Metric switcher tabs
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 330;
              final tabWidgets = List.generate(widget.metrics.length, (i) {
                final m = widget.metrics[i];
                final active = i == safeIdx;
                final dp = m.deltaPercent;
                final tabChild = InkWell(
                  key: Key('u098_tab_$i'),
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => setState(() => _selectedTab = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: active ? surface : surfaceSubtle,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: active ? accent : border,
                        width: active ? 1.8 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.tabLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          m.formatValue(m.latest),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: ink,
                            fontFeatures: SmartStayTypography.tabularFeatures,
                          ),
                        ),
                        Text(
                          '${dp >= 0 ? '+' : '−'}${dp.abs().toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: dp < 0 ? danger : mint,
                            fontFeatures: SmartStayTypography.tabularFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
                return narrow
                    ? Padding(
                        padding: EdgeInsets.only(
                          bottom: i == widget.metrics.length - 1 ? 0 : 6,
                        ),
                        child: tabChild,
                      )
                    : Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: i == widget.metrics.length - 1 ? 0 : 6,
                          ),
                          child: tabChild,
                        ),
                      );
              });

              return narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: tabWidgets,
                    )
                  : Row(children: tabWidgets);
            },
          ),
        ],
      ),
    );
  }
}

class _U098SparkPainter extends CustomPainter {
  final List<double> values;
  final double progress;
  final Color accent;
  final Color surface;

  const _U098SparkPainter({
    required this.values,
    required this.progress,
    required this.accent,
    required this.surface,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final ptsData = values.length >= 2
        ? values
        : [0.0, values.isNotEmpty ? values.first : 0.0];
    final minVal = ptsData.reduce(math.min);
    final maxVal = ptsData.reduce(math.max);
    final pad = (maxVal - minVal) * 0.28;
    final lo = math.max(0.0, minVal - (pad > 0 ? pad : 1.0));
    final hi = maxVal + (pad > 0 ? pad : 1.0);
    final span = math.max(0.0001, hi - lo);
    final step = (size.width - 16) / math.max(1, ptsData.length - 1);

    final pts = List<Offset>.generate(ptsData.length, (i) {
      final x = 8 + i * step;
      final norm = (ptsData[i] - lo) / span;
      final y = 10 + (1 - norm) * (size.height - 20);
      return Offset(x, y);
    });

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * progress.clamp(0.0, 1.0), size.height),
    );

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      linePath.lineTo(pts[i].dx, pts[i].dy);
    }

    final areaPath = Path.from(linePath)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: 0.25),
          accent.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(areaPath, areaPaint);

    final strokePaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);
    canvas.restore();

    if (progress > 0.92) {
      final last = pts.last;
      canvas.drawCircle(last, 5.5, Paint()..color = accent);
      canvas.drawCircle(
        last,
        5.5,
        Paint()
          ..color = surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _U098SparkPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.values != values ||
      oldDelegate.accent != accent;
}

/// Dữ liệu 1 lát của biểu đồ Donut u097.
class U097DonutSlice {
  final String label;
  final double amount;
  final Color color;

  const U097DonutSlice({
    required this.label,
    required this.amount,
    required this.color,
  });
}

/// Biểu đồ tròn Donut tương tác (tái hiện Lucian u097):
/// chạm tách lát, bấm legend ẩn/hiện khoản mục và số tổng VNĐ lăn mượt.
class U097RevenueDonutCard extends StatefulWidget {
  final String subtitle;
  final String title;
  final List<U097DonutSlice> slices;

  const U097RevenueDonutCard({
    super.key,
    this.subtitle = 'Cơ cấu hóa đơn & doanh thu',
    this.title = 'Phân bổ nguồn thu thực tế',
    required this.slices,
  });

  @override
  State<U097RevenueDonutCard> createState() => _U097RevenueDonutCardState();
}

class _U097RevenueDonutCardState extends State<U097RevenueDonutCard> {
  late List<bool> _enabled;
  int _activeIndex = -1;

  @override
  void initState() {
    super.initState();
    _enabled = List<bool>.filled(widget.slices.length, true);
  }

  @override
  void didUpdateWidget(covariant U097RevenueDonutCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slices.length != widget.slices.length) {
      _enabled = List<bool>.filled(widget.slices.length, true);
      _activeIndex = -1;
    }
  }

  double get _activeTotal {
    double s = 0;
    for (var i = 0; i < widget.slices.length; i++) {
      if (_enabled[i]) s += math.max(0, widget.slices[i].amount);
    }
    return s;
  }

  void _toggleSlice(int index) {
    final activeCount = _enabled.where((e) => e).length;
    if (_enabled[index] && activeCount <= 1) return;
    setState(() {
      _enabled[index] = !_enabled[index];
      if (!_enabled[index] && _activeIndex == index) {
        _activeIndex = -1;
      } else if (_enabled[index]) {
        _activeIndex = index;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = SmartStayColors.surfaceOf(context);
    final surfaceSubtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final total = _activeTotal;
    final hasActive = _activeIndex >= 0 &&
        _activeIndex < widget.slices.length &&
        _enabled[_activeIndex];
    final centerTitle = hasActive
        ? widget.slices[_activeIndex].label
        : (_enabled.every((e) => e)
              ? 'Tổng cơ cấu'
              : '${_enabled.where((e) => e).length} khoản đã chọn');
    final centerAmount = hasActive ? widget.slices[_activeIndex].amount : total;
    final centerNote = hasActive && total > 0
        ? '${((widget.slices[_activeIndex].amount / total) * 100).round()}% tổng thu'
        : _formatVndFull(total);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.subtitle,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: ink,
            ),
          ),
          const SizedBox(height: 12),

          Center(
            child: SizedBox(
              width: 196,
              height: 196,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, progress, _) {
                      return CustomPaint(
                        size: const Size(196, 196),
                        painter: _U097DonutPainter(
                          slices: widget.slices,
                          enabled: _enabled,
                          activeIndex: hasActive ? _activeIndex : -1,
                          trackColor: surfaceSubtle,
                          progress: progress,
                        ),
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          centerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: centerAmount),
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeOutCubic,
                          builder: (context, val, _) {
                            return Text(
                              _formatVndShort(val),
                              key: const Key('u097_center_total'),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: ink,
                                fontFeatures:
                                    SmartStayTypography.tabularFeatures,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 2),
                        Text(
                          centerNote,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: muted,
                            fontFeatures: SmartStayTypography.tabularFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth < 300 ? 1 : 2;
              final itemW = cols == 1
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 6) / 2;
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: List.generate(widget.slices.length, (i) {
                  final s = widget.slices[i];
                  final isOn = _enabled[i];
                  final isFocused = _activeIndex == i;
                  return SizedBox(
                    width: itemW,
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _activeIndex = i),
                      onExit: (_) => setState(() => _activeIndex = -1),
                      child: InkWell(
                        key: Key('u097_legend_$i'),
                        borderRadius: BorderRadius.circular(11),
                        onTap: () => _toggleSlice(i),
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: isOn ? 1.0 : 0.45,
                          child: Container(
                            height: 38,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            decoration: BoxDecoration(
                              color: isFocused
                                  ? s.color.withValues(alpha: 0.12)
                                  : surfaceSubtle,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isFocused
                                    ? s.color.withValues(alpha: 0.5)
                                    : border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: isOn ? s.color : Colors.transparent,
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(
                                      color: s.color,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    s.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: ink,
                                      decoration: isOn
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatVndShort(s.amount),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: muted,
                                    fontFeatures:
                                        SmartStayTypography.tabularFeatures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _U097DonutPainter extends CustomPainter {
  final List<U097DonutSlice> slices;
  final List<bool> enabled;
  final int activeIndex;
  final Color trackColor;
  final double progress;

  const _U097DonutPainter({
    required this.slices,
    required this.enabled,
    required this.activeIndex,
    required this.trackColor,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 72.0;
    const baseStroke = 22.0;
    const gapRad = 0.04;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = baseStroke,
    );

    double total = 0;
    for (var i = 0; i < slices.length; i++) {
      if (enabled[i]) total += math.max(0, slices[i].amount);
    }
    if (total <= 0) return;

    double startAngle = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      if (!enabled[i] || slices[i].amount <= 0) continue;
      final frac = slices[i].amount / total;
      final sweep = math.max(0.0, frac * math.pi * 2 * progress - gapRad);
      final isHot = activeIndex == i;
      final hasFocus = activeIndex >= 0;
      final mid = startAngle + sweep / 2;
      final popOffset = isHot
          ? Offset(math.cos(mid) * 6.0, math.sin(mid) * 6.0)
          : Offset.zero;

      final paint = Paint()
        ..color = slices[i].color.withValues(
          alpha: hasFocus && !isHot ? 0.36 : 1.0,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHot ? 28.0 : baseStroke
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        Rect.fromCircle(center: center + popOffset, radius: radius),
        startAngle,
        sweep,
        false,
        paint,
      );
      startAngle += frac * math.pi * 2;
    }
  }

  @override
  bool shouldRepaint(covariant _U097DonutPainter oldDelegate) => true;
}
