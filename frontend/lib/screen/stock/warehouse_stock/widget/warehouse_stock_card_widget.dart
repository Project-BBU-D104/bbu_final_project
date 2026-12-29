import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:frontend/controllers/warehouse_stock_controller.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/utils/role_access.dart';

String stockRelationLabel(Map<String, dynamic> stock, String relation) {
  final value = stock[relation];
  final name = value is Map ? '${value['name'] ?? ''}'.trim() : '';
  if (name.isNotEmpty) return name;
  final id = stock['${relation}_id'] ?? (value is Map ? value['id'] : null);
  return '${(relation == 'warehouse' ? 'Warehouse' : 'Product').tr} ${id ?? 'Unavailable'.tr}';
}

class WarehouseStockActions extends StatelessWidget {
  const WarehouseStockActions({super.key, required this.stock});
  final Map<String, dynamic> stock;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<WarehouseStockController>();
    final id = int.tryParse('${stock['id']}');
    final qty = num.tryParse('${stock['qty']}');
    final canTransfer = RoleAccess.canAccessRoute(AppRoutes.stockTransfer);
    final canAdjust = RoleAccess.canAccessRoute(AppRoutes.stockAdjustment);
    final canDelete =
        id != null && qty == 0 && RoleAccess.canFull('warehouse');
    if (!canTransfer && !canAdjust && !canDelete) {
      return const SizedBox.shrink();
    }
    return Obx(
      () => PopupMenuButton<String>(
        tooltip: 'Actions'.tr,
        enabled: !c.isSaving.value,
        onSelected: (action) {
          if (action == 'delete') {
            if (id != null) c.onDeleteWarehouseStock(id, context);
          } else {
            Get.toNamed(action);
          }
        },
        itemBuilder: (_) => [
          if (canTransfer)
            PopupMenuItem(
              value: AppRoutes.stockTransfer,
              child: Text('Stock Transfer'.tr),
            ),
          if (canAdjust)
            PopupMenuItem(
              value: AppRoutes.stockAdjustment,
              child: Text('Stock Adjustment'.tr),
            ),
          if (canDelete)
            PopupMenuItem(value: 'delete', child: Text('Delete'.tr)),
        ],
      ),
    );
  }
}

class WarehouseStockCardWidget extends StatelessWidget {
  const WarehouseStockCardWidget({super.key, required this.warehouseStock});
  final Map<String, dynamic> warehouseStock;
  @override
  Widget build(BuildContext context) => AppListCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(stockRelationLabel(warehouseStock, 'product')),
              Text(stockRelationLabel(warehouseStock, 'warehouse')),
              Text('${'Quantity'.tr}: ${warehouseStock['qty'] ?? 0}'),
            ],
          ),
        ),
        WarehouseStockActions(stock: warehouseStock),
      ],
    ),
  );
}
