import 'package:flutter/material.dart';
import 'package:frontend/controllers/category_controller.dart';
import 'package:frontend/screen/category/widget/card_category_widget.dart';
import 'package:frontend/screen/category/widget/table_category_widget.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class CategoryScreen extends StatelessWidget {
  CategoryScreen({super.key});
  final controller = Get.find<CategoryController>();

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Categories'),
      body: AppPage(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop) ...[
                    AppPageHeader(
                      title: 'Categories',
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
                            title: 'Search Categories',
                          ),
                        ),
                      ),
                      if (controller.canWrite) ...[
                        const SizedBox(width: AppSpacing.md),
                        IconButton.filled(
                          tooltip: 'Add Category'.tr,
                          onPressed: () => controller.addCategory(context),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
            SliverFillRemaining(
              child: Obx(() {
                final loading = controller.isLoading.value;
                final error = controller.loadError.value;
                final items = controller.searchCategoryList.toList();
                if (loading && controller.categoryList.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (loading) const LinearProgressIndicator(minHeight: 2),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                        child: Wrap(
                          spacing: AppSpacing.md,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(error),
                            TextButton(
                              onPressed: loading ? null : controller.onRefresh,
                              child: Text('Retry'.tr),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: items.isEmpty
                          ? SingleChildScrollView(
                              child: AppEmptyState(
                                icon: Icons.category_outlined,
                                message: error.isNotEmpty
                                    ? ''
                                    : (controller.categoryList.isEmpty
                                          ? 'No categories yet'
                                          : 'No matching categories'),
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, content) {
                                final table =
                                    content.maxWidth >= AppTokens.bpTable &&
                                    MediaQuery.textScalerOf(context).scale(16) <=
                                        AppTokens.tableMaxScaledBodySize;
                                return RefreshIndicator(
                                  onRefresh: controller.onRefresh,
                                  child: table
                                      ? SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child: CategoryTableWidget(
                                            items: items,
                                          ),
                                        )
                                      : ListView.builder(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          itemCount: items.length,
                                          itemBuilder: (_, i) =>
                                              CategoryCardWidget(
                                                item: items[i],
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
}
