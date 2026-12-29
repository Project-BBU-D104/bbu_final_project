import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/controllers/image_upload_controller.dart';
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/user/widget/add_user_widget.dart';
import 'package:frontend/screen/user/widget/edit_user_widget.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/main_service/user_service.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:frontend/controllers/search_controller.dart';
import 'package:frontend/controllers/system_configuration_controller.dart';

class UserController extends GetxController {
  UserController({
    UserService? service,
    SystemConfigurationController? systemConfigurationCtr,
    ProfileService? profileService,
  }) : service = service ?? UserService(),
       systemConfigurationCtr =
           systemConfigurationCtr ?? Get.put(SystemConfigurationController()),
       _profileService = profileService;

  final UserService service;
  final SystemConfigurationController systemConfigurationCtr;
  ProfileService? _profileService;

  Future<void> _refreshPermissions() async {
    try {
      final profile = _profileService ??= ProfileService();
      await profile.refreshStoredPermissionsIfValid();
    } catch (_) {
      // A failed refresh must not undo a saved user change.
    }
  }
  var selectedUser = RxnString();

  final isLoading = false.obs;
  final isListLoading = false.obs;
  final loadError = RxnString();
  bool _loadingList = false;
  bool _writeInProgress = false;

  // final selectedRole = ''.obs;
  final selectedRole = RxnString(null);
  final selectedSystemConfiguration = RxnString(null);
  final permissions = <String, String>{}.obs;
  final userList = <Map<String, dynamic>>[].obs;
  final searchUserList = <Map<String, dynamic>>[].obs;
  final userPhotoController = TextEditingController();
  final userNameController = TextEditingController();
  final userEmailController = TextEditingController();
  final userPasswordController = TextEditingController();
  final userPhoneController = TextEditingController();

  final key = GlobalKey<FormState>();
  bool _editSheetOpen = false;
  bool _formOpen = false;
  int _formSession = 0;
  String _searchKeyword = '';

  var isChecked = false.obs;

  static final List<Map<String, dynamic>> _cache = [];
  static DateTime? _cachedAt;
  static const Duration _cacheTtl = Duration(seconds: 60);

  static bool get _hasFreshCache =>
      _cachedAt != null && DateTime.now().difference(_cachedAt!) < _cacheTtl;

  @override
  void onInit() {
    super.onInit();

    if (_hasFreshCache) {
      userList.value = List<Map<String, dynamic>>.from(_cache);
      searchUser(_searchKeyword);
    } else {
      getUserList();
    }

    final search = Get.put(SearchController());
    _searchKeyword = search.keyword.value;
    searchUser(_searchKeyword);
    ever(search.keyword, (keyword) {
      searchUser(keyword);
    });
  }

  void clearUser() {
    selectedRole.value = null;
    selectedSystemConfiguration.value = null;
    userPhotoController.clear();
    userNameController.clear();
    userEmailController.clear();
    userPhoneController.clear();
    isChecked.value = false;
    permissions.clear();
  }

  void loadPermissions(Object? raw) {
    permissions.clear();
    if (raw is Map) {
      raw.forEach((key, value) {
        final level = value?.toString();
        if (key != null && level != null) {
          permissions[key.toString()] = level;
        }
      });
    }
  }

