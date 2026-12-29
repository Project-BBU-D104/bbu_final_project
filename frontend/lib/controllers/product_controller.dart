import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/controllers/category_controller.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/controllers/unit_controller.dart';
import 'package:frontend/controllers/warehouse_controller.dart';
import 'package:frontend/global.dart';
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/product/widget/add_product_widget.dart';
import 'package:frontend/screen/product/widget/edit_product_widget.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/main_service/product_service.dart';
import 'package:frontend/utils/barcode_utils.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/bottom_sheets.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:frontend/controllers/search_controller.dart';

class ProductController extends GetxController {
  ProductController({ProductService? service})
    : service = service ?? ProductService();

  final ProductService service;

  bool get canWrite => RoleAccess.hasStoredPermissions
      ? RoleAccess.canEdit('product')
      : (storage.hasRole('Admin') || storage.hasRole('Stock Manager'));

  bool get canDelete => RoleAccess.hasStoredPermissions
      ? RoleAccess.canFull('product')
      : (storage.hasRole('Admin') || storage.hasRole('Stock Manager'));

  CategoryController get categoryCtr => Get.isRegistered<CategoryController>()
      ? Get.find<CategoryController>()
      : Get.put(CategoryController());

  UnitController get unitCtr => Get.isRegistered<UnitController>()
      ? Get.find<UnitController>()
      : Get.put(UnitController());

  CurrencyController get currencyCtr => Get.isRegistered<CurrencyController>()
      ? Get.find<CurrencyController>()
      : Get.put(CurrencyController());

  WarehouseController get warehouseCtr =>
      Get.isRegistered<WarehouseController>()
      ? Get.find<WarehouseController>()
      : Get.put(WarehouseController());

  var isLoading = false.obs;
  var loadError = ''.obs;
  var searchQuery = ''.obs;

  /// Form submission state, separate from the list's isLoading.
  final isSaving = false.obs;
  final formError = ''.obs;
  final isOpeningEdit = false.obs;
  final filterWarehouseId = RxnInt();
  var filterCategory = 'All'.obs;
  var selectedStatus = 'All'.obs;
  var selectedRecency = 'All'.obs;

  final selectedCategory = RxnString();
  final selectedUnit = RxnString();
  final selectedCurrency = RxnString();
  final selectedWarehouse = RxnString();

  var scannedProduct = Rxn<Map<String, dynamic>>();
  var scanResultText = ''.obs;
  bool _formOpen = false;

  final productPhotoController = TextEditingController();
  final productNameController = TextEditingController();
  final productBarcodeController = TextEditingController();
  final productCostPriceController = TextEditingController();
  final productSalePriceController = TextEditingController();
  final productDescriptionController = TextEditingController();

  static final List<Map<String, dynamic>> _cache = [];
  static DateTime? _cachedAt;
  static const Duration _cacheTtl = Duration(seconds: 12000);

  static bool get _hasFreshCache =>
      _cache.isNotEmpty &&
      _cachedAt != null &&
      DateTime.now().difference(_cachedAt!) < _cacheTtl;

  final RxList<Map<String, dynamic>> _masterList = <Map<String, dynamic>>[].obs;

  final searchProductList = <Map<String, dynamic>>[].obs;

  List<Map<String, dynamic>> get products => _masterList;

  /// True when any list filter is narrowing the products shown on screen.
  bool get hasActiveFilters =>
      filterWarehouseId.value != null ||
      filterCategory.value != 'All' ||
      selectedStatus.value != 'All' ||
      selectedRecency.value != 'All';

  /// Category names used by the product filter, built from the loaded
  /// products and the category master list.
  List<String> get filterCategoryOptions {
    final names = <String>{};

    for (final category in categoryCtr.categoryList) {
      final name = (category['name'] ?? '').toString().trim();
      if (name.isNotEmpty) names.add(name);
    }

    for (final product in _masterList) {
      final category = product['category'];
      final name = category is Map
          ? (category['name'] ?? '').toString().trim()
          : (category ?? '').toString().trim();
      if (name.isNotEmpty) names.add(name);
    }

    final sorted = names.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return ['All', ...sorted];
  }

  @override
  void onInit() {
    super.onInit();

    final fromCache = _hasFreshCache;
    if (fromCache) {
      // Show cached data straight away, but still refresh below so a stale
      // cache can never leave the screen stuck without products.
      _masterList.assignAll(_cache);
      searchProductList.assignAll(_masterList);
    }

    // Always hit the API. Cached data only avoids the initial spinner.
    getProducts(showLoading: !fromCache);

    final search = Get.put(SearchController());

    ever(search.keyword, (keyword) {
      searchProduct(keyword);
    });
  }

  Future<void> getProducts({bool showLoading = true}) async {
    try {
      if (showLoading) isLoading.value = true;

      final resp = await service.getProducts();

      if (resp is List) {
        _masterList.assignAll(List<Map<String, dynamic>>.from(resp));

        if (searchQuery.value.isEmpty) {
          searchProductList.assignAll(_masterList);
        } else {
          // Keep the active search in sync with freshly loaded data.
          searchProduct(searchQuery.value);
        }

        // Update the shared cache so the next visit reuses this data.
        _cache
          ..clear()
          ..addAll(_masterList);
        _cachedAt = DateTime.now();
        loadError.value = '';
      } else {
        loadError.value = 'Unexpected response from the server.';
      }
    } catch (e) {
      loadError.value = e.toString();
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      if (showLoading) isLoading.value = false;
    }
  }

