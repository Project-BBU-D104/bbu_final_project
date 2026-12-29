import 'package:flutter/material.dart';
import 'package:frontend/controllers/stock_adjustment_controller.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';
import 'widget/stock_adjustment_card_widget.dart';
import 'widget/stock_adjustment_table_widget.dart';

class StockAdjustmentScreen extends StatelessWidget {
  StockAdjustmentScreen({super.key});
  final ctr = Get.find<StockAdjustmentController>();
  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Stock Adjustment'),
      body: AppPage(
        child: LayoutBuilder(
          builder: (context, content) => Obx(() {
            final loading = ctr.isLoading.value;
            final error = ctr.loadError.value;
            final formError = ctr.formError.value;
            final records = ctr.searchStockAdjustmentList.toList();
            final empty = ctr.stockAdjustmentList.isEmpty;
            final table =
                content.maxWidth >= AppTokens.bpTable &&
                MediaQuery.textScalerOf(context).scale(16) <=
                    AppTokens.tableMaxScaledBodySize;
            final busy = ctr.isSaving.value || ctr.isOpeningEdit.value;
            return RefreshIndicator(
              onRefresh: ctr.onRefresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (desktop) ...[
                          AppPageHeader(
                            title: 'Stock Adjustment',
                            leading: IconButton.outlined(
                              tooltip: 'Back'.tr,
                              onPressed: () => Get.back(),
                              icon: const Icon(Icons.arrow_back),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxl),
                        ],
                        Row(
                          children: [
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: AppTokens.bpSearchField,
                                ),
                                child: const AppSearchField(
                                  title: 'Search Stock Adjustment',
                                ),
                              ),
                            ),
                            if (RoleAccess.canEdit('stock_adjustment')) ...[
                              const SizedBox(width: AppSpacing.md),
                              IconButton.filled(
                                tooltip: 'Add Stock Adjustment'.tr,
                                onPressed: busy
                                    ? null
                                    : () => ctr.addStockAdjustment(context),
                                icon: const Icon(Icons.add),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (loading) const LinearProgressIndicator(),
                        if (error.isNotEmpty)
                          Wrap(
                            spacing: AppSpacing.md,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(error.tr),
                              TextButton(
                                onPressed: loading ? null : ctr.onRefresh,
                                child: Text('Retry'.tr),
                              ),
                            ],
                          ),
                        if (formError.isNotEmpty)
                          Semantics(
                            liveRegion: true,
                            child: Text(formError.tr),
                          ),
                      ],
                    ),
                  ),
                  if (empty && loading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (records.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: AppEmptyState(
                          icon: Icons.inventory_2_outlined,
                          message: error.isNotEmpty
                              ? ''
                              : empty
                              ? 'No stock adjustments yet'
                              : 'No matching stock adjustments',
                        ),
                      ),
                    )
                  else if (table)
                    SliverToBoxAdapter(
                      child: StockAdjustmentTableWidget(
                        stockAdjustments: records,
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: records.length,
                      itemBuilder: (_, index) => StockAdjustmentCardWidget(
                        stockAdjustment: records[index],
                      ),
                    ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}
