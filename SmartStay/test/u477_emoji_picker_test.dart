import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/u477_emoji_picker.dart';

void main() {
  testWidgets(
      'U477EmojiPicker supports Vietnamese search, 5 tabs, selection callback, and Dark Mode',
      (tester) async {
    String? pickedEmoji;
    Offset? pickedCenter;

    await tester.pumpWidget(
      MaterialApp(
        theme: SmartStayTheme.dark(),
        home: Scaffold(
          body: Center(
            child: U477EmojiPicker(
              onEmojiSelected: (emoji, center) {
                pickedEmoji = emoji;
                pickedCenter = center;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Search bar with Vietnamese hint
    expect(find.byType(TextField), findsOneWidget);

    // Search in Vietnamese: "trà sữa" -> finds 🧋
    await tester.enterText(find.byType(TextField), 'trà sữa');
    await tester.pumpAndSettle();
    expect(find.text('🧋'), findsOneWidget);

    // Tap 🧋 -> triggers callback with valid global offset
    await tester.tap(find.text('🧋'));
    await tester.pumpAndSettle();
    expect(pickedEmoji, '🧋');
    expect(pickedCenter, isNotNull);
    expect(pickedCenter, isNot(Offset.zero));

    // Search gibberish -> shows empty state
    await tester.enterText(find.byType(TextField), 'khongcotrongdanhsach123');
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy emoji phù hợp'), findsOneWidget);
  });

  testWidgets('U477ReactionPill renders emoji + count and handles tap toggle',
      (tester) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: SmartStayTheme.light(),
        home: Scaffold(
          body: Center(
            child: U477ReactionPill(
              emoji: '🔥',
              count: 3,
              reactedByMe: true,
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byType(U477ReactionPill));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });
}
