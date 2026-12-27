import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/product_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/screen/product/product_screen.dart';
import 'package:frontend/screen/product/widget/filter_widget.dart';
import 'package:frontend/screen/product/widget/product_card_detail_widget.dart';
import 'package:frontend/screen/product/widget/product_card_widget.dart';
import 'package:frontend/screen/product/widget/product_form_widget.dart';
import 'package:frontend/screen/product/widget/product_table_widget.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/utils/date_formatter.dart';
import 'package:frontend/widget/app_cached_image.dart';
import 'package:frontend/widget/search_widget.dart';
import 'package:get/get.dart';

import 'product_test_support.dart';
import 'profile_widget_test.dart' show FakeStorageService;

class _TestStorage extends FakeStorageService {
  String role = 'Admin';

  @override
  String get currentUserRole => role;

  @override
  bool hasRole(String role) =>
      currentUserRole.trim().toLowerCase() == role.trim().toLowerCase();
}

/// Fails getProducts on demand while keeping already-loaded items.
class _FlakyProductService extends FakeProductService {
  _FlakyProductService(super.items);

  bool fail = false;

  @override
  Future<dynamic> getProducts() async {
    if (fail) {
      getCalls++;
      throw Exception('network down');
    }
    return super.getProducts();
  }
}

/// Records delete calls and edit-fetch ids for the detail action tests.
class _RecordingProductService extends FakeProductService {
  _RecordingProductService(super.items);

  int deleteCalls = 0;
  int? lastFetchedId;

  @override
  Future<dynamic> deleteProduct(int id) async {
    deleteCalls++;
    return super.deleteProduct(id);
  }

  @override
  Future<dynamic> getProductById(int id) async {
    lastFetchedId = id;
    return super.getProductById(id);
  }
}

