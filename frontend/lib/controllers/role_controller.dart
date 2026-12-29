import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/screen/role/widget/add_role_widget.dart';
import 'package:frontend/screen/role/widget/edit_role_widget.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/main_service/role_service.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:frontend/controllers/search_controller.dart';

class RoleController extends GetxController {
  RoleController({RoleService? service, ProfileService? profileService})
    : service = service ?? RoleService(),
      _profileService = profileService;

  final RoleService service;
  ProfileService? _profileService;

  Future<void> _refreshPermissions() async {
    try {
      final profile = _profileService ??= ProfileService();
      await profile.refreshStoredPermissionsIfValid();
    } catch (_) {
      // A failed refresh must not undo a saved role change.
    }
  }

  var isLoading = false.obs;
  final isListLoading = false.obs;
  final loadError = RxnString();
  bool _loadingList = false;
  bool _writeInProgress = false;
  bool _formOpen = false;
  int _formSession = 0;
  String _searchKeyword = '';
  final roleList = <Map<String, dynamic>>[].obs;
  final searchRoleList = <Map<String, dynamic>>[].obs;
  final roleNameController = TextEditingController();
  final roleDescriptionController = TextEditingController();
  final isActive = false.obs;
  final permissions = <String, String>{}.obs;

  final key = GlobalKey<FormState>();

  static final List<Map<String, dynamic>> _cache = [];
  static DateTime? _cachedAt;
  static const Duration _cacheTtl = Duration(seconds: 60);

  static bool get _hasFreshCache =>
      _cachedAt != null && DateTime.now().difference(_cachedAt!) < _cacheTtl;

  @override
  void onInit() {
    super.onInit();

    if (_hasFreshCache) {
      roleList.value = List<Map<String, dynamic>>.from(_cache);
      searchRole(_searchKeyword);
    } else {
      getRoles();
    }

    final search = Get.put(SearchController());
    _searchKeyword = search.keyword.value;
    searchRole(_searchKeyword);

    ever(search.keyword, (keyword) {
      searchRole(keyword);
    });
  }

  void clearRole() {
    roleNameController.clear();
    roleDescriptionController.clear();
    isActive.value = false;
    permissions.clear();
  }

  void loadPermissions(Object? raw) {
    permissions.clear();
    if (raw is Map) {
      raw.forEach((key, value) {
        final level = value?.toString();
        if (key != null && level != null && level != 'none') {
          permissions[key.toString()] = level;
        }
      });
    }
  }

  Future<void> getRoles() async {
    if (_loadingList) return;
    try {
      _loadingList = true;
      isListLoading.value = true;
      loadError.value = null;
      final resp = await service.getRoles();
      if (resp is List) {
        roleList.value = List<Map<String, dynamic>>.from(resp);

        searchRole(_searchKeyword);

        _cache
          ..clear()
          ..addAll(roleList);
        _cachedAt = DateTime.now();
      }
    } catch (e) {
      loadError.value = e.toString();
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _loadingList = false;
      isListLoading.value = false;
    }
  }

  void searchRole(String keyword) {
    _searchKeyword = keyword;
    final search = keyword.trim().toLowerCase();

    if (search.isEmpty) {
      searchRoleList.value = roleList;
      return;
    }

    searchRoleList.value = roleList.where((role) {
      return (role["name"] ?? "").toString().toLowerCase().contains(search);
    }).toList();
  }

  void addRole(BuildContext context) {
    if (_formOpen) return;
    _formOpen = true;
    clearRole();
    AppFormShell.show(context, const AddRoleWidget()).whenComplete(() {
      _formOpen = false;
    });
  }

  Future<void> onSaveRole() async {
    if (_writeInProgress) return;
    try {
      _writeInProgress = true;
      isLoading.value = true;
      loadError.value = null;
      final data = {
        "name": roleNameController.text.trim(),
        "description": roleDescriptionController.text.trim(),
        "is_active": isActive.value,
        "permissions": Map<String, String>.from(permissions),
      };

      await service.createRole(data);
      await _refreshPermissions();

      // Reload Category
      await getRoles();

      ToastWidget.show(
        message: "Role created successfully",
        type: ToastType.success,
      );

      // Clear textfields
      clearRole();

      // Close BottomSheet
      if (Get.context != null && Navigator.canPop(Get.context!)) {
        Navigator.pop(Get.context!);
      }
    } catch (e) {
      loadError.value = e.toString();
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _writeInProgress = false;
      isLoading.value = false;
    }
  }

  Future<void> editRole(BuildContext context, int roleId) async {
    if (_formOpen) return;
    final session = ++_formSession;
    _formOpen = true;
    try {
      final role = await service.getRoleById(roleId);
      if (session != _formSession || !context.mounted) return;

      roleNameController.text = role["name"]?.toString() ?? "";
      roleDescriptionController.text = role["description"]?.toString() ?? "";
      isActive.value = role["is_active"] == true;
      loadPermissions(role["permissions"]);
      await AppFormShell.show(context, EditRoleWidget(roleId: roleId));
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _formOpen = false;
    }
  }

  Future<void> updateRole(int roleId, BuildContext context) async {
    if (_writeInProgress) return;
    try {
      _writeInProgress = true;
      isLoading.value = true;
      loadError.value = null;
      final data = {
        "name": roleNameController.text.trim(),
        "description": roleDescriptionController.text.trim(),
        "is_active": isActive.value,
        "permissions": Map<String, String>.from(permissions),
      };

      await service.updateRole(roleId, data);
      await _refreshPermissions();

      // Reload Category
      await getRoles();

      // Close BottomSheet
      if (context.mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      ToastWidget.show(
        message: "Role updated successfully",
        type: ToastType.success,
      );

      // clear
      clearRole();
    } catch (e) {
      loadError.value = e.toString();
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _writeInProgress = false;
      isLoading.value = false;
    }
  }

  void onDeleteRole(int roleId, BuildContext context) async {
    showConfirmDialog(
      context: context,
      message: "Do you want to delete this role?".tr,
      onConfirm: () async {
        try {
          await service.deleteRole(roleId);
          await _refreshPermissions();

          // Refresh category list
          await getRoles();

          ToastWidget.show(
            message: "Role deleted successfully".tr,
            type: ToastType.success,
          );
        } catch (e) {
          ToastWidget.show(message: e.toString(), type: ToastType.error);
        }
      },
      onCancel: () {
        // Do nothing
      },
    );
  }
}
