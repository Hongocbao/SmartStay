import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/local_storage_service.dart';
import '../theme/smartstay_theme.dart';

const String _kRecentEmojisStorageKey = 'smartstay_recent_emojis_v1';
const List<String> _kDefaultRecentEmojis = [
  '👍',
  '😂',
  '❤️',
  '🎉',
  '🙏',
  '🔥',
  '😍',
];

class _EmojiEntry {
  final String emoji;
  final int category;
  final String keywords;
  final String normalizedKeywords;

  const _EmojiEntry({
    required this.emoji,
    required this.category,
    required this.keywords,
    required this.normalizedKeywords,
  });
}

class _EmojiCategoryMeta {
  final String label;
  final IconData icon;
  const _EmojiCategoryMeta(this.label, this.icon);
}

const List<_EmojiCategoryMeta> _kCategories = [
  _EmojiCategoryMeta('Cảm xúc', Icons.sentiment_satisfied_alt_rounded),
  _EmojiCategoryMeta('Cử chỉ', Icons.front_hand_outlined),
  _EmojiCategoryMeta('Trái tim', Icons.favorite_border_rounded),
  _EmojiCategoryMeta('Ẩm thực', Icons.local_cafe_outlined),
  _EmojiCategoryMeta('Hoạt động', Icons.public_rounded),
];

String _normalizeVi(String input) {
  var s = input.toLowerCase().trim();
  const pairs = <String, String>{
    'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
    'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
    'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
    'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
    'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
    'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
    'đ': 'd',
  };
  final buf = StringBuffer();
  for (final ch in s.split('')) {
    buf.write(pairs[ch] ?? ch);
  }
  return buf.toString();
}

final List<_EmojiEntry> _kAllEmojis = _buildAllEmojis();

List<_EmojiEntry> _buildAllEmojis() {
  const rows = <String>[
    '😀 😃 😄 😁 😆 😅 😂 🤣 😊 😇 🙂 😉 😍 🥰 😘 😋 😎 🤩 🥳 🤔 😮 😢 😭 😴',
    '👍 👎 👏 🙌 🙏 👋 🤝 ✌️ 🤞 🤟 👌 🤙 👊 ✊ 💪 🤲 👀 🙋 🙆 🙅 🤷 🤦 💁 🙇',
    '❤️ 🧡 💛 💚 💙 💜 🖤 🤍 💖 💕 💞 💔 💯 ✨ 🔥 ⭐ 🌟 💫 ✅ ❗ ❓ 💤 🎵 💬',
    '🍎 🍓 🍑 🍉 🍋 🥑 🍕 🍔 🍟 🌮 🍣 🍜 🍙 🍗 🥟 🍰 🍩 🍪 🍫 🍦 ☕ 🧋 🍺 🥂',
    '🎉 🎊 🎁 🎂 🎈 🏆 🥇 ⚽ 🏀 ⚾ 🎾 🎮 🎧 🎨 📷 🎬 📚 💻 ✈️ 🚗 🏖️ ⛺ 🌙 ☀️',
  ];
  const kw = <String>[
    'grin smile cuoi vui|smile big cuoi tuoi|happy smile hanh phuc|beam cuoi rang ro|laugh haha|sweat phew hoi hop|joy tears laugh cuoi ra nuoc mat haha|rofl laugh cuoi lan lon|blush smile ngai ngung|angel halo thien than|slight smile mim cuoi|wink nhay mat|heart eyes love me man yeu|love hearts yeu thuong|kiss hon|yum tasty ngon|cool sunglasses ngau|star struck tuyet voi|party celebrate chuc mung|thinking hmm suy nghi|wow surprised ngac nhien|sad tear buon|sob cry khoc|sleepy sleep buon ngu',
    'thumbs up like thich tot ok|thumbs down dislike khong thich|clap applause vo tay|raise hands hooray hoan ho|pray thanks please cam on nan ni|wave hello chao tam biet|handshake bat tay hop tac|victory peace chien thang|fingers crossed luck may man|love you yeu|ok fine duoc roi|call me goi dien|fist bump cu dam|fist cheer co len|muscle strong manh me|open hands mo long|eyes look nhin xem|raise hand gio tay|ok gesture yes dong y|no gesture khong|shrug khong biet|facepalm bo tay|info desk tu van|bow sorry xin loi',
    'red heart love tim do yeu|orange heart tim cam|yellow heart tim vang|green heart tim xanh la|blue heart tim xanh duong|purple heart tim tim|black heart tim den|white heart tim trang|sparkling heart tim lap lanh|two hearts hai trai tim|revolving hearts tim xoay|broken heart tan vo|hundred perfect 100 diem tuyet doi|sparkles shine lap lanh|fire lit chay qua dinh|star ngoi sao|glowing star sao sang|dizzy star chong mat|check done xong ok|exclamation important quan trong|question hoi cham|zzz sleep ngu|music note song nhac|speech bubble chat nhan tin',
    'apple tao|strawberry dau tay|peach dao|watermelon dua hau|lemon chanh|avocado bo|pizza banh pizza|burger banh mi kep|fries khoai tay chien|taco|sushi|ramen noodles mi pho bun|rice ball com nam|chicken ga ran|dumpling banh bao ha cao|cake banh kem|donut banh vong|cookie banh quy|chocolate socola|ice cream kem|coffee ca phe|bubble tea boba tra sua|beer bia nhau|cheers toast cung ly chuc mung',
    'party popper celebrate chuc mung tiec|confetti phao giay|gift present qua tang|birthday cake sinh nhat|balloon bong bay|trophy win cup chien thang|gold medal first huy chuong vang|soccer bong da|basketball bong ro|baseball bong chay|tennis quan vot|game choi game|music headphones tai nghe nhac|art paint ve tranh|photo camera chup anh|movie film xem phim|books study sach hoc|laptop work lam viec|plane travel may bay du lich|car xe hoi|beach vacation bien nghi mat|camping cam trai|moon night mat trang dem|sun sunny mat troi nang',
  ];

  final out = <_EmojiEntry>[];
  for (var c = 0; c < rows.length; c++) {
    final emojis = rows[c].split(' ');
    final kws = kw[c].split('|');
    for (var i = 0; i < emojis.length; i++) {
      final k = i < kws.length ? kws[i] : '';
      final combined = '$k ${_kCategories[c].label}';
      out.add(
        _EmojiEntry(
          emoji: emojis[i],
          category: c,
          keywords: combined,
          normalizedKeywords: _normalizeVi(combined),
        ),
      );
    }
  }
  return out;
}

