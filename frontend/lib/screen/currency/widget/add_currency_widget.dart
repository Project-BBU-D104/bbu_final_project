import 'package:flutter/material.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class AddCurrencyWidget extends StatelessWidget {
  const AddCurrencyWidget({super.key});

  @override
  Widget build(BuildContext context) => const CurrencyForm();
}

class CurrencyForm extends StatelessWidget {
  const CurrencyForm({super.key, this.currencyId});

  final int? currencyId;

  @override
  Widget build(BuildContext context) {
    final ctr = Get.find<CurrencyController>();
    final id = currencyId;
    final title = id == null ? 'Add Currency' : 'Edit Currency';
    return Obx(() {
      final busy = ctr.isLoading.value;
      void close() => Navigator.of(context).pop();
      return PopScope(
        canPop: !busy,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.xxl,
              MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xxl,
            ),
            child: Form(
              key: ctr.key,
              child: AppFormSection(
                title: title,
                children: [
                  AppFormField(
                    controller: ctr.currencyCodeController,
                    label: 'Currency Code',
                    enabled: !busy,
                    validator: (value) =>
                        value!.isEmpty ? 'Please enter currency code'.tr : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFormField(
                    controller: ctr.currencyNameController,
                    label: 'Currency Name',
                    enabled: !busy,
                    validator: (value) =>
                        value!.isEmpty ? 'Please enter currency name'.tr : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFormField(
                    controller: ctr.currencySymbolController,
                    label: 'Currency symbol',
                    enabled: !busy,
                    validator: (value) => value!.isEmpty
                        ? 'Please enter currency symbol'.tr
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFormField(
                    controller: ctr.currencyRateController,
                    label: 'Exchange Rate',
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: validateExchangeRate,
                    wrapErrors: true,
                  ),
                  CheckboxListTile(
                    title: Text('Set as default currency'.tr),
                    value: ctr.isDefault.value,
                    onChanged: busy
                        ? null
                        : (value) => ctr.isDefault.value = value ?? false,
                  ),
                  CheckboxListTile(
                    title: Text('Status'.tr),
                    value: ctr.isActive.value,
                    onChanged: busy
                        ? null
                        : (value) => ctr.isActive.value = value ?? false,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppFormActions(
                    onCancel: close,
                    saving: busy,
                    saveLabel: id == null ? 'Save' : 'Update',
                    onSave: () {
                      if (ctr.key.currentState?.validate() != true) return;
                      FocusScope.of(context).unfocus();
                      if (id == null) {
                        ctr.onSaveCurrency(context);
                      } else {
                        ctr.onUpdateCurrency(id, context);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
