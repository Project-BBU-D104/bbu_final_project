import 'package:flutter/material.dart';
import 'package:frontend/controllers/product_controller.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/screen/product/widget/filter_widget.dart';
import 'package:frontend/screen/product/widget/product_card_widget.dart';
import 'package:frontend/screen/product/widget/product_table_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class ProductScreen extends StatelessWidget {
  ProductScreen({super.key});

  final productCtrl = Get.find<ProductController>();

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Products'),
      body: AppPage(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop) ...[
                    AppPageHeader(
                      title: 'Products',
                      leading: IconButton.outlined(
                        tooltip: 'Back'.tr,
                        onPressed: () => Get.back(),
                        icon: const Icon(Icons.arrow_back, size: 20),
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
                            title: 'Search Product',
                            showScan: true,
                          ),
                        ),
                      ),
                      if (productCtrl.canWrite) ...[
                        const SizedBox(width: AppSpacing.md),
                        IconButton.filled(
                          tooltip: 'Add Product'.tr,
                          onPressed: () => productCtrl.addProduct(context),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.md,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Obx(() {
                        final category = productCtrl.filterCategory.value;
                        return FilterWidget(
                          icon: Icons.tune,
                          label: category == 'All'
                              ? 'Category'.tr
                              : category,
                          isSelected: category != 'All',
                          onPressed: () => _openFilterBottomSheet<String>(
                            context,
                            title: 'Filter by Category',
                            options: {
                              for (final name
                                  in productCtrl.filterCategoryOptions)
                                name: name == 'All' ? 'All'.tr : name,
                            },
                            selected: category,
                            select: (value) =>
                                productCtrl.filterCategory.value = value,
                          ),
                        );
                      }),
                      Obx(() {
                        final id = productCtrl.filterWarehouseId.value;
                        final options = <int?, String>{
                          null: 'All'.tr,
                          for (final w
                              in productCtrl.warehouseCtr.warehouseList)
                            w['id'] as int: w['name'].toString(),
                        };
                        return FilterWidget(
                          icon: Icons.warehouse_outlined,
                          label: options[id] != null && id != null
                              ? options[id]!
                              : 'Warehouse'.tr,
                          isSelected: id != null,
                          onPressed: () => _openFilterBottomSheet<int?>(
                            context,
                            title: 'Filter by Warehouse',
                            options: options,
                            selected: id,
                            select: (value) =>
                                productCtrl.filterWarehouseId.value = value,
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
            SliverFillRemaining(
              child: Obx(() {
                final loading = productCtrl.isLoading.value;
                final error = productCtrl.loadError.value;
                final items = productCtrl.filteredItems.toList();
                if (loading && productCtrl.products.isEmpty) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (loading)
                      const LinearProgressIndicator(minHeight: 2),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                        child: Wrap(
                          spacing: AppSpacing.md,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('Could not load products'.tr),
                            TextButton(
                              onPressed: loading
                                  ? null
                                  : productCtrl.getProducts,
                              child: Text('Retry'.tr),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: items.isEmpty
                          ? SingleChildScrollView(
                              child: _emptyState(error),
                            )
                          : LayoutBuilder(
                              builder: (context, content) {
                                // Text scale above 1.3 clips the wide table
                                // cells, so fall back to cards there.
                                final table =
                                    content.maxWidth >= AppTokens.bpTable &&
                                    MediaQuery.textScalerOf(context).scale(16) <=
                                        AppTokens.tableMaxScaledBodySize;
                                return RefreshIndicator(
                                  onRefresh: productCtrl.getProducts,
                                  child: table
                                      ? SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child: ProductTableWidget(
                                            items: items,
                                          ),
                                        )
                                      : ListView.builder(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          itemCount: items.length,
                                          itemBuilder: (_, i) =>
                                              ProductCardWidget(
                                                product: items[i],
                                              ),
                                        ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(String error) {
    final isSearching = productCtrl.searchQuery.value.isNotEmpty;
    final hasFilters = productCtrl.hasActiveFilters;

    final IconData icon;
    final String message;
    if (error.isNotEmpty) {
      icon = Icons.cloud_off;
      message = '';
    } else if (isSearching) {
      icon = Icons.search_off;
      message = 'No products found';
    } else if (hasFilters) {
      icon = Icons.filter_alt_off;
      message = 'No products match the selected filter';
    } else {
      icon = Icons.inventory_2_outlined;
      message = 'No products available';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppEmptyState(icon: icon, message: message),
        if (!isSearching && hasFilters)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: TextButton.icon(
              onPressed: productCtrl.clearFilters,
              icon: const Icon(Icons.filter_alt_off),
              label: Text('Clear filters'.tr),
            ),
          ),
      ],
    );
  }

  void _openFilterBottomSheet<T>(
    BuildContext ctx, {
    required String title,
    required Map<T, String> options,
    required T selected,
    required ValueChanged<T> select,
  }) {
    final theme = Theme.of(ctx);
    Get.bottomSheet(
      // Material host so ListTile ink stays visible on the themed surface.
      Material(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusSheet),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.tr,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: options.entries
                        .map(
                          (opt) => ListTile(
                            title: Text(
                              opt.value,
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            trailing: selected == opt.key
                                ? Icon(
                                    Icons.check,
                                    color: theme.colorScheme.primary,
                                  )
                                : null,
                            onTap: () {
                              select(opt.key);
                              Get.back();
                            },
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      isScrollControlled: true,
    );
  }
}
