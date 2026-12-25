import 'package:flutter/material.dart';
import 'package:frontend/controllers/dashboard_controller.dart';
import 'package:frontend/screen/dashboard/widget/card_kpi_widget.dart';
import 'package:frontend/screen/dashboard/widget/category_revenue_widget.dart';
import 'package:frontend/screen/dashboard/widget/low_stock_widget.dart';
import 'package:frontend/screen/dashboard/widget/stock_in_chart_widget.dart';
import 'package:frontend/screen/dashboard/widget/top_proudct_widget.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ctr = Get.find<DashboardController>();
    return SafeArea(
      child: Obx(() {
        final kpi = ctr.kpiData;
        final currency = ctr.currency;
        final hasData =
            kpi.isNotEmpty ||
            ctr.monthlySaleList.isNotEmpty ||
            ctr.revenueByCategory.isNotEmpty ||
            ctr.lowstockProducts.isNotEmpty ||
            ctr.topProducts.isNotEmpty;
        return RefreshIndicator(
          onRefresh: ctr.getDashboardData,
          child: HomeTabLayout(
            title: 'Dashboard',
            inlineAction: true,
            action: IconButton(
              tooltip: 'Refresh'.tr,
              onPressed: ctr.isLoading.value ? null : ctr.getDashboardData,
              icon: const Icon(Icons.refresh),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ctr.isLoading.value) ...[
                  LinearProgressIndicator(
                    semanticsLabel: 'Loading inventory data...'.tr,
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                ],
                if (ctr.errorMessage.value.isNotEmpty) ...[
                  HomeSectionCard(
                    compact: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Failed to load dashboard'.tr,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          (hasData
                                  ? 'Showing previously loaded data. Please try again.'
                                  : 'Check your connection and try again.')
                              .tr,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextButton.icon(
                          onPressed: ctr.isLoading.value
                              ? null
                              : ctr.getDashboardData,
                          icon: const Icon(Icons.refresh),
                          label: Text('Retry'.tr),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                if (hasData ||
                    (!ctr.isLoading.value &&
                        ctr.errorMessage.value.isEmpty)) ...[
                  _KpiCards(kpi: kpi, currency: currency),
                  const SizedBox(height: AppSpacing.lg),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide =
                          constraints.maxWidth >= AppTokens.bpTwoColumn;
                      final children = <Widget>[
                        StockInChartWidget(
                          data: ctr.monthlySaleList.toList(),
                          currency: currency,
                        ),
                        CategoryRevenueWidget(
                          data: ctr.revenueByCategory.toList(),
                          currency: currency,
                        ),
                        LowStockWidget(products: ctr.lowstockProducts.toList()),
                        TopProudctWidget(
                          products: ctr.topProducts.toList(),
                          currency: currency,
                        ),
                      ];
                      return Wrap(
                        spacing: AppSpacing.lg,
                        runSpacing: AppSpacing.lg,
                        children: [
                          for (final child in children)
                            SizedBox(
                              width: wide
                                  ? (constraints.maxWidth - AppSpacing.lg) / 2
                                  : constraints.maxWidth,
                              child: child,
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _KpiCards extends StatelessWidget {
  const _KpiCards({required this.kpi, required this.currency});
  final Map<String, dynamic> kpi;
  final Map<String, dynamic> currency;

  @override
  Widget build(BuildContext context) {
    final lowStock =
        num.tryParse(kpi['low_stock_alerts']?.toString() ?? '') ?? 0;
    final stockValueAmount =
        num.tryParse(kpi['total_stock_value']?.toString() ?? '') ?? 0;
    final stockValue = CardKpiWidget(
      icon: Icons.account_balance_wallet_outlined,
      title: 'Total stock value',
      value: currency.isEmpty
          ? NumberFormat('#,##0.00').format(stockValueAmount)
          : CurrencyFormatter.format(stockValueAmount.toDouble(), currency),
      featured: true,
    );
    final lowStockCard = CardKpiWidget(
      icon: Icons.warning_amber_outlined,
      title: 'Low stock alerts',
      value: lowStock.toString(),
    );
    final movementCard = CardKpiWidget(
      icon: Icons.compare_arrows_rounded,
      title: 'Stock movement',
      value: (kpi['stock_movement'] ?? 0).toString(),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppTokens.bpTable) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: stockValue),
                const SizedBox(width: AppSpacing.lg),
                Expanded(child: lowStockCard),
                const SizedBox(width: AppSpacing.lg),
                Expanded(child: movementCard),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stockValue,
            const SizedBox(height: AppSpacing.lg),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: lowStockCard),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(child: movementCard),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
