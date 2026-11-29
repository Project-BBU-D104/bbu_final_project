import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screen/report/all_report/purchase_report_screen.dart';
import 'package:frontend/screen/report/report_export_menu.dart';
import 'package:get/get.dart';

import 'purchase_test_support.dart';

void main() {
  testWidgets('purchase chart and export preserve each invoice currency', (
    tester,
  ) async {
    final date = DateTime.now().toIso8601String();
    final service = FakePurchaseService()
      ..items = [
        {
          ...purchaseJson(
            1,
            invoiceNo: 'KHR-1',
            purchaseDate: date,
            total: 40000,
            due: .50,
          ),
          'currency_id': 2,
          'currency': {'id': 2, 'code': 'KHR'},
        },
        purchaseJson(2, invoiceNo: 'USD-2', purchaseDate: date, total: 10),
        {
          ...purchaseJson(
            3,
            invoiceNo: 'LEGACY-3',
            purchaseDate: date,
            total: 7,
          ),
          'currency_id': null,
          'currency': null,
        },
      ];
    await tester.pumpWidget(
      GetMaterialApp(home: PurchaseReportScreen(service: service)),
    );
    await tester.pumpAndSettle();
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(
      chart.data.lineBarsData.map((line) => line.spots.single.y),
      unorderedEquals([40000, 10]),
    );
    final data = tester
        .widget<ReportExportMenu>(find.byType(ReportExportMenu))
        .buildData();
    final currencyIndex = data.headers.indexOf('Currency');
    final totalIndex = data.headers.indexOf('Total');
    expect(
      data.rows.map((row) => (row[0], row[currencyIndex], row[totalIndex])),
      unorderedEquals([
        ('KHR-1', 'KHR', 40000),
        ('USD-2', 'USD', 10),
        ('LEGACY-3', 'Currency unrecorded', 7),
      ]),
    );
    await tester.scrollUntilVisible(
      find.text('LEGACY-3'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('LEGACY-3'), findsOneWidget);
    expect(find.text('0.50 KHR'), findsOneWidget);
  });
}
