import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/widgets/smartstay_lucian_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SmartStayCopyButton copies value and morphs into copied state', (tester) async {
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>;
        copiedText = args['text'] as String?;
      }
      return null;
    });

    var callbackFired = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SmartStayCopyButton(
              copyValue: 'HD-202612-P305',
              idleLabel: 'Sao chép',
              onCopied: () => callbackFired = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Sao chép'), findsOneWidget);
    final size = tester.getSize(find.byType(SmartStayCopyButton));
    expect(size.width, greaterThanOrEqualTo(44));

    await tester.tap(find.byType(SmartStayCopyButton));
    await tester.pump(const Duration(milliseconds: 250));

    expect(copiedText, 'HD-202612-P305');
    expect(callbackFired, isTrue);
    expect(find.text('Đã chép'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Sao chép'), findsOneWidget);
  });

  testWidgets('SmartStayPasswordStrengthMeter updates strength and match checklist live', (tester) async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    addTearDown(() {
      passCtrl.dispose();
      confirmCtrl.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SmartStayPasswordStrengthMeter(
              passwordController: passCtrl,
              confirmController: confirmCtrl,
              minLength: 8,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Chưa nhập'), findsOneWidget);

    passCtrl.text = 'abc';
    await tester.pumpAndSettle();
    expect(find.text('Yếu'), findsOneWidget);

    passCtrl.text = 'SmartStay2026!';
    confirmCtrl.text = 'SmartStay2026!';
    await tester.pumpAndSettle();
    expect(find.text('Mạnh'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(3));
  });

  testWidgets('SmartStaySlideToConfirm triggers onConfirmed when dragged to end', (tester) async {
    var unlocked = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: SmartStaySlideToConfirm(
                label: 'Trượt để mở khóa P.305',
                confirmedLabel: 'Đã gửi lệnh mở khóa P.305',
                onConfirmed: () => unlocked = true,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Trượt để mở khóa P.305'), findsOneWidget);

    // Kéo ngắn -> tự bật lại, không kích hoạt
    await tester.drag(find.byIcon(Icons.keyboard_double_arrow_right_rounded), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(unlocked, isFalse);

    // Kéo hết sang phải -> kích hoạt xác nhận
    await tester.drag(find.byIcon(Icons.keyboard_double_arrow_right_rounded), const Offset(260, 0));
    await tester.pumpAndSettle();
    expect(unlocked, isTrue);
    expect(find.text('Đã gửi lệnh mở khóa P.305'), findsOneWidget);
  });

  testWidgets('SmartStayThinkingIndicator renders cleanly with reduced motion', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: SmartStayThinkingIndicator(label: 'Đang phân tích...'),
          ),
        ),
      ),
    );

    expect(find.text('Đang phân tích...'), findsOneWidget);
  });
}