  // search
  void searchProduct(String keyword) {
    final search = keyword.trim().toLowerCase();

    // Keep ProductController searchQuery in sync
    searchQuery.value = search;

    if (search.isEmpty) {
      searchProductList.assignAll(_masterList);
      return;
    }

    searchProductList.assignAll(
      _masterList.where((product) {
        final name = (product['name'] ?? '').toString().toLowerCase();

        final barcode = (product['barcode'] ?? '').toString().toLowerCase();

        return name.contains(search) || BarcodeUtils.matches(barcode, search);
      }).toList(),
    );
  }

  /// Set data from API
  void setProducts(List<Map<String, dynamic>> data) {
    _masterList.assignAll(data);
  }

  void clearProducts() {
    productNameController.clear();
    productBarcodeController.clear();
    productCostPriceController.clear();
    productSalePriceController.clear();
    productDescriptionController.clear();
    productPhotoController.clear();
    selectedCategory.value = null;
    selectedUnit.value = null;
    selectedCurrency.value = null;
    selectedWarehouse.value = null;
  }

  List<Map<String, dynamic>> get filteredItems {
    final query = searchQuery.value;

    final warehouseId = filterWarehouseId.value;
    final stockedIds = warehouseId == null
        ? <int>{}
        : warehouseCtr
              .productsForWarehouse(warehouseId)
              .map((p) => p['id'] as int)
              .toSet();

    return _masterList.where((item) {
      if (warehouseId != null &&
          item['warehouse']?['id'] != warehouseId &&
          !stockedIds.contains(item['id']))
        return false;

      // Category filter
      final catMatch =
          filterCategory.value == 'All' ||
          (item['category']?['name'] ?? '') == filterCategory.value;

      // Status filter
      bool statusMatch = true;

      if (selectedStatus.value != 'All') {
        final stockQty = item['stock_qty'] ?? 0;

        if (selectedStatus.value == 'IN STOCK') {
          statusMatch = stockQty > 0;
        } else if (selectedStatus.value == 'LOW STOCK') {
          statusMatch = stockQty > 0 && stockQty <= 10;
        } else if (selectedStatus.value == 'OUT OF STOCK') {
          statusMatch = stockQty <= 0;
        }
      }

      // Query filter — same matching as searchProduct.
      bool queryMatch = true;

      if (query.isNotEmpty) {
        final name = (item['name'] ?? '').toString().toLowerCase();
        final barcode = (item['barcode'] ?? '').toString().toLowerCase();
        queryMatch =
            name.contains(query) || BarcodeUtils.matches(barcode, query);
      }

      return catMatch && statusMatch && queryMatch;
    }).toList();
  }

  void addProduct(BuildContext context) {
    if (!canWrite ||
        _formOpen ||
        isSaving.value ||
        isOpeningEdit.value ||
        isClosed) {
      return;
    }
    clearProducts();
    formError.value = '';
    _showForm(context, AddProductWidget());
  }

