import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/purchase/purchase_payment_controller.dart';
import 'package:frontend/screen/purchase_payment/purchase_payment_screen.dart';
import 'package:frontend/screen/purchase_payment/widget/add_purchase_payment_widget.dart';
import 'package:frontend/screen/purchase_payment/widget/edit_purchase_payment_widget.dart';
import 'package:get/get.dart';
import 'purchase_payment_test_support.dart';

Future<PurchasePaymentController> seed(
  WidgetTester tester,
  FakePurchasePaymentService service,
) async {
  final c = PurchasePaymentController(
    service: service,
    purchaseCtr: FakePurchaseController(),
    paymentTypeCtr: FakePaymentTypeController(
      types: [
        {'id': 2, 'name': 'Cash'},
      ],
    ),
  );
  await c.onGetPaymentList();
  Get.put<PurchasePaymentController>(c);
  await pumpPurchasePaymentHost(tester, home: PurchasePaymentScreen());
  await tester.pumpAndSettle();
  return c;
}

Future<void> fillValid(PurchasePaymentController c) async {
  c.selectedPurchaseId.value = 3;
  c.selectedPaymentTypeId.value = 2;
  c.amountCtrl.text = '40';
  c.noteCtrl.text = ' First ';
  c.purchaseDate.value = DateTime.utc(2026, 11, 9);
}

