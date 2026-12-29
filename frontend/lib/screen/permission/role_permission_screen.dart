import 'package:flutter/material.dart' hide SearchController;
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/controllers/search_controller.dart';
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/screen/home/desktop_app_shell.dart';
import 'package:frontend/services/main_service/profile_service.dart';
import 'package:frontend/services/main_service/role_service.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/utils/self_lockout.dart';
import 'package:frontend/widget/bottom_sheets.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';

String _levelLabel(String level) => switch (level) {
  'full' => 'Full'.tr,
  'edit' => 'Edit'.tr,
  'view' => 'View'.tr,
  _ => 'None'.tr,
};

class RolePermissionScreen extends StatefulWidget {
  const RolePermissionScreen({
    super.key,
    required this.roleId,
    required this.roleName,
    this.service,
    this.profileService,
  });

  final int roleId;
  final String roleName;
  final RoleService? service;
  final ProfileService? profileService;

  @override
  State<RolePermissionScreen> createState() => _RolePermissionScreenState();
}

class _RolePermissionScreenState extends State<RolePermissionScreen> {
  late final RoleService _service = widget.service ?? RoleService();
  ProfileService? _profileService;
  final _search = SearchController();
  final _permissions = <String, String>{};
  late final Worker _searchWorker;
  late String _roleName = widget.roleName;
  String _keyword = '';
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _profileService = widget.profileService;
    _searchWorker = ever<String>(_search.keyword, (value) {
      final next = value.trim().toLowerCase();
      if (!mounted || next == _keyword) return;
      setState(() => _keyword = next);
    });
    _loadRole();
  }

  @override
  void dispose() {
    _searchWorker.dispose();
    super.dispose();
  }

  Future<void> _loadRole() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final role = await _service.getRoleById(widget.roleId);
      if (!mounted) return;
      if (role is! Map) throw Exception('Unable to load role permissions');
      final raw = role['permissions'];
      final loaded = <String, String>{};
      if (raw is Map) {
        raw.forEach((key, value) {
          final level = value?.toString();
          if (key != null && level != null && level != 'none') {
            loaded[key.toString()] = level;
          }
        });
      }
      setState(() {
        _roleName = role['name']?.toString() ?? _roleName;
        _permissions
          ..clear()
          ..addAll(loaded);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  String _levelOf(String module) => _permissions[module] ?? 'none';

  void _setLevel(String module, String level) {
    setState(() {
      if (level == 'none') {
        _permissions.remove(module);
      } else {
        _permissions[module] = level;
      }
    });
  }

  List<({String label, List<({String key, String label})> modules})>
  _visibleGroups() {
    final labels = {for (final module in RoleAccess.modules) module.key: module.label};
    final groups =
        <({String label, List<({String key, String label})> modules})>[];
    for (final group in RoleAccess.permissionGroups) {
      final groupMatches = group.label.tr.toLowerCase().contains(_keyword);
      final modules = [
        for (final key in group.modules)
          if (groupMatches ||
              labels[key]!.tr.toLowerCase().contains(_keyword))
            (key: key, label: labels[key]!),
      ];
      if (modules.isNotEmpty) {
        groups.add((label: group.label, modules: modules));
      }
    }
    return groups;
  }

  Map<String, int> _levelCounts(List<String> modules) {
    final counts = <String, int>{};
    for (final module in modules) {
      final level = _levelOf(module);
      counts[level] = (counts[level] ?? 0) + 1;
    }
    return counts;
  }

  String get _title => _roleName.isEmpty
      ? 'Permissions'.tr
      : 'Permissions for @role'.trParams({'role': _roleName});

  Future<void> _save() async {
    if (_saving || _loading || _loadFailed) return;
    final ownRole = SelfLockout.isEditingOwnRole(
      roleId: widget.roleId,
      roleName: _roleName,
    );
    final locksOut =
        ownRole &&
        SelfLockout.roleWouldLockOut(Map<String, String>.from(_permissions));
    await showConfirmDialog(
      context: context,
      title: 'Confirm'.tr,
      message: locksOut
          ? 'You may remove your own access to role and user management. Save anyway?'
                .tr
          : 'Save permission changes for @role?'.trParams({'role': _roleName}),
      cancelText: 'Cancel'.tr,
      confirmText: 'Save'.tr,
      icon: Icons.warning_amber_rounded,
      onConfirm: () => _persist(),
    );
  }

  Future<void> _persist() async {
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      await _service.updateRole(widget.roleId, {
        'permissions': Map<String, String>.from(_permissions),
      });
      try {
        final profile = _profileService ??= ProfileService();
        await profile.refreshStoredPermissionsIfValid();
      } catch (_) {
        // A failed refresh must not undo a saved permission change.
      }
      if (Get.isRegistered<RoleController>()) {
        await Get.find<RoleController>().getRoles();
      }
      if (!mounted) return;
      ToastWidget.show(
        message: 'Permissions updated successfully'.tr,
        type: ToastType.success,
      );
      if (Navigator.canPop(context)) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ToastWidget.show(
        message: 'Unable to save permissions. Please try again.'.tr,
        type: ToastType.error,
      );
    }
  }

  Future<void> _showLevelSheet(
    BuildContext context,
    ({String key, String label}) module,
  ) async {
    final current = _levelOf(module.key);
    final selected = await AppBottomSheets.show<String>(
      context,
      child: Builder(
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${'Access level'.tr} · ${module.label.tr}',
                        style: Theme.of(sheetContext).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close'.tr,
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                RadioGroup<String>(
                  groupValue: current,
                  onChanged: (value) =>
                      Navigator.of(sheetContext).pop(value),
                  child: Column(
                    children: [
                      for (final entry in const [
                        ('none', 'No access'),
                        ('view', 'View only'),
                        ('edit', 'Edit'),
                        ('full', 'Full permission'),
                      ])
                        RadioListTile<String>(
                          value: entry.$1,
                          title: Text(entry.$2.tr),
                          controlAffinity: ListTileControlAffinity.trailing,
                          contentPadding: EdgeInsets.zero,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      _setLevel(module.key, selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = DesktopAppShell.isVisible(context);
    final canEdit = RoleAccess.canFull('role');
    final canSave = canEdit && !_loading && !_loadFailed && !_saving;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final gutter = screenWidth < AppTokens.bpPageGutter
        ? AppTokens.gutterCompact
        : AppTokens.gutterWide;
    final buttonWidth = (screenWidth - gutter * 2)
        .clamp(0.0, AppTokens.contentMaxWidth)
        .toDouble();

    return Scaffold(
      appBar: desktop ? null : CustomAppBar(title: _title),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: canEdit
          ? SafeArea(
              top: false,
              child: SizedBox(
                width: buttonWidth,
                child: FilledButton(
                  onPressed: canSave ? _save : null,
                  child: Text(_saving ? 'Saving...'.tr : 'Save'.tr),
                ),
              ),
            )
          : null,
      body: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (desktop) ...[
              AppPageHeader(
                title: _title,
                leading: IconButton.outlined(
                  tooltip: 'Back'.tr,
                  onPressed: () => Get.back(),
                  icon: const Icon(Icons.arrow_back, size: 20),
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
            ],
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_loadFailed)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Unable to load role permissions. Please try again.'.tr,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextButton(
                        onPressed: _loadRole,
                        child: Text('Retry'.tr),
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(child: _buildEditor(canEdit: canEdit)),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor({required bool canEdit}) {
    final groups = _visibleGroups();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppTokens.bpSearchField),
            child: AppSearchField(
              title: 'Search modules',
              searchController: _search,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Expanded(
          child: groups.isEmpty
              ? SingleChildScrollView(
                  child: AppEmptyState(
                    icon: Icons.search_off_outlined,
                    message: 'No matching results',
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.only(
                    bottom: canEdit
                        ? AppTokens.controlHeight + AppSpacing.xxxl
                        : 0,
                  ),
                  itemCount: groups.length,
                  itemBuilder: (context, index) =>
                      _buildGroup(context, groups[index], canEdit),
                ),
        ),
      ],
    );
  }

  Widget _buildGroup(
    BuildContext context,
    ({String label, List<({String key, String label})> modules}) group,
    bool canEdit,
  ) {
    final theme = Theme.of(context);
    final counts = _levelCounts(
      group.modules.map((module) => module.key).toList(),
    );
    return AppListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.label.tr,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _GroupSummaryBadge(counts: counts),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final module in group.modules)
            InkWell(
              onTap: canEdit && !_saving
                  ? () => _showLevelSheet(context, module)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        module.label.tr,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    _LevelBadge(level: _levelOf(module.key)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupSummaryBadge extends StatelessWidget {
  const _GroupSummaryBadge({required this.counts});

  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final full = counts['full'] ?? 0;
    final edit = counts['edit'] ?? 0;
    final view = counts['view'] ?? 0;
    if (full == 0 && edit == 0 && view == 0) return const SizedBox.shrink();
    final (background, foreground) = full > 0
        ? (colors.errorContainer, colors.onErrorContainer)
        : (colors.primaryContainer, colors.onPrimaryContainer);
    final labelStyle = theme.textTheme.labelLarge?.copyWith(color: foreground);

    Widget iconCount(IconData icon, int count) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: AppTokens.permissionSummaryIconSize,
          color: foreground,
        ),
        const SizedBox(width: AppSpacing.xs),
        Text('$count', style: labelStyle),
      ],
    );

    final items = <Widget>[
      if (full > 0) Text('$full ${'Full'.tr}', style: labelStyle),
      if (edit > 0) iconCount(Icons.edit_outlined, edit),
      if (view > 0) iconCount(Icons.visibility_outlined, view),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < items.length; index++) ...[
            if (index > 0) const SizedBox(width: AppSpacing.sm),
            items[index],
          ],
        ],
      ),
    );
  }
}

class _LevelBadge extends StatelessWidget {
  const _LevelBadge({required this.level});

  final String level;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (Color? background, Color foreground, Color? border) = switch (level) {
      'full' => (colors.error, colors.onError, null),
      'edit' => (colors.secondaryContainer, colors.onSecondaryContainer, null),
      'view' => (null, colors.primary, colors.primary),
      _ => (colors.surfaceContainerHighest, colors.onSurfaceVariant, null),
    };
    return Container(
      constraints: const BoxConstraints(
        minWidth: AppTokens.permissionBadgeMinWidth,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Text(
        _levelLabel(level),
        style: theme.textTheme.labelMedium?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
