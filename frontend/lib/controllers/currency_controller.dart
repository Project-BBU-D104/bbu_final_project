import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/screen/currency/widget/add_currency_widget.dart';
import 'package:frontend/screen/currency/widget/edit_currency_widget.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:frontend/controllers/search_controller.dart';

String? validateExchangeRate(String? raw) {
  final rate = double.tryParse(raw?.trim() ?? '');
  return rate != null && rate.isFinite && rate > 0
      ? null
      : 'Enter a finite exchange rate greater than zero.'.tr;
}

class CurrencyController extends GetxController {
  CurrencyController({CurrencyService? service})
    : service = service ?? CurrencyService();

  final CurrencyService service;

  var isLoading = false.obs;

  final currencyNameController = TextEditingController();
  final currencyCodeController = TextEditingController();
  final currencySymbolController = TextEditingController();
  final currencyRateController = TextEditingController();
  final isDefault = false.obs;
  final isActive = false.obs;

  final key = GlobalKey<FormState>();

  var currencyList = <Map<String, dynamic>>[].obs;
  final searchCurrencyList = <Map<String, dynamic>>[].obs;

  static final List<Map<String, dynamic>> _cache = [];
  static DateTime? _cachedAt;
  static const Duration _cacheTtl = Duration(seconds: 60);

  static bool get _hasFreshCache =>
      _cachedAt != null && DateTime.now().difference(_cachedAt!) < _cacheTtl;

  @override
  void onInit() {
    super.onInit();

    if (_hasFreshCache) {
      currencyList.value = List<Map<String, dynamic>>.from(_cache);
      searchCurrencyList.value = currencyList;
    } else {
      getCurrencyList();
    }

    final search = Get.put(SearchController());

    ever(search.keyword, (search) {
      searchCurrency(search);
    });
  }

  void onClear() {
    currencyNameController.clear();
    currencyCodeController.clear();
    currencySymbolController.clear();
    currencyRateController.clear();

    isDefault.value = false;
    isActive.value = false;
  }

  Future<void> getCurrencyList() async {
    try {
      isLoading.value = true;

      final resp = await service.getCurrencies();

      if (resp is List) {
        currencyList.value = List<Map<String, dynamic>>.from(resp);

        searchCurrencyList.value = currencyList;

        _cache
          ..clear()
          ..addAll(currencyList);
        _cachedAt = DateTime.now();
      }
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      isLoading.value = false;
    }
  }

  void searchCurrency(String keyword) {
    final search = keyword.trim().toLowerCase();
    if (search.isEmpty) {
      searchCurrencyList.value = currencyList;
    }

    searchCurrencyList.value = currencyList.where((currency) {
      final name = currency["name"]?.toLowerCase() ?? "";
      final code = currency["code"]?.toLowerCase() ?? "";
      final symbol = currency["symbol"]?.toLowerCase() ?? "";
      return name.contains(search) ||
          code.contains(search) ||
          symbol.contains(search);
    }).toList();
  }

  void addCurrency(BuildContext context) {
    onClear();
    AppFormShell.show(
      context,
      const AddCurrencyWidget(),
      preferBottomSheet: true,
    );
  }

  Map<String, dynamic> get _formData => {
    "name": currencyNameController.text,
    "code": currencyCodeController.text,
    "symbol": currencySymbolController.text,
    "exchange_rate": double.parse(currencyRateController.text.trim()),
    "is_default": isDefault.value,
    "status": isActive.value,
  };

  Future<void> onSaveCurrency(BuildContext context) async {
    if (isLoading.value ||
        validateExchangeRate(currencyRateController.text) != null) {
      return;
    }
    try {
      isLoading.value = true;
      await service.createCurrency(_formData);

      ToastWidget.show(
        message: "Currency created successfully",
        type: ToastType.success,
      );

      await getCurrencyList();

      if (context.mounted) Navigator.pop(context);

      onClear();
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      isLoading.value = false;
    }
  }

  void editCurrency(BuildContext context, int currencyId) async {
    try {
      final currency = await service.getCurrencyById(currencyId);
      if (!context.mounted) return;

      currencyNameController.text = currency["name"] ?? "";
      currencyCodeController.text = currency["code"] ?? "";
      currencySymbolController.text = currency["symbol"] ?? "";
      currencyRateController.text = currency["exchange_rate"]?.toString() ?? "";
      isDefault.value = currency["is_default"] ?? false;
      isActive.value = currency["status"] ?? false;

      AppFormShell.show(
        context,
        EditCurrencyWidget(currencyId: currencyId),
        preferBottomSheet: true,
      );
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    }
  }

  Future<void> onUpdateCurrency(int currencyId, BuildContext context) async {
    if (isLoading.value ||
        validateExchangeRate(currencyRateController.text) != null) {
      return;
    }
    try {
      isLoading.value = true;
      await service.updateCurrency(currencyId, _formData);

      await getCurrencyList();

      if (context.mounted) Navigator.pop(context);

      ToastWidget.show(
        message: "Currency updated successfully",
        type: ToastType.success,
      );

      onClear();
    } catch (e) {
      ToastWidget.show(message: e.toString(), type: ToastType.error);
    } finally {
      isLoading.value = false;
    }
  }

  void onDeleteCurrency(BuildContext context, int currencyId) async {
    showConfirmDialog(
      context: context,
      message: "Do you want to delete this currency?".tr,
      onConfirm: () async {
        try {
          await service.deleteCurrency(currencyId);

          // Refresh currency list
          await getCurrencyList();

          ToastWidget.show(
            message: "Currency deleted successfully".tr,
            type: ToastType.success,
          );

          Get.back();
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
