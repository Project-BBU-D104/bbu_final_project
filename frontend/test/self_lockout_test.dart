// ignore_for_file: must_call_super

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/controllers/system_configuration_controller.dart';
import 'package:frontend/controllers/user_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/screen/role/widget/role_form_widget.dart';
import 'package:frontend/screen/user/widget/user_form_widget.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/main_service/role_service.dart';
import 'package:frontend/services/main_service/user_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/utils/self_lockout.dart';
import 'package:get/get.dart';

class _PermissionStorage implements IStorageService {
  Map<String, dynamic> login = {
    'token': 'token',
    'user': {
      'id': 1,
      'role': {'id': 7, 'name': 'Admin'},
      'permissions': {'role': 'full', 'user': 'full'},
    },
  };

  void setUser(Map<String, dynamic> user) {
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

class _RecordingRoles implements RoleService {
  int updateCalls = 0;

  @override
  Future<dynamic> getRoles() async => [];
  @override
  Future<dynamic> getRoleById(int id) async => {
    'id': id,
    'name': 'Admin',
    'description': '',
    'is_active': true,
    'permissions': {'role': 'full', 'user': 'full'},
  };
  @override
  Future<dynamic> createRole(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> updateRole(int id, Map<String, dynamic> data) async {
    updateCalls++;
    return data;
  }

  @override
  Future<dynamic> deleteRole(int id) async => true;
}

class _RecordingUsers implements UserService {
  int updateCalls = 0;

  @override
  Future<dynamic> getUsers() async => [];
  @override
  Future<dynamic> getUserById(int id) async => {
    'id': id,
    'name': 'Admin',
    'role': {'id': 1, 'name': 'Admin'},
    'system_configuration_id': 2,
  };
  @override
  Future<dynamic> createUser(Map<String, dynamic> data) async => data;
  @override
  Future<dynamic> updateUser(int id, Map<String, dynamic> data) async {
    updateCalls++;
    return data;
  }

  @override
  Future<dynamic> deleteUser(int id) async => true;
}

class _NoopRoleController extends RoleController {
  @override
  void onInit() {}
}

class _NoopSystemConfigurationController
    extends SystemConfigurationController {
  @override
  void onInit() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _PermissionStorage storage;

  setUpAll(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    storage = _PermissionStorage();
    locator.registerSingleton<IStorageService>(storage);
  });
  tearDownAll(() => locator.reset());

  setUp(() {
    Get.testMode = true;
    storage.setUser({
      'id': 1,
      'role': {'id': 7, 'name': 'Admin'},
      'permissions': {'role': 'full', 'user': 'full'},
    });
  });
  tearDown(Get.reset);

  test('detects own role and user changes that remove access', () {
    expect(
      SelfLockout.isEditingOwnRole(roleId: 7, roleName: 'Admin'),
      isTrue,
    );
    expect(
      SelfLockout.roleWouldLockOut({'role': 'view', 'user': 'full'}),
      isTrue,
    );
    expect(
      SelfLockout.roleWouldLockOut({'role': 'full', 'user': 'full'}),
      isFalse,
    );

    storage.setUser({
      'id': 1,
      'role': 'Admin',
      'permissions': {'role': 'full', 'user': 'full'},
    });
    final roles = [
      {'id': 1, 'name': 'Admin'},
      {'id': 2, 'name': 'Cashier'},
    ];
    expect(
      SelfLockout.userWouldLockOut(
        userId: 1,
        selectedRoleId: '1',
        overrides: {'user': 'view'},
        roles: roles,
      ),
      isTrue,
    );
    expect(
      SelfLockout.userWouldLockOut(
        userId: 1,
        selectedRoleId: '2',
        overrides: {},
        roles: roles,
      ),
      isTrue,
    );
    expect(
      SelfLockout.userWouldLockOut(
        userId: 1,
        selectedRoleId: '1',
        overrides: {},
        roles: roles,
      ),
      isFalse,
    );
  });

  testWidgets('editing own role warns before removing role access', (
    tester,
  ) async {
    final roles = _RecordingRoles();
    final profile = _RecordingProfileService();
    final ctr = Get.put(
      RoleController(service: roles, profileService: profile),
    );
    ctr.roleNameController.text = 'Admin';
    ctr.permissions.assignAll({'role': 'view', 'user': 'full'});

    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: Scaffold(body: RoleFormWidget(roleId: 7)),
      ),
    );

    final update = find.widgetWithText(FilledButton, 'Update');
    await tester.ensureVisible(update);
    await tester.tap(update);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'You may remove your own access to role and user management. Save anyway?',
      ),
      findsOneWidget,
    );
    expect(roles.updateCalls, 0);

    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(roles.updateCalls, 0);

    await tester.ensureVisible(update);
    await tester.tap(update);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(roles.updateCalls, 1);
    expect(profile.refreshCalls, 1);
  });

  testWidgets('editing own user warns before removing own user access', (
    tester,
  ) async {
    storage.setUser({
      'id': 1,
      'role': {'id': 1, 'name': 'Admin'},
      'permissions': {'role': 'full', 'user': 'full'},
    });
    Get.put<RoleController>(
      _NoopRoleController()
        ..roleList.assignAll([
          {'id': 1, 'name': 'Admin'},
        ]),
    );
    final configs = _NoopSystemConfigurationController();
    configs.systemConfigurationList.assignAll([
      {'id': 2, 'company_name': 'Company'},
    ]);
    final users = _RecordingUsers();
    final profile = _RecordingProfileService();
    final ctr = Get.put(
      UserController(
        service: users,
        systemConfigurationCtr: configs,
        profileService: profile,
      ),
    );
    ctr.userNameController.text = 'Admin';
    ctr.selectedRole.value = '1';
    ctr.selectedSystemConfiguration.value = '2';
    ctr.permissions['user'] = 'view';

    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: Scaffold(body: UserFormWidget(userId: 1)),
      ),
    );
    await tester.pump();

    final update = find.widgetWithText(FilledButton, 'Update');
    await tester.ensureVisible(update);
    await tester.tap(update);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'You may remove your own access to role and user management. Save anyway?',
      ),
      findsOneWidget,
    );
    expect(users.updateCalls, 0);

    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(users.updateCalls, 0);

    await tester.ensureVisible(update);
    await tester.tap(update);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(users.updateCalls, 1);
    expect(profile.refreshCalls, 1);
  });
}
