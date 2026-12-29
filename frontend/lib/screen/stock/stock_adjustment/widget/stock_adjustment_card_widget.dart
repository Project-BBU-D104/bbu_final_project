import 'package:flutter/material.dart';
import 'package:frontend/controllers/stock_adjustment_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:get/get.dart';

String adjustmentValue(dynamic value) =>
    value == null || '$value'.trim().isEmpty ? '-' : '$value';
String adjustmentRelation(
  Map<String, dynamic> data,
  String name, [
  String field = 'name',
]) => adjustmentValue(data[name] is Map ? data[name][field] : null);
String adjustmentDirection(Map<String, dynamic> data) =>
    data['adjustment_type'] == 'increase'
    ? 'Increase'.tr
    : data['adjustment_type'] == 'decrease'
    ? 'Decrease'.tr
    : '-';
String adjustmentChange(Map<String, dynamic> data) =>
    '${adjustmentDirection(data)} ${data['adjustment_type'] == 'increase'
        ? '+'
        : data['adjustment_type'] == 'decrease'
        ? '-'
        : ''}${adjustmentValue(data['qty'])}';

String adjustmentSourceTypeLabel(dynamic source) => switch (source) {
  'count_correction' => 'Count correction'.tr,
  'damage' => 'Damage'.tr,
  'expiry' => 'Expiry'.tr,
  'loss' => 'Loss'.tr,
  'found' => 'Found'.tr,
  'other' => 'Other'.tr,
  _ => '-',
};

String adjustmentSignedQuantity(Map<String, dynamic> data) {
  final qty = adjustmentValue(data['qty']).replaceFirst(RegExp(r'^[+-]'), '');
  if (qty == '-') return '-';
  if (data['adjustment_type'] == 'increase') return '+$qty';
  if (data['adjustment_type'] == 'decrease') return '-$qty';
  return qty;
}

class StockAdjustmentCardWidget extends StatelessWidget {
  const StockAdjustmentCardWidget({super.key, required this.stockAdjustment});
  final Map<String, dynamic> stockAdjustment;
  @override
  Widget build(BuildContext context) {
    final c = Get.find<StockAdjustmentController>();
    final theme = Theme.of(context);
    final data = stockAdjustment;
    final reference = adjustmentValue(data['reference_no']);
    final product = adjustmentRelation(data, 'product');
    final meta =
        '${'Warehouse'.tr}: ${adjustmentRelation(data, 'warehouse')} · ${'Quantity'.tr}: ${adjustmentValue(data['qty'])}';
    return AppListCard(
      onTap: () => c.gotoStockAdjustmentDetailScreen(data),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: reference,
                        child: Text(
                          reference,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _AdjustmentTypeBadge(data: data),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Tooltip(
                  message: product,
                  child: Text(
                    product,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  meta,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          StockAdjustmentActions(id: int.tryParse('${data['id']}')),
        ],
      ),
    );
  }
}

class _AdjustmentTypeBadge extends StatelessWidget {
  const _AdjustmentTypeBadge({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final signedQty = adjustmentSignedQuantity(data);
    final (background, foreground) = switch (data['adjustment_type']) {
      'increase' =>
        dark
            ? (
                AppTokens.successMarkDarkBackground,
                AppTokens.successMarkDarkForeground,
              )
            : (
                AppTokens.successMarkLightBackground,
                AppTokens.successMarkLightForeground,
              ),
      'decrease' => (colors.errorContainer, colors.onErrorContainer),
      _ => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
    };
    return Semantics(
      label: '${adjustmentDirection(data)} $signedQty',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          ),
          child: Text(
            signedQty,
            maxLines: 1,
            style: theme.textTheme.labelMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class StockAdjustmentActions extends StatelessWidget {
  const StockAdjustmentActions({
    super.key,
    required this.id,
    this.closeDetailOnSuccess = false,
  });

  final int? id;
  final bool closeDetailOnSuccess;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<StockAdjustmentController>();
    final errorColor = Theme.of(context).colorScheme.error;
    if (!RoleAccess.canEdit('stock_adjustment')) {
      return const SizedBox.shrink();
    }
    return Obx(
      () => PopupMenuButton<String>(
        tooltip: 'Actions'.tr,
        enabled:
            !controller.isSaving.value &&
            !controller.isOpeningEdit.value &&
            id != null &&
            id! > 0,
        icon: const Icon(Icons.more_vert),
        onSelected: (action) {
          final adjustmentId = id;
          if (adjustmentId == null || adjustmentId <= 0) return;
          if (action == 'edit') {
            controller.editStockAdjustment(context, adjustmentId);
          } else if (action == 'delete') {
            controller.onDeleteStockAdjustment(
              adjustmentId,
              context,
              closeDetailOnSuccess: closeDetailOnSuccess,
            );
          }
        },
        itemBuilder: (_) => [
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
          if (RoleAccess.canFull('stock_adjustment'))
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete_outline, color: errorColor),
                  const SizedBox(width: AppSpacing.sm),
                  Text('Delete'.tr, style: TextStyle(color: errorColor)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
