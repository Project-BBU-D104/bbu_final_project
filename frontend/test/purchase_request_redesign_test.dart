import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/purchase/purchase_request_controller.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/screen/purchase_request/purchase_request_screen.dart';
import 'package:frontend/screen/purchase_request/widget/card_purchase_request_detail_widget.dart';
import 'package:frontend/screen/purchase_request/widget/card_purchase_request_widget.dart';
import 'package:frontend/screen/purchase_request/widget/purchase_request_table_widget.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:get/get.dart';
import 'purchase_request_test_support.dart';

Future<PurchaseRequestController> seedPurchaseRequestController() async {
  final s = FakePurchaseRequestService()
    ..requests = [
      purchaseRequestJson(1, requestNo: 'REQ-1'),
      purchaseRequestJson(2, requestNo: 'REQ-2'),
    ]
    ..items = [purchaseRequestItemJson(11, requestId: 1)];
  final c = PurchaseRequestController(
    service: s,
    warehouses: FakeWarehouseController(),
    products: FakeProductController(),
  );
  await c.onGetPurchaseRequests();
  return Get.put<PurchaseRequestController>(c);
}

void main() {
  setUp(setUpPurchaseRequestTests);
  tearDown(Get.reset);

  testWidgets('card handles missing fields and follows the theme', (
    tester,
  ) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(
          body: CardPurchaseRequestWidget(
            purchaseRequest: {
              'id': 1,
              'request_no': 'REQ-1',
              'warehouse_id': null,
              'request_date': null,
            },
          ),
        ),
      ),
    );
    expect(find.text('REQ-1'), findsOneWidget);
    expect(find.text('-'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card shows translated status, type, warehouse and reason', (
    tester,
  ) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: CardPurchaseRequestWidget(
            purchaseRequest: purchaseRequestJson(1, status: 'approved'),
          ),
        ),
      ),
    );
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('purchase'), findsOneWidget);
    expect(find.textContaining('Main'), findsOneWidget);
    expect(find.text('Restock'), findsOneWidget);
  });

  testWidgets('table renders one row per request', (tester) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: PurchaseRequestTableWidget(
            requests: [
              purchaseRequestJson(1),
              purchaseRequestJson(2, requestNo: 'REQ-2'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Request No'), findsOneWidget);
    expect(find.text('REQ-1'), findsOneWidget);
    expect(find.text('REQ-2'), findsOneWidget);
  });

  testWidgets('list adapts cards/table to usable width', (tester) async {
    await seedPurchaseRequestController();
    await pumpPurchaseRequestHost(
      tester,
      home: PurchaseRequestScreen(),
      size: const Size(900, 900),
    );
    expect(find.byType(CardPurchaseRequestWidget), findsNWidgets(2));
    expect(find.byType(PurchaseRequestTableWidget), findsNothing);
    expect(find.byTooltip('Add Purchase Request'), findsOneWidget);
    expect(find.text('Add Purchase Request'), findsNothing);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Refresh'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(r'^\d+\s+Purchase Requests$').hasMatch(widget.data ?? ''),
      ),
      findsNothing,
    );
    final searchCenter = tester.getCenter(find.byType(AppSearchField));
    final addCenter = tester.getCenter(find.byTooltip('Add Purchase Request'));
    expect((searchCenter.dy - addCenter.dy).abs(), lessThan(1));
    expect(searchCenter.dx, lessThan(addCenter.dx));
    await pumpPurchaseRequestHost(
      tester,
      home: PurchaseRequestScreen(),
      size: const Size(1440, 900),
    );
    expect(find.byType(PurchaseRequestTableWidget), findsOneWidget);
    expect(find.byTooltip('Add Purchase Request'), findsOneWidget);
    expect(find.text('Add Purchase Request'), findsNothing);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Refresh'), findsNothing);
    final header = tester.widget<AppPageHeader>(find.byType(AppPageHeader));
    expect(header.title, 'Purchase Requests');
    expect(header.subtitle, isNull);
    expect(header.actions, isNull);
    expect(header.leading, isNotNull);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Purchase Requests'), findsOneWidget);
    final desktopSearch = tester.getRect(find.byType(AppSearchField));
    final desktopAdd = tester.getRect(
      find.byTooltip('Add Purchase Request'),
    );
    expect((desktopSearch.center.dy - desktopAdd.center.dy).abs(), lessThan(1));
    expect(desktopSearch.right, lessThanOrEqualTo(desktopAdd.left));
    final headerRect = tester.getRect(find.byType(AppPageHeader));
    expect(desktopSearch.top, greaterThanOrEqualTo(headerRect.bottom));
  });

  testWidgets('loading, error, empty and no-match states are distinct', (
    tester,
  ) async {
    final c = await seedPurchaseRequestController();
    await pumpPurchaseRequestHost(tester, home: PurchaseRequestScreen());
    c.isLoading.value = true;
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    c.isLoading.value = false;
    c.loadError.value = 'Unable to load purchase requests. Please try again.';
    await tester.pump();
    expect(
      find.text('Unable to load purchase requests. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    c.loadError.value = '';
    c.searchRequests('missing');
    await tester.pumpAndSettle();
    expect(find.text('No matching purchase requests'), findsOneWidget);
    expect(
      find.text('Try a different search or clear the filter.'),
      findsNothing,
    );
    expect(find.byIcon(Icons.assignment_outlined), findsOneWidget);
    c.requestList.clear();
    c.searchRequests('');
    await tester.pumpAndSettle();
    expect(find.text('No purchase requests yet'), findsOneWidget);
    expect(find.byIcon(Icons.assignment_outlined), findsOneWidget);
    c.isLoading.value = true;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    c.isLoading.value = false;
    await tester.pump();
  });

  testWidgets('long Khmer content reflows in both themes', (tester) async {
    final c = await seedPurchaseRequestController();
    c.requestList[0] = {
      ...c.requestList.first,
      'request_no': 'សំណើទិញ ' * 12,
      'reason': 'មូលហេតុ ' * 20,
    };
    c.searchRequests('');
    for (final dark in [false, true]) {
      await pumpPurchaseRequestHost(
        tester,
        home: PurchaseRequestScreen(),
        size: const Size(360, 720),
        dark: dark,
        locale: const Locale('km', 'KH'),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('detail renders placeholders for missing fields', (tester) async {
    purchaseRequestStorage.stored['user']['permissions'] = {
      'purchase_request': 'full',
    };
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {'id': 1, 'request_no': 'REQ-1', 'items': []},
      ),
    );
    expect(find.text('REQ-1'), findsWidgets);
    expect(find.text('-'), findsWidgets);
    expect(find.text('No items in this request'), findsOneWidget);
    expect(find.byType(HomeTabLayout), findsOneWidget);
    expect(find.byType(HomeSectionCard), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Edit'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delete from detail refreshes the list and invokes the close '
      'callback', (tester) async {
    final s = FakePurchaseRequestService()
      ..requests = [purchaseRequestJson(1)]
      ..items = [];
    final c = PurchaseRequestController(
      service: s,
      warehouses: FakeWarehouseController(),
      products: FakeProductController(),
    );
    await c.onGetPurchaseRequests();
    Get.put(c);
    await pumpPurchaseRequestHost(tester, home: PurchaseRequestScreen());
    var deleted = false;
    c.deletePurchaseRequest(
      tester.element(find.byType(PurchaseRequestScreen)),
      1,
      onDeleted: () => deleted = true,
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Do you want to delete this purchase request?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ok'));
    await tester.pumpAndSettle();
    expect(s.deleteCalls, 1);
    expect(deleted, isTrue);
    expect(c.requestList, isEmpty);
  });

  testWidgets('detail localizes the items heading in Khmer', (tester) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {
          'id': 1,
          'request_no': 'REQ-1',
          'items': [
            {'product_id': 1, 'qty': 2, 'unit': 'pcs'},
          ],
        },
      ),
      locale: const Locale('km', 'KH'),
    );
    expect(find.textContaining('ទំនិញដែលបានស្នើ'), findsOneWidget);
    expect(find.textContaining('Requested Items'), findsNothing);
  });

  testWidgets('card shows warehouse when lookups arrive after first paint', (
    tester,
  ) async {
    final c = Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    c.warehouseController.warehouseList.clear();
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: CardPurchaseRequestWidget(
            purchaseRequest: purchaseRequestJson(1),
          ),
        ),
      ),
    );
    expect(find.text('Main'), findsNothing);
    c.warehouseController.warehouseList.assignAll([
      {'id': 1, 'name': 'Main'},
    ]);
    await tester.pump();
    expect(find.text('Main'), findsOneWidget);
  });

  testWidgets('table shows warehouse when lookups arrive after first paint', (
    tester,
  ) async {
    final c = Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    c.warehouseController.warehouseList.clear();
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: PurchaseRequestTableWidget(requests: [purchaseRequestJson(1)]),
        ),
      ),
    );
    expect(find.text('Main'), findsNothing);
    c.warehouseController.warehouseList.assignAll([
      {'id': 1, 'name': 'Main'},
    ]);
    await tester.pump();
    expect(find.text('Main'), findsOneWidget);
  });

  testWidgets('detail shows warehouse when lookups arrive after first paint', (
    tester,
  ) async {
    final c = Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    c.warehouseController.warehouseList.clear();
    await pumpPurchaseRequestHost(
      tester,
      home: CardPurchaseRequestDetailWidget(
        purchaseRequest: {
          'id': 1,
          'request_no': 'REQ-1',
          'warehouse_id': 1,
          'items': [],
        },
      ),
    );
    expect(find.text('Main'), findsNothing);
    c.warehouseController.warehouseList.assignAll([
      {'id': 1, 'name': 'Main'},
    ]);
    await tester.pump();
    expect(find.text('Main'), findsOneWidget);
  });

  testWidgets('detail keeps actions in the header on desktop only', (
    tester,
  ) async {
    purchaseRequestStorage.stored['user']['permissions'] = {
      'purchase_request': 'full',
    };
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {'id': 1, 'request_no': 'REQ-1', 'items': []},
      ),
      size: const Size(1440, 900),
    );
    final desktopScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(desktopScaffold.bottomNavigationBar, isNull);
    expect(find.widgetWithText(FilledButton, 'Edit'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Delete'), findsOneWidget);

    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {'id': 1, 'request_no': 'REQ-1', 'items': []},
      ),
    );
    final mobileScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(mobileScaffold.bottomNavigationBar, isNotNull);
  });

  testWidgets('detail uses supplier section titles and selectable values', (
    tester,
  ) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {'id': 1, 'request_no': 'REQ-1', 'items': []},
      ),
    );
    expect(find.text('Request details'), findsOneWidget);
    expect(find.text('Requested Items'), findsOneWidget);
    expect(find.byType(SelectableText), findsWidgets);
  });

  testWidgets('detail surfaces a failed edit error as a live region', (
    tester,
  ) async {
    final c = Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    c.formError.value = 'Unable to save purchase request. Please try again.';
    await pumpPurchaseRequestHost(
      tester,
      home: const CardPurchaseRequestDetailWidget(
        purchaseRequest: {'id': 1, 'request_no': 'REQ-1', 'items': []},
      ),
    );
    expect(
      find.text('Unable to save purchase request. Please try again.'),
      findsOneWidget,
    );
    final semantics = tester.getSemantics(
      find.text('Unable to save purchase request. Please try again.'),
    );
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
  });

  testWidgets('card exposes edit and delete in the actions menu', (
    tester,
  ) async {
    purchaseRequestStorage.stored['user']['permissions'] = {
      'purchase_request': 'full',
    };
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: CardPurchaseRequestWidget(
            purchaseRequest: purchaseRequestJson(1),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('table localizes its headers in Khmer', (tester) async {
    Get.put(
      PurchaseRequestController(
        service: FakePurchaseRequestService(),
        warehouses: FakeWarehouseController(),
        products: FakeProductController(),
      ),
    );
    await pumpPurchaseRequestHost(
      tester,
      home: Scaffold(
        body: PurchaseRequestTableWidget(requests: [purchaseRequestJson(1)]),
      ),
      locale: const Locale('km', 'KH'),
    );
    expect(find.text('លេខសំណើ'), findsOneWidget);
    expect(find.text('Request No'), findsNothing);
  });
}
