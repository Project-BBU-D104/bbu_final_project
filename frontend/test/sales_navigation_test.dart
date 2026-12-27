import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/screen/sale/sale_screen/sale_screen.dart';
import 'package:frontend/screen/sale/current_sale/current_sale_screen.dart';
import 'package:frontend/screen/sale/widget/payment_success_widget.dart';
import 'package:frontend/screen/sale/widget/payment_footer_widget.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';
import 'sale_test_support.dart';
import 'customer_test_support.dart' show setUpCustomerTests;

class NavigationSaleController extends SaleController {
  NavigationSaleController(
    SaleTestSaleService sales,
    SaleTestPaymentService payments,
  ) : super(service: sales, salePaymentService: payments);
  @override
  // ignore: must_call_super
  void onInit() => seedSaleCurrency(this);
}

class LifecycleSaleController extends SaleController {
  LifecycleSaleController(
    SaleTestSaleService sales,
    SaleTestPaymentService payments,
  ) : super(service: sales, salePaymentService: payments);
  static int created = 0;
  @override
  // ignore: must_call_super
  void onInit() {
    created++;
    seedSaleCurrency(this);
    categories.assignAll([
      {
        'name': 'Drinks',
        'products': [saleProductJson(1, 'Water')],
      },
    ]);
    paymentTypes.assignAll([
      {'id': 1, 'name': 'Cash'},
    ]);
    selectedPaymentType.value = paymentTypes.first;
  }
}

class LifecycleSaleBinding extends Bindings {
  LifecycleSaleBinding(this.sales, this.payments);
  final SaleTestSaleService sales;
  final SaleTestPaymentService payments;
  @override
  void dependencies() {
    Get.lazyPut<SaleController>(
      () => LifecycleSaleController(sales, payments),
    );
  }
}

