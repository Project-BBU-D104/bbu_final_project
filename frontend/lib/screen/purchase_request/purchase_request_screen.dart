import 'package:flutter/material.dart';
import 'package:frontend/controllers/purchase/purchase_request_controller.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/screen/purchase_request/widget/card_purchase_request_widget.dart';
import 'package:frontend/screen/purchase_request/widget/purchase_request_table_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class PurchaseRequestScreen extends StatelessWidget {
  PurchaseRequestScreen({super.key});
  final ctr = Get.find<PurchaseRequestController>();

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Purchase Requests'),
      body: AppPage(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop) ...[
                    AppPageHeader(
                      title: 'Purchase Requests',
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
                            title: 'Search Purchase Requests',
                          ),
                        ),
                      ),
                      if (RoleAccess.canEdit('purchase_request')) ...[
                        const SizedBox(width: AppSpacing.md),
                        IconButton.filled(
                          tooltip: 'Add Purchase Request'.tr,
                          onPressed: () => ctr.addPurchaseRequest(context),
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
                final loading = ctr.isLoading.value;
                final error = ctr.loadError.value;
                final items = ctr.searchRequestList.toList();
                if (loading && ctr.requestList.isEmpty) {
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
                              onPressed: loading ? null : ctr.onRefresh,
                              child: Text('Retry'.tr),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: items.isEmpty
                          ? SingleChildScrollView(
                              child: AppEmptyState(
                                message: error.isNotEmpty
                                    ? ''
                                    : (ctr.requestList.isEmpty
                                          ? 'No purchase requests yet'
                                          : 'No matching purchase requests'),
                                icon: Icons.assignment_outlined,
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, content) {
                                final table =
                                    content.maxWidth >= AppTokens.bpTable &&
                                    MediaQuery.textScalerOf(context).scale(16) <
                                        AppTokens.tableMaxScaledBodySize;
                                return RefreshIndicator(
                                  onRefresh: ctr.onRefresh,
                                  child: table
                                      ? SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child:
                                              PurchaseRequestTableWidget(
                                                requests: items,
                                              ),
                                        )
                                      : ListView.builder(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          itemCount: items.length,
                                          itemBuilder: (_, i) =>
                                              CardPurchaseRequestWidget(
                                                purchaseRequest: items[i],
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
