import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartstay_theme.dart';

/// ============================================================================
/// SmartStay × Lucian UX/UI Widgets (Flutter Web & Mobile)
/// Bám sát Editorial-Utility Indigo/Slate Design System, hỗ trợ Light/Dark Mode,
/// WCAG 4.5:1, touch target >= 44px và MediaQuery.disableAnimations.
/// Gồm: u008 (Copy-to-Check), u404 (Password Strength), u462 (Slide to Confirm),
///      u453 (Calm AI Thinking Sheen).
/// ============================================================================

/// u008: Nút sao chép chuyển mượt thành dấu tích xanh + "Đã chép" (target >= 44x36).
class SmartStayCopyButton extends StatefulWidget {
  final String copyValue;
  final String? semanticLabel;
  final String? idleLabel;
  final String? copiedLabel;
  final VoidCallback? onCopied;

  const SmartStayCopyButton({
    super.key,
    required this.copyValue,
    this.semanticLabel,
    this.idleLabel,
    this.copiedLabel,
    this.onCopied,
  });

  @override
  State<SmartStayCopyButton> createState() => _SmartStayCopyButtonState();
}

class _SmartStayCopyButtonState extends State<SmartStayCopyButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleCopy() async {
    await Clipboard.setData(ClipboardData(text: widget.copyValue));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copied = true);
    widget.onCopied?.call();
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = SmartStayColors.accentOf(context);
    final success = SmartStayColors.successOf(context);
    final subtle = SmartStayColors.surfaceSubtleOf(context);
    final border = SmartStayColors.borderOf(context);
    final isDark = SmartStayColors.isDark(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dur = reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    final bgColor = _copied
        ? (isDark ? const Color(0xFF065F46) : const Color(0xFF15803D))
        : subtle;
    final fgColor = _copied ? Colors.white : accent;
    final bdColor = _copied ? success : border;

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? 'Sao chép ${widget.copyValue}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _handleCopy,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
            child: AnimatedContainer(
              duration: dur,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: bdColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedSwitcher(
                    duration: dur,
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: anim,
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      key: ValueKey<bool>(_copied),
                      size: 15,
                      color: fgColor,
                    ),
                  ),
                  if (_copied || (widget.idleLabel != null && widget.idleLabel!.isNotEmpty)) ...[
                    const SizedBox(width: 5),
                    Text(
                      _copied ? (widget.copiedLabel ?? 'Đã chép') : widget.idleLabel!,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: fgColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// u404: Thanh đo độ mạnh mật khẩu 4 vạch & danh sách quy tắc kiểm tra trực tiếp.
class SmartStayPasswordStrengthMeter extends StatelessWidget {
  final TextEditingController passwordController;
  final TextEditingController confirmController;
  final int minLength;
  final bool forceDarkSurface;

  const SmartStayPasswordStrengthMeter({
    super.key,
    required this.passwordController,
    required this.confirmController,
    this.minLength = 8,
    this.forceDarkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([passwordController, confirmController]),
      builder: (context, _) {
        final v = passwordController.text;
        final c = confirmController.text;
        final hasLen = v.length >= minLength;
        final hasMix = RegExp(r'[A-Za-z]').hasMatch(v) && RegExp(r'\d').hasMatch(v);
        final hasStrong = v.length >= (minLength + 2) &&
            (RegExp(r'[^A-Za-z0-9\s]').hasMatch(v) ||
                (RegExp(r'[a-z]').hasMatch(v) && RegExp(r'[A-Z]').hasMatch(v)));
        final isMatch = v.isNotEmpty && v == c;

        int level = 0;
        if (v.isNotEmpty) {
          level = 1;
          if (hasLen) level = 2;
          if (hasLen && hasMix) level = 3;
          if (hasLen && hasMix && hasStrong) level = 4;
        }

        final isDark = forceDarkSurface || SmartStayColors.isDark(context);
        final labels = ['Chưa nhập', 'Yếu', 'Trung bình', 'Khá', 'Mạnh'];
        final activeColor = switch (level) {
          1 => isDark ? SmartStayColors.dangerDark : SmartStayColors.danger,
          2 => isDark ? SmartStayColors.warningDark : SmartStayColors.warning,
          3 || 4 => isDark ? SmartStayColors.successDark : SmartStayColors.success,
          _ => isDark ? SmartStayColors.textMutedDark : SmartStayColors.inkMuted,
        };
        final surfaceBg = forceDarkSurface
            ? const Color(0x800F172A)
            : SmartStayColors.surfaceSubtleOf(context);
        final borderCol = forceDarkSurface
            ? const Color(0x3394A3B8)
            : SmartStayColors.borderOf(context);
        final trackBg = forceDarkSurface
            ? const Color(0x3894A3B8)
            : SmartStayColors.dividerOf(context);
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final dur = reduceMotion ? Duration.zero : const Duration(milliseconds: 240);

        return Semantics(
          label: 'Độ mạnh mật khẩu: ${labels[level]}',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: surfaceBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: List.generate(4, (idx) {
                          final on = idx < level;
                          return Expanded(
                            child: Container(
                              height: 5,
                              margin: EdgeInsets.only(right: idx < 3 ? 5 : 0),
                              decoration: BoxDecoration(
                                color: trackBg,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: AnimatedFractionallySizedBox(
                                    duration: dur,
                                    curve: Curves.easeOutCubic,
                                    widthFactor: on ? 1.0 : 0.0,
                                    child: Container(color: activeColor),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 72,
                      child: Text(
                        labels[level],
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: activeColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _RulePill(label: 'Tối thiểu $minLength ký tự', ok: hasLen, forceDark: forceDarkSurface),
                    _RulePill(label: 'Gồm chữ và số', ok: hasMix, forceDark: forceDarkSurface),
                    _RulePill(label: 'Khớp xác nhận', ok: isMatch, forceDark: forceDarkSurface),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RulePill extends StatelessWidget {
  final String label;
  final bool ok;
  final bool forceDark;

  const _RulePill({required this.label, required this.ok, this.forceDark = false});

  @override
  Widget build(BuildContext context) {
    final isDark = forceDark || SmartStayColors.isDark(context);
    final okColor = isDark ? SmartStayColors.successDark : SmartStayColors.success;
    final muted = isDark ? SmartStayColors.textMutedDark : SmartStayColors.inkMuted;
    final ink = isDark ? SmartStayColors.textPrimaryDark : SmartStayColors.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          size: 15,
          color: ok ? okColor : muted,
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: ok ? FontWeight.w600 : FontWeight.w400,
            color: ok ? ink : muted,
          ),
        ),
      ],
    );
  }
}

/// u462: Thanh trượt xác nhận thao tác phần cứng quan trọng (mở khóa cửa IoT từ xa).
/// Hỗ trợ cả kéo tay lẫn kích hoạt bằng phím Enter/Space hoặc bấm xác nhận cho trợ năng.
class SmartStaySlideToConfirm extends StatefulWidget {
  final String label;
  final String confirmedLabel;
  final VoidCallback onConfirmed;

  const SmartStaySlideToConfirm({
    super.key,
    required this.label,
    this.confirmedLabel = 'Đã xác nhận',
    required this.onConfirmed,
  });

  @override
  State<SmartStaySlideToConfirm> createState() => _SmartStaySlideToConfirmState();
}

class _SmartStaySlideToConfirmState extends State<SmartStaySlideToConfirm> {
  double _progress = 0.0;
  bool _dragging = false;
  bool _confirmed = false;

  void _complete() {
    if (_confirmed) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _confirmed = true;
      _dragging = false;
      _progress = 1.0;
    });
    widget.onConfirmed();
  }

  @override
  Widget build(BuildContext context) {
    final accentFill = SmartStayColors.accentFillOf(context);
    final isDark = SmartStayColors.isDark(context);
    final trackColor = _confirmed
        ? (isDark ? const Color(0xFF065F46) : const Color(0xFF15803D))
        : SmartStayColors.surfaceSubtleOf(context);
    final borderColor = _confirmed
        ? SmartStayColors.successOf(context)
        : SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: true,
      label: _confirmed ? widget.confirmedLabel : widget.label,
      hint: 'Trượt sang phải hoặc nhấn Enter để xác nhận',
      onTap: _confirmed ? null : _complete,
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (!_confirmed) _complete();
              return null;
            },
          ),
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            const thumbSize = 46.0;
            const pad = 4.0;
            final trackWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 280.0;
            final maxDrag = (trackWidth - thumbSize - pad * 2).clamp(1.0, double.infinity);

            return AnimatedContainer(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              height: thumbSize + pad * 2,
              width: trackWidth,
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: borderColor),
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (!_confirmed)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: (pad * 2 + thumbSize + _progress * maxDrag).clamp(0.0, trackWidth),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: accentFill.withValues(alpha: isDark ? 0.28 : 0.14),
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                    ),
                  Center(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: _confirmed ? 0 : thumbSize * 0.75,
                        right: _confirmed ? thumbSize * 0.6 : 12,
                      ),
                      child: AnimatedOpacity(
                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
                        opacity: _confirmed ? 1.0 : (1.0 - _progress * 1.4).clamp(0.0, 1.0),
                        child: Text(
                          _confirmed ? widget.confirmedLabel : widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: _confirmed ? Colors.white : ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: (_dragging || reduceMotion)
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    curve: Curves.easeOutBack,
                    left: pad + _progress * maxDrag,
                    top: pad,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: _confirmed
                          ? null
                          : (_) => setState(() => _dragging = true),
                      onHorizontalDragUpdate: _confirmed
                          ? null
                          : (details) {
                              final next = (_progress + details.delta.dx / maxDrag).clamp(0.0, 1.0);
                              setState(() => _progress = next);
                              if (next >= 0.96) _complete();
                            },
                      onHorizontalDragEnd: _confirmed
                          ? null
                          : (_) {
                              if (_progress >= 0.84) {
                                _complete();
                              } else {
                                setState(() {
                                  _dragging = false;
                                  _progress = 0.0;
                                });
                              }
                            },
                      onHorizontalDragCancel: _confirmed
                          ? null
                          : () => setState(() {
                                _dragging = false;
                                _progress = 0.0;
                              }),
                      child: Container(
                        width: thumbSize,
                        height: thumbSize,
                        decoration: BoxDecoration(
                          color: _confirmed ? Colors.white.withValues(alpha: 0.22) : accentFill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _confirmed
                              ? Icons.check_rounded
                              : Icons.keyboard_double_arrow_right_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// u453: Chỉ báo AI đang phân tích dạng chữ ánh sáng quét dịu nhẹ (không orb neon).
class SmartStayThinkingIndicator extends StatefulWidget {
  final String label;

  const SmartStayThinkingIndicator({
    super.key,
    this.label = 'Đang đối chiếu ngữ cảnh & dữ liệu Supabase...',
  });

  @override
  State<SmartStayThinkingIndicator> createState() => _SmartStayThinkingIndicatorState();
}

class _SmartStayThinkingIndicatorState extends State<SmartStayThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = SmartStayColors.accentOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final ink = SmartStayColors.inkOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (reduceMotion) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(widget.label, style: TextStyle(fontSize: 12.5, color: muted)),
          ),
        ],
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final pulse = 0.65 + 0.35 * (1.0 - (2 * t - 1).abs());
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(
              opacity: pulse,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) {
                  final sweep = -0.6 + t * 2.2;
                  return LinearGradient(
                    begin: Alignment(sweep - 0.55, 0),
                    end: Alignment(sweep + 0.55, 0),
                    colors: [muted, ink, muted],
                    stops: const [0.0, 0.5, 1.0],
                  ).createShader(bounds);
                },
                child: Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
