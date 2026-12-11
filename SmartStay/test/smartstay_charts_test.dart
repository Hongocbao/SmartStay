import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartstay/theme/smartstay_theme.dart';
import 'package:smartstay/widgets/smartstay_charts.dart';

void main() {
  testWidgets(
      'U098TrendSparklineCard switches 3 real tabs and fits 375x812 Dark Mode',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: SmartStayTheme.dark(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: U098TrendSparklineCard(
              metrics: [
                U098TrendMetric(
                  tabLabel: 'Doanh thu',
                  title: 'Doanh thu 6 tháng gần nhất',
                  values: [12.0, 15.5, 18.2],
                  xLabels: ['T8', 'T9', 'T10'],
                  unitSuffix: ' tr',
                  subtitle: 'Hóa đơn thực thu',
                ),
                U098TrendMetric(
                  tabLabel: 'Tỷ lệ lấp đầy (%)',
                  title: 'Tỷ lệ lấp đầy phòng',
                  values: [75.0, 80.0, 88.5],
                  xLabels: ['T8', 'T9', 'T10'],
                  unitSuffix: '%',
                  subtitle: 'Phòng đang thuê',
                ),
                U098TrendMetric(
                  tabLabel: 'Sự cố xử lý',
                  title: 'Phiếu sự cố đang mở',
                  values: [4, 3, 2],
                  xLabels: ['T8', 'T9', 'T10'],
                  unitSuffix: ' phiếu',
                  decimals: 0,
                  subtitle: 'Cần xử lý',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Doanh thu 6 tháng gần nhất'), findsOneWidget);
    expect(find.text('18.2 tr'), findsAtLeastNWidgets(1));

    await tester.tap(find.byKey(const Key('u098_tab_1')));
    await tester.pumpAndSettle();
    expect(find.text('Tỷ lệ lấp đầy phòng'), findsOneWidget);
    expect(find.text('88.5%'), findsAtLeastNWidgets(1));

    await tester.tap(find.byKey(const Key('u098_tab_2')));
    await tester.pumpAndSettle();
    expect(find.text('Phiếu sự cố đang mở'), findsOneWidget);
    expect(find.text('2 phiếu'), findsAtLeastNWidgets(1));
  });

  testWidgets(
      'U097RevenueDonutCard displays 5 Vietnamese slices and toggles visibility cleanly',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SmartStayTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: U097RevenueDonutCard(
              slices: [
                U097DonutSlice(
                  label: 'Tiền phòng',
                  amount: 10000000,
                  color: Color(0xFF4F46E5),
                ),
                U097DonutSlice(
                  label: 'Tiền điện',
                  amount: 2000000,
                  color: Color(0xFFF59E0B),
                ),
                U097DonutSlice(
                  label: 'Tiền nước',
                  amount: 500000,
                  color: Color(0xFF0EA5E9),
                ),
                U097DonutSlice(
                  label: 'Dịch vụ',
                  amount: 500000,
                  color: Color(0xFF10B981),
                ),
                U097DonutSlice(
                  label: 'Công nợ',
                  amount: 1000000,
                  color: Color(0xFFE11D48),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tiền phòng'), findsOneWidget);
    expect(find.text('Tiền điện'), findsOneWidget);
    expect(find.text('Tiền nước'), findsOneWidget);
    expect(find.text('Dịch vụ'), findsOneWidget);
    expect(find.text('Công nợ'), findsOneWidget);
    expect(find.text('14 tr'), findsOneWidget);

    // Toggle Tiền phòng (10tr) off -> total drops to 4 tr
    await tester.tap(find.byKey(const Key('u097_legend_0')));
    await tester.pumpAndSettle();
    expect(find.text('4 tr'), findsOneWidget);
  });
}
