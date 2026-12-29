import 'package:frontend/services/main_service/role_service.dart';
import 'package:get/get.dart';

class PermissionController extends GetxController {
  PermissionController({RoleService? service})
    : service = service ?? RoleService();

  final RoleService service;
  final roleList = <Map<String, dynamic>>[].obs;
  final isListLoading = false.obs;
  final loadError = RxnString();
  bool _loadingList = false;

  @override
  void onInit() {
    super.onInit();
    getRoles();
  }

  Future<void> getRoles() async {
    if (_loadingList) return;
    try {
      _loadingList = true;
      isListLoading.value = true;
      loadError.value = null;
      final resp = await service.getRoles();
      if (resp is List) {
        roleList.assignAll(List<Map<String, dynamic>>.from(resp));
      }
    } catch (e) {
      loadError.value = e.toString();
    } finally {
      _loadingList = false;
      isListLoading.value = false;
    }
  }
}
