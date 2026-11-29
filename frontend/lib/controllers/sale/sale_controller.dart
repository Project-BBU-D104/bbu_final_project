import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/controllers/search_controller.dart';
import 'package:frontend/constants/enum.dart';
import 'package:frontend/controllers/sale/sale_list_controller.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/global.dart';
import 'package:frontend/services/main_service/customer_service.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/services/main_service/payment_type_service.dart';
import 'package:frontend/services/main_service/product_service.dart';
import 'package:frontend/services/main_service/sale_service.dart';
import 'package:frontend/services/main_service/system_configuration_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/barcode_utils.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/utils/sale_currency_calculator.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';

class SaleController extends GetxController {
  SaleController({
    SaleService? service,
    ProductService? productService,
    CustomerService? customerService,
    CurrencyService? currencyService,
    PaymentTypeService? paymentTypeService,
    IStorageService? storageService,
    SystemConfigurationService? configurationService,
  }) : service = service ?? SaleService(),
       productService = productService ?? ProductService(),
       customerService = customerService ?? CustomerService(),
       currencyService = currencyService ?? CurrencyService(),
       paymentTypeService = paymentTypeService ?? PaymentTypeService(),
       _storageService = storageService,
       configurationService =
           configurationService ?? SystemConfigurationService();

  final SaleService service;
  final ProductService productService;
  final CustomerService customerService;
  final CurrencyService currencyService;
  final PaymentTypeService paymentTypeService;

  Map<int, Map<String, dynamic>>? _catalog;
  final SystemConfigurationService configurationService;
  final IStorageService? _storageService;
  IStorageService get _localStorage => _storageService ?? storage;
  Map<String, dynamic>? get _quotedCurrency =>
      _catalog?.values.firstOrNull?['pos_currency'] as Map<String, dynamic>?;

  final categories = <Map<String, dynamic>>[].obs;
  final customers = <Map<String, dynamic>>[].obs;
  final paymentTypes = <Map<String, dynamic>>[].obs;
  final currencies = <Map<String, dynamic>>[].obs;
  final currency = Rxn<Map<String, dynamic>>();
  final selectedCustomer = Rxn<Map<String, dynamic>>();
  final selectedPaymentType = Rxn<Map<String, dynamic>>();
  final cart = <(int, int), Map<String, dynamic>>{}.obs;

  /// Null keeps the adaptive default until the user chooses a layout.
  final productGridView = RxnBool();
  final productGridColumns = 2.obs;
  Future<void> _layoutSave = Future.value();
  final isLoading = false.obs;
  final isCustomersLoading = false.obs;
  final isPaymentTypesLoading = false.obs;
  final isProcessingPayment = false.obs;

  final searchCtr = SearchController();
  final productLoadError = ''.obs;
  final customerLoadError = ''.obs;
  final paymentTypesLoadError = ''.obs;
  final currencyLoadError = ''.obs;
  final checkoutError = ''.obs;
  final needsPriceRefresh = false.obs;
  final isConfirmingPayment = false.obs;
  bool get checkoutBusy =>
      isConfirmingPayment.value || isProcessingPayment.value;
  final _pending = Rxn<Map<String, dynamic>>();
  String? _owner;
  final checkoutConflict = false.obs;
  String? get _scope {
    final id = _localStorage.lastUserLoginRead['user']?['id'];
    return id == null ? null : '${service.baseUrl}|$id';
  }

  bool get hasPendingCheckout => _pending.value != null && _owner == _scope;
  bool get cartLocked => checkoutBusy || hasPendingCheckout;
  PendingCheckoutStorage? get _pendingStorage => switch (_localStorage) {
    final PendingCheckoutStorage pending => pending,
    _ => null,
  };

  Future<void> restorePendingCheckout() async {
    final owner = _scope;
    final entry = owner == null
        ? null
        : await _pendingStorage?.readPendingCheckout(owner);
    if (_scope == owner) {
      _owner = owner;
      _pending.value = entry;
      checkoutConflict.value = entry?['conflict'] == true;
    }
  }

