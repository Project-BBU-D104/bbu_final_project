import 'package:flutter/material.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class LowStockWidget extends StatelessWidget {
  const LowStockWidget({super.key, required this.products});
  final List<Map<String, dynamic>> products;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return HomeSectionCard(
      title: 'Low Stock Products',
      compact: true,
      child: products.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                'No low stock products'.tr,
                textAlign: TextAlign.center,
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < products.length; i++) ...[
                  if (i > 0) const Divider(height: AppSpacing.xl),
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          products[i]['product_name']?.toString() ?? '-',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      AppStatusBadge(
                        label:
                            '${'Stock'.tr}: ${NumberFormat.decimalPattern().format(num.tryParse(products[i]['stock_quantity']?.toString() ?? '') ?? 0)}',
                        tone: AppStatusTone.error,
                        compact: true,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
