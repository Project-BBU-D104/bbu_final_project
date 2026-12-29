import 'package:flutter/material.dart';
import 'package:frontend/controllers/warehouse_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:get/get.dart';

String warehouseValue(dynamic value) =>
    value == null || value.toString().trim().isEmpty
    ? 'Not available'.tr
    : value.toString();

class WarehouseCardWidget extends StatelessWidget {
  const WarehouseCardWidget({super.key, required this.warehouse});
  final Map<String, dynamic> warehouse;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<WarehouseController>();
    final theme = Theme.of(context);
    final name = warehouseValue(warehouse['name']);
    return AppListCard(
      onTap: () => c.gotoWarehouseDetail(warehouse),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Tooltip(
              message: name,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          WarehouseRowActions(warehouse: warehouse),
        ],
      ),
    );
  }
}

class WarehouseRowActions extends StatelessWidget {
  const WarehouseRowActions({super.key, required this.warehouse});
  final Map<String, dynamic> warehouse;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<WarehouseController>();
    return Obx(() {
      final busy = c.isSaving.value || c.isOpeningEdit.value;
      final id = warehouse['id'];
      final error = Theme.of(context).colorScheme.error;
      if (!RoleAccess.canEdit('warehouse')) return const SizedBox.shrink();
      return PopupMenuButton<String>(
        tooltip: 'Actions'.tr,
        enabled: !busy && id is int,
        icon: const Icon(Icons.more_vert),
        onSelected: (action) {
          if (id is! int) return;
          if (action == 'edit') {
            c.editWarehouse(context, id);
          } else if (action == 'delete') {
            c.deleteWarehouse(context, id);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'edit',
            child: Row(
              children: [
                const Icon(Icons.edit_outlined),
                const SizedBox(width: AppSpacing.sm),
                Text('Edit'.tr),
              ],
            ),
          ),
          if (RoleAccess.canFull('warehouse'))
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete_outline, color: error),
                  const SizedBox(width: AppSpacing.sm),
                  Text('Delete'.tr, style: TextStyle(color: error)),
                ],
              ),
            ),
        ],
      );
    });
  }
}
