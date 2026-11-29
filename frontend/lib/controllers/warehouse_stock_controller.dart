import 'package:flutter/material.dart' hide SearchController;
import 'package:get/get.dart';
import 'package:frontend/controllers/search_controller.dart';
import 'package:frontend/utils/stock_refresh.dart' as stock_refresh;
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/services/main_service/warehouse_stock_service.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/screen/stock/warehouse_stock/widget/add_warehouse_stock_widget.dart';
import 'package:frontend/services/api_service.dart';

class WarehouseStockController extends GetxController {
  WarehouseStockController({
    WarehouseStockService? service,
    Future<void> Function()? onStockChanged,
  }) : service = service ?? WarehouseStockService(),
       _onStockChanged = onStockChanged;
  final WarehouseStockService service;
  final Future<void> Function()? _onStockChanged;
  final isLoading = false.obs, isSaving = false.obs;
  final loadError = ''.obs, formError = ''.obs, searchQuery = ''.obs;
  final warehouseStockList = <Map<String, dynamic>>[].obs;
  final searchwarehouseStockList = <Map<String, dynamic>>[].obs;
  final selectedWarehouse = RxnString();
  final productRows = <RxnString>[].obs;
  Worker? _searchWorker;
  int _request = 0;
  bool _closed = false, _formOpen = false, _confirmingDelete = false;

  @override
  void onInit() {
    super.onInit();
    onClearWarehouseStock();
    final search = Get.isRegistered<SearchController>()
        ? Get.find<SearchController>()
        : Get.put(SearchController());
    searchWarehouseStock(search.keyword.value);
    _searchWorker = ever(search.keyword, searchWarehouseStock);
    getWarehouseStock();
  }

  void addProductRow() {
    if (isSaving.value) return;
    productRows.add(RxnString());
  }

  void removeProductRow(int index) {
    if (isSaving.value ||
        productRows.length <= 1 ||
        index < 0 ||
        index >= productRows.length) {
      return;
    }
    productRows.removeAt(index);
  }

  void onClearWarehouseStock() {
    if (isSaving.value) return;
    productRows.assignAll([RxnString()]);
    selectedWarehouse.value = null;
    formError.value = '';
  }

  Future<void> getWarehouseStock() async {
    final request = ++_request;
    isLoading.value = true;
    try {
      final response = await service.getWarehouseStock();
      if (_closed || request != _request) return;
      if (response is! List) throw const FormatException();
      warehouseStockList.assignAll(List<Map<String, dynamic>>.from(response));
      searchWarehouseStock(searchQuery.value);
      loadError.value = '';
    } catch (_) {
      if (!_closed && request == _request) {
        loadError.value =
            'Unable to load warehouse stock. Please try again.'.tr;
      }
    } finally {
      if (!_closed && request == _request) isLoading.value = false;
    }
  }

  Future<void> onRefresh() => getWarehouseStock();
  void searchWarehouseStock(String keyword) {
    searchQuery.value = keyword;
    final q = keyword.trim().toLowerCase();
    searchwarehouseStockList.assignAll(
      warehouseStockList.where(
        (r) =>
            q.isEmpty ||
            [
              'id',
              'warehouse_id',
              'product_id',
            ].any((k) => '${r[k] ?? ''}'.toLowerCase().contains(q)) ||
            ['warehouse', 'product'].any(
              (k) => '${r[k] is Map ? r[k]['name'] ?? '' : ''}'
                  .toLowerCase()
                  .contains(q),
            ),
      ),
    );
  }

  bool validateDraft() {
    String? error;
    if ((int.tryParse(selectedWarehouse.value ?? '') ?? 0) <= 0) {
      error = 'Please select a warehouse';
    }
    if (productRows.isEmpty) {
      error ??= 'Add at least one product';
    }
    final seen = <int>{};
    for (final row in productRows) {
      final id = int.tryParse(row.value ?? '') ?? 0;
      if (id <= 0) {
        error ??= 'Select a product';
      } else if (!seen.add(id)) {
        error ??= 'Select each product only once';
      }
    }
    formError.value = error?.tr ?? '';
    return error == null;
  }

  Map<String, dynamic> _payload() => {
    'warehouse_id': int.parse(selectedWarehouse.value!),
    'items': productRows
        .map((r) => {'product_id': int.parse(r.value!), 'qty': 0})
        .toList(),
  };
  Future<void> refreshStockReadModels() =>
      stock_refresh.refreshStockReadModels();

  Future<void> _changed() async {
    try {
      await (_onStockChanged?.call() ?? refreshStockReadModels());
    } catch (_) {}
  }

  Future<void> addWarehouseStock(BuildContext context) async {
    if (_formOpen || isSaving.value) return;
    onClearWarehouseStock();
    _formOpen = true;
    try {
      await AppFormShell.show(context, const AddWarehouseStockWidget());
    } finally {
      _formOpen = false;
    }
  }

  Future<void> onSaveWarehouseStock(BuildContext context) async {
    if (_closed || isSaving.value || !context.mounted) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return;
    if (!validateDraft()) {
      return;
    }
    final navigator = Navigator.of(context);
    isSaving.value = true;
    try {
      await service.createWarehouseStock(_payload());
    } catch (_) {
      if (!_closed) {
        formError.value =
            'Unable to save warehouse stock. Please try again.'.tr;
        isSaving.value = false;
      }
      return;
    }
    if (_closed) return;
    // A committed write remains successful even when a subsequent read fails.
    ++_request;
    isSaving.value = false;
    if (context.mounted &&
        route != null &&
        route.isCurrent &&
        navigator.canPop()) {
      navigator.pop();
    }
    await Future.wait([getWarehouseStock(), _changed()]);
  }

  Future<void> onDeleteWarehouseStock(int id, BuildContext context) async {
    if (_closed || isSaving.value || _formOpen || _confirmingDelete) {
      return;
    }
    _confirmingDelete = true;
    formError.value = '';
    showConfirmDialog(
      context: context,
      title: 'Confirm'.tr,
      cancelText: 'Cancel'.tr,
      confirmText: 'Ok'.tr,
      message: 'Remove this warehouse assignment?'.tr,
      onConfirm: () async {
        if (_closed || isSaving.value) return;
        isSaving.value = true;
        try {
          await service.deleteWarehouseStock(id);
        } catch (error) {
          if (!_closed) {
            formError.value = error is ApiException && error.statusCode == 409
                ? error.message
                : 'Unable to delete warehouse stock. Please try again.'.tr;
            isSaving.value = false;
          }
          return;
        }
        if (_closed) return;
        ++_request;
        warehouseStockList.removeWhere((r) => r['id'] == id);
        searchWarehouseStock(searchQuery.value);
        await Future.wait([getWarehouseStock(), _changed()]);
        if (!_closed) isSaving.value = false;
      },
      onCancel: () {},
    ).whenComplete(() => _confirmingDelete = false);
  }

  @override
  void onClose() {
    _closed = true;
    ++_request;
    _searchWorker?.dispose();
    super.onClose();
  }
}
