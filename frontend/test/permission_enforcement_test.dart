// ignore_for_file: must_call_super

import 'dart:convert';

import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/customer_controller.dart';
import 'package:frontend/controllers/home_controller.dart';
import 'package:frontend/controllers/report_controller.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/controllers/unit_controller.dart';
import 'package:frontend/controllers/warehouse_stock_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/customer/customer_screen.dart';
import 'package:frontend/screen/customer/widget/add_customer_widget.dart';
import 'package:frontend/screen/home/home_screen.dart';
import 'package:frontend/screen/sale/widget/select_customer_card_widget.dart';
import 'package:frontend/screen/stock/warehouse_stock/widget/warehouse_stock_card_widget.dart';
import 'package:frontend/screen/unit/unit_screen.dart';
import 'package:frontend/screen/unit/widget/edit_unit_widget.dart';
import 'package:frontend/screen/unit/widget/unit_table_widget.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/main_service/home_service.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:get/get.dart';

import 'customer_test_support.dart';
import 'unit_test_support.dart';
import 'warehouse_stock_test_support.dart';

class _TestStorage implements IStorageService {
  Map<String, dynamic> login = {
    'token': 'token',
    'token_type': 'bearer',
    'user': {
      'id': 1,
      'role': 'Custom',
      'permissions': <String, dynamic>{},
    },
  };

  void setPermissions(Map<String, dynamic> permissions, {String? role}) {
    final user = Map<String, dynamic>.from(login['user'] as Map);
    user['permissions'] = permissions;
    if (role != null) user['role'] = role;
    login = {...login, 'user': user};
  }

  @override
  Map<String, dynamic> get lastUserLoginRead => login;
  @override
  String get currentUserRole {
    final role = login['user']['role'];
    return role is Map ? role['name']?.toString() ?? '' : role?.toString() ?? '';
  }

  @override
  bool hasRole(String role) =>
      currentUserRole.toLowerCase() == role.toLowerCase();
  @override
  T? readStorage<T>(StorageKey key) => null;
  @override
  Future<void> writeStorage(StorageKey key, dynamic value) async {}
  @override
  Future<void> removeStorage(StorageKey key) async {}
  @override
  Future<void> removeStorageMultiple(List<StorageKey> keys) async {}
  @override
  Future<void> appStartUpWrite({required String route}) async {}
  @override
  String get appStartUpRead => '';
  @override
  Future<void> lastUserLoginWrite({required Map<String, dynamic> data}) async {
    login = data;
  }

  @override
  Future<void> lastUserLoginRemove() async {}
}

class _NoopSaleController extends SaleController {
  @override
  void onInit() {}
}

class _FakeHomeService extends HomeService {
  @override
  Future<dynamic> getRecentSales() async => [];
  @override
  Future<dynamic> getRecentPrucases() async => [];
}

