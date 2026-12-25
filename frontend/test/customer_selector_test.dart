import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/customer_controller.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/screen/customer/widget/add_customer_widget.dart';
import 'package:frontend/screen/sale/widget/select_customer_card_widget.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:get/get.dart';
import 'customer_test_support.dart';

class TestSaleController extends SaleController {
  TestSaleController({super.customerService});

  @override
  // ignore: must_call_super
  void onInit() {}
}

class CountingSaleController extends TestSaleController {
  int loadCalls = 0;

  @override
  Future<void> loadCustomers() async {
    loadCalls++;
  }
}

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    Get.testMode = true;
  });
  tearDown(Get.reset);

  Future<void> pumpSelector(WidgetTester tester, {bool dark = false}) async {
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        defaultTransition: Transition.noTransition,
        home: Scaffold(body: SelectCustomerCardWidget()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> switchToReseller(WidgetTester tester) async {
    await tester.tap(find.text('Reseller'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'card defaults to walk-in helper text without customer controls',
    (tester) async {
      final c = Get.put<SaleController>(TestSaleController());
      c.customerLoadError.value = 'Unable to load customers. Please try again.';
      await pumpSelector(tester);
      expect(find.text('Walk-in'), findsOneWidget);
      expect(find.text('Reseller'), findsOneWidget);
      expect(
        find.text('No customer account needed — pay in full.'),
        findsOneWidget,
      );
      expect(find.text('Select reseller customer'), findsNothing);
      expect(
        find.text('Please select a customer for this sale.'),
        findsNothing,
      );
      expect(
        find.text('Unable to load customers. Please try again.'),
        findsNothing,
      );
      expect(find.text('Retry'), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(find.byIcon(Icons.person_outline), findsNothing);
    },
  );

  testWidgets('switching to reseller shows the customer row and picker', (
    tester,
  ) async {
    final c = Get.put<SaleController>(TestSaleController());
    await pumpSelector(tester);
    await switchToReseller(tester);
    expect(c.customerMode.value, SaleCustomerMode.reseller);
    expect(find.text('Select reseller customer'), findsOneWidget);
    expect(
      find.text('Please select a customer for this sale.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('No customers found'), findsOneWidget);
  });

  testWidgets('card shows the selected customer in reseller mode', (
    tester,
  ) async {
    final c = Get.put<SaleController>(TestSaleController());
    await pumpSelector(tester);
    c.selectCustomer(customerJson(1, 'Dara'));
    await tester.pumpAndSettle();
    expect(find.text('Dara'), findsOneWidget);
    expect(find.text('012345678'), findsOneWidget);
  });

  testWidgets(
    'reseller shows lookup error and retry while walk-in hides them',
    (tester) async {
      final c = CountingSaleController();
      Get.put<SaleController>(c);
      c.customerLoadError.value = 'Unable to load customers. Please try again.';
      await pumpSelector(tester);
      expect(
        find.text('Unable to load customers. Please try again.'),
        findsNothing,
      );
      expect(find.text('Retry'), findsNothing);
      await switchToReseller(tester);
      expect(
        find.text('Unable to load customers. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(c.loadCalls, 1);
      await tester.tap(find.text('Walk-in'));
      await tester.pumpAndSettle();
      expect(
        find.text('Unable to load customers. Please try again.'),
        findsNothing,
      );
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets('picker selects a customer and closes', (tester) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.customers.assignAll([customerJson(1, 'Alpha'), customerJson(2, 'Beta')]);
    await pumpSelector(tester);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(2));
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(c.selectedCustomer.value?['id'], 2);
    expect(c.customerMode.value, SaleCustomerMode.reseller);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('picker search filters by name and phone', (tester) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.customers.assignAll([
      customerJson(1, 'Alpha', phone: '012345678'),
      customerJson(2, 'Beta', phone: '0987654321'),
    ]);
    await pumpSelector(tester);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0987');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    await tester.enterText(find.byType(TextField), 'ALP');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
  });

  testWidgets('picker hides walk-in customer rows defensively', (tester) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.customers.assignAll([
      customerJson(1, 'Alpha'),
      {...customerJson(9, 'Walk-in Customer'), 'is_walk_in': true},
    ]);
    await pumpSelector(tester);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Walk-in Customer'), findsNothing);
  });

  testWidgets('empty picker offers add customer and retry on load failure', (
    tester,
  ) async {
    final c = CountingSaleController();
    Get.put<SaleController>(c);
    c.customerLoadError.value = 'Unable to load customers. Please try again.';
    await pumpSelector(tester);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('Unable to load customers. Please try again.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Add Customer')),
      findsNWidgets(2),
    );
    final retry = find.descendant(of: sheet, matching: find.text('Retry'));
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(c.loadCalls, 1);
  });

  testWidgets('dismiss without selecting keeps the current customer', (
    tester,
  ) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.customers.assignAll([customerJson(1, 'Alpha'), customerJson(2, 'Beta')]);
    c.selectCustomer(customerJson(1, 'Alpha'));
    await pumpSelector(tester);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(c.selectedCustomer.value?['id'], 1);
    expect(find.text('Alpha'), findsOneWidget);
  });

  testWidgets('switching back to walk-in clears the reseller selection', (
    tester,
  ) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.selectCustomer(customerJson(1, 'Dara'));
    await pumpSelector(tester);
    expect(find.text('Dara'), findsOneWidget);
    await tester.tap(find.text('Walk-in'));
    await tester.pumpAndSettle();
    expect(c.customerMode.value, SaleCustomerMode.walkIn);
    expect(c.selectedCustomer.value, isNull);
    expect(
      find.text('No customer account needed — pay in full.'),
      findsOneWidget,
    );
    expect(find.text('Dara'), findsNothing);
    await switchToReseller(tester);
    expect(c.selectedCustomer.value, isNull);
    expect(find.text('Select reseller customer'), findsOneWidget);
  });

  testWidgets('picker creates a customer and selects it for the sale', (
    tester,
  ) async {
    final service = FakeCustomerService();
    final c = Get.put<SaleController>(
      TestSaleController(customerService: service),
    );
    final customerCtr = Get.put<CustomerController>(
      CustomerController(service: service),
    );
    c.customers.assignAll([customerJson(1, 'Alpha')]);
    await pumpSelector(tester);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Customer'));
    await tester.pumpAndSettle();
    expect(find.byType(AddCustomerWidget), findsOneWidget);
    customerCtr.customerNameController.text = 'Dara';
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(service.createCalls, 1);
    expect(c.selectedCustomer.value?['name'], 'Dara');
    expect(c.customerMode.value, SaleCustomerMode.reseller);
    expect(c.customers.map((customer) => customer['name']), contains('Dara'));
    expect(find.byType(ListTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card and picker use the dark card surface', (tester) async {
    final c = Get.put<SaleController>(TestSaleController());
    c.customers.assignAll([customerJson(1, 'Alpha')]);
    await pumpSelector(tester, dark: true);
    final card = tester.widget<Card>(find.byType(Card).first);
    final theme = Theme.of(
      tester.element(find.byType(SelectCustomerCardWidget)),
    );
    expect(card.color, theme.cardColor);
    await switchToReseller(tester);
    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