void main() {
  setUp(setUpCustomerTests);
  tearDown(Get.reset);
  testWidgets('leaving a sale with selected products requires confirmation', (
    tester,
  ) async {
    final ctr = Get.put<SaleController>(
      NavigationSaleController(SaleTestSaleService(), SaleTestPaymentService()),
      permanent: true,
    );
    ctr.categories.add({
      'name': 'Drinks',
      'products': [saleProductJson(1, 'Water')],
    });
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light(),
        initialRoute: '/home',
        getPages: [
          GetPage(
            name: '/home',
            page: () => Scaffold(
              body: TextButton(
                onPressed: () => Get.toNamed('/sale'),
                child: const Text('Quick sale'),
              ),
            ),
          ),
          GetPage(name: '/sale', page: () => SaleScreen()),
        ],
      ),
    );
    await tester.tap(find.text('Quick sale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/sale');
    expect(ctr.totalItems, 1);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Confirm'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/home');

    ctr.cart.clear();
    await tester.tap(find.text('Quick sale'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/home');
    expect(find.text('Confirm'), findsNothing);
  });

  testWidgets('sell through current cart confirmation receipt and back', (
    tester,
  ) async {
    final sales = SaleTestSaleService();
    final payments = SaleTestPaymentService();
    final ctr = Get.put<SaleController>(
      NavigationSaleController(sales, payments),
      permanent: true,
    );
    ctr.categories.add({
      'name': 'Drinks',
      'products': [saleProductJson(1, 'Water')],
    });
    ctr.customers.add({'id': 1, 'name': 'Dara'});
    ctr.selectCustomer(ctr.customers.first);
    ctr.paymentTypes.add({'id': 1, 'name': 'Cash'});
    ctr.selectedPaymentType.value = ctr.paymentTypes.first;
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light(),
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        initialRoute: '/home',
        builder: (context, child) =>
            DesktopAppShell(route: Get.currentRoute, child: child!),
        getPages: [
          GetPage(
            name: '/home',
            page: () => Scaffold(
              body: TextButton(
                onPressed: () => Get.toNamed('/sale'),
                child: const Text('Quick sale'),
              ),
            ),
          ),
          GetPage(name: '/sale', page: () => SaleScreen()),
          GetPage(name: '/current-sale', page: () => CurrentSaleWidget()),
          GetPage(
            name: '/payment-success',
            page: () => const PaymentSuccessWidget(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick sale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Water'));
    await tester.pump();
    await tester.tap(find.byType(PaymentFooterWidget));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/current-sale');
    expect(find.byType(CustomAppBar), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(ctr.totalItems, 1);
    await tester.tap(find.byType(PaymentFooterWidget));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Payment'));
    await tester.tap(find.text('Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/payment-success');
    expect(sales.createCalls, hasLength(1));
    expect(sales.createCalls.single['customer_id'], 1);
    expect(payments.createCalls, isEmpty);
    await tester.ensureVisible(find.text('Back to Sale'));
    await tester.tap(find.text('Back to Sale'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/sale');
    expect(ctr.totalItems, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'immediate transition Back to Sale reuses a live sale controller',
    (tester) async {
      LifecycleSaleController.created = 0;
      final sales = SaleTestSaleService()
        ..categories = [
          {
            'name': 'Drinks',
            'products': [saleProductJson(1, 'Water')],
          },
        ];
      final payments = SaleTestPaymentService();
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light(),
          translations: AppTranslation(),
          locale: const Locale('en', 'US'),
          transitionDuration: Duration.zero,
          defaultTransition: Transition.noTransition,
          initialRoute: '/home',
          getPages: [
            GetPage(
              name: '/home',
              page: () => Scaffold(
                body: TextButton(
                  onPressed: () => Get.toNamed('/sale'),
                  child: const Text('Quick sale'),
                ),
              ),
            ),
            GetPage(
              name: '/sale',
              binding: LifecycleSaleBinding(sales, payments),
              page: () => SaleScreen(),
            ),
            GetPage(name: '/current-sale', page: () => CurrentSaleWidget()),
            GetPage(
              name: '/payment-success',
              page: () => const PaymentSuccessWidget(),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quick sale'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Water'));
      await tester.pump();
      await tester.tap(find.byType(PaymentFooterWidget));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Payment'));
      await tester.tap(find.text('Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/payment-success');
      final firstController = Get.find<SaleController>();

      await tester.ensureVisible(find.text('Back to Sale'));
      await tester.tap(find.text('Back to Sale'));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/sale');
      expect(identical(Get.find<SaleController>(), firstController), isTrue);
      expect(firstController.isClosed, isFalse);
      expect(LifecycleSaleController.created, 1);

      await tester.tap(find.text('Water'));
      await tester.pump();
      await tester.tap(find.byType(PaymentFooterWidget));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/current-sale');
      final paymentButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Payment'),
      );
      expect(paymentButton.onPressed, isNotNull);
      expect(firstController.canCheckout, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('repeated sales work after back and after Back to Sale', (
    tester,
  ) async {
    LifecycleSaleController.created = 0;
    final sales = SaleTestSaleService()
      ..categories = [
        {
          'name': 'Drinks',
          'products': [saleProductJson(1, 'Water')],
        },
      ];
    final payments = SaleTestPaymentService();
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light(),
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        initialRoute: '/home',
        getPages: [
          GetPage(
            name: '/home',
            page: () => Scaffold(
              body: TextButton(
                onPressed: () => Get.toNamed('/sale'),
                child: const Text('Quick sale'),
              ),
            ),
          ),
          GetPage(
            name: '/sale',
            binding: LifecycleSaleBinding(sales, payments),
            page: () => SaleScreen(),
          ),
          GetPage(name: '/current-sale', page: () => CurrentSaleWidget()),
          GetPage(
            name: '/payment-success',
            page: () => const PaymentSuccessWidget(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick sale'));
    await tester.pumpAndSettle();

    Future<void> completeSale() async {
      await tester.tap(find.text('Water'));
      await tester.pump();
      await tester.tap(find.byType(PaymentFooterWidget));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/current-sale');
      await tester.ensureVisible(find.text('Payment'));
      await tester.tap(find.text('Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(Get.currentRoute, '/payment-success');
    }

    await completeSale();
    expect(sales.createCalls, hasLength(1));
    final firstController = Get.find<SaleController>();

    // Hardware back pops the receipt and reuses the controller under /sale.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/sale');
    expect(identical(Get.find<SaleController>(), firstController), isTrue);
    expect(firstController.selectedPaymentType.value, isNotNull);

    await completeSale();
    expect(sales.createCalls, hasLength(2));

    // Back to Sale returns to the existing sale route without rebuilding it.
    await tester.ensureVisible(find.text('Back to Sale'));
    await tester.tap(find.text('Back to Sale'));
    await tester.pumpAndSettle();
    expect(Get.currentRoute, '/sale');
    expect(identical(Get.find<SaleController>(), firstController), isTrue);
    expect(firstController.isClosed, isFalse);
    expect(LifecycleSaleController.created, 1);

    await completeSale();
    expect(sales.createCalls, hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
