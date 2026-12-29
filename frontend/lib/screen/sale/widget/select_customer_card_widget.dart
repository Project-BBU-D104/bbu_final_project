import 'package:frontend/ui/app_section_card.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:frontend/controllers/customer_controller.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/app_cached_image.dart';
import 'package:frontend/widget/bottom_sheets.dart';
import 'package:get/get.dart';

class SelectCustomerCardWidget extends StatefulWidget {
  const SelectCustomerCardWidget({super.key, this.enabled = true});
  final bool enabled;

  @override
  State<SelectCustomerCardWidget> createState() =>
      _SelectCustomerCardWidgetState();
}

class _SelectCustomerCardWidgetState extends State<SelectCustomerCardWidget>
    with SingleTickerProviderStateMixin {
  late final SaleController ctr;
  late final TabController _tabController;
  late final Worker _modeWorker;

  @override
  void initState() {
    super.initState();
    ctr = Get.find<SaleController>();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: ctr.customerMode.value == SaleCustomerMode.walkIn ? 0 : 1,
    );
    _modeWorker = ever<SaleCustomerMode>(ctr.customerMode, (mode) {
      final index = mode == SaleCustomerMode.walkIn ? 0 : 1;
      if (_tabController.index != index) _tabController.animateTo(index);
    });
  }

  @override
  void dispose() {
    _modeWorker.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final mode = ctr.customerMode.value;
      final isWalkIn = mode == SaleCustomerMode.walkIn;
      final customer = ctr.selectedCustomer.value;
      final loadError = ctr.customerLoadError.value;
      return AppSectionCard(
        title: 'Customer',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IgnorePointer(
              ignoring: !widget.enabled,
              child: TabBar(
                controller: _tabController,
                onTap: (index) {
                  if (!widget.enabled) return;
                  if (index == 0) {
                    ctr.selectWalkInMode();
                  } else {
                    ctr.selectResellerMode();
                  }
                },
                tabs: [
                  Tab(text: 'Walk-in'.tr),
                  Tab(text: 'Reseller'.tr),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AnimatedSize(
              duration: kTabScrollDuration,
              curve: Curves.easeInOut,
              child: AnimatedSwitcher(
                duration: kTabScrollDuration,
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                transitionBuilder: (child, animation) {
                  final enteringWalkIn =
                      child.key == ValueKey(SaleCustomerMode.walkIn);
                  final begin = enteringWalkIn
                      ? const Offset(-0.1, 0)
                      : const Offset(0.1, 0);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: begin,
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                ),
                child: KeyedSubtree(
                  key: ValueKey(mode),
                  child: isWalkIn
                      ? Text('No customer account needed — pay in full.'.tr)
                      : _resellerContent(context, customer, loadError),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _resellerContent(
    BuildContext context,
    Map<String, dynamic>? customer,
    String loadError,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: !widget.enabled
              ? null
              : () => AppBottomSheets.show<void>(
                  context,
                  child: _CustomerPicker(controller: ctr),
                ),
          child: Row(
            children: [
              CircleAvatar(
                child: ClipOval(
                  child: AppCachedImage(
                    url: customer?['photo']?.toString(),
                    width: AppTokens.controlHeight,
                    height: AppTokens.controlHeight,
                    fallbackIcon: Icons.person_outline,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer?['name']?.toString() ??
                          'Select reseller customer'.tr,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      customer?['phone']?.toString() ??
                          'Please select a customer for this sale.'.tr,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
        if (loadError.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(loadError),
          TextButton(
            onPressed: widget.enabled ? ctr.loadCustomers : null,
            child: Text('Retry'.tr),
          ),
        ],
      ],
    );
  }
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker({required this.controller});

  final SaleController controller;

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addCustomer() async {
    if (!RoleAccess.canEdit('customer')) return;
    final customerController = Get.isRegistered<CustomerController>()
        ? Get.find<CustomerController>()
        : Get.put(CustomerController());
    final existingIds = customerController.customerList
        .map((customer) => customer['id'])
        .toSet();
    await customerController.addCustomer(context);
    if (!mounted) return;
    Map<String, dynamic>? created;
    for (final customer in customerController.customerList) {
      if (!existingIds.contains(customer['id'])) {
        created = customer;
        break;
      }
    }
    if (created == null) return;
    await widget.controller.loadCustomers();
    if (!mounted) return;
    widget.controller.selectCustomer(created);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * AppTokens.formMaxHeightFactor,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: const AppFormSection(
                    title: 'Select Customer',
                    children: [],
                  ),
                ),
                IconButton(
                  tooltip: 'Close'.tr,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Search Customers'.tr,
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            if (RoleAccess.canEdit('customer'))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _addCustomer,
                  icon: const Icon(Icons.person_add_outlined),
                  label: Text('Add Customer'.tr),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: Obx(() {
                if (controller.isCustomersLoading.value) {
                  return const Center(child: CircularProgressIndicator());
                }
                final customers = controller.customers.where((customer) {
                  if (customer['is_walk_in'] == true) return false;
                  if (_query.isEmpty) return true;
                  final name = (customer['name'] ?? '')
                      .toString()
                      .toLowerCase();
                  final phone = (customer['phone'] ?? '')
                      .toString()
                      .toLowerCase();
                  return name.contains(_query) || phone.contains(_query);
                }).toList();
                if (customers.isEmpty) {
                  final loadError = controller.customerLoadError.value;
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loadError.isNotEmpty
                              ? loadError
                              : 'No customers found'.tr,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        if (RoleAccess.canEdit('customer'))
                          TextButton.icon(
                            onPressed: _addCustomer,
                            icon: const Icon(Icons.person_add_outlined),
                            label: Text('Add Customer'.tr),
                          ),
                        if (loadError.isNotEmpty)
                          TextButton(
                            onPressed: () => controller.loadCustomers(),
                            child: Text('Retry'.tr),
                          ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: customers.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, index) {
                    final customer = customers[index];
                    final isSelected =
                        controller.selectedCustomer.value?['id'] ==
                        customer['id'];
                    return ListTile(
                      leading: CircleAvatar(
                        child: ClipOval(
                          child: AppCachedImage(
                            url: customer['photo']?.toString(),
                            width: AppTokens.controlHeight,
                            height: AppTokens.controlHeight,
                            fallbackIcon: Icons.person_outline,
                          ),
                        ),
                      ),
                      title: Text(
                        customer['name']?.toString() ?? 'Customer'.tr,
                      ),
                      subtitle: Text(customer['phone']?.toString() ?? ''),
                      trailing: isSelected ? const Icon(Icons.check) : null,
                      onTap: () {
                        controller.selectCustomer(customer);
                        Navigator.pop(context);
                      },
                    );
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}
