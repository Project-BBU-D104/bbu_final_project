import 'package:flutter/material.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:get/get.dart';

/// Per-module access dropdowns used by the role and user forms.
///
/// Role forms offer No access / View only / Edit / Full permission. User forms
/// add "Use role default" so only explicit overrides are stored.
class PermissionEditor extends StatelessWidget {
  const PermissionEditor({
    super.key,
    required this.values,
    required this.onChanged,
    this.allowInherit = false,
    this.enabled = true,
  });

  final Map<String, String> values;
  final void Function(String module, String? level) onChanged;
  final bool allowInherit;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(
      () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final module in RoleAccess.modules)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(child: Text(module.label.tr)),
                  const SizedBox(width: AppSpacing.md),
                  DropdownButton<String>(
                    value:
                        values[module.key] ??
                        (allowInherit ? '__inherit__' : 'none'),
                    isDense: true,
                    onChanged: enabled
                        ? (value) => onChanged(
                            module.key,
                            value == '__inherit__' ? null : value,
                          )
                        : null,
                    items: [
                      if (allowInherit)
                        DropdownMenuItem(
                          value: '__inherit__',
                          child: Text('Use role default'.tr),
                        ),
                      DropdownMenuItem(
                        value: 'none',
                        child: Text('No access'.tr),
                      ),
                      DropdownMenuItem(
                        value: 'view',
                        child: Text('View only'.tr),
                      ),
                      DropdownMenuItem(value: 'edit', child: Text('Edit'.tr)),
                      DropdownMenuItem(
                        value: 'full',
                        child: Text('Full permission'.tr),
                      ),
                    ],
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
