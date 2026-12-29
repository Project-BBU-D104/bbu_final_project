import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/role/role_screen.dart';
import 'package:frontend/screen/role/widget/role_form_widget.dart';
import 'package:frontend/services/main_service/role_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/permission_editor.dart';
import 'package:get/get.dart';

class _PermissionStorage implements IStorageService {
  Map<String, dynamic> user = {
    'id': 1,
    'role': 'Cashier',
    'permissions': <String, dynamic>{},
  };

  @override
  Map<String, dynamic> get lastUserLoginRead => {'token': 't', 'user': user};
  @override
  String get currentUserRole => user['role']?.toString() ?? '';
  @override
  bool hasRole(String role) => currentUserRole.toLowerCase() == role.toLowerCase();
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

class _NoopRoles implements RoleService {
  @override
  Future<dynamic> getRoles() async => [];
  @override
  Future<dynamic> getRoleById(int id) async => {};
  @override
  Future<dynamic> createRole(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> updateRole(int id, Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> deleteRole(int id) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _PermissionStorage storage;

  setUp(() async {
    await locator.reset();
    storage = _PermissionStorage();
    locator.registerSingleton<IStorageService>(storage);
  });

  test('RoleAccess reads view/edit/full levels from login permissions', () {
    storage.user = {
      'id': 1,
      'role': 'Anything',
      'permissions': {
        'product': 'view',
        'sale': 'edit',
        'customer': 'full',
        'role': 'none',
      },
    };

    expect(RoleAccess.levelFor('product'), 'view');
    expect(RoleAccess.canView('product'), isTrue);
    expect(RoleAccess.canEdit('product'), isFalse);
    expect(RoleAccess.canFull('product'), isFalse);

    expect(RoleAccess.canEdit('sale'), isTrue);
    expect(RoleAccess.canFull('sale'), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.saleList), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.sale), isTrue);

    expect(RoleAccess.canFull('customer'), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.customer), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.product), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);
  });

  test('POS sale route requires edit while sale list only needs view', () {
    storage.user = {
      'id': 1,
      'role': 'Anything',
      'permissions': {'sale': 'view'},
    };
    expect(RoleAccess.canAccessRoute(AppRoutes.saleList), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.sale), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.salePayment), isFalse);
  });

  testWidgets('PermissionEditor reports the selected level', (tester) async {
    final changes = <(String, String?)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PermissionEditor(
              values: const {'product': 'view'},
              onChanged: (module, level) => changes.add((module, level)),
            ),
          ),
        ),
      ),
    );
    final productDropdown = find.byType(DropdownButton<String>).at(4);
    await tester.tap(productDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full permission').last);
    await tester.pumpAndSettle();
    expect(changes.last, ('product', 'full'));
  });

  test('role controller loads and clears permissions', () async {
    Get.testMode = true;
    final ctr = RoleController(service: _NoopRoles());
    ctr.loadPermissions({'product': 'view', 'sale': 'edit', 'role': 'none'});
    expect(ctr.permissions, {'product': 'view', 'sale': 'edit'});
    ctr.clearRole();
    expect(ctr.permissions, isEmpty);
    addTearDown(Get.reset);
  });

  testWidgets('role form submits selected permissions', (tester) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    final service = _RecordingRoles();
    final ctr = Get.put(RoleController(service: service));
    ctr.permissions['product'] = 'edit';
    await tester.pumpWidget(
      GetMaterialApp(home: Scaffold(body: RoleFormWidget())),
    );
    await tester.enterText(find.byType(TextFormField).first, 'Stock Clerk');
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.created?['permissions'], {'product': 'edit'});
  });

  testWidgets('view-only role cannot add or open role actions', (
    tester,
  ) async {
    Get.testMode = true;
    addTearDown(Get.reset);
    storage.user = {
      'id': 1,
      'role': 'Custom',
      'permissions': {'role': 'view'},
    };
    final service = _ListRoles();
    final ctr = Get.put(RoleController(service: service));
    await ctr.getRoles();
    expect(RoleAccess.canEdit('role'), isFalse);
    await tester.pumpWidget(GetMaterialApp(home: RoleScreen()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add Role'), findsNothing);
    expect(find.byTooltip('Actions'), findsNothing);
  });
}

class _ListRoles extends _NoopRoles {
  @override
  Future<dynamic> getRoles() async => [
        {
          'id': 1,
          'name': 'Cashier',
          'description': 'Till',
          'is_active': true,
        },
      ];
}

class _RecordingRoles extends _NoopRoles {
  Map<String, dynamic>? created;

  @override
  Future<dynamic> createRole(Map<String, dynamic> data) async {
    created = data;
    return data;
  }
}
