import 'package:flutter/material.dart';
import 'package:frontend/controllers/purchase/purchase_payment_controller.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/screen/purchase_payment/widget/purchase_payment_card_widget.dart';
import 'package:frontend/screen/purchase_payment/widget/purchase_payment_table_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class PurchasePaymentScreen extends StatelessWidget {
  PurchasePaymentScreen({super.key});

  final ctr = Get.find<PurchasePaymentController>();

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Purchase Payments'),
      body: AppPage(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop) ...[
                    AppPageHeader(
                      title: 'Purchase Payments',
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
                            title: 'Search Purchase Payments',
                          ),
                        ),
                      ),
                      if (RoleAccess.canEdit('purchase_payment')) ...[
                        const SizedBox(width: AppSpacing.md),
                        IconButton.filled(
                          tooltip: 'Add Purchase Payment'.tr,
                          onPressed: () => ctr.addPurchasePayment(context),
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
                final payments = ctr.searchPaymentList.toList();
                if (loading && ctr.purchasePaymentList.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (payments.isEmpty && error.isNotEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error, textAlign: TextAlign.center),
                        const SizedBox(height: AppSpacing.md),
                        TextButton(
                          onPressed: loading ? null : ctr.onRefresh,
                          child: Text('Retry'.tr),
                        ),
                      ],
                    ),
                  );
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
                      child: payments.isEmpty
                          ? SingleChildScrollView(
                              child: AppEmptyState(
                                message: ctr.purchasePaymentList.isEmpty
                                    ? 'No purchase payments yet'
                                    : 'No matching purchase payments',
                                icon: Icons.payments_outlined,
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, content) {
                                final table =
                                    content.maxWidth >= AppTokens.bpTable &&
                                    MediaQuery.textScalerOf(
                                          context,
                                        ).scale(16) <=
                                        AppTokens.tableMaxScaledBodySize;
                                return RefreshIndicator(
                                  onRefresh: ctr.onRefresh,
                                  child: table
                                      ? SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child: PurchasePaymentTableWidget(
                                            payments: payments,
                                            onEdit: (payment) =>
                                                ctr.editPurchasePayment(
                                                  context,
                                                  payment,
                                                ),
                                            onDelete: (payment) {
                                              final id = int.tryParse(
                                                payment['id']?.toString() ?? '',
                                              );
                                              if (id != null) {
                                                ctr.onDeletePurchasePayment(
                                                  context,
                                                  id,
                                                );
                                              }
                                            },
                                          ),
                                        )
                                      : ListView.builder(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          itemCount: payments.length,
                                          itemBuilder: (context, index) {
                                            final payment = payments[index];
                                            final id = int.tryParse(
                                              payment['id']?.toString() ?? '',
                                            );
                                            return PurchasePaymentCardWidget(
                                              payment: payment,
                                              onEdit: () =>
                                                  ctr.editPurchasePayment(
                                                    context,
                                                    payment,
                                                  ),
                                              onDelete: id == null
                                                  ? null
                                                  : () => ctr
                                                        .onDeletePurchasePayment(
                                                          context,
                                                          id,
                                                        ),
                                            );
                                          },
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