/// Quản lý danh sách Emoji dùng gần đây (lưu bền vững trong LocalStorageService).
class SmartStayRecentEmojis {
  static List<String> _cache = List<String>.from(_kDefaultRecentEmojis);
  static bool _loaded = false;

  static Future<List<String>> load() async {
    if (_loaded) return List<String>.from(_cache);
    try {
      final raw = LocalStorageService.getString(_kRecentEmojisStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .take(7)
              .toList();
          if (parsed.isNotEmpty) {
            _cache = parsed;
          }
        }
      }
    } catch (_) {
      // fallback to default list
    }
    _loaded = true;
    return List<String>.from(_cache);
  }

  static Future<List<String>> record(String emoji) async {
    final trimmed = emoji.trim();
    if (trimmed.isEmpty) return List<String>.from(_cache);
    _cache = [
      trimmed,
      ..._cache.where((e) => e != trimmed),
    ].take(7).toList();
    _loaded = true;
    try {
      LocalStorageService.setString(
        _kRecentEmojisStorageKey,
        jsonEncode(_cache),
      );
    } catch (_) {}
    return List<String>.from(_cache);
  }
}

/// Hiệu ứng emoji bay vòng cung (u477-fly) bằng OverlayEntry + AnimationController
/// từ vị trí ô emoji được chọn tới vị trí pill cảm xúc trên bong bóng tin nhắn.
void launchU477ArcFlight(
  BuildContext context, {
  required String emoji,
  required Offset fromGlobalCenter,
  required Offset toGlobalCenter,
  VoidCallback? onLand,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  if (reduceMotion) {
    onLand?.call();
    return;
  }
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) {
    onLand?.call();
    return;
  }

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _U477ArcFlightOverlay(
      emoji: emoji,
      from: fromGlobalCenter,
      to: toGlobalCenter,
      onDone: () {
        if (entry.mounted) entry.remove();
        onLand?.call();
      },
    ),
  );
  overlay.insert(entry);
}

class _U477ArcFlightOverlay extends StatefulWidget {
  final String emoji;
  final Offset from;
  final Offset to;
  final VoidCallback onDone;

  const _U477ArcFlightOverlay({
    required this.emoji,
    required this.from,
    required this.to,
    required this.onDone,
  });

  @override
  State<_U477ArcFlightOverlay> createState() => _U477ArcFlightOverlayState();
}

