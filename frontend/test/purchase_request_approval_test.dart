import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/purchase/purchase_request_controller.dart';
import 'package:frontend/screen/purchase_request/widget/card_purchase_request_detail_widget.dart';
import 'package:get/get.dart';

import 'purchase_request_test_support.dart';

void main() {
  setUp(setUpPurchaseRequestTests);
  tearDown(Get.reset);

  const question = 'Are you sure you want to approve this purchase request?';
  final approveButton = find.widgetWithText(FilledButton, 'Approve');

  Future<PurchaseRequestController> showDetail(
    WidgetTester tester,
    FakePurchaseRequestService service, {
    bool admin = true,
    String status = 'pending',
    Size size = const Size(390, 844),
  }) async {
    purchaseRequestStorage.stored['user']['role'] = admin ? 'Admin' : 'Cashier';
    service.requests = [purchaseRequestJson(1, status: status)];
    service.items = [purchaseRequestItemJson(11, requestId: 1)];
    final controller = PurchaseRequestController(
      service: service,
      warehouses: FakeWarehouseController(),
      products: FakeProductController(),
    );
    await controller.onGetPurchaseRequests();
    Get.put(controller);
    await pumpPurchaseRequestHost(
      tester,
      home: CardPurchaseRequestDetailWidget(
        purchaseRequest: Map.of(controller.requestList.first),
      ),
      size: size,
    );
    return controller;
  }

  testWidgets('other users cannot approve from detail or the controller', (
    tester,
  ) async {
    final service = FakePurchaseRequestService();
    final controller = await showDetail(tester, service, admin: false);
    expect(approveButton, findsNothing);
    await controller.approvePurchaseRequest(
      tester.element(find.byType(CardPurchaseRequestDetailWidget)),
      1,
    );
    await tester.pumpAndSettle();
    expect(find.text(question), findsNothing);
    expect(service.updateCalls, 0);
  });

  testWidgets('Admin sees approve for pending requests on desktop', (
    tester,
  ) async {
    await showDetail(
      tester,
      FakePurchaseRequestService(),
      size: const Size(1440, 900),
    );
    expect(approveButton, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final status in ['approved', 'rejected']) {
    testWidgets('approve is hidden when status is $status', (tester) async {
      await showDetail(tester, FakePurchaseRequestService(), status: status);
      expect(approveButton, findsNothing);
    });
  }

  testWidgets('approval asks for confirmation and Cancel makes no changes', (
    tester,
  ) async {
    final service = FakePurchaseRequestService();
    final controller = await showDetail(tester, service);
    await tester.tap(approveButton);
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    expect(service.updateCalls, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.updateCalls, 0);
    expect(controller.requestList.first['status'], 'pending');
    expect(controller.requestList.first['approved_date'], isNull);
    expect(approveButton, findsOneWidget);
  });

  testWidgets(
    'confirm refreshes detail with approval data returned by the API',
    (tester) async {
      final service = FakePurchaseRequestService()
        ..updateResponse = {
          'approved_by': 'Admin Reviewer',
          'approved_date': '2026-12-11T09:15:00',
        };
      final controller = await showDetail(tester, service);
      await tester.tap(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve').last);
      await tester.pumpAndSettle();

      expect(service.updateCalls, 1);
      expect(service.lastUpdatedData, {'status': 'approved'});
      expect(controller.requestList.first['status'], 'approved');
      expect(controller.requestList.first['items'], hasLength(1));
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Admin Reviewer'), findsOneWidget);
      expect(find.text('2026-12-11'), findsOneWidget);
      expect(find.text('Widget'), findsOneWidget);
      expect(approveButton, findsNothing);
      expect(find.byType(CardPurchaseRequestDetailWidget), findsOneWidget);
    },
  );

  testWidgets('duplicate clicks open one confirmation and submit one update', (
    tester,
  ) async {
    final service = FakePurchaseRequestService()
      ..updateGate = Completer<void>();
    final controller = await showDetail(tester, service);
    final context = tester.element(
      find.byType(CardPurchaseRequestDetailWidget),
    );
    unawaited(controller.approvePurchaseRequest(context, 1));
    unawaited(controller.approvePurchaseRequest(context, 1));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    await tester.tap(find.text('Approve').last);
    await tester.pumpAndSettle();
    expect(service.updateCalls, 1);
    expect(find.text('Approving...'), findsOneWidget);
    unawaited(controller.approvePurchaseRequest(context, 1));
    await tester.pump();
    expect(service.updateCalls, 1);
    expect(find.text(question), findsNothing);
    service.updateGate!.complete();
    await tester.pumpAndSettle();
    expect(approveButton, findsNothing);
  });

  testWidgets('failed approval keeps Pending and allows retry', (tester) async {
    final service = FakePurchaseRequestService()..failWrite = true;
    final controller = await showDetail(tester, service);
    await tester.tap(approveButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to approve purchase request. Please try again.'),
      findsOneWidget,
    );
    expect(controller.requestList.first['status'], 'pending');
    expect(controller.requestList.first['approved_date'], isNull);
    expect(approveButton, findsOneWidget);
    expect(controller.isSaving.value, isFalse);

    service.failWrite = false;
    await tester.tap(approveButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve').last);
    await tester.pumpAndSettle();
    expect(service.updateCalls, 2);
    expect(
      find.text('Unable to approve purchase request. Please try again.'),
      findsNothing,
    );
    expect(approveButton, findsNothing);
  });

  testWidgets('successful approval remains visible if the list refresh fails', (
    tester,
  ) async {
    final service = FakePurchaseRequestService()
      ..updateResponse = {
        'approved_by': 'Admin Reviewer',
        'approved_date': '2026-12-11T09:15:00',
      };
    await showDetail(tester, service);
    service.failGet = true;
    await tester.tap(approveButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve').last);
    await tester.pumpAndSettle();
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Admin Reviewer'), findsOneWidget);
    expect(approveButton, findsNothing);
  });
}