  Future<void> _save(String owner, Map<String, dynamic>? entry) async {
    final pendingStorage = _pendingStorage;
    if (pendingStorage == null) {
      throw StateError('Checkout storage unavailable');
    }
    await pendingStorage.writePendingCheckout(owner, entry);
    if (_scope == owner) {
      _owner = owner;
      _pending.value = entry;
      checkoutConflict.value = entry?['conflict'] == true;
    }
  }

  Future<void> dismissConflict() async {
    if (checkoutBusy || !hasPendingCheckout || !checkoutConflict.value) return;
    isProcessingPayment.value = true;
    try {
      await _save(_owner!, null);
      checkoutError.value = '';
    } catch (_) {
      checkoutError.value = 'Unable to save checkout. Please try again.'.tr;
    } finally {
      isProcessingPayment.value = false;
    }
  }

  bool get canCheckout =>
      !checkoutBusy &&
      cart.isNotEmpty &&
      cart.values.every((row) => row['qty'] <= row['available_qty']) &&
      selectedCustomer.value != null &&
      selectedPaymentType.value != null &&
      !needsPriceRefresh.value &&
      subtotal != null &&
      subtotal! > 0;

  /// Exchange rates share a base, so their ratio gives riel per US dollar.
  double? get usdToKhrRate {
    double? rateFor(String code) {
      final row = currencies.firstWhereOrNull(
        (item) => item['code']?.toString().trim().toUpperCase() == code,
      );
      final rate = double.tryParse(row?['exchange_rate']?.toString() ?? '');
      return rate != null && rate.isFinite && rate > 0 ? rate : null;
    }

    final usd = rateFor('USD');
    final khr = rateFor('KHR');
    if (usd == null || khr == null) return null;
    final result = khr / usd;
    return result.isFinite && result > 0 ? result : null;
  }

  @override
  void onClose() {
    searchCtr.onClose();
    super.onClose();
  }

  /// Categories with products filtered by the search keyword.
  /// Categories that have no matching products are hidden while searching.
  List<Map<String, dynamic>> get filteredCategories {
    final keyword = searchCtr.keyword.value.trim().toLowerCase();

    if (keyword.isEmpty) return categories;

    final result = <Map<String, dynamic>>[];

    for (final category in categories) {
      final products = (category['products'] as List? ?? [])
          .cast<Map<String, dynamic>>()
          .where((product) {
            final name = (product['name'] ?? '').toString().toLowerCase();
            final barcode = (product['barcode'] ?? '').toString().toLowerCase();

            return name.contains(keyword) ||
                BarcodeUtils.matches(barcode, keyword);
          })
          .toList();

      if (products.isNotEmpty) {
        result.add({...category, 'products': products});
      }
    }

    return result;
  }

  @override
  void onInit() {
    super.onInit();
    unawaited(
      restorePendingCheckout().catchError((Object _) {
        checkoutError.value = 'Unable to save checkout. Please try again.'.tr;
      }),
    );
    loadProductLayout();
    loadProductCategories();
    loadCustomers();
    loadPaymentTypes();
    loadCurrency();
  }

  void loadProductLayout() {
    final saved = _localStorage.readStorage<dynamic>(StorageKey.saleLayout);
    if (saved is! Map) return;
    final grid = saved['grid'];
    final columns = saved['columns'];
    if (grid is bool) productGridView.value = grid;
    if (columns is int &&
        columns >= 2 &&
        columns <= AppTokens.saleGridMaxColumns) {
      productGridColumns.value = columns;
    }
  }