/// Mounts ProductScreen on a GetMaterialApp with the Home-group theme, locale,
/// and shell setup. Seeds the static product cache through the fake service
/// before mounting so each pump is independent of prior cache contents.
Future<ProductController> pumpProductScreen(
  WidgetTester tester, {
  required FakeProductService service,
  Size size = const Size(390, 844),
  bool dark = false,
  bool khmer = false,
  double scale = 1,
  bool shell = false,
  bool realDetail = false,
  void Function(Object? arguments)? onDetail,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final family = khmer ? 'NotoSansKhmer' : 'NotoSans';
  final controller = ProductController(service: service);
  await controller.getProducts(showLoading: false);
  Get.put(controller);

  await tester.pumpWidget(
    GetMaterialApp(
      debugShowCheckedModeBanner: false,
      translations: AppTranslation(),
      locale: khmer ? const Locale('km', 'KH') : const Locale('en', 'US'),
      theme: dark
          ? AppTheme.dark(fontFamily: family)
          : AppTheme.light(fontFamily: family),
      defaultTransition: Transition.noTransition,
      getPages: [
        GetPage(
          name: AppRoutes.productCardDetail,
          page: () {
            onDetail?.call(Get.arguments);
            return realDetail
                ? ProductCardDetailWidget()
                : const Scaffold(body: Text('detail-stub'));
          },
        ),
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: shell
            ? DesktopAppShell(route: AppRoutes.product, child: child!)
            : child!,
      ),
      home: ProductScreen(),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

List<Map<String, dynamic>> twoProducts() => [
  productFixture(1, 'Water'),
  productFixture(2, 'Milk'),
];

void main() {
  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    locator.registerSingleton<IStorageService>(_TestStorage());
    for (final font in ['NotoSans', 'NotoSansKhmer', 'MaterialIcons-Regular']) {
      final icons = font == 'MaterialIcons-Regular';
      await (FontLoader(icons ? 'MaterialIcons' : font)
            ..addFont(rootBundle.load('fonts/$font.${icons ? 'otf' : 'ttf'}')))
          .load();
    }
  });

  setUp(() {
    Get.testMode = true;
    (locator<IStorageService>() as _TestStorage).role = 'Admin';
  });
  tearDown(Get.reset);

  test('canWrite is limited to Admin and Stock Manager', () {
    final c = ProductController(service: FakeProductService([]));
    final s = locator<IStorageService>() as _TestStorage;
    for (final role in ['Admin', 'Stock Manager']) {
      s.role = role;
      expect(c.canWrite, isTrue, reason: role);
    }
    for (final role in ['Supervisor', 'Cashier']) {
      s.role = role;
      expect(c.canWrite, isFalse, reason: role);
    }
  });

  testWidgets('cashier sees product list and detail read-only', (tester) async {
    (locator<IStorageService>() as _TestStorage).role = 'Cashier';
    seedProductLookups();
    final service = _RecordingProductService(twoProducts());
    final controller = await pumpProductScreen(
      tester,
      service: service,
      realDetail: true,
    );

    expect(find.byTooltip('Add Product'), findsNothing);
    expect(find.byType(ProductCardWidget), findsWidgets);
    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();

    final detail = find.byType(ProductCardDetailWidget);
    expect(detail, findsOneWidget);
    expect(
      find.descendant(of: detail, matching: find.text('Product Information')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detail, matching: find.text('Delete')),
      findsNothing,
    );
    expect(
      find.descendant(of: detail, matching: find.text('Edit')),
      findsNothing,
    );

    final context = tester.element(detail);
    controller.addProduct(context);
    await tester.pumpAndSettle();
    expect(find.byType(ProductFormWidget), findsNothing);
    await controller.onEditProduct(1, context);
    await tester.pumpAndSettle();
    expect(find.byType(ProductFormWidget), findsNothing);
    await controller.onSaveProduct(context);
    await controller.onUpdateProduct(1, context);
    controller.onDeleteProduct(1, context);
    await tester.pumpAndSettle();
    expect(find.text('Ok'), findsNothing);
    expect(service.createCalls, 0);
    expect(service.updateCalls, 0);
    expect(service.deleteCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product list adapts to available width', (tester) async {
    // Available content width = view width - 2 * outer padding (32 at >= 600).
    // 863 -> 799 available: cards. 864 -> 800 available: table.
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(863, 844),
    );
    expect(find.byType(ProductCardWidget), findsWidgets);
    expect(find.byType(ProductTableWidget), findsNothing);
    expect(tester.takeException(), isNull);

    Get.reset();
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(864, 844),
    );
    expect(find.byType(ProductTableWidget), findsWidgets);
    expect(find.byType(ProductCardWidget), findsNothing);
    expect(tester.takeException(), isNull);

    // Mobile under the desktop shell: sidebar hidden, cards shown.
    Get.reset();
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(390, 844),
      shell: true,
    );
    expect(find.byType(ProductCardWidget), findsWidgets);
    expect(find.byType(SearchWidget), findsOneWidget);
    expect(find.byType(FilterWidget), findsNWidgets(2));
    expect(find.byTooltip('Add Product'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Product'), findsNothing);
    expect(tester.takeException(), isNull);

    // Desktop under the shell: persistent sidebar plus table presentation.
    Get.reset();
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(1440, 900),
      shell: true,
    );
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(ProductTableWidget), findsWidgets);
    expect(find.byType(SearchWidget), findsOneWidget);
    expect(find.byType(FilterWidget), findsNWidgets(2));
    expect(find.byTooltip('Add Product'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Product'), findsNothing);
    expect(tester.takeException(), isNull);

    // Narrow, Khmer, 200% text scaling: controls stay reachable, no overflow.
    Get.reset();
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(390, 844),
      khmer: true,
      scale: 2,
      shell: true,
    );
    expect(find.byType(SearchWidget), findsOneWidget);
    expect(find.byType(FilterWidget), findsNWidgets(2));
    expect(find.byTooltip('Add Product'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search and add share a row without refresh or item count', (
    tester,
  ) async {
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(390, 844),
    );
    final search = tester.getRect(find.byType(TextField));
    final add = tester.getRect(find.byTooltip('Add Product'));
    expect(add.left, greaterThan(search.right));
    expect(add.center.dy, closeTo(search.center.dy, 0.1));
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Product'), findsNothing);
    expect(
      find.text('Manage products, barcodes, prices, and stock.'),
      findsNothing,
    );
    expect(find.text('2 Products'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop product header shows only the title', (tester) async {
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(1440, 900),
      shell: true,
    );
    expect(find.text('Products'), findsOneWidget);
    expect(find.byType(AppPageHeader), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Add Product'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(
      find.text('Manage products, barcodes, prices, and stock.'),
      findsNothing,
    );
    expect(find.text('2 Products'), findsNothing);
  });

  testWidgets('loading error empty and no-match states are distinct', (
    tester,
  ) async {
    seedProductLookups();
    final controller = await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
    );
    controller.loadError.value = 'network down';
    await tester.pumpAndSettle();
    expect(find.text('Could not load products'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Water'), findsOneWidget);

    controller.loadError.value = '';
    controller.searchProduct('missing');
    await tester.pumpAndSettle();
    expect(find.text('No products found'), findsOneWidget);

    controller.searchProduct('');
    controller.products.clear();
    await tester.pumpAndSettle();
    expect(find.text('No products available'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
  });

  testWidgets('list cards show the image and name and hide secondary content', (
    tester,
  ) async {
    final preview = productFixture(1, 'Water')
      ..['description'] = 'Water description'
      ..['created_at'] = '2025-01-02T08:00:00';
    await pumpProductScreen(
      tester,
      service: FakeProductService([preview, productFixture(2, 'Milk')]),
      size: const Size(390, 844),
    );
    expect(find.text('Water'), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Water description'), findsNothing);
    expect(find.text('Barcode: 111'), findsNothing);
    expect(find.text('Stock: 2'), findsOneWidget);
    expect(find.text('Stock: 4'), findsOneWidget);
    expect(find.byType(AppCachedImage), findsNWidgets(2));
    expect(
      find.text(DateFormatter.formatDate(DateTime.parse('2025-01-02T08:00:00'))),
      findsNothing,
    );
    final title = tester.widget<Text>(find.text('Water'));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    expect(find.byTooltip('Water'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The desktop table still handles missing and malformed dates safely.
    Get.reset();
    await pumpProductScreen(
      tester,
      service: FakeProductService([
        productFixture(1, 'Water')..remove('created_at'),
        productFixture(2, 'Milk')..['created_at'] = 'not-a-date',
      ]),
      size: const Size(1440, 900),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('-'), findsWidgets);
    expect(find.byType(AppCachedImage), findsWidgets);
    expect(
      find.text(CurrencyFormatter.format(1.5, {'symbol': r'$', 'code': 'USD'})),
      findsOneWidget,
    );
  });

  testWidgets('refresh failure retains products and retry', (tester) async {
    final service = _FlakyProductService(twoProducts());
    final controller = await pumpProductScreen(
      tester,
      service: service,
      size: const Size(390, 844),
    );
    expect(find.text('Water'), findsOneWidget);

    service.fail = true;
    final callsBefore = service.getCalls;
    await controller.getProducts();
    await tester.pumpAndSettle();
    // Let the error snackbar finish so it cannot intercept the Retry tap.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Water'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(service.getCalls, greaterThan(callsBefore));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('warehouse filter selects products and All resets it', (
    tester,
  ) async {
    seedProductLookups();
    final products = twoProducts();
    products.first['warehouse'] = {'id': 1, 'name': 'Main'};
    final controller = await pumpProductScreen(
      tester,
      service: FakeProductService(products),
    );
    await tester.tap(find.widgetWithText(FilterWidget, 'Warehouse'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Main'));
    await tester.pumpAndSettle();
    expect(controller.filteredItems.map((item) => item['name']), ['Water']);
    await tester.tap(find.widgetWithText(FilterWidget, 'Main'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'All'));
    await tester.pumpAndSettle();
    expect(controller.filteredItems, hasLength(2));
  });

  testWidgets('category sheet and search use dark surfaces', (tester) async {
    await pumpProductScreen(
      tester,
      service: FakeProductService([
        productFixture(1, 'Water'),
        productFixture(2, 'Bread', category: 'Bakery'),
      ]),
      size: const Size(390, 844),
      dark: true,
    );

    final theme = Theme.of(tester.element(find.byType(SearchWidget)));

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.fillColor, isNull);
    expect(theme.inputDecorationTheme.filled, isTrue);
    expect(
      theme.inputDecorationTheme.fillColor,
      Color.alphaBlend(
        theme.colorScheme.onSurface.withValues(alpha: AppTokens.controlAlpha),
        theme.cardColor,
      ),
    );
    await tester.tap(find.widgetWithText(FilterWidget, 'Category'));
    await tester.pumpAndSettle();

    final title = find.text('Filter by Category');
    expect(title, findsOneWidget);
    final sheetMaterial = tester.widget<Material>(
      find.ancestor(of: title, matching: find.byType(Material)).first,
    );
    expect(sheetMaterial.color, theme.colorScheme.surface);
    expect(
      tester.widget<Text>(title).style?.color,
      theme.colorScheme.onSurface,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('products activate by keyboard and controls are labeled', (
    tester,
  ) async {
    final water = productFixture(1, 'Water');
    Object? detailArgs;
    await pumpProductScreen(
      tester,
      service: FakeProductService([water, productFixture(2, 'Milk')]),
      size: const Size(390, 844),
      onDetail: (arguments) => detailArgs = arguments,
    );

    expect(find.byTooltip('Add Product'), findsOneWidget);
    expect(find.text('Add Product'), findsNothing);
    expect(find.byTooltip('Scan Barcode'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wa');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final handle = tester.ensureSemantics();
    final filterSemantics = tester.getSemantics(
      find.widgetWithText(FilterWidget, 'Category'),
    );
    expect(filterSemantics.flagsCollection.isButton, isTrue);
    expect(filterSemantics.label, isNotEmpty);
    handle.dispose();

    // Focus the first product card and activate it with Enter.
    final inkwell = find.descendant(
      of: find.byType(ProductCardWidget).first,
      matching: find.byType(InkWell),
    );
    expect(inkwell, findsOneWidget);
    Focus.of(tester.element(inkwell)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(detailArgs, same(water));
    expect(Get.currentRoute, AppRoutes.productCardDetail);
  });

  testWidgets('product list meets Android tap-target guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpProductScreen(
      tester,
      service: FakeProductService(twoProducts()),
      size: const Size(390, 844),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('product detail', () {
    const longName =
        'Premium Imported Sparkling Mineral Water Family Size 1500ml';
    const longBarcode = '12345678901234567890';

    Map<String, dynamic> longProduct() =>
        productFixture(1, longName)..['barcode'] = longBarcode;

    Future<ThemeData> openDetail(
      WidgetTester tester,
      Size size, {
      bool dark = false,
      bool khmer = false,
      double scale = 1,
    }) async {
      // Unmount the previous GetMaterialApp before resetting GetX, otherwise
      // its deferred teardown clears the freshly registered controller.
      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
      await pumpProductScreen(
        tester,
        service: _RecordingProductService([
          longProduct(),
          productFixture(2, 'Milk'),
        ]),
        size: size,
        dark: dark,
        khmer: khmer,
        scale: scale,
        realDetail: true,
      );
      await tester.tap(find.text(longName));
      await tester.pumpAndSettle();
      return Theme.of(tester.element(find.byType(ProductCardDetailWidget)));
    }

    testWidgets('detail reflows long translated content', (tester) async {
      final detail = find.byType(ProductCardDetailWidget);

      Rect imageRect() => tester.getRect(
        find
            .descendant(of: detail, matching: find.byType(AppCachedImage))
            .first,
      );
      Rect infoRect() => tester.getRect(
        find.descendant(of: detail, matching: find.text('Product Information')),
      );

      // 899 pixels of available detail width: image stacks above information.
      await openDetail(tester, const Size(963, 900));
      expect(infoRect().top, greaterThanOrEqualTo(imageRect().bottom));
      expect(
        find.descendant(of: detail, matching: find.byType(Card)),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);

      // 900 pixels: image beside information.
      await openDetail(tester, const Size(964, 900));
      expect(infoRect().left, greaterThanOrEqualTo(imageRect().right));
      expect(tester.takeException(), isNull);

      // Themed surfaces follow the active theme.
      var theme = Theme.of(tester.element(detail));
      final card = tester.widget<Card>(
        find.descendant(of: detail, matching: find.byType(Card)).first,
      );
      expect(card.color, theme.cardColor);
      var scaffold = tester.widget<Scaffold>(
        find.descendant(of: detail, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.backgroundColor, theme.scaffoldBackgroundColor);

      // Long values stay fully readable, not ellipsized.
      final nameFinder = find.descendant(
        of: detail,
        matching: find.text(longName),
      );
      expect(nameFinder, findsOneWidget);
      expect(tester.widget<Text>(nameFinder).maxLines, isNull);
      final barcodeFinder = find.descendant(
        of: detail,
        matching: find.text(longBarcode),
      );
      expect(barcodeFinder, findsOneWidget);
      expect(tester.widget<Text>(barcodeFinder).maxLines, isNull);

      // Dark, Khmer, 200% scaling on a narrow screen: nothing overflows and
      // the footer actions stay reachable.
      theme = await openDetail(
        tester,
        const Size(390, 844),
        dark: true,
        khmer: true,
        scale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(of: detail, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.byType(OutlinedButton)),
        findsOneWidget,
      );
      scaffold = tester.widget<Scaffold>(
        find.descendant(of: detail, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.backgroundColor, theme.scaffoldBackgroundColor);
      final khmerName = find.descendant(
        of: detail,
        matching: find.text(longName),
      );
      expect(khmerName, findsOneWidget);
      expect(tester.widget<Text>(khmerName).maxLines, isNull);
    });

    testWidgets('detail shows total stock and stock by warehouse', (
      tester,
    ) async {
      final product = productFixture(1, 'Water')
        ..['stock_qty'] = 7
        ..['stock_by_warehouse'] = [
          {'warehouse_id': 1, 'warehouse_name': 'Main', 'qty': 5},
          {'warehouse_id': 2, 'warehouse_name': 'Branch', 'qty': 2},
          {'warehouse_id': 3, 'warehouse_name': 'Reserve', 'qty': 0},
        ];
      await pumpProductScreen(
        tester,
        service: _RecordingProductService([product]),
        size: const Size(390, 844),
        realDetail: true,
      );
      await tester.tap(find.text('Water'));
      await tester.pumpAndSettle();

      final detail = find.byType(ProductCardDetailWidget);
      expect(
        find.descendant(
          of: detail,
          matching: find.text('Stock by Warehouse'),
        ),
        findsOneWidget,
      );
      expect(find.text('Total stock: 7'), findsOneWidget);
      expect(find.text('Main'), findsOneWidget);
      expect(find.text('Branch'), findsOneWidget);
      expect(find.text('Reserve'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(
        find.descendant(
          of: detail,
          matching: find.text('No warehouse stock available'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail tolerates absent optional fields', (tester) async {
      final product = productFixture(1, 'Water')
        ..['unit'] = null
        ..['category'] = null
        ..['currency'] = null
        ..['photo'] = null
        ..['description'] = null
        ..['created_at'] = null
        ..['stock_by_warehouse'] = null;

      await pumpProductScreen(
        tester,
        service: _RecordingProductService([product]),
        size: const Size(390, 844),
        realDetail: true,
      );
      await tester.tap(find.text('Water'));
      await tester.pumpAndSettle();

      final detail = find.byType(ProductCardDetailWidget);
      final theme = Theme.of(tester.element(detail));
      expect(tester.takeException(), isNull);
      // Unit and category fall back to '-'.
      expect(
        find.descendant(of: detail, matching: find.text('-')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: detail,
          matching: find.text(CurrencyFormatter.format(1.5, null)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.text('Description')),
        findsNothing,
      );
      expect(find.text('Total stock: 2'), findsOneWidget);
      expect(
        find.descendant(
          of: detail,
          matching: find.text('No warehouse stock available'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.byType(AppCachedImage)),
        findsWidgets,
      );
      final scaffold = tester.widget<Scaffold>(
        find.descendant(of: detail, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.backgroundColor, theme.scaffoldBackgroundColor);
    });

    testWidgets('detail actions preserve product navigation and confirmation', (
      tester,
    ) async {
      final product = productFixture(1, 'Water');
      final service = _RecordingProductService([
        product,
        productFixture(2, 'Milk'),
      ]);
      final controller = await pumpProductScreen(
        tester,
        service: service,
        size: const Size(390, 844),
        realDetail: true,
      );
      await tester.tap(find.text('Water'));
      await tester.pumpAndSettle();

      final detail = find.byType(ProductCardDetailWidget);
      expect(Get.find<ProductController>(), same(controller));
      expect(
        find.descendant(of: detail, matching: find.text('Water')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detail, matching: find.byType(AppCachedImage)),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);

      // Delete then Cancel sends no delete request and stays on detail.
      await tester.tap(
        find.descendant(of: detail, matching: find.text('Delete')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(service.deleteCalls, 0);
      expect(Get.currentRoute, AppRoutes.productCardDetail);

      // Edit fetches the same id and opens the shared form as a modal.
      seedProductLookups();
      await tester.tap(
        find.descendant(of: detail, matching: find.text('Edit')),
      );
      await tester.pumpAndSettle();
      expect(service.lastFetchedId, product['id']);
      expect(find.byType(ProductFormWidget), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(Get.currentRoute, AppRoutes.productCardDetail);
    });

    testWidgets('detail moves actions into the page header on desktop', (
      tester,
    ) async {
      final detail = find.byType(ProductCardDetailWidget);

      await pumpProductScreen(
        tester,
        service: FakeProductService(twoProducts()),
        size: const Size(390, 844),
        realDetail: true,
      );
      await tester.tap(find.text('Water'));
      await tester.pumpAndSettle();
      var scaffold = tester.widget<Scaffold>(
        find.descendant(of: detail, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.appBar, isNotNull);
      expect(scaffold.bottomNavigationBar, isNotNull);

      await tester.pumpWidget(const SizedBox.shrink());
      Get.reset();
      await pumpProductScreen(
        tester,
        service: FakeProductService(twoProducts()),
        size: const Size(1440, 900),
        shell: true,
        realDetail: true,
      );
      await tester.tap(find.text('Water'));
      await tester.pumpAndSettle();
      scaffold = tester.widget<Scaffold>(
        find.descendant(of: detail, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.appBar, isNull);
      expect(scaffold.bottomNavigationBar, isNull);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(
        find.descendant(of: detail, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
