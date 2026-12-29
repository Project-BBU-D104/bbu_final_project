import 'package:flutter/material.dart';
import 'package:frontend/controllers/category_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class CategoryCardWidget extends StatelessWidget {
  const CategoryCardWidget({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = Get.find<CategoryController>();
    final canWrite = controller.canWrite;
    final categoryId = item['id'] is int ? item['id'] as int : null;
    final name = (item['name'] ?? '').toString().trim();
    return AppListCard(
      onTap: !canWrite || categoryId == null
          ? null
          : () => controller.onEditCategory(categoryId, context),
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
              if (canWrite)
                PopupMenuButton<String>(
                  tooltip: 'Actions'.tr,
                  onSelected: (value) {
                    if (categoryId == null) return;
                    if (value == 'edit') {
                      controller.onEditCategory(categoryId, context);
                    } else if (value == 'delete') {
                      controller.onDeleteCategory(categoryId, context);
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
                    if (controller.canDelete)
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
        ],
      ),
    );
  }
}