  Future<void> setProductLayout({required bool grid, int? columns}) {
    if (columns != null &&
        (columns < 2 || columns > AppTokens.saleGridMaxColumns)) {
      return Future.value();
    }
    if (columns != null) productGridColumns.value = columns;
    productGridView.value = grid;
    final preference = {'grid': grid, 'columns': productGridColumns.value};
    _layoutSave = _layoutSave
        .then(
          (_) => _localStorage.writeStorage(StorageKey.saleLayout, preference),
        )
        .catchError((Object error) {
          debugPrint('Unable to save sale layout: $error');
        });
    return _layoutSave;
  }

  /// Load the currency selected in the signed-in user's system configuration.
  Future<void> loadCurrency() async {
    currencyLoadError.value = '';
    try {
      final user = _localStorage.lastUserLoginRead['user'];
      final configId = user is Map
          ? int.tryParse(user['system_configuration_id']?.toString() ?? '')
          : null;
      if (configId == null) {
        throw const FormatException('Missing system configuration');
      }
      final results = await Future.wait([
        currencyService.getCurrencies(),
        configurationService.getSystemConfigurationById(configId),
      ]);
      final response = results[0];
      final config = results[1];
      if (response is! List || config is! Map) {
        throw const FormatException('Invalid currency configuration');
      }
      final configured = config['default_currency'];
      final id = configured is Map
          ? configured['id']
          : config['default_currency_id'];
      final rows = List<Map<String, dynamic>>.from(response);
      final selected = rows.firstWhereOrNull(
        (row) => id != null && row['id']?.toString() == id.toString(),
      );
      if (selected == null) {
        throw const FormatException('Configured currency missing');
      }
      currencies.assignAll(rows);
      currency.value = _quotedCurrency ?? selected;
    } catch (error) {
      currencies.clear();
      currency.value = _quotedCurrency;
      if (_quotedCurrency != null) return;
      currencyLoadError.value =
          'Unable to load the configured sale currency. Please check system configuration and retry.'
              .tr;
    }
  }

  Future<void> loadPaymentTypes() async {
    paymentTypesLoadError.value = '';
    try {
      isPaymentTypesLoading.value = true;
      final response = await paymentTypeService.getPaymentTypes();
      if (response is! List) throw const FormatException('Expected list');
      {
        paymentTypes.value = List<Map<String, dynamic>>.from(
          response,
        ).where((paymentType) => paymentType['status'] == true).toList();
        selectedPaymentType.value =
            paymentTypes.firstWhereOrNull(
              (row) => row['id'] == selectedPaymentType.value?['id'],
            ) ??
            paymentTypes.firstOrNull;
      }
    } catch (error) {
      paymentTypesLoadError.value =
          'Unable to load payment types. Please try again.'.tr;
    } finally {
      isPaymentTypesLoading.value = false;
    }
  }

  void selectPaymentType(Map<String, dynamic> paymentType) {
    if (cartLocked) return;
    selectedPaymentType.value = paymentType;
  }

  Future<void> loadCustomers() async {
    customerLoadError.value = '';
    try {
      isCustomersLoading.value = true;
      final response = await customerService.getCustomers();
      if (response is! List) throw const FormatException('Expected list');
      {
        customers.value = List<Map<String, dynamic>>.from(response);
        selectedCustomer.value =
            customers.firstWhereOrNull(
              (row) => row['id'] == selectedCustomer.value?['id'],
            ) ??
            customers.firstOrNull;
      }
    } catch (error) {
      customerLoadError.value =
          'Unable to load customers. Please try again.'.tr;
    } finally {
      isCustomersLoading.value = false;
    }
  }

  void selectCustomer(Map<String, dynamic> customer) {
    if (cartLocked) return;
    selectedCustomer.value = customer;
  }

