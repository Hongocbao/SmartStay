import 'package:flutter/material.dart';

import '../theme/smartstay_theme.dart';

/// 4 phương thức thanh toán chuẩn SmartStay Việt Nam (u443).
enum SmartStayPaymentMethod {
  vietqr(
    code: 'vietqr',
    label: 'Chuyển khoản VietQR (NAPAS 247)',
    shortLabel: 'VietQR',
    badgeText: 'QR',
    badgeColor: Color(0xFF1D4ED8),
    badgeTextColor: Colors.white,
  ),
  momo(
    code: 'momo',
    label: 'Ví điện tử MoMo',
    shortLabel: 'MoMo',
    badgeText: 'MoMo',
    badgeColor: Color(0xFFA50064),
    badgeTextColor: Colors.white,
  ),
  vnpay(
    code: 'vnpay',
    label: 'VNPay / ZaloPay',
    shortLabel: 'VNPay / ZaloPay',
    badgeText: 'VNPay',
    badgeColor: Color(0xFF0068FF),
    badgeTextColor: Colors.white,
  ),
  cash(
    code: 'cash',
    label: 'Tiền mặt tại Ban Quản lý',
    shortLabel: 'Tiền mặt',
    badgeText: '',
    badgeColor: Color(0xFFE2E8F0),
    badgeTextColor: Color(0xFF334155),
  );

  final String code;
  final String label;
  final String shortLabel;
  final String badgeText;
  final Color badgeColor;
  final Color badgeTextColor;

  const SmartStayPaymentMethod({
    required this.code,
    required this.label,
    required this.shortLabel,
    required this.badgeText,
    required this.badgeColor,
    required this.badgeTextColor,
  });
}

/// Component chọn Phương thức thanh toán (tái hiện Lucian u443):
/// vòng viền nổi trượt lò xo theo chiều dọc (`AnimatedPositioned` + `Curves.easeOutBack`),
/// hiệu ứng nhấn nhún `scale(0.97)` và chấm tròn radio nảy vào tâm.
class U443PaymentMethodSelector extends StatelessWidget {
  final SmartStayPaymentMethod selected;
  final ValueChanged<SmartStayPaymentMethod> onChanged;
  final List<SmartStayPaymentMethod> methods;

  const U443PaymentMethodSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.methods = SmartStayPaymentMethod.values,
  });

  static const double _itemHeight = 56.0;
  static const double _itemGap = 8.0;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = methods.indexOf(selected).clamp(0, methods.length - 1);
    final totalHeight =
        methods.length * _itemHeight + (methods.length - 1) * _itemGap;
    final accent = SmartStayColors.accentOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return SizedBox(
      width: double.infinity,
      height: totalHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Lớp 1 (NẰM DƯỚI các hàng): Vầng sáng mềm bên ngoài thẻ đang chọn
          // Tuyệt đối không đặt BoxShadow phía trên Column vì Flutter vẽ BoxShadow đè đặc lên chữ & icon!
          AnimatedPositioned(
            key: const Key('u443_halo_underlay'),
            duration: Duration(milliseconds: reduceMotion ? 1 : 500),
            curve: Curves.easeOutBack,
            left: 0,
            right: 0,
            top: selectedIndex * (_itemHeight + _itemGap),
            height: _itemHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: [
                    BoxShadow(
                      color: accentSoft,
                      blurRadius: 0,
                      spreadRadius: 4,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Lớp 2 (GIỮA): Các hàng phương thức thanh toán (icon, chữ, radio hiển thị rõ 100%)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(methods.length, (index) {
              final method = methods[index];
              final isSelected = method == selected;
              return Padding(
                padding: EdgeInsets.only(
                  bottom: index == methods.length - 1 ? 0 : _itemGap,
                ),
                child: _U443MethodRow(
                  key: Key('u443_method_${method.code}'),
                  method: method,
                  height: _itemHeight,
                  isSelected: isSelected,
                  onTap: () => onChanged(method),
                ),
              );
            }),
          ),

          // Lớp 3 (TRÊN CÙNG, trong suốt hoàn toàn bên trong): CHỈ vẽ đường viền 1.75px trượt lò xo, KHÔNG có boxShadow
          AnimatedPositioned(
            key: const Key('u443_border_ring'),
            duration: Duration(milliseconds: reduceMotion ? 1 : 500),
            curve: Curves.easeOutBack,
            left: 0,
            right: 0,
            top: selectedIndex * (_itemHeight + _itemGap),
            height: _itemHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: accent, width: 1.75),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _U443MethodRow extends StatefulWidget {
  final SmartStayPaymentMethod method;
  final double height;
  final bool isSelected;
  final VoidCallback onTap;

  const _U443MethodRow({
    super.key,
    required this.method,
    required this.height,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_U443MethodRow> createState() => _U443MethodRowState();
}

class _U443MethodRowState extends State<_U443MethodRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = SmartStayColors.surfaceOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final cashBg = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final cashInk = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155);

    return Semantics(
      selected: widget.isSelected,
      inMutuallyExclusiveGroup: true,
      button: true,
      label: widget.method.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        child: AnimatedScale(
          duration: Duration(milliseconds: _pressed ? 90 : 380),
          curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
          scale: _pressed ? 0.97 : 1.0,
          child: Container(
            height: widget.height,
            padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                  spreadRadius: -6,
                ),
              ],
            ),
            child: Row(
              children: [
                // Brand badge (.u443-mk)
                Container(
                  width: 50,
                  height: 32,
                  decoration: BoxDecoration(
                    color: widget.method == SmartStayPaymentMethod.cash
                        ? cashBg
                        : widget.method.badgeColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: widget.method == SmartStayPaymentMethod.cash
                      ? Icon(
                          Icons.payments_outlined,
                          size: 19,
                          color: cashInk,
                        )
                      : Text(
                          widget.method.badgeText,
                          maxLines: 1,
                          style: TextStyle(
                            color: widget.method.badgeTextColor,
                            fontSize:
                                widget.method == SmartStayPaymentMethod.vietqr
                                    ? 12.5
                                    : 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                ),
                const SizedBox(width: 12),

                // Label (.u443-nm)
                Expanded(
                  child: Text(
                    widget.method.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.15,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Bouncy radio dot (.u443-rd)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.isSelected ? accent : Colors.transparent,
                    border: Border.all(
                      color: widget.isSelected ? accent : border,
                      width: 1.75,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutBack,
                    scale: widget.isSelected ? 1.0 : 0.0,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isDark ? const Color(0xFF0F172A) : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