  Future<void> _showForm(BuildContext context, Widget child) async {
    _formOpen = true;
    try {
      if (MediaQuery.sizeOf(context).width >= 840) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => Dialog(
            constraints: const BoxConstraints(maxWidth: 720),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: child,
          ),
        );
      } else {
        await AppBottomSheets.show(
          context,
          child: child,
          isDismissible: false,
          enableDrag: false,
          constraints: const BoxConstraints(maxWidth: 760),
        );
      }
    } finally {
      _formOpen = false;
    }
  }

  Future<void> onSaveProduct(BuildContext context) async {
    if (!canWrite || isSaving.value) return;
    isSaving.value = true;
    formError.value = '';
    try {
      final data = {
        'name': productNameController.text,
        'category_id': selectedCategory.value,
        'unit_id': selectedUnit.value,
        'currency_id': selectedCurrency.value,
        'barcode': productBarcodeController.text,
        // Trimmed text keeps the API's Decimal-compatible representation;
        // the form validates finiteness before submission.
        'cost_price': productCostPriceController.text.trim(),
        'sale_price': productSalePriceController.text.trim(),
        'description': productDescriptionController.text,
        'photo': productPhotoController.text,
        'warehouse_id': selectedWarehouse.value == null
            ? null
            : int.parse(selectedWarehouse.value!),
      };
      await service.createProduct(data);

      ToastWidget.show(
        message: "Product created successfully",
        type: ToastType.success,
      );
      // Reload Category
      await getProducts();
      _refreshSaleProducts();

      // Never pop a second route if the user already left this form while
      // the write was in flight.
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }

      // Clear textfields
      clearProducts();
    } catch (e) {
      formError.value = e is ApiException && e.statusCode < 500
          ? e.message
          : 'Could not save product. Please try again.'.tr;
    } finally {
      isSaving.value = false;
    }
  }

  void gotoProductDetail(Map<String, dynamic> product) {
    Get.toNamed(AppRoutes.productCardDetail, arguments: product);
  }

  Future<void> onEditProduct(int productId, BuildContext context) async {
    if (!canWrite ||
        _formOpen ||
        isOpeningEdit.value ||
        isSaving.value ||
        isClosed) {
      return;
    }
    final route = ModalRoute.of(context);
    formError.value = '';
    isOpeningEdit.value = true;
    try {
      final product = await service.getProductById(productId);
      if (isClosed || !context.mounted || route?.isCurrent != true) return;
      productPhotoController.text = product["photo"] ?? "";
      productNameController.text = product["name"] ?? "";
      productDescriptionController.text = product["description"] ?? "";
      productBarcodeController.text = product["barcode"] ?? "";
      productCostPriceController.text = product["cost_price"].toString();
      productSalePriceController.text = product["sale_price"].toString();

      selectedCategory.value = product["category"] is Map
          ? product["category"]["id"].toString()
          : product["category"].toString();

      selectedUnit.value = product["unit"] is Map
          ? product["unit"]["id"].toString()
          : product["unit"].toString();

      selectedCurrency.value = product["currency"] is Map
          ? product["currency"]["id"].toString()
          : product["currency"].toString();

      _showForm(context, EditProductWidget(productId: productId));
    } catch (e) {
      ToastWidget.show(
        message: 'Could not open product. Please try again.'.tr,
        type: ToastType.error,
      );
    } finally {
      isOpeningEdit.value = false;
    }
  }

  Future<void> onUpdateProduct(int productId, BuildContext context) async {
    if (!canWrite || isSaving.value) return;
    isSaving.value = true;
    formError.value = '';
    try {
      final data = {
        "name": productNameController.text.trim(),
        "category_id": selectedCategory.value,
        "currency_id": selectedCurrency.value,
        "unit_id": selectedUnit.value,
        "barcode": productBarcodeController.text.trim(),
        // Trimmed text keeps the API's Decimal-compatible representation;
        // the form validates finiteness before submission.
        "cost_price": productCostPriceController.text.trim(),
        "sale_price": productSalePriceController.text.trim(),
        "description": productDescriptionController.text.trim(),
        "photo": productPhotoController.text,
      };

      await service.updateProduct(productId, data);

      // Reload Product
      await getProducts();
      _refreshSaleProducts();

      // Never pop a second route if the user already left this form while
      // the write was in flight.
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }

      ToastWidget.show(
        message: "Product updated successfully",
        type: ToastType.success,
      );
    } catch (e) {
      formError.value = e is ApiException && e.statusCode < 500
          ? e.message
          : 'Could not save product. Please try again.'.tr;
    } finally {
      isSaving.value = false;
    }
  }

  void onDeleteProduct(int productId, BuildContext context) async {
    if (!canDelete) return;
    showConfirmDialog(
      context: context,
      message: "Do you want to delete this product?".tr,
      onConfirm: () async {
        if (!canDelete) return;
        try {
          await service.deleteProduct(productId);
          // Refresh category list
          await getProducts();
          // If the deleted product was the last one matching the active
          // filters, reset them so the remaining products stay visible instead
          // of showing an empty "No products available" screen.
          _resetFiltersIfNoMatches();
          _refreshSaleProducts();

          Get.back();

          ToastWidget.show(
            message: "Product deleted successfully".tr,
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

  /// Clears filters when they hide every product even though products exist.
  void _resetFiltersIfNoMatches() {
    if (searchQuery.value.isNotEmpty) return;
    if (_masterList.isEmpty || filteredItems.isNotEmpty) return;

    filterWarehouseId.value = null;
    filterCategory.value = 'All';
    selectedStatus.value = 'All';
    selectedRecency.value = 'All';
  }

  /// Keeps an open Sale screen in sync after products are added/edited/deleted.
  void _refreshSaleProducts() {
    if (Get.isRegistered<SaleController>()) {
      Get.find<SaleController>().loadProductCategories();
    }
  }

  Map<String, dynamic>? findByBarcode(String code) {
    try {
      return _masterList.firstWhere(
        (p) => BarcodeUtils.equals((p['barcode'] ?? '').toString(), code),
      );
    } catch (_) {
      return null;
    }
  }

  void onBarcodeScanned(String code) {
    final product = findByBarcode(code);

    if (product != null) {
      scannedProduct.value = product;
      scanResultText.value = product['name'] ?? '';

      Get.snackbar('Found', product['name'] ?? '');

      gotoProductDetail(product);
    } else {
      scannedProduct.value = null;
      scanResultText.value = 'Not Found';

      Get.snackbar('Error', 'Product not found');
    }
  }

  /// Clears list filters only; the search field's clear button owns the query
  /// and form selections (category/unit/currency) are left untouched.
  void clearFilters() {
    filterWarehouseId.value = null;
    filterCategory.value = 'All';
    selectedStatus.value = 'All';
    selectedRecency.value = 'All';
  }
}
