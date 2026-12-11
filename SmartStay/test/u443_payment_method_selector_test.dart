import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/u443_payment_method_selector.dart';

void main() {
  testWidgets(
      'U443PaymentMethodSelector renders 4 Vietnam methods, switches selection smoothly, and fits 375px Dark Mode',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var current = SmartStayPaymentMethod.vietqr;

    await tester.pumpWidget(
      MaterialApp(
        theme: SmartStayTheme.dark(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (context, setState) {
                return U443PaymentMethodSelector(
                  selected: current,
                  onChanged: (next) => setState(() => current = next),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chuyển khoản VietQR (NAPAS 247)'), findsOneWidget);
    expect(find.text('Ví điện tử MoMo'), findsOneWidget);
    expect(find.text('VNPay / ZaloPay'), findsOneWidget);
    expect(find.text('Tiền mặt tại Ban Quản lý'), findsOneWidget);
    expect(find.text('QR'), findsOneWidget);
    expect(find.text('MoMo'), findsOneWidget);
    expect(find.text('VNPay'), findsOneWidget);

    await tester.tap(find.byKey(const Key('u443_method_momo')));
    await tester.pumpAndSettle();
    expect(current, SmartStayPaymentMethod.momo);

    await tester.tap(find.byKey(const Key('u443_method_vnpay')));
    await tester.pumpAndSettle();
    expect(current, SmartStayPaymentMethod.vnpay);

    await tester.tap(find.byKey(const Key('u443_method_cash')));
    await tester.pumpAndSettle();
    expect(current, SmartStayPaymentMethod.cash);
  });
}