  Future<void> loadProductCategories() async {
    productLoadError.value = '';
    try {
      isLoading.value = true;
      final response = await service.getProductCategories();
      if (response is! List) throw const FormatException('Expected list');
      {
        final categoryList = response.map<Map<String, dynamic>>((rawCategory) {
          if (rawCategory is! Map) {
            throw const FormatException('Invalid category');
          }
          final category = Map<String, dynamic>.from(rawCategory);
          final rawProducts = category['products'] ?? [];
          if (rawProducts is! List) {
            throw const FormatException('Invalid products');
          }
          category['products'] = rawProducts.map<Map<String, dynamic>>((
            rawProduct,
          ) {
            if (rawProduct is! Map) {
              throw const FormatException('Invalid product');
            }
            final product = Map<String, dynamic>.from(rawProduct);
            final id = int.tryParse(product['id']?.toString() ?? '');
            if (id == null) throw const FormatException('Invalid product ID');
            return {
              ...product,
              'id': id,
              if (product['pos_price'] != null)
                'sale_price': product['pos_price'],
            };
          }).toList();
          return category;
        }).toList();
        await _mergeProductDetails(categoryList);
        _catalog = {
          for (final category in categoryList)
            for (final product in category['products'])
              product['id'] as int: product as Map<String, dynamic>,
        };
        final displayCurrency = _catalog!.values.firstOrNull?['pos_currency'];
        if (displayCurrency is Map<String, dynamic>) {
          currency.value = displayCurrency;
          currencyLoadError.value = '';
        }
        categories.value = categoryList;
        if (cart.isNotEmpty) {
          final limits = {
            for (final category in categoryList)
              for (final product in category['products'])
                for (final row in warehouses(product))
                  (product['id'] as int, row['warehouse_id'] as int):
                      row['qty'] as int,
          };
          cart.assignAll({
            for (final entry in cart.entries)
              entry.key: {
                ...entry.value,
                if (_catalog![entry.key.$1] case final product?) ...{
                  'sale_price': product['sale_price'],
                  'currency_id': product['currency_id'],
                  'currency': product['currency'],
                  'pos_price': product['pos_price'],
                  'pos_currency': product['pos_currency'],
                },
                'available_qty': limits[entry.key] ?? 0,
              },
          });
        }
      }
    } catch (error) {
      productLoadError.value = 'Unable to load products. Please try again.'.tr;
    } finally {
      isLoading.value = false;
    }
  }

  /// Older product-category APIs omit barcodes and product currencies.
  Future<void> _mergeProductDetails(
    List<Map<String, dynamic>> categoryList,
  ) async {
    try {
      final response = await productService.getProducts();
      if (response is! List) return;

      final barcodes = <int, String>{};
      final currenciesByProduct = <int, Map<String, dynamic>>{};

      for (final product in response) {
        if (product is! Map) continue;

        final id = int.tryParse(product['id']?.toString() ?? '');
        final barcode = product['barcode']?.toString().trim() ?? '';

        if (id != null && barcode.isNotEmpty) {
          barcodes[id] = barcode;
        }
        final productCurrency = product['currency'];
        if (id != null && productCurrency is Map) {
          currenciesByProduct[id] = Map<String, dynamic>.from(productCurrency);
        }
      }

      for (final category in categoryList) {
        final products = category['products'];
        if (products is! List) continue;

        for (final product in products) {
          if (product is! Map) continue;

          final id = int.tryParse(product['id']?.toString() ?? '');
          final barcode = barcodes[id];

          if (barcode != null) {
            product['barcode'] = barcode;
          }
          final productCurrency = currenciesByProduct[id];
          if (product['currency'] == null && productCurrency != null) {
            product['currency'] = productCurrency;
          }
        }
      }
    } catch (_) {
      // Barcode lookup is optional; keep the product list usable if it fails.
    }
  }

  static List<Map<String, dynamic>> warehouses(Map<String, dynamic> product) {
    final rows = product['warehouse_availability'];
    if (rows is! List ||
        rows.any(
          (r) =>
              r is! Map<String, dynamic> ||
              r['warehouse_id'] is! int ||
              r['warehouse_name'] is! String ||
              r['qty'] is! int,
        )) {
      return [];
    }
    return rows.cast<Map<String, dynamic>>();
  }

