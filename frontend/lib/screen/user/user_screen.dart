import 'package:flutter/material.dart';
import 'package:frontend/controllers/user_controller.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/screen/user/widget/user_card_list_widget.dart';
import 'package:frontend/screen/user/widget/user_table_list_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

class UserScreen extends StatelessWidget {
  UserScreen({super.key});

  final controller = Get.find<UserController>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = DesktopAppShell.isVisible(context);
    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: 'Users'),
      body: AppPage(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop) ...[
                    AppPageHeader(
                      title: 'Users',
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
                          child: const AppSearchField(title: 'Search Users'),
                        ),
                      ),
                      if (RoleAccess.canEdit('user')) ...[
                        const SizedBox(width: AppSpacing.md),
                        IconButton.filled(
                          tooltip: 'Add User'.tr,
                          onPressed: () => controller.addUser(context),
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
                final loading = controller.isListLoading.value;
                final error = controller.loadError.value;
                final items = controller.searchUserList.toList();
                if (loading && controller.userList.isEmpty) {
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
                              'Unable to refresh users'.tr,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                            TextButton(
                              onPressed: loading
                                  ? null
                                  : controller.getUserList,
                              child: Text('Retry'.tr),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: items.isEmpty
                          ? SingleChildScrollView(
                              child: AppEmptyState(
                                icon: Icons.people_outline,
                                message: error != null
                                    ? 'Unable to load users'
                                    : (controller.userList.isEmpty
                                          ? 'No users yet'
                                          : 'No matching users'),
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
                                  onRefresh: controller.getUserList,
                                  child: table
                                      ? SingleChildScrollView(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          child: UserTableListWidget(
                                            users: items,
                                          ),
                                        )
                                      : ListView.builder(
                                          physics:
                                              const AlwaysScrollableScrollPhysics(),
                                          itemCount: items.length,
                                          itemBuilder: (_, index) =>
                                              UserCardListWidget(
                                                user: items[index],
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
