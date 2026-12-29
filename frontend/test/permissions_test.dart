// ignore_for_file: must_call_super

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/controllers/system_configuration_controller.dart';
import 'package:frontend/controllers/user_controller.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/role/role_screen.dart';
import 'package:frontend/screen/role/widget/role_form_widget.dart';
import 'package:frontend/screen/role/widget/role_table_widget.dart';
import 'package:frontend/screen/user/widget/user_form_widget.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/main_service/role_service.dart';
import 'package:frontend/services/main_service/user_service.dart';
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

class _NoSuchMethodStorage implements IStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingStorage implements IStorageService {
  _ThrowingStorage({this.loginThrows = false});

  final bool loginThrows;

  @override
  Map<String, dynamic> get lastUserLoginRead {
    if (loginThrows) throw StateError('corrupt login');
    return {
      'token': 't',
      'user': {'id': 1, 'role': 'Admin'},
    };
  }

  @override
  String get currentUserRole => throw UnsupportedError('role unavailable');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopRoleController extends RoleController {
  @override
  void onInit() {}
}

class _NoopSystemConfigurationController extends SystemConfigurationController {
  @override
  void onInit() {}
}

class _RecordingProfileService implements ProfileService {
  int refreshCalls = 0;

  @override
  Future<dynamic> getMe() async => {};
  @override
  Future<void> refreshStoredPermissions() async {
    refreshCalls++;
  }

  @override
  Future<void> refreshStoredPermissionsIfValid() async {
    refreshCalls++;
  }

  @override
  Future<dynamic> updateProfile(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> changePassword(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> verifyPassword(Map<String, dynamic> data) async => {};
}

class _RecordingUsers implements UserService {
  int updateCalls = 0;
  Map<String, dynamic>? lastUpdatedData;

  @override
  Future<dynamic> getUsers() async => [];
  @override
  Future<dynamic> getUserById(int id) async => {};
  @override
  Future<dynamic> createUser(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> updateUser(int id, Map<String, dynamic> data) async {
    updateCalls++;
    lastUpdatedData = data;
    return data;
  }

  @override
  Future<dynamic> deleteUser(int id) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _PermissionStorage storage;

  setUpAll(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
  });

  setUp(() async {
    await locator.reset();
    storage = _PermissionStorage();
    locator.registerSingleton<IStorageService>(storage);
  });

  void useDesktopSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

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

  test('legacy canFull keeps purchase_request edit-only for Stock Manager', () {
    storage.user = {'id': 1, 'role': 'Stock Manager'};
    expect(RoleAccess.hasStoredPermissions, isFalse);
    expect(RoleAccess.canEdit('purchase_request'), isTrue);
    expect(RoleAccess.canFull('purchase_request'), isFalse);
    expect(RoleAccess.canFull('product'), isTrue);
    expect(RoleAccess.canFull('user'), isFalse);

    storage.user = {'id': 1, 'role': 'Admin'};
    expect(RoleAccess.canFull('purchase_request'), isTrue);
    expect(RoleAccess.canFull('user'), isTrue);
  });

  test('legacy session without permissions falls back to role names', () {
    for (final role in ['Admin', 'Owner']) {
      storage.user = {'id': 1, 'role': role};
      expect(RoleAccess.hasStoredPermissions, isFalse);
      expect(RoleAccess.levelFor('role'), 'full');
      expect(RoleAccess.canView('user'), isTrue);
      expect(RoleAccess.canFull('role'), isTrue);
      expect(RoleAccess.canFull('purchase_request'), isTrue);
      expect(RoleAccess.canAccessRoute(AppRoutes.role), isTrue);
      expect(RoleAccess.canAccessRoute(AppRoutes.user), isTrue);
      expect(RoleAccess.canAccessRoute(AppRoutes.auditLogs), isTrue);
      expect(RoleAccess.canAccessRoute(AppRoutes.saleReport), isTrue);
    }

    storage.user = {'id': 1, 'role': 'Cashier'};
    expect(RoleAccess.levelFor('sale'), 'full');
    expect(RoleAccess.levelFor('customer'), 'full');
    expect(RoleAccess.levelFor('product'), 'view');
    expect(RoleAccess.canView('product'), isTrue);
    expect(RoleAccess.canFull('product'), isFalse);
    expect(RoleAccess.canFull('sale'), isTrue);
    expect(RoleAccess.canFull('purchase'), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.sale), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.saleList), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.supplier), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);

    storage.user = {'id': 1, 'role': 'Supervisor'};
    expect(RoleAccess.levelFor('report'), 'view');
    expect(RoleAccess.canView('report'), isTrue);
    expect(RoleAccess.canFull('report'), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.auditLogs), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);