  /// Return the product's own currency, without guessing when it is missing.
  Map<String, dynamic>? currencyForProduct(Map<String, dynamic> product) {
    final quote = product['pos_currency'];
    if (quote is Map<String, dynamic>) return quote;
    final raw = product['currency'];
    final productCurrency = raw is Map ? Map<String, dynamic>.from(raw) : null;
    final id = product['currency_id'] ?? productCurrency?['id'];
    final known = currencies.firstWhereOrNull(
      (row) => id != null && row['id']?.toString() == id.toString(),
    );
    if (known != null) return {...?productCurrency, ...known};
    if (productCurrency?['symbol'] != null) return productCurrency;
    return null;
  }

  void addProduct(Map<String, dynamic> product, {int? warehouseId}) {
    if (cartLocked) return;
    if (_catalog != null) {
      final current = _catalog![product['id']];
      if (current == null) return;
      product = current;
    }
    final rows = warehouses(product);
    final row = warehouseId == null
        ? rows.singleOrNull
        : rows.firstWhereOrNull((r) => r['warehouse_id'] == warehouseId);
    if (row == null) return;
    final key = (product['id'] as int, row['warehouse_id'] as int);
    final quantity = (cart[key]?['qty'] as int? ?? 0) + 1;
    if (quantity > row['qty']) return;
    cart[key] = {
      ...product,
      'warehouse_id': key.$2,
      'warehouse_name': row['warehouse_name'],
      'available_qty': row['qty'],
      'qty': quantity,
    };
  }

  void changeQuantity(int productId, int warehouseId, int change) {
    if (cartLocked) return;
    final key = (productId, warehouseId);
    final product = cart[key];
    if (product == null) return;
    final quantity = (product['qty'] as int) + change;
    if (quantity <= 0) {
      cart.remove(key);
    } else if (change < 0 || quantity <= product['available_qty']) {
      cart[key] = {...product, 'qty': quantity};
    }
  }

  List<Map<String, dynamic>> get selectedProducts => cart.values.toList();

  int get totalItems => cart.values.fold<int>(
    0,
    (total, product) => total + (product['qty'] as int),
  );

  BigInt? get _subtotalMinor {
    final target = currency.value;
    if (target == null || target['id'] == null || target['code'] == null) {
      return null;
    }
    var total = BigInt.zero;
    for (final product in cart.values) {
      final qty = product['qty'];
      if (qty is! int || qty <= 0) return null;
      final quote = product['pos_currency'];
      if (quote != null && (quote is! Map || quote['id'] != target['id'])) {
        return null;
      }
      // Quoted units are already rounded in the sale currency.
      final quoted = quote != null;
      final unit = SaleCurrencyCalculator.convertedLineMinor(
        price: quoted ? product['pos_price'] : product['sale_price'],
        quantity: 1,
        source: quoted
            ? const {'exchange_rate': 1}
            : currencyForProduct(product),
        target: quoted ? {...target, 'exchange_rate': 1} : target,
      );
      if (unit == null) return null;
      total += unit * BigInt.from(qty);
    }
    final max = SaleCurrencyCalculator.decimalPlaces(target) == 0
        ? BigInt.parse('9999999999')
        : BigInt.parse('999999999999');
    return total <= max ? total : null;
  }

  String? get confirmedSubtotal {
    final target = currency.value;
    final total = _subtotalMinor;
    if (target == null || total == null) return null;
    return SaleCurrencyCalculator.formatMinor(
      total,
      SaleCurrencyCalculator.decimalPlaces(target),
    );
  }

  double? get subtotal => double.tryParse(confirmedSubtotal ?? '');

  void onCurrentSale() {
    Get.toNamed(AppRoutes.currentSale);
  }

  Future<void> refreshSalePrices() async {
    if (checkoutBusy) return;
    await Future.wait([loadCurrency(), loadProductCategories()]);
    if (currencyLoadError.value.isEmpty &&
        productLoadError.value.isEmpty &&
        subtotal != null) {
      needsPriceRefresh.value = false;
      checkoutError.value = '';
    }
  }

