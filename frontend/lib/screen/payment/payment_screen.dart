import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:frontend/controllers/payment_controller.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/payment/widget/payment_card_list_widget.dart';
import 'package:frontend/screen/payment/widget/payment_table_widget.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:get/get.dart';

class PaymentScreen extends StatelessWidget {
  PaymentScreen({super.key});
  final ctr = Get.isRegistered<PaymentController>()
      ? Get.find<PaymentController>()
      : Get.put(PaymentController());

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    final shortViewport =
        MediaQuery.sizeOf(context).height < AppTokens.bpSaleShellMinHeight;
    final canEdit = RoleAccess.canEdit('sale');
    final canFull = RoleAccess.canFull('sale');
    final addPayment = Obx(
      () => FilledButton.icon(
        onPressed: ctr.isOpeningForm.value
            ? null
            : () => ctr.addPayment(context),
        icon: const Icon(Icons.add),
        label: Text('Add Payment'.tr),
      ),
    );

    return Scaffold(
      appBar: desktop
          ? null
          : CustomAppBar(
              title: 'Payment',
              onBack: () => _back(context),
              showRefresh: true,
              onRefresh: ctr.onRefresh,
            ),
      body: AppPage(
        verticalGutter: desktop ? null : AppSpacing.md,
        child: LayoutBuilder(
          builder: (context, bounds) => RefreshIndicator(
            onRefresh: ctr.onRefresh,
            child: Obx(() {
              final rows = ctr.filteredPaymentList;
              final loading = ctr.isLoading.value;
              final error = ctr.loadError.value;
              final initialPending =
                  ctr.paymentList.isEmpty && (loading || error.isNotEmpty);
              final largeText =
                  MediaQuery.textScalerOf(context).scale(
                    Theme.of(context).textTheme.bodyMedium?.fontSize ??
                        AppSpacing.lg,
                  ) >
                  AppTokens.tableMaxScaledBodySize;
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (desktop)
                          AppPageHeader(
                            title: 'Payment',
                            compactActionsAlignment: Alignment.centerLeft,
                            leading: IconButton.outlined(
                              tooltip: 'Back'.tr,
                              onPressed: () => _back(context),
                              icon: const Icon(Icons.arrow_back),
                            ),
                            actions: Wrap(
                              spacing: AppSpacing.md,
                              runSpacing: AppSpacing.md,
                              children: [
                                if (canEdit) addPayment,
                                IconButton.outlined(
                                  tooltip: 'Refresh'.tr,
                                  onPressed: ctr.onRefresh,
                                  icon: const Icon(Icons.refresh),
                                ),
                              ],
                            ),
                          )
                        else if (canEdit)
                          addPayment,
                        const SizedBox(height: AppSpacing.lg),
                        AppSearchField(
                          title: 'Search Payment',
                          searchController: ctr.searchCtr,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (error.isNotEmpty)
                          Semantics(
                            liveRegion: true,
                            child: Wrap(
                              spacing: AppSpacing.md,
                              runSpacing: AppSpacing.sm,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(error.tr),
                                TextButton(
                                  onPressed: ctr.onRefresh,
                                  child: Text('Retry'.tr),
                                ),
                              ],
                            ),
                          ),
                        if (loading) const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                  if (rows.isEmpty && !initialPending)
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          AppEmptyState(
                            message: ctr.paymentList.isEmpty
                                ? 'No payments found'
                                : 'No matching payments',
                          ),
                          if (ctr.searchCtr.keyword.value.isNotEmpty)
                            TextButton(
                              onPressed: ctr.searchCtr.clear,
                              child: Text('Clear search'.tr),
                            ),
                        ],
                      ),
                    )
                  else if (rows.isNotEmpty &&
                      bounds.maxWidth >= AppTokens.bpTable &&
                      !shortViewport &&
                      !largeText)
                    SliverToBoxAdapter(
                      child: PaymentTableWidget(
                        payments: rows,
                        onEdit: canEdit
                            ? (payment) => ctr.editPayment(context, payment)
                            : null,
                        onDelete: canFull
                            ? (payment) =>
                                  ctr.onDeletePayment(context, payment['id'])
                            : null,
                      ),
                    )
                  else if (rows.isNotEmpty)
                    SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) => PaymentCardListWidget(
                        payment: rows[index],
                        onEdit: canEdit
                            ? () => ctr.editPayment(context, rows[index])
                            : null,
                        onDelete: canFull
                            ? () =>
                                  ctr.onDeletePayment(context, rows[index]['id'])
                            : null,
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  void _back(BuildContext context) => Navigator.of(context).canPop()
      ? Get.back()
      : Get.offNamed(AppRoutes.home);
}
