import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../theme/smartstay_theme.dart';

/// Avatar Account Menu Dropdown (hiệu ứng bung lò xo `Curves.easeOutBack` + stagger reveal 35ms/dòng)
/// Dùng chung trên Topbar góc phải cho mọi vai trò (Admin, Quản lý, Kỹ thuật viên, Cư dân).
class AccountAvatarMenu extends StatefulWidget {
  final UserModel? user;
  final String fullName;
  final String subtitle;
  final String fallbackInitials;
  final bool isDarkMode;
  final VoidCallback onOpenProfile;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenAssistant;
  final VoidCallback? onOpenGuide;
  final VoidCallback? onDownloadApp;
  final VoidCallback onLogout;

  const AccountAvatarMenu({
    super.key,
    required this.user,
    required this.fullName,
    required this.subtitle,
    required this.fallbackInitials,
    required this.isDarkMode,
    required this.onOpenProfile,
    required this.onToggleTheme,
    required this.onOpenAssistant,
    this.onOpenGuide,
    this.onDownloadApp,
    required this.onLogout,
  });

  @override
  State<AccountAvatarMenu> createState() => _AccountAvatarMenuState();
}

class _AccountAvatarMenuState extends State<AccountAvatarMenu>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  late final AnimationController _animController;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;
  bool _isOpen = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _scaleAnim = Tween<double>(begin: 0.16, end: 1.0).animate(
      CurvedAnimation(
        parent: _animController,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _fadeAnim = CurvedAnimation(
      parent: _animController,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _open() {
    if (_isOpen) return;
    setState(() => _isOpen = true);
    _overlayController.show();
    _animController.forward(from: 0);
  }

  Future<void> _close() async {
    if (!_isOpen) return;
    setState(() => _isOpen = false);
    await _animController.reverse();
    if (mounted && !_isOpen && _overlayController.isShowing) {
      _overlayController.hide();
    }
  }

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  Future<void> _selectAction(VoidCallback action) async {
    await _close();
    if (mounted) action();
  }

  Widget _staggeredChild(int index, Widget child) {
    // 35ms stagger per row trên tổng thời lượng 420ms (~0.083 interval/item)
    final start = (0.12 + index * 0.083).clamp(0.0, 0.72);
    final end = (start + 0.36).clamp(0.2, 1.0);
    final itemAnim = CurvedAnimation(
      parent: _animController,
      curve: Interval(start, end, curve: Curves.easeOutBack),
      reverseCurve: Curves.easeIn,
    );

    return AnimatedBuilder(
      animation: itemAnim,
      builder: (_, c) {
        final t = itemAnim.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, -6 * (1 - itemAnim.value)),
            child: c,
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildMenuItem({
    required BuildContext context,
    required int index,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isDanger = false,
  }) {
    final color = isDanger
        ? SmartStayColors.dangerOf(context)
        : SmartStayColors.inkOf(context);
    final iconColor = isDanger
        ? SmartStayColors.dangerOf(context)
        : SmartStayColors.secondaryInkOf(context);
    final hoverBg = isDanger
        ? SmartStayColors.dangerSoftOf(context)
        : SmartStayColors.surfaceSubtleOf(context);

    return _staggeredChild(
      index,
      Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: hoverBg,
          splashColor: hoverBg,
          onTap: () => _selectAction(onTap),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: iconColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: color,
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

  Widget _buildOverlay(BuildContext context) {
    final surface = SmartStayColors.surfaceOf(context);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final isDark = SmartStayColors.isDark(context);

    return Stack(
      children: [
        // Bấm ra ngoài để đóng menu mượt mà
        Positioned.fill(
          child: GestureDetector(
            key: const Key('account_menu_backdrop'),
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomRight,
          followerAnchor: Alignment.topRight,
          offset: const Offset(0, 10),
          child: FadeTransition(
            opacity: _fadeAnim,
            child: ScaleTransition(
              scale: _scaleAnim,
              alignment: const Alignment(0.84, -1.0),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  key: const Key('account_avatar_dropdown'),
                  width: 248,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.52 : 0.16,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _staggeredChild(
                        0,
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: muted,
                                  fontFeatures:
                                      SmartStayTypography.tabularFeatures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _buildMenuItem(
                        context: context,
                        index: 1,
                        icon: Icons.person_outline_rounded,
                        label: 'Hồ sơ & Hợp đồng',
                        onTap: widget.onOpenProfile,
                      ),
                      _buildMenuItem(
                        context: context,
                        index: 2,
                        icon: widget.isDarkMode
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        label: 'Cài đặt / Đổi giao diện',
                        onTap: widget.onToggleTheme,
                      ),
                      _buildMenuItem(
                        context: context,
                        index: 3,
                        icon: Icons.chat_bubble_outline_rounded,
                        label: 'Trợ lý SmartStay',
                        onTap: widget.onOpenAssistant,
                      ),
                      if (widget.onOpenGuide != null)
                        _buildMenuItem(
                          context: context,
                          index: 4,
                          icon: Icons.error_outline_rounded,
                          label: 'Hướng dẫn trang này',
                          onTap: widget.onOpenGuide!,
                        ),
                      if (widget.onDownloadApp != null)
                        _buildMenuItem(
                          context: context,
                          index: widget.onOpenGuide != null ? 5 : 4,
                          icon: Icons.download_for_offline_outlined,
                          label: 'Tải ứng dụng (PC & Mobile)',
                          onTap: widget.onDownloadApp!,
                        ),
                      _staggeredChild(
                        4 +
                            (widget.onOpenGuide != null ? 1 : 0) +
                            (widget.onDownloadApp != null ? 1 : 0),
                        Container(
                          height: 1,
                          margin: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 5,
                          ),
                          color: border,
                        ),
                      ),
                      _buildMenuItem(
                        context: context,
                        index: 5 +
                            (widget.onOpenGuide != null ? 1 : 0) +
                            (widget.onDownloadApp != null ? 1 : 0),
                        icon: Icons.logout_rounded,
                        label: 'Đăng xuất',
                        isDanger: true,
                        onTap: widget.onLogout,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAvatarCircle(BuildContext context) {
    final url = widget.user?.avatarUrl?.trim() ?? '';
    final hasImage = url.startsWith('http');
    return CircleAvatar(
      radius: 18,
      backgroundColor: SmartStayColors.accentSoftOf(context),
      backgroundImage: hasImage ? NetworkImage(url) : null,
      child: hasImage
          ? null
          : Text(
              widget.fallbackInitials,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: SmartStayColors.accentOf(context),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topbarBg = SmartStayColors.topbarOf(context);
    final accent = SmartStayColors.accentOf(context);

    return OverlayPortal(
      controller: _overlayController,
      overlayChildBuilder: _buildOverlay,
      child: CompositedTransformTarget(
        link: _layerLink,
        child: Semantics(
          button: true,
          label: 'Mở menu tài khoản ${widget.fullName}',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              key: const Key('account_avatar_trigger'),
              onTap: _toggle,
              child: AnimatedScale(
                scale: _hovered ? 1.06 : 1.0,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  width: 42,
                  height: 42,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _isOpen ? accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Center(
                        child: _buildAvatarCircle(context),
                      ),
                      Positioned(
                        right: -1,
                        bottom: -1,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            shape: BoxShape.circle,
                            border: Border.all(color: topbarBg, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