  Future<void> getUserList() async {
    if (_loadingList) return;
    try {
      _loadingList = true;
      isListLoading.value = true;
      loadError.value = null;

      final resp = await service.getUsers();

      if (resp is List) {
        userList.value = List<Map<String, dynamic>>.from(resp);

        searchUser(_searchKeyword);

        _cache
          ..clear()
          ..addAll(userList);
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

  void searchUser(String keyword) {
    _searchKeyword = keyword;
    final search = keyword.trim().toLowerCase();

    if (search.isEmpty) {
      searchUserList.value = userList;
      return;
    }

    searchUserList.value = userList.where((user) {
      return (user["name"] ?? "").toString().toLowerCase().contains(search);
    }).toList();
  }

  void addUser(BuildContext context) {
    if (_formOpen) return;
    _formOpen = true;
    clearUser();
    AppFormShell.show(context, const AddUserWidget()).whenComplete(() {
      _formOpen = false;
    });
  }

  Future<void> onSaveUser(BuildContext context) async {
    if (_writeInProgress) return;
    try {
      _writeInProgress = true;
      isLoading.value = true;

      final data = {
        'photo': userPhotoController.text.trim(),
        'name': userNameController.text.trim(),
        'email': userEmailController.text.trim(),
        'password': userPasswordController.text.trim(),
        'phone': userPhoneController.text.trim(),
        'role_id': selectedRole.value,
        'system_configuration_id': int.tryParse(
          selectedSystemConfiguration.value ?? '',
        ),
        'is_active': !isChecked.value,
        'permissions': Map<String, String>.from(permissions),
      };

      await service.createUser(data);
      await _refreshPermissions();

      ToastWidget.show(
        message: "User created successfully",
        type: ToastType.success,
      );
      // Reload User
      await getUserList();

      // Clear textfields

      clearUser();

      Get.find<ImageUploadController>().clearImage();

      // Close BottomSheet
      if (context.mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _writeInProgress = false;
      isLoading.value = false;
    }
  }

  void gotoUserDetail(Map<String, dynamic> user) {
    Get.toNamed(AppRoutes.userDetail, arguments: user);
  }

  void editUser(BuildContext context, int userId) async {
    // The form key is shared, so a second sheet would duplicate the GlobalKey.
    if (_editSheetOpen || _formOpen) return;
    _editSheetOpen = true;
    _formOpen = true;
    final session = ++_formSession;
    try {
      final user = await service.getUserById(userId);
      if (session != _formSession) return;

      userPhotoController.text = user["photo"] ?? "";
      userNameController.text = user["name"] ?? "";
      userEmailController.text = user["email"] ?? "";
      userPhoneController.text = user["phone"] ?? "";
      userPasswordController.text = user["password"] ?? "";
      selectedRole.value = user["role"]?["id"]?.toString();
      selectedSystemConfiguration.value = user["system_configuration_id"]
          ?.toString();
      isChecked.value = user["is_active"] != true;
      loadPermissions(user["permissions"]);
      if (!context.mounted) return;
      await AppFormShell.show(context, EditUserWidget(userId: userId));
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _editSheetOpen = false;
      _formOpen = false;
    }
  }

  Future<void> onUpdateUser(int userId, BuildContext context) async {
    if (_writeInProgress) return;
    try {
      _writeInProgress = true;
      isLoading.value = true;
      final data = {
        "photo": userPhotoController.text.trim(),
        "name": userNameController.text.trim(),
        "email": userEmailController.text.trim(),
        "phone": userPhoneController.text.trim(),
        "password": userPasswordController.text.trim(),
        "role_id": selectedRole.value,
        "system_configuration_id": int.tryParse(
          selectedSystemConfiguration.value ?? '',
        ),
        "is_active": !isChecked.value,
        "permissions": Map<String, String>.from(permissions),
      };

      await service.updateUser(userId, data);
      await _refreshPermissions();

      ToastWidget.show(
        message: "User updated successfully".tr,
        type: ToastType.success,
      );

      if (context.mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      await getUserList();

      clearUser();
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      _writeInProgress = false;
      isLoading.value = false;
    }
  }

  Future<void> deleteUser(int userId, BuildContext context) async {
    showConfirmDialog(
      context: context,
      message: "Do you want to delete this user?".tr,
      onConfirm: () async {
        try {
          await service.deleteUser(userId);
          await _refreshPermissions();
          // Refresh user list
          await getUserList();

          Get.back();

          ToastWidget.show(
            message: "User deleted successfully".tr,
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
