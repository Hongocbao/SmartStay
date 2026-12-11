import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/smartstay_delete_dialog.dart';

void main() {
  Widget wrapHost({
    required ThemeData theme,
    required Future<void> Function(BuildContext) onTrigger,
  }) {
    return MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => onTrigger(context),
              child: const Text('Mở hộp thoại'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('showSmartStayDeleteDialog cancels cleanly and returns false',
      (tester) async {
    bool? result;
    var called = false;

    await tester.pumpWidget(
      wrapHost(
        theme: SmartStayTheme.light(),
        onTrigger: (ctx) async {
          result = await showSmartStayDeleteDialog(
            ctx,
            title: 'Xóa bản ghi?',
            message: 'Bản ghi sẽ bị xóa vĩnh viễn.',
            onConfirm: () {
              called = true;
              return true;
            },
          );
        },
      ),
    );

    await tester.tap(find.text('Mở hộp thoại'));
    await tester.pumpAndSettle();

    expect(find.text('Xóa bản ghi?'), findsOneWidget);
    expect(find.text('Bản ghi sẽ bị xóa vĩnh viễn.'), findsOneWidget);
    expect(find.text('Hủy'), findsOneWidget);
    expect(find.text('Xóa'), findsOneWidget);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(called, isFalse);
  });

  testWidgets(
      'showSmartStayDeleteDialog locks buttons, animates 1.25s with onConfirm, and returns true',
      (tester) async {
    bool? result;
    final completer = Completer<bool>();
    var called = false;

    await tester.pumpWidget(
      wrapHost(
        theme: SmartStayTheme.dark(),
        onTrigger: (ctx) async {
          result = await showSmartStayDeleteDialog(
            ctx,
            title: 'Rời nhóm?',
            message: 'Bạn sẽ không còn nhận tin nhắn từ nhóm này.',
            confirmText: 'Rời nhóm',
            cancelText: 'Ở lại',
            onConfirm: () {
              called = true;
              return completer.future;
            },
          );
        },
      ),
    );

    await tester.tap(find.text('Mở hộp thoại'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rời nhóm'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(called, isTrue);
    // Buttons must be disabled while busy
    final cancelBtn = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(cancelBtn.onPressed, isNull);

    completer.complete(true);
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect(find.text('Rời nhóm?'), findsNothing);
  });

  testWidgets(
      'showSmartStayDeleteDialog shows inline error and unlocks buttons when onConfirm fails',
      (tester) async {
    await tester.pumpWidget(
      wrapHost(
        theme: SmartStayTheme.light(),
        onTrigger: (ctx) async {
          await showSmartStayDeleteDialog(
            ctx,
            title: 'Xóa thông báo?',
            message: 'Thao tác không thể hoàn tác.',
            onConfirm: () async {
              throw Exception('Mất kết nối máy chủ.');
            },
          );
        },
      ),
    );

    await tester.tap(find.text('Mở hộp thoại'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xóa'));
    await tester.pump(const Duration(milliseconds: 1350));
    await tester.pumpAndSettle();

    // Dialog stays open with inline error and unlocked buttons
    expect(find.text('Xóa thông báo?'), findsOneWidget);
    expect(find.text('Mất kết nối máy chủ.'), findsOneWidget);
    final cancelBtn = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
    expect(cancelBtn.onPressed, isNotNull);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa thông báo?'), findsNothing);
  });
}
