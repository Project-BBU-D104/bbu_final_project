import 'package:flutter/material.dart';
import 'package:frontend/controllers/permission_controller.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class PermissionScreen extends StatelessWidget {
  PermissionScreen({super.key});

  final controller = Get.find<PermissionController>();

  @override
  Widget build(BuildContext context) {
    final desktop = DesktopAppShell.isVisible(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: desktop ? null : CustomAppBar(title: 'Permission'),
        body: AppPage(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (desktop) ...[
                AppPageHeader(
                  title: 'Permission',
                  leading: IconButton.outlined(
                    tooltip: 'Back'.tr,
                    onPressed: () => Get.back(),
                    icon: const Icon(Icons.arrow_back, size: 20),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
              ],
              TabBar(
                tabs: [
                  Tab(text: 'Role'.tr),
                  Tab(text: 'User'.tr),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Expanded(
                child: TabBarView(
                  children: [
                    _RolePermissionsTab(controller: controller),
                    const _UserPermissionsTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RolePermissionsTab extends StatelessWidget {
  const _RolePermissionsTab({required this.controller});

  final PermissionController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final loading = controller.isListLoading.value;
      final error = controller.loadError.value;
      final items = controller.roleList.toList();
      if (loading && items.isEmpty) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: Wrap(
                spacing: AppSpacing.md,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Unable to load roles'.tr,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  TextButton(
                    onPressed: loading ? null : controller.getRoles,
                    child: Text('Retry'.tr),
                  ),
                ],
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? SingleChildScrollView(
                    child: AppEmptyState(
                      icon: Icons.admin_panel_settings_outlined,
                      message: error != null
                          ? 'Unable to load roles'
                          : 'No roles yet',
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: controller.getRoles,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: items.length,
                      itemBuilder: (_, index) =>
                          _RolePermissionCard(role: items[index]),
                    ),
                  ),
          ),
        ],
      );
    });
  }
}

class _RolePermissionCard extends StatelessWidget {
  const _RolePermissionCard({required this.role});

  final Map<String, dynamic> role;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final description = role['description']?.toString() ?? '';
    final isActive = role['is_active'] == true;
    return AppListCard(
      onTap: () {
        final id = int.tryParse(role['id']?.toString() ?? '');
        if (id == null) return;
        Get.toNamed(
          AppRoutes.rolePermission,
          arguments: {'roleId': id, 'roleName': role['name']?.toString() ?? ''},
        );
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  role['name']?.toString() ?? '-',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          AppStatusBadge(
            label: (isActive ? 'Active' : 'Inactive').tr,
            compact: true,
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _UserPermissionsTab extends StatelessWidget {
  const _UserPermissionsTab();

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: AppEmptyState(
      icon: Icons.lock_outline,
      message: 'User permissions are coming soon.',
    ),
  );
}
