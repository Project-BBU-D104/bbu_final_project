import 'package:flutter/material.dart';
import 'package:frontend/controllers/image_upload_controller.dart';
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/controllers/user_controller.dart';
import 'package:frontend/helper/confirm_dialog_helper.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/utils/self_lockout.dart';
import 'package:frontend/widget/image_upload_widget.dart';
import 'package:frontend/widget/permission_editor.dart';
import 'package:get/get.dart';

class UserFormWidget extends StatefulWidget {
  const UserFormWidget({super.key, this.userId});

  final int? userId;

  @override
  State<UserFormWidget> createState() => _UserFormWidgetState();
}

class _UserFormWidgetState extends State<UserFormWidget> {
  final UserController ctr = Get.find<UserController>();
  final RoleController roleCtr = Get.put(RoleController());
  final upload = Get.put(ImageUploadController());

  bool get isEdit => widget.userId != null;
  bool get canManageAccess => RoleAccess.canFull('user');

  @override
  void initState() {
    super.initState();
    upload.clearImage();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final saving = ctr.isLoading.value;
      final uploading = upload.loading.value;
      final busy = saving || uploading;
      return PopScope(
        canPop: !busy,
        child: Material(
          color: theme.cardColor,
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.xxl),
                child: Form(
                  key: ctr.key,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _header(context, busy: busy),
                      const Divider(height: AppSpacing.xxl),
                      AppFormSection(
                        title: 'Account details',
                        children: [
                          ImageUploadWidget(
                            bucket: 'user',
                            folder: 'users',
                            enabled: !saving,
                            imageUrl: ctr.userPhotoController.text,
                            onUploaded: (url) =>
                                ctr.userPhotoController.text = url,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          AppFormField(
                            label: 'Username',
                            controller: ctr.userNameController,
                            hint: 'Enter Username',
                            enabled: !saving,
                            maxLines: 1,
                            validator: (value) => value == null || value.isEmpty
                                ? 'Please enter username'.tr
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          _pair(
                            AppFormField(
                              label: 'Email',
                              controller: ctr.userEmailController,
                              hint: 'Enter Email',
                              keyboardType: TextInputType.emailAddress,
                              enabled: !saving,
                              maxLines: 1,
                            ),
                            AppFormField(
                              label: 'Phone Number',
                              controller: ctr.userPhoneController,
                              hint: 'Enter Phone Number',
                              keyboardType: TextInputType.phone,
                              enabled: !saving,
                              maxLines: 1,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          AppFormField(
                            label: 'Password',
                            controller: ctr.userPasswordController,
                            hint: 'Enter Password',
                            obscureText: true,
                            enabled: !saving,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxl),
                      AppFormSection(
                        title: 'Access',
                        children: [
                          _pair(_roleField(), _configurationField()),
                          Obx(
                            () => CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: ctr.isChecked.value,
                              onChanged: ctr.isLoading.value
                                  ? null
                                  : (value) =>
                                        ctr.isChecked.value = value ?? false,
                              title: Text('Disable User'.tr),
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                          ),
                          if (canManageAccess) ...[
                            const SizedBox(height: AppSpacing.lg),
                            Text(
                              'Special permissions'.tr,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            PermissionEditor(
                              values: ctr.permissions,
                              allowInherit: true,
                              enabled: !saving,
                              onChanged: (module, level) {
                                if (level == null) {
                                  ctr.permissions.remove(module);
                                } else {
                                  ctr.permissions[module] = level;
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxl),
                      AppFormActions(
                        saving: saving,
                        saveLabel: isEdit ? 'Update' : 'Save',
                        onCancel: uploading
                            ? null
                            : () => Navigator.of(context).pop(),
                        onSave: uploading ? null : () => _submit(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _header(BuildContext context, {required bool busy}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            isEdit ? 'Edit User'.tr : 'Add User'.tr,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: 'Close'.tr,
          onPressed: busy ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }

  Widget _pair(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: AppSpacing.lg,
        runSpacing: AppSpacing.lg,
        children: [
          for (final field in [first, second])
            SizedBox(
              width: constraints.maxWidth >= AppTokens.bpFormPair
                  ? (constraints.maxWidth - AppSpacing.lg) / 2
                  : constraints.maxWidth,
              child: field,
            ),
        ],
      ),
    );
  }

  Widget _roleField() {
    return Obx(
      () => DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue:
            roleCtr.roleList.any(
              (role) => role['id'].toString() == ctr.selectedRole.value,
            )
            ? ctr.selectedRole.value
            : null,
        decoration: InputDecoration(
          labelText: 'Role'.tr,
          hintText: 'Select Role'.tr,
        ),
        items: roleCtr.roleList
            .map(
              (role) => DropdownMenuItem<String>(
                value: role['id'].toString(),
                child: Text(role['name']?.toString() ?? '-'),
              ),
            )
            .toList(),
        onChanged: ctr.isLoading.value || (isEdit && !canManageAccess)
            ? null
            : (value) => ctr.selectedRole.value = value,
        validator: (value) =>
            value == null || value.isEmpty ? 'Please select a role'.tr : null,
      ),
    );
  }

  Widget _configurationField() {
    return Obx(
      () => DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue:
            ctr.systemConfigurationCtr.systemConfigurationList.any(
              (configuration) =>
                  configuration['id'].toString() ==
                  ctr.selectedSystemConfiguration.value,
            )
            ? ctr.selectedSystemConfiguration.value
            : null,
        decoration: InputDecoration(
          labelText: 'System Configuration'.tr,
          hintText: 'Select System Configuration'.tr,
        ),
        items: ctr.systemConfigurationCtr.systemConfigurationList
            .map(
              (configuration) => DropdownMenuItem<String>(
                value: configuration['id'].toString(),
                child: Text(configuration['company_name']?.toString() ?? '-'),
              ),
            )
            .toList(),
        onChanged: ctr.isLoading.value
            ? null
            : (value) => ctr.selectedSystemConfiguration.value = value,
        validator: (value) => value == null || value.isEmpty
            ? 'Please select a system configuration'.tr
            : null,
      ),
    );
  }

  void _submit(BuildContext context) {
    if (ctr.isLoading.value || upload.loading.value) return;
    if (!(ctr.key.currentState?.validate() ?? false)) return;
    if (!isEdit) {
      ctr.onSaveUser(context);
      return;
    }
    final needsWarning = SelfLockout.userWouldLockOut(
      userId: widget.userId,
      selectedRoleId: ctr.selectedRole.value,
      overrides: Map<String, String>.from(ctr.permissions),
      roles: roleCtr.roleList,
    );
    if (!needsWarning) {
      ctr.onUpdateUser(widget.userId!, context);
      return;
    }
    showConfirmDialog(
      context: context,
      title: 'Confirm'.tr,
      message:
          'You may remove your own access to role and user management. Save anyway?'
              .tr,
      cancelText: 'Cancel'.tr,
      confirmText: 'Save'.tr,
      onConfirm: () => ctr.onUpdateUser(widget.userId!, context),
    );
  }
}
