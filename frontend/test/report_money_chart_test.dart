import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screen/report/report_money_chart.dart';

void main() {
  testWidgets('daily totals and touch labels use the transaction currency', (tester) async {
    final date = DateTime(2026, 11, 30);
    const riel = {'code': 'KHR', 'symbol': '៛'};
    const dollar = {'code': 'USD', 'symbol': r'$'};
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReportMoneyChart(
      title: 'Sales Chart',
      emptyMessage: 'No sales found',
      entries: [
        (date: date, amount: 4000.0, currency: riel),
        (date: date, amount: 1000.0, currency: riel),
        (date: date, amount: 2.5, currency: dollar),
      ],
    ))));
    final chart = tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(find.text('KHR (៛)'), findsOneWidget);
    expect(find.text(r'USD ($)'), findsOneWidget);
    expect(chart.lineBarsData.map((line) => line.spots.single.y), [5000, 2.5]);
    final labels = chart.lineTouchData.touchTooltipData.getTooltipItems([
      for (final (i, line) in chart.lineBarsData.indexed)
        LineBarSpot(line, i, line.spots.single),
    ]);
    expect(labels.first!.text, contains('៛5,000'));
    expect(labels.last!.text, contains(r'$2.50'));
    expect(labels.last!.text, contains('30 Nov 2026'));
  });
}
