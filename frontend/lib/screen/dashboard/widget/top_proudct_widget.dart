import 'package:flutter/material.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class TopProudctWidget extends StatelessWidget {
  const TopProudctWidget({
    super.key,
    required this.products,
    this.currency = const {},
  });
  final List<Map<String, dynamic>> products;
  final Map<String, dynamic> currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = NumberFormat('#,##0.00');
    String formatAmount(dynamic value) {
      final amount = num.tryParse(value?.toString() ?? '') ?? 0;
      return currency.isEmpty
          ? money.format(amount)
          : CurrencyFormatter.format(amount.toDouble(), currency);
    }
    return HomeSectionCard(
      title: 'Top Products',
      compact: true,
      child: products.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text('No sales yet'.tr, textAlign: TextAlign.center),
            )
          : Column(
              children: [
                for (var i = 0; i < products.length; i++) ...[
                  if (i > 0) const Divider(height: AppSpacing.xl),
                  Row(
                    children: [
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${'Sold'.tr}: ${products[i]['total_sold'] ?? 0}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            formatAmount(products[i]['total_revenue']),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