  Future<void> onPayment() async {
    if (checkoutBusy) return;
    final owner = _scope;
    if (owner == null) {
      ToastWidget.show(
        message: 'Unable to identify the logged-in user.'.tr,
        type: ToastType.error,
      );
      return;
    }
    isProcessingPayment.value = true;
    try {
      await restorePendingCheckout();
    } catch (_) {
      checkoutError.value = 'Unable to save checkout. Please try again.'.tr;
      return;
    } finally {
      isProcessingPayment.value = false;
    }
    if (_scope != owner) return;
    if (hasPendingCheckout) {
      if (!checkoutConflict.value) await _submit(owner, _pending.value!);
      return;
    }
    final customer = selectedCustomer.value;
    final paymentType = selectedPaymentType.value;
    if (selectedProducts.isEmpty || customer == null || paymentType == null) {
      ToastWidget.show(
        message:
            'Select a customer, payment type, and at least one product.'.tr,
        type: ToastType.error,
      );
      return;
    }
    if (!canCheckout) return;
    isConfirmingPayment.value = true;
    checkoutError.value = '';
    try {
      final confirmedProducts = selectedProducts
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final total = subtotal!;
      final displayCurrency = currency.value;
      final method = paymentType['name']?.toString() ?? '';
      final confirmed = await Get.dialog<bool>(
        AlertDialog(
          title: Text('Confirm payment'.tr),
          content: Text(
            'Charge @amount to @customer using @method?'.trParams({
              'amount': CurrencyFormatter.format(total, displayCurrency),
              'customer': customer['name']?.toString() ?? '',
              'method': method,
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: Text('Cancel'.tr),
            ),
            ElevatedButton(
              onPressed: () => Get.back(result: true),
              child: Text('Confirm'.tr),
            ),
          ],
        ),
        barrierDismissible: false,
      );
      if (confirmed != true) return;

      if (_scope != owner) return;
      final random = Random.secure();
      final id = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final entry = {
        'currency': displayCurrency,
        'request': {
          'checkout_id': id,
          'customer_id': customer['id'],
          'payment_type_id': paymentType['id'],
          'currency_id': displayCurrency!['id'],
          'expected_total': total.toStringAsFixed(2),
          'sale_items': [
            for (final p in confirmedProducts)
              {
                'product_id': p['id'],
                'warehouse_id': p['warehouse_id'],
                'qty': p['qty'],
              },
          ],
        },
      };
      try {
        await _save(owner, entry);
      } catch (_) {
        checkoutError.value = 'Unable to save checkout. Please try again.'.tr;
        return;
      }
      if (_scope == owner) await _submit(owner, entry);
    } finally {
      isConfirmingPayment.value = false;
    }
  }

  Future<void> _submit(String owner, Map<String, dynamic> entry) async {
    isProcessingPayment.value = true;
    checkoutError.value = '';
    final request = Map<String, dynamic>.from(entry['request']);
    try {
      late final Map<String, dynamic> receipt;
      try {
        receipt = await service.checkout(request);
      } on ApiException catch (error) {
        if (_scope != owner) return;
        if (error.statusCode >= 500) SaleListController.invalidateCache();
        checkoutError.value = error.message;
        if ([404, 405].contains(error.statusCode)) {
          checkoutError.value = 'Checkout requires a backend upgrade.'.tr;
        } else if ([400, 422].contains(error.statusCode)) {
          if (error.message ==
                  'Cart prices have changed. Review the updated total.' ||
              error.message == 'Sale currency changed. Refresh the cart.') {
            needsPriceRefresh.value = true;
          }
          await loadProductCategories();
          if (_scope != owner) return;
          _restoreDraft(request);
          await _save(owner, null);
        } else if (error.statusCode == 409) {
          checkoutConflict.value = true;
          await _save(owner, {...entry, 'conflict': true});
        }
        return;
      }
      _validateReceipt(receipt, request);
      SaleListController.invalidateCache();
      if (_scope != owner) return;
      await loadProductCategories();
      if (_scope != owner) return;
      if (productLoadError.value.isNotEmpty) {
        checkoutError.value = productLoadError.value;
        return;
      }
      await _save(owner, null);
      if (_scope != owner) return;
      cart.clear();
      selectedCustomer.value = null;
      selectedPaymentType.value = null;
      Get.offNamed(
        AppRoutes.paymentSuccess,
        arguments: {...receipt, 'currency': entry['currency']},
      );
    } catch (_) {
      SaleListController.invalidateCache();
      checkoutError.value = 'Unable to complete payment. Please try again.'.tr;
    } finally {
      isProcessingPayment.value = false;
    }
  }

  void _restoreDraft(Map<String, dynamic> request) {
    for (final line in request['sale_items']) {
      final id = line['product_id'] as int;
      final warehouse = line['warehouse_id'] as int;
      final key = (id, warehouse);
      final product = _catalog?[id];
      final row = product == null
          ? null
          : warehouses(
              product,
            ).firstWhereOrNull((r) => r['warehouse_id'] == warehouse);
      cart[key] = {
        ...?cart[key],
        ...?product,
        'id': id,
        'warehouse_id': warehouse,
        'name': product?['name'] ?? cart[key]?['name'] ?? '#$id',
        'warehouse_name': row?['warehouse_name'] ?? '#$warehouse',
        'available_qty': row?['qty'] ?? 0,
        'qty': line['qty'],
      };
    }
    selectedCustomer.value =
        customers.firstWhereOrNull((r) => r['id'] == request['customer_id']) ??
        (selectedCustomer.value?['id'] == request['customer_id']
            ? selectedCustomer.value
            : null);
    selectedPaymentType.value =
        paymentTypes.firstWhereOrNull(
          (r) => r['id'] == request['payment_type_id'],
        ) ??
        (selectedPaymentType.value?['id'] == request['payment_type_id']
            ? selectedPaymentType.value
            : null);
  }

  void _validateReceipt(
    Map<String, dynamic> receipt,
    Map<String, dynamic> request,
  ) {
    int cents(dynamic value) {
      if (value is! String || !RegExp(r'^\d+\.\d{2}$').hasMatch(value)) {
        throw const FormatException('Invalid receipt amount');
      }
      return int.parse(value.replaceAll('.', ''));
    }

    final expected = {
      for (final line in request['sale_items'])
        (line['product_id'], line['warehouse_id']): line['qty'],
    };
    final date = DateTime.tryParse(receipt['payment_date']?.toString() ?? '');
    if (receipt['checkout_id'] != request['checkout_id'] ||
        receipt['reference_no'] != request['checkout_id'] ||
        receipt['sale_id'] is! int ||
        receipt['sale_id'] <= 0 ||
        receipt['invoice_no'] != 'POS-${receipt['sale_id']}' ||
        receipt['customer'] is! String ||
        receipt['payment_method'] is! String ||
        date == null ||
        !date.isUtc ||
        receipt['lines'] is! List ||
        receipt['total'] != request['expected_total']) {
      throw const FormatException('Invalid receipt');
    }
    var total = 0;
    for (final line in receipt['lines']) {
      if (line is! Map ||
          line['product_name'] is! String ||
          line['qty'] is! int ||
          line['qty'] !=
              expected.remove((line['product_id'], line['warehouse_id'])) ||
          cents(line['sale_price']) * line['qty'] != cents(line['subtotal'])) {
        throw const FormatException('Invalid receipt line');
      }
      total += cents(line['subtotal']);
    }
    if (expected.isNotEmpty ||
        cents(receipt['subtotal']) != total ||
        cents(receipt['total']) != total) {
      throw const FormatException('Invalid receipt total');
    }
  }

  void onConfirm() {
    Get.offNamed(AppRoutes.paymentSuccess);
  }
}
