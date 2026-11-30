import 'package:flutter/material.dart';
import 'package:frontend/controllers/purchase/purchase_controller.dart';
import 'package:frontend/controllers/warehouse_controller.dart';
import 'package:frontend/screen/purchases/widget/purchase_item_form.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:get/get.dart';

class PurchaseItemRowWidget extends StatelessWidget {
  PurchaseItemRowWidget({
    super.key,
    required this.item,
    required this.onRemove,
    this.canRemove = true,
    this.enabled = true,
  });

  final PurchaseItemForm item;
  final VoidCallback onRemove;
  final bool canRemove;
  final bool enabled;

  final purchaseCtr = Get.find<PurchaseController>();
  final warehouses = Get.find<WarehouseController>();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Obx(() {
                    final products = purchaseCtr.availableProducts;
                    final selectedId = item.product.value?["id"];
                    final validSelection = products.any(
                      (p) => p['id'] == selectedId,
                    );
                    final canSelect =
                        enabled &&
                        purchaseCtr.selectedWarehouse.value != null &&
                        !warehouses.isLoading.value &&
                        warehouses.loadError.value.isEmpty;
                    return DropdownButtonFormField<int>(
                      key: ValueKey(item.product.value?["id"]),
                      value: validSelection ? selectedId : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Product'.tr,
                        hintText: purchaseCtr.selectedWarehouse.value == null
                            ? 'Select a warehouse'.tr
                            : products.isEmpty
                            ? 'No products available'.tr
                            : null,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: products
                          .map(
                            (product) => DropdownMenuItem<int>(
                              value: product["id"],
                              child: Text(product["name"] ?? ""),
                            ),
                          )
                          .toList(),
                      onChanged: canSelect
                          ? (value) {
                              if (value == null) {
                                item.product.value = null;
                                return;
                              }
                              final product = products.firstWhere(
                                (p) => p["id"] == value,
                              );
                              item.product.value = product;
                              item.costCtrl.text = (product["cost_price"] ?? 0)
                                  .toString();
                            }
                          : null,
                      validator: (value) =>
                          value == null ? 'Select a product'.tr : null,
                    );
                  }),
                ),
                if (canRemove)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    tooltip: 'Delete'.tr,
                    onPressed: enabled ? onRemove : null,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Obx(() {
              final currency = item.product.value?['currency'];
              final productCurrency = currency is Map<String, dynamic>
                  ? currency
                  : null;
              return Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: item.qtyCtrl,
                      enabled: enabled,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Qty'.tr,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (value) {
                        final qty = double.tryParse(value ?? '');
                        return qty == null || qty <= 0
                            ? 'Enter a quantity greater than zero'.tr
                            : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: item.costCtrl,
                      enabled: enabled,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Cost Price'.tr,
                        prefixText: productCurrency?['symbol']?.toString(),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (value) {
                        final cost = double.tryParse(value ?? '');
                        return cost == null || cost <= 0
                            ? 'Enter a cost greater than zero'.tr
                            : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      CurrencyFormatter.format(item.subtotal, productCurrency),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}
