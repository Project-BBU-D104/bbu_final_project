import 'package:flutter/material.dart';
import 'package:frontend/controllers/unit_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/date_formatter.dart';
import 'package:get/get.dart';

class UnitCardWidget extends StatelessWidget {
  const UnitCardWidget({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = Get.find<UnitController>();
    final unitId = item['id'] is int ? item['id'] as int : null;
    final name = (item['name'] ?? '').toString().trim();
    final active = item['status'] == true;
    final status = active ? 'Active' : 'Inactive';
    final createdAt = DateTime.tryParse((item['created_at'] ?? '').toString());
    return AppListCard(
      onTap: unitId == null
          ? null
          : () => controller.onEditUnit(unitId, context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: AppStatusBadge(
                  label: status.tr,
                  tone: active ? AppStatusTone.success : AppStatusTone.neutral,
                  compact: true,
                  maxLines: 1,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Actions'.tr,
                onSelected: (value) {
                  if (unitId == null) return;
                  if (value == 'edit') {
                    controller.onEditUnit(unitId, context);
                  } else if (value == 'delete') {
                    controller.onDeleteUnit(unitId, context);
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  createdAt == null
                      ? '-'
                      : DateFormatter.formatDate(createdAt),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
