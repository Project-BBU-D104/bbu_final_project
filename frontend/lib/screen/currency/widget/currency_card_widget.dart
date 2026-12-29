import 'package:flutter/material.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:get/get.dart';

class CurrencyCardWidget extends StatelessWidget {
  const CurrencyCardWidget({super.key, required this.currency});
  final Map<String, dynamic> currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = Get.find<CurrencyController>();
    final currencyId = currency['id'] is int ? currency['id'] as int : null;
    final name = (currency['name'] ?? '').toString().trim();
    final isDefault = currency['is_default'] == true;
    final rate = currency['exchange_rate']?.toString() ?? '-';
    return AppListCard(
      onTap: currencyId == null || !RoleAccess.canEdit('currency')
          ? null
          : () => controller.editCurrency(context, currencyId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Tooltip(
                  message: name,
                  child: Text(
                    name.isEmpty ? '-' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              if (isDefault) ...[
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: AppStatusBadge(
                    label: 'Default'.tr,
                    tone: AppStatusTone.success,
                    compact: true,
                    maxLines: 1,
                  ),
                ),
              ],
              if (RoleAccess.canEdit('currency'))
                PopupMenuButton<String>(
                  tooltip: 'Actions'.tr,
                  onSelected: (value) {
                    if (currencyId == null) return;
                    if (value == 'edit') {
                      controller.editCurrency(context, currencyId);
                    } else if (value == 'delete') {
                      controller.onDeleteCurrency(context, currencyId);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          const Icon(Icons.edit_outlined),
                          const SizedBox(width: AppSpacing.md),
                          Text('Edit'.tr),
                        ],
                      ),
                    ),
                    if (RoleAccess.canFull('currency'))
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              color: theme.colorScheme.error,
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Text(
                              'Delete'.tr,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Exchange rate: @rate'.trParams({'rate': rate}),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}