class _U477ArcFlightOverlayState extends State<_U477ArcFlightOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onDone();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dx = widget.to.dx - widget.from.dx;
    final dy = widget.to.dy - widget.from.dy;
    // Control point creates a crisp upward arc matching u477 (dy * 0.45 - 46)
    final ctrlX = widget.from.dx + dx * 0.38;
    final ctrlY = widget.from.dy + dy * 0.45 - 52;

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = const Cubic(0.4, 0.1, 0.3, 1.0).transform(_ctrl.value);
          final inv = 1.0 - t;
          final x = inv * inv * widget.from.dx +
              2 * inv * t * ctrlX +
              t * t * widget.to.dx;
          final y = inv * inv * widget.from.dy +
              2 * inv * t * ctrlY +
              t * t * widget.to.dy;

          final scale = t < 0.45
              ? 1.35 + (1.7 - 1.35) * (t / 0.45)
              : 1.7 - (1.7 - 0.95) * ((t - 0.45) / 0.55);
          final angleRad = t < 0.45
              ? (-12 * math.pi / 180) * (t / 0.45)
              : (-12 * math.pi / 180) * (1.0 - (t - 0.45) / 0.55);

          return Stack(
            children: [
              Positioned(
                left: x - 14,
                top: y - 14,
                child: Transform.rotate(
                  angle: angleRad,
                  child: Transform.scale(
                    scale: scale,
                    child: Material(
                      color: Colors.transparent,
                      child: Text(
                        widget.emoji,
                        style: const TextStyle(
                          fontSize: 22,
                          height: 1,
                          shadows: [
                            Shadow(
                              color: Color(0x40000000),
                              blurRadius: 6,
                              offset: Offset(0, 4),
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
        },
      ),
    );
  }
}

/// Emoji Picker tái hiện giao diện & chuyển động của Lucian u477:
/// ô tìm kiếm (hỗ trợ tiếng Việt), hàng Dùng gần đây, 5 tab danh mục có thanh trượt indicator,
/// và lưới 8 cột có hiệu ứng nảy khi hover / chọn.
class U477EmojiPicker extends StatefulWidget {
  final void Function(String emoji, Offset globalCenter) onEmojiSelected;
  final double width;

  const U477EmojiPicker({
    super.key,
    required this.onEmojiSelected,
    this.width = 296,
  });

  @override
  State<U477EmojiPicker> createState() => _U477EmojiPickerState();
}

class _U477EmojiPickerState extends State<U477EmojiPicker> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<String> _recent = List<String>.from(_kDefaultRecentEmojis);
  int _activeTab = 0;
  String _query = '';
  int _tabAnimEpoch = 0;

  @override
  void initState() {
    super.initState();
    SmartStayRecentEmojis.load().then((list) {
      if (mounted) setState(() => _recent = list);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_EmojiEntry> get _visibleEmojis {
    if (_query.isEmpty) {
      return _kAllEmojis.where((e) => e.category == _activeTab).toList();
    }
    final norm = _normalizeVi(_query);
    return _kAllEmojis
        .where(
          (e) =>
              e.normalizedKeywords.contains(norm) ||
              e.emoji.contains(_query.trim()),
        )
        .take(24)
        .toList();
  }

  Future<void> _handlePick(String emoji, Offset globalCenter) async {
    widget.onEmojiSelected(emoji, globalCenter);
    final updated = await SmartStayRecentEmojis.record(emoji);
    if (mounted) {
      setState(() => _recent = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = SmartStayColors.surfaceOf(context);
    final surface2 = isDark
        ? const Color(0xFF0F172A)
        : const Color(0xFFF1F5F9);
    final border = SmartStayColors.borderOf(context);
    final ink = SmartStayColors.inkOf(context);
    final muted = SmartStayColors.mutedInkOf(context);
    final accent = SmartStayColors.accentOf(context);
    final accentSoft = SmartStayColors.accentSoftOf(context);

    final emojis = _visibleEmojis;
    final isSearching = _query.isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: widget.width,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.16),
              blurRadius: 34,
              offset: const Offset(0, 16),
              spreadRadius: -10,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Search input
            SizedBox(
              height: 36,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v.trim()),
                style: TextStyle(fontSize: 13, color: ink),
                decoration: InputDecoration(
                  hintText: 'Tìm emoji (vd: cười, tim, trà sữa)...',
                  hintStyle: TextStyle(fontSize: 12.5, color: muted),
                  prefixIcon: Icon(Icons.search_rounded, size: 16, color: muted),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Xóa tìm kiếm',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          icon: Icon(Icons.close_rounded, size: 15, color: muted),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: surface2,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: accent, width: 1.4),
                  ),
                ),
              ),
            ),

            // Recently used row
            Container(
              height: 36,
              margin: const EdgeInsets.only(top: 6, bottom: 2),
              padding: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Dùng gần đây',
                    child: Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: muted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Row(
                      children: _recent
                          .take(7)
                          .map(
                            (e) => Expanded(
                              child: _EmojiCellButton(
                                key: ValueKey('recent_$e'),
                                emoji: e,
                                hoverBg: surface2,
                                onTap: (pos) => _handlePick(e, pos),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ),
            ),

            // 5 Category tabs with sliding indicator
            SizedBox(
              height: 34,
              child: Stack(
                children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: isSearching ? 0.0 : 1.0,
                    child: AnimatedAlign(
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeOutBack,
                      alignment: Alignment(
                        -1.0 + (_activeTab * (2.0 / (_kCategories.length - 1))),
                        0,
                      ),
                      child: FractionallySizedBox(
                        widthFactor: 1 / _kCategories.length,
                        heightFactor: 0.84,
                        child: Container(
                          decoration: BoxDecoration(
                            color: accentSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(_kCategories.length, (idx) {
                      final selected = !isSearching && _activeTab == idx;
                      final meta = _kCategories[idx];
                      return Expanded(
                        child: Tooltip(
                          message: meta.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              if (_query.isNotEmpty) {
                                _searchCtrl.clear();
                              }
                              setState(() {
                                _query = '';
                                _activeTab = idx;
                                _tabAnimEpoch++;
                              });
                            },
                            child: Center(
                              child: AnimatedScale(
                                duration: const Duration(milliseconds: 280),
                                curve: Curves.easeOutBack,
                                scale: selected ? 1.14 : 1.0,
                                child: Icon(
                                  meta.icon,
                                  size: 18,
                                  color: selected ? accent : muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),

            // 8-column Emoji grid (3 rows = 24 cells)
            SizedBox(
              height: 108,
              child: emojis.isEmpty
                  ? Center(
                      child: Text(
                        'Không tìm thấy emoji phù hợp',
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                    )
                  : GridView.builder(
                      key: ValueKey('grid_${_activeTab}_${_query}_$_tabAnimEpoch'),
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 8,
                        mainAxisExtent: 36,
                      ),
                      itemCount: emojis.length,
                      itemBuilder: (context, index) {
                        final entry = emojis[index];
                        return _EmojiCellButton(
                          emoji: entry.emoji,
                          hoverBg: surface2,
                          staggerIndex: index,
                          onTap: (pos) => _handlePick(entry.emoji, pos),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmojiCellButton extends StatefulWidget {
  final String emoji;
  final Color hoverBg;
  final int staggerIndex;
  final void Function(Offset globalCenter) onTap;

  const _EmojiCellButton({
    super.key,
    required this.emoji,
    required this.hoverBg,
    this.staggerIndex = 0,
    required this.onTap,
  });

  @override
  State<_EmojiCellButton> createState() => _EmojiCellButtonState();
}

class _EmojiCellButtonState extends State<_EmojiCellButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _triggerTap() {
    final box = context.findRenderObject() as RenderBox?;
    final center = box != null
        ? box.localToGlobal(box.size.center(Offset.zero))
        : Offset.zero;
    widget.onTap(center);
  }

  @override
  Widget build(BuildContext context) {
    final scale = _pressed
        ? 1.15
        : (_hovered ? 1.38 : 1.0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          _triggerTap();
        },
        child: Semantics(
          button: true,
          label: widget.emoji,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 140),
                opacity: _hovered ? 1.0 : 0.0,
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  scale: _hovered ? 1.0 : 0.65,
                  child: Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: widget.hoverBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
              ),
              AnimatedScale(
                duration: Duration(milliseconds: _pressed ? 90 : 280),
                curve: Curves.easeOutBack,
                scale: scale,
                child: Text(
                  widget.emoji,
                  style: const TextStyle(fontSize: 20, height: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pill hiển thị số lượng cảm xúc gắn ở góc dưới bong bóng tin nhắn (u477-rx),
/// có hiệu ứng pop khi mới thêm và bump khi số đếm thay đổi.
class U477ReactionPill extends StatefulWidget {
  final String emoji;
  final int count;
  final bool reactedByMe;
  final VoidCallback onTap;

  const U477ReactionPill({
    super.key,
    required this.emoji,
    required this.count,
    required this.reactedByMe,
    required this.onTap,
  });

  @override
  State<U477ReactionPill> createState() => _U477ReactionPillState();
}

class _U477ReactionPillState extends State<U477ReactionPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant U477ReactionPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.count != widget.count ||
        oldWidget.reactedByMe != widget.reactedByMe) {
      _anim.forward(from: 0.45);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = SmartStayColors.surfaceOf(context);
    final accent = SmartStayColors.accentOf(context);
    final border = widget.reactedByMe
        ? accent
        : SmartStayColors.borderOf(context);
    final textColor = widget.reactedByMe
        ? accent
        : SmartStayColors.inkOf(context);

    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) {
        final t = _anim.value;
        final double scale;
        if (t < 0.6) {
          scale = Curves.easeOutBack.transform(t / 0.6) * 1.14;
        } else {
          scale = 1.14 - 0.14 * ((t - 0.6) / 0.4);
        }
        return Transform.scale(scale: scale.clamp(0.01, 1.25), child: child);
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: border,
                width: widget.reactedByMe ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.10),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.emoji, style: const TextStyle(fontSize: 13.5, height: 1)),
                const SizedBox(width: 3),
                Text(
                  '${widget.count}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