String _validToken() {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'exp':
            DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000,
      }),
    ),
  );
  return 'header.$payload.signature';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _TestStorage storage;

  setUpAll(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    storage = _TestStorage();
    locator.registerSingleton<IStorageService>(storage);
  });
  tearDownAll(() => locator.reset());

  setUp(() {
    Get.testMode = true;
    storage.login = {
      'token': 'token',
      'token_type': 'bearer',
      'user': {
        'id': 1,
        'role': 'Custom',
        'permissions': <String, dynamic>{},
      },
    };
  });
  tearDown(Get.reset);

  testWidgets('unit table row tap stays inert for view-only unit access', (
    tester,
  ) async {
    storage.setPermissions({'unit': 'view'});
    final controller = UnitController(service: FakeUnitService());
    await controller.getUnitList();
    Get.put<UnitController>(controller);

    await pumpUnitHost(
      tester,
      home: UnitScreen(),
      size: const Size(1440, 900),
    );
    expect(find.byType(UnitTableWidget), findsOneWidget);
    expect(find.byTooltip('Edit'), findsNothing);

    await tester.tap(find.text('Kilogram'));
    await tester.pumpAndSettle();
    expect(find.byType(EditUnitWidget), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sale customer picker hides and blocks Add Customer for view', (
    tester,
  ) async {
    storage.setPermissions({'sale': 'edit', 'customer': 'view'});
    final sale = Get.put<SaleController>(_NoopSaleController());
    sale.customerMode.value = SaleCustomerMode.reseller;
    final customerService = FakeCustomerService()..items = [];
    final customers = Get.put<CustomerController>(
      CustomerController(service: customerService),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        theme: AppTheme.light(),
        home: Scaffold(body: SelectCustomerCardWidget()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select reseller customer'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Add Customer')),
      findsNothing,
    );

    await customers.addCustomer(tester.element(sheet));
    await tester.pumpAndSettle();
    expect(find.byType(AddCustomerWidget), findsNothing);
    expect(customerService.createCalls, 0);
  });

  test('stored permissions without report cannot access report routes', () {
    storage.setPermissions({});
    expect(RoleAccess.canView('report'), isFalse);
    for (final route in [
      AppRoutes.saleReport,
      AppRoutes.salePaymentReport,
      AppRoutes.purchaseReport,
      AppRoutes.purchasePaymentReport,
      AppRoutes.stockLedgerReport,
      AppRoutes.profitAndLossReport,
    ]) {
      expect(RoleAccess.canAccessRoute(route), isFalse, reason: route);
    }
    expect(RoleAccess.canAccessRoute('/unknown-route'), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.home), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.login), isTrue);

    storage.setPermissions({'report': 'view'});
    expect(RoleAccess.canAccessRoute(AppRoutes.saleReport), isTrue);
  });

  testWidgets('ReportController.goTo is blocked without report permission', (
    tester,
  ) async {
    storage.setPermissions({});
    final report = Get.put(ReportController());
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: const Scaffold(body: Text('Home')),
        getPages: [
          GetPage(
            name: AppRoutes.saleReport,
            page: () => const Scaffold(body: Text('Sale report page')),
          ),
        ],
      ),
    );

    report.goTo(AppRoutes.saleReport);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, isNot(AppRoutes.saleReport));
    expect(find.text('Access denied'), findsOneWidget);
    Get.closeAllSnackbars();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    storage.setPermissions({'report': 'view'});
    report.goTo(AppRoutes.saleReport);
    await tester.pumpAndSettle();
    expect(Get.currentRoute, AppRoutes.saleReport);
    expect(find.text('Sale report page'), findsOneWidget);
  });

  testWidgets('dashboard and report tabs are hidden without report access', (
    tester,
  ) async {
    storage.setPermissions({'sale': 'view', 'purchase': 'view'});
    Get.put<HomeController>(HomeController(homeService: _FakeHomeService()));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: HomeScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Report'), findsNothing);
    expect(find.text('Recent Sale Order'), findsOneWidget);
    expect(find.text('Recent Purchase Order'), findsOneWidget);
  });

  testWidgets('warehouse stock actions follow transfer/adjust permissions', (
    tester,
  ) async {
    Get.put(WarehouseStockController(service: FakeWarehouseStockService()));
    storage.setPermissions({'warehouse': 'view', 'stock_transfer': 'edit'});
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: Scaffold(
          body: WarehouseStockCardWidget(
            warehouseStock: warehouseStockJson(1, qty: 10),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    expect(find.text('Stock Transfer'), findsOneWidget);
    expect(find.text('Stock Adjustment'), findsNothing);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('warehouse edit without stock actions renders no empty menu', (
    tester,
  ) async {
    Get.put(WarehouseStockController(service: FakeWarehouseStockService()));
    storage.setPermissions({'warehouse': 'edit'});
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: Scaffold(
          body: WarehouseStockCardWidget(
            warehouseStock: warehouseStockJson(1, qty: 10),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byTooltip('Actions'), findsNothing);
  });

  test('refreshing stored permissions updates RoleAccess without logout', () async {
    storage.login = {
      'token': _validToken(),
      'token_type': 'bearer',
      'user': {
        'id': 1,
        'role': 'Cashier',
        'permissions': <String, dynamic>{},
      },
    };
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);

    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(), 'http://test/profile/me');
      return http.Response(
        jsonEncode({
          'role': 'Admin',
          'permissions': {'role': 'full', 'user': 'full', 'report': 'view'},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final service = ProfileService(
      api: ApiService(
        client: client,
        baseUrl: 'http://test',
        onUnauthorized: () {},
      ),
      storageService: storage,
    );

    await service.refreshStoredPermissionsIfValid();

    expect(RoleAccess.canAccessRoute(AppRoutes.role), isTrue);
    expect(RoleAccess.canFull('role'), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.saleReport), isTrue);
    expect(storage.login['token'], isNotEmpty);
    expect(storage.login['token_type'], 'bearer');
  });

  testWidgets('customer view-only empty state is neutral and has no add', (
    tester,
  ) async {
    storage.setPermissions({'customer': 'view'});
    final service = FakeCustomerService()..items = [];
    final controller = CustomerController(service: service);
    await controller.getCustomers();
    Get.put<CustomerController>(controller);

    await pumpCustomerHost(tester, home: CustomerScreen());
    expect(find.text('No customers yet'), findsOneWidget);
    expect(
      find.text('Try a different search or clear the filter.'),
      findsNothing,
    );
    expect(find.byTooltip('Add Customer'), findsNothing);
    expect(find.byType(CustomerScreen), findsOneWidget);
  });
}