void main() {
  setUp(setUpPurchasePaymentTests);
  tearDown(Get.reset);

  testWidgets('blank required fields never write and show inline errors', (
    tester,
  ) async {
    final s = FakePurchasePaymentService();
    final c = await seed(tester, s);
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    c.amountCtrl.clear();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(s.createCalls, 0);
    expect(find.text('Please select a purchase'), findsOneWidget);
    expect(find.text('Please select a payment type'), findsOneWidget);
    expect(find.text('Enter a valid amount'), findsOneWidget);
  });

  testWidgets('payload keeps the purchase payment contract', (tester) async {
    final s = FakePurchasePaymentService();
    final c = await seed(tester, s);
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    await fillValid(c);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(s.lastCreatedData, {
      'payment_no': '',
      'purchase_id': 3,
      'supplier_id': 9,
      'payment_type_id': 2,
      'currency_id': 1,
      'amount': 40.0,
      'payment_date': '2026-11-09T00:00:00.000Z',
      'status': 'completed',
      'note': 'First',
    });
  });

  testWidgets('switching to a KHR invoice clears and denominates the payment', (
    tester,
  ) async {
    final service = FakePurchasePaymentService();
    final c = await seed(tester, service);
    c.purchaseCtr.purchaseList.add({
      ...purchaseFixture(id: 4, invoiceNo: 'KHR-4', due: 36000),
      'currency_id': 2,
      'currency': {'id': 2, 'code': 'KHR'},
    });
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    await fillValid(c);
    await tester.pumpAndSettle();
    final dropdown = find.byKey(const ValueKey('purchase-3'));
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('KHR-4').last);
    await tester.pumpAndSettle();
    expect(c.amountCtrl.text, isEmpty);
    c.amountCtrl.text = '1000';
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.lastCreatedData?['currency_id'], 2);
  });

  testWidgets('write failure preserves the draft and shows an error', (
    tester,
  ) async {
    final s = FakePurchasePaymentService()..failWrite = true;
    final c = await seed(tester, s);
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    await fillValid(c);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AddPurchasePaymentWidget), findsOneWidget);
    expect(
      find.text('Unable to save purchase payment. Please try again.'),
      findsOneWidget,
    );
    expect(c.amountCtrl.text, '40');
    expect(c.noteCtrl.text, ' First ');
    expect(s.createCalls, 1);
  });

  testWidgets('payment picker survives a refresh after the selected invoice settles', (tester) async {
    final service = FakePurchasePaymentService();
    final c = await seed(tester, service);
    c.purchaseCtr.purchaseList.add(purchaseFixture(id: 4, invoiceNo: 'PUR-4'));
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    await fillValid(c);
    await tester.pumpAndSettle();

    c.purchaseCtr.purchaseList[0] = purchaseFixture(due: 0);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final dropdown = tester.widget<DropdownButtonFormField<int>>(
      find.byKey(const ValueKey('purchase-3')),
    );
    expect(dropdown.initialValue, isNull);
    expect(c.maxAmount, 0);
  });

  testWidgets('repeated save taps send one request and block dismissal', (
    tester,
  ) async {
    final s = FakePurchasePaymentService()..createGate = Completer();
    final c = await seed(tester, s);
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    await fillValid(c);
    final context = tester.element(find.byType(AddPurchasePaymentWidget));
    c.onSavePurchasePayment(context);
    c.onSavePurchasePayment(context);
    await tester.pump();
    expect(s.createCalls, 1);
    expect(await Navigator.of(context).maybePop(), true);
    await tester.pump();
    expect(find.byType(AddPurchasePaymentWidget), findsOneWidget);
    s.createGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AddPurchasePaymentWidget), findsNothing);
  });

  testWidgets('edit prefills fields and update sends the contract', (
    tester,
  ) async {
    final s = FakePurchasePaymentService(
      payments: [purchasePaymentJson(11, paymentNo: 'PP-11')],
    );
    final c = await seed(tester, s);
    await c.editPurchasePayment(
      tester.element(find.byType(PurchasePaymentScreen)),
      s.payments.first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(EditPurchasePaymentWidget), findsOneWidget);
    expect(c.paymentNoCtrl.text, 'PP-11');
    expect(c.selectedPurchaseId.value, 3);
    expect(c.selectedPaymentTypeId.value, 2);
    expect(c.invoiceCurrencyId, 1);
    expect(find.text('PUR-3 · Due 60.0 USD'), findsOneWidget);
    c.amountCtrl.text = '45';
    await tester.ensureVisible(find.text('Update'));
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(s.lastUpdatedData?['amount'], 45.0);
    expect(s.lastUpdatedData?['payment_no'], 'PP-11');
  });

  testWidgets(
    'edit falls back to a recorded invoice and blocks an unresolved one',
    (tester) async {
      final original = purchasePaymentJson(11);
      final service = FakePurchasePaymentService(payments: [original]);
      final c = await seed(tester, service);
      c.purchaseCtr.purchaseList.clear();
      final host = tester.element(find.byType(PurchasePaymentScreen));
      await c.editPurchasePayment(host, original);
      await tester.pumpAndSettle();
      expect(c.invoiceCurrencyId, 1);
      expect(c.maxAmount, 100);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await c.editPurchasePayment(host, {
        ...original,
        'purchase': {
          ...purchaseFixture(),
          'currency_id': null,
          'currency': null,
        },
      });
      await tester.pumpAndSettle();
      expect(
        find.text('Reconcile the invoice currency before editing.'),
        findsOneWidget,
      );
      await c.onUpdatePurchasePayment(
        tester.element(find.byType(EditPurchasePaymentWidget)),
      );
      expect(service.updateCalls, 0);
    },
  );

  testWidgets('a second add tap during the purchase load opens one form', (
    tester,
  ) async {
    final gate = Completer<void>();
    final c = PurchasePaymentController(
      service: FakePurchasePaymentService(),
      purchaseCtr: DelayedPurchaseController(gate: gate),
      paymentTypeCtr: FakePaymentTypeController(
        types: [
          {'id': 2, 'name': 'Cash'},
        ],
      ),
    );
    await c.onGetPaymentList();
    Get.put<PurchasePaymentController>(c);
    await pumpPurchasePaymentHost(tester, home: PurchasePaymentScreen());

    final context = tester.element(find.byType(PurchasePaymentScreen));
    c.addPurchasePayment(context);
    c.addPurchasePayment(context);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(AddPurchasePaymentWidget), findsOneWidget);
  });

  testWidgets('wide screens host the form in a dialog', (tester) async {
    final c = await seed(tester, FakePurchasePaymentService());
    await pumpPurchasePaymentHost(
      tester,
      home: PurchasePaymentScreen(),
      size: const Size(1440, 900),
    );
    c.addPurchasePayment(tester.element(find.byType(PurchasePaymentScreen)));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
  });
}