    storage.user = {'id': 1, 'role': 'Admin', 'permissions': null};
    expect(RoleAccess.hasStoredPermissions, isFalse);
    expect(RoleAccess.canFull('user'), isTrue);
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isTrue);

    storage.user = {'id': 1, 'role': 'Custom'};
    expect(RoleAccess.canView('role'), isFalse);
    expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);
  });

  test(
    'RoleAccess tolerates missing or throwing storage and fails closed',
    () async {
      await locator.reset();

      void expectNoSessionFallback() {
        expect(RoleAccess.currentUser, isNull);
        expect(RoleAccess.hasStoredPermissions, isFalse);
        expect(RoleAccess.levelFor('role'), 'none');
        expect(RoleAccess.canView('role'), isFalse);
        expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);
        expect(RoleAccess.canAccessRoute(AppRoutes.saleList), isFalse);
        expect(RoleAccess.canAccessRoute(AppRoutes.home), isTrue);
        expect(RoleAccess.canAccessRoute(AppRoutes.login), isTrue);
      }

      expectNoSessionFallback();

      locator.registerSingleton<IStorageService>(_NoSuchMethodStorage());
      expectNoSessionFallback();

      await locator.reset();
      locator.registerSingleton<IStorageService>(
        _ThrowingStorage(loginThrows: true),
      );
      expectNoSessionFallback();

      await locator.reset();
      locator.registerSingleton<IStorageService>(
        _ThrowingStorage(loginThrows: false),
      );
      expect(RoleAccess.hasStoredPermissions, isFalse);
      expect(RoleAccess.levelFor('role'), 'none');
      expect(RoleAccess.canView('role'), isFalse);
      expect(RoleAccess.canAccessRoute(AppRoutes.role), isFalse);
      expect(RoleAccess.canAccessRoute(AppRoutes.home), isTrue);
    },
  );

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

  testWidgets('PermissionEditor reports and displays the selected level', (
    tester,
  ) async {
    final values = <String, String>{'product': 'view'}.obs;
    final changes = <(String, String?)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PermissionEditor(
              values: values,
              onChanged: (module, level) {
                changes.add((module, level));
                if (level == null) {
                  values.remove(module);
                } else {
                  values[module] = level;
                }
              },
            ),
          ),
        ),
      ),
    );
    DropdownButton<String> productDropdown() =>
        tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>).at(4),
        );
    expect(productDropdown().value, 'view');
    await tester.tap(find.byType(DropdownButton<String>).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full permission').last);
    await tester.pumpAndSettle();
    expect(changes.last, ('product', 'full'));
    expect(values['product'], 'full');
    expect(productDropdown().value, 'full');
  });

  testWidgets('PermissionEditor inherit round-trips role default and edit', (
    tester,
  ) async {
    final values = <String, String>{'product': 'view'}.obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PermissionEditor(
              values: values,
              allowInherit: true,
              onChanged: (module, level) {
                if (level == null) {
                  values.remove(module);
                } else {
                  values[module] = level;
                }
              },
            ),
          ),
        ),
      ),
    );
    DropdownButton<String> productDropdown() =>
        tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>).at(4),
        );
    expect(productDropdown().value, 'view');

    await tester.tap(find.byType(DropdownButton<String>).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use role default').last);
    await tester.pumpAndSettle();
    expect(values.containsKey('product'), isFalse);
    expect(productDropdown().value, '__inherit__');

    await tester.tap(find.byType(DropdownButton<String>).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').last);
    await tester.pumpAndSettle();
    expect(values['product'], 'edit');
    expect(productDropdown().value, 'edit');
  });

  testWidgets('selecting No access removes a role permission override', (
    tester,
  ) async {
    final values = <String, String>{'product': 'edit'}.obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PermissionEditor(
              values: values,
              onChanged: (module, level) {
                if (level == null || level == 'none') {
                  values.remove(module);
                } else {
                  values[module] = level;
                }
              },
            ),
          ),
        ),
      ),
    );
    DropdownButton<String> productDropdown() =>
        tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>).at(4),
        );
    expect(productDropdown().value, 'edit');

    await tester.tap(find.byType(DropdownButton<String>).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No access').last);
    await tester.pumpAndSettle();
    expect(values.containsKey('product'), isFalse);
    expect(productDropdown().value, 'none');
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
    useDesktopSize(tester);
    Get.testMode = true;
    addTearDown(Get.reset);
    storage.user = {
      'id': 1,
      'role': 'Custom',
      'permissions': {'role': 'full'},
    };
    final service = _RecordingRoles();
    final ctr = Get.put(RoleController(service: service));
    await tester.pumpWidget(
      GetMaterialApp(home: Scaffold(body: RoleFormWidget())),
    );
    await tester.pump();

    final productDropdown = find.byType(DropdownButton<String>).at(4);
    await tester.ensureVisible(productDropdown);
    await tester.tap(productDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButton<String>>(productDropdown).value,
      'edit',
    );
    expect(ctr.permissions, {'product': 'edit'});

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, 'Stock Clerk');
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(service.created?['permissions'], {'product': 'edit'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('only full role managers see the permission editor', (
    tester,
  ) async {
    useDesktopSize(tester);
    Get.testMode = true;
    addTearDown(Get.reset);
    Get.put(RoleController(service: _NoopRoles()));

    storage.user = {
      'id': 1,
      'role': 'Custom',
      'permissions': {'role': 'edit'},
    };
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: RoleFormWidget(key: UniqueKey())),
      ),
    );
    expect(RoleAccess.canFull('role'), isFalse);
    expect(find.text('Permissions'), findsNothing);
    expect(find.byType(PermissionEditor), findsNothing);
    expect(tester.takeException(), isNull);

    storage.user = {
      'id': 1,
      'role': 'Custom',
      'permissions': {'role': 'full'},
    };
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: RoleFormWidget(key: UniqueKey())),
      ),
    );
    await tester.pump();
    expect(RoleAccess.canFull('role'), isTrue);
    expect(find.text('Permissions'), findsOneWidget);
    expect(find.byType(PermissionEditor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('view-only role cannot add or open role actions', (tester) async {
    useDesktopSize(tester);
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
    expect(find.byType(RoleTableWidget), findsOneWidget);
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Cashier'), findsOneWidget);
    expect(find.byTooltip('Add Role'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'user form sends inherit as removed and keeps explicit none overrides',
    (tester) async {
      useDesktopSize(tester);
      Get.testMode = true;
      addTearDown(Get.reset);
      storage.user = {
        'id': 1,
        'role': 'Custom',
        'permissions': {'user': 'full'},
      };
      final users = _RecordingUsers();
      final profile = _RecordingProfileService();
      final roles = _NoopRoleController()
        ..roleList.assignAll([
          {'id': 1, 'name': 'Warehouse Role'},
        ]);
      Get.put<RoleController>(roles);
      final configs = _NoopSystemConfigurationController()
        ..systemConfigurationList.assignAll([
          {'id': 2, 'company_name': 'Stock Company'},
        ]);
      final ctr = Get.put(
        UserController(
          service: users,
          systemConfigurationCtr: configs,
          profileService: profile,
        ),
      );
      ctr.userNameController.text = 'Stock Clerk';
      ctr.selectedRole.value = '1';
      ctr.selectedSystemConfiguration.value = '2';
      ctr.permissions.assignAll({
        'supplier': 'edit',
        'customer': 'full',
        'product': 'view',
        'sale': 'none',
      });

      await tester.pumpWidget(
        GetMaterialApp(home: Scaffold(body: UserFormWidget(userId: 7))),
      );
      await tester.pump();
      expect(find.byType(PermissionEditor), findsOneWidget);

      Finder permissionDropdown(int index) => find
          .descendant(
            of: find.byType(PermissionEditor),
            matching: find.byType(DropdownButton<String>),
          )
          .at(index);
      DropdownButton<String> dropdownAt(int index) =>
          tester.widget<DropdownButton<String>>(permissionDropdown(index));

      expect(dropdownAt(0).value, 'edit');
      expect(dropdownAt(1).value, 'full');
      expect(dropdownAt(4).value, 'view');
      expect(dropdownAt(11).value, 'none');

      await tester.ensureVisible(permissionDropdown(4));
      await tester.tap(permissionDropdown(4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use role default').last);
      await tester.pumpAndSettle();
      expect(ctr.permissions.containsKey('product'), isFalse);
      expect(dropdownAt(4).value, '__inherit__');

      await tester.ensureVisible(permissionDropdown(0));
      await tester.tap(permissionDropdown(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No access').last);
      await tester.pumpAndSettle();
      expect(ctr.permissions['supplier'], 'none');
      expect(dropdownAt(0).value, 'none');

      final update = find.widgetWithText(FilledButton, 'Update');
      await tester.ensureVisible(update);
      await tester.tap(update);
      await tester.pumpAndSettle();

      expect(users.updateCalls, 1);
      expect(profile.refreshCalls, 1);
      expect(users.lastUpdatedData?['permissions'], {
        'supplier': 'none',
        'customer': 'full',
        'sale': 'none',
      });
      expect(
        (users.lastUpdatedData?['permissions'] as Map).containsKey('product'),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('user form gates permission controls by view/edit/full level', (
    tester,
  ) async {
    useDesktopSize(tester);
    Get.testMode = true;
    addTearDown(Get.reset);
    final users = _RecordingUsers();
    final profile = _RecordingProfileService();
    final roles = _NoopRoleController()
      ..roleList.assignAll([
        {'id': 1, 'name': 'Warehouse Role'},
      ]);
    Get.put<RoleController>(roles);
    final configs = _NoopSystemConfigurationController()
      ..systemConfigurationList.assignAll([
        {'id': 2, 'company_name': 'Stock Company'},
      ]);
    final ctr = Get.put(
      UserController(
        service: users,
        systemConfigurationCtr: configs,
        profileService: profile,
      ),
    );
    ctr.userNameController.text = 'Stock Clerk';
    ctr.selectedRole.value = '1';
    ctr.selectedSystemConfiguration.value = '2';

    for (final (level, canView, canEdit, canFull) in [
      ('none', false, false, false),
      ('view', true, false, false),
      ('edit', true, true, false),
      ('full', true, true, true),
    ]) {
      storage.user = {
        'id': 1,
        'role': 'Admin',
        'permissions': {'user': level},
      };
      expect(RoleAccess.canView('user'), canView, reason: level);
      expect(RoleAccess.canEdit('user'), canEdit, reason: level);
      expect(RoleAccess.canFull('user'), canFull, reason: level);

      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(body: UserFormWidget(key: UniqueKey(), userId: 7)),
        ),
      );
      await tester.pump();
      expect(
        find.byType(PermissionEditor),
        canFull ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Special permissions'),
        canFull ? findsOneWidget : findsNothing,
      );
      final roleDropdown = find.byType(DropdownButtonFormField<String>).at(0);
      expect(
        tester.widget<DropdownButtonFormField<String>>(roleDropdown).onChanged,
        canFull ? isNotNull : isNull,
        reason: level,
      );
      expect(tester.takeException(), isNull, reason: level);
    }
  });
}

class _ListRoles extends _NoopRoles {
  @override
  Future<dynamic> getRoles() async => [
    {'id': 1, 'name': 'Cashier', 'description': 'Till', 'is_active': true},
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
