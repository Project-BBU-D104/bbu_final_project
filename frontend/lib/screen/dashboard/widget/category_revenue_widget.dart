import 'package:flutter/material.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

class CategoryRevenueWidget extends StatelessWidget {
  const CategoryRevenueWidget({
    super.key,
    required this.data,
    this.currency = const {},
  });
  final List<Map<String, dynamic>> data;
  final Map<String, dynamic> currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = <Color>[
      colors.primary,
      colors.secondary,
      colors.error,
      colors.tertiary,
    ];
    double amountOf(Map<String, dynamic> item) =>
        double.tryParse(item['amount']?.toString() ?? '') ?? 0;
    final total = data.fold<double>(0, (sum, item) => sum + amountOf(item));
    final compact = NumberFormat.compact();
    final activeCurrency = currency.isEmpty ? null : currency;
    String compactAmount(double amount) => activeCurrency == null
        ? compact.format(amount)
        : CurrencyFormatter.formatCompact(amount, activeCurrency);
    return HomeSectionCard(
      title: 'Revenue by Category',
      compact: true,
      child: data.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                'No category revenue yet'.tr,
                textAlign: TextAlign.center,
              ),
            )
          : Semantics(
              label:
                  '${'Revenue by Category'.tr}: ${data.map((item) => '${item['category']}: ${compactAmount(amountOf(item))}').join(', ')}',
              child: Column(
                children: [
                  SizedBox(
                    height: AppTokens.dashboardDonutHeight,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SfCircularChart(
                          tooltipBehavior: TooltipBehavior(
                            enable: true,
                            header: 'Amount'.tr,
                          ),
                          series: <CircularSeries>[
                            DoughnutSeries<Map<String, dynamic>, String>(
                              dataSource: data,
                              innerRadius: '68%',
                              animationDuration:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? 0
                                  : 300,
                              pointColorMapper: (item, index) =>
                                  palette[index % palette.length],
                              xValueMapper: (item, _) =>
                                  item['category']?.toString() ?? 'Unknown'.tr,
                              yValueMapper: (item, _) => amountOf(item),
                              enableTooltip: true,
                            ),
                          ],
                        ),
                        IgnorePointer(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xxxl,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    compactAmount(total),
                                    maxLines: 1,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                ),
                                Text(
                                  'Total'.tr,
                                  maxLines: 1,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (var i = 0; i < data.length; i++)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.sm),
                      child: Row(
                        children: [
                          Container(
                            width: AppSpacing.sm,
                            height: AppSpacing.sm,
                            decoration: BoxDecoration(
                              color: palette[i % palette.length],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              data[i]['category']?.toString() ?? 'Unknown'.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            compactAmount(amountOf(data[i])),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
