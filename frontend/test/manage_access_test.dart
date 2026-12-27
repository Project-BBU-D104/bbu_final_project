import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/manage_controller.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/manage/manage_screen.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:get/get.dart';

class FakeStorageService implements IStorageService {
  String role = 'cashier';

  @override
  Map<String, dynamic> get lastUserLoginRead => {
    'token': 'token',
    'user': {'id': 1, 'role': role},
  };

  @override
  String get currentUserRole => role;

  @override
  bool hasRole(String role) =>
      currentUserRole.trim().toLowerCase() == role.trim().toLowerCase();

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
  Future<void> lastUserLoginWrite({required Map<String, dynamic> data}) async {}

  @override
  Future<void> lastUserLoginRemove() async {}
}

Widget app() {
  return GetMaterialApp(
    initialRoute: '/',
    getPages: [
      GetPage(name: '/', page: () => ManageScreen()),
      GetPage(
        name: AppRoutes.saleList,
        page: () => const Scaffold(body: Text('sale list page')),
      ),
      GetPage(
        name: AppRoutes.warehouse,
        page: () => const Scaffold(body: Text('warehouse page')),
      ),
    ],
  );
}

List<String> visibleItemTitles(ManageController controller) {
  return [
    for (final section in controller.accessibleSections)
      for (final item in section['items'] as List) item['title'] as String,
  ];
}

Future<void> tapTile(WidgetTester tester, String title) async {
  final tile = find.text(title);
  expect(tile, findsWidgets);
  await tester.ensureVisible(tile.first);
  await tester.pumpAndSettle();
  await tester.tap(tile.first);
  await tester.pumpAndSettle();
}

void main() {
  final fake = FakeStorageService();

  setUpAll(() {
    locator.registerSingleton<IStorageService>(fake);
  });

  tearDown(() {
    Get.reset();
  });

  // Sale Payment and Warehouse Stock are intentionally hidden from the
  // Manage menu for every role.
  const hiddenTiles = ['Sale Payment', 'Warehouse Stock'];
  const auditLogRoles = {'admin', 'owner', 'supervisor'};

  for (final role in [
    'cashier',
    'stock manager',
    'supervisor',
    'admin',
    'owner',
  ]) {
    test('$role sees only the allowed Manage tiles', () {
      fake.role = role;
      final controller = ManageController();

      final titles = visibleItemTitles(controller);
      final sectionTitles = controller.accessibleSections
          .map((section) => section['title'])
          .toList();

      for (final title in hiddenTiles) {
        expect(titles, isNot(contains(title)));
      }
      expect(
        titles.contains('Audit Logs'),
        auditLogRoles.contains(role),
        reason: 'Audit Logs visibility for $role',
      );
      expect(
        sectionTitles,
        auditLogRoles.contains(role)
            ? contains('History Management')
            : isNot(contains('History Management')),
      );
      expect(
        titles.contains('Customer'),
        role == 'cashier' || role == 'admin' || role == 'owner',
        reason: 'Customer visibility for $role',
      );
    });
  }

  test('cashier sees sale tiles but not stock tiles', () {
    fake.role = 'cashier';
    final controller = ManageController();

    final titles = visibleItemTitles(controller);

    expect(titles, contains('Sale List'));
    expect(titles, contains('Sale'));
    expect(titles, isNot(contains('Warehouse')));
    expect(titles, isNot(contains('Stock Adjustment')));
  });

  test('stock manager sees stock tiles but not sale tiles', () {
    fake.role = 'stock manager';
    final controller = ManageController();

    final titles = visibleItemTitles(controller);

    expect(titles, contains('Warehouse'));
    expect(titles, contains('Stock Adjustment'));
    expect(titles, isNot(contains('Sale List')));
  });

  testWidgets('cashier taps Sale List tile to navigate', (tester) async {
    fake.role = 'cashier';
    await tester.pumpWidget(app());

    await tapTile(tester, 'Sale List');
    expect(Get.currentRoute, AppRoutes.saleList);
  });

  testWidgets('stock manager taps Warehouse tile to navigate', (tester) async {
    fake.role = 'stock manager';
    await tester.pumpWidget(app());

    await tapTile(tester, 'Warehouse');
    expect(Get.currentRoute, AppRoutes.warehouse);
  });
}
