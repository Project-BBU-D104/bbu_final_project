import 'package:flutter/material.dart';
import 'package:frontend/controllers/profile_controller.dart';
import 'package:frontend/screen/profile/widget/profile_form_layout.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class ChangePasswordWidget extends StatefulWidget {
  const ChangePasswordWidget({super.key});
  @override
  State<ChangePasswordWidget> createState() => _ChangePasswordWidgetState();
}

class _ChangePasswordWidgetState extends State<ChangePasswordWidget> {
  final ctr = Get.find<ProfileController>();
  final _keys = List.generate(3, (_) => GlobalKey<FormFieldState<String>>());
  final _focus = List.generate(3, (_) => FocusNode());
  final _hidden = [true, true, true];

  @override
  void dispose() {
    for (final node in _focus) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _verify() async {
    if (ctr.isSaving.value ||
        ctr.isVerifying.value ||
        ctr.currentPasswordVerified.value) {
      return;
    }
    if (!(_keys[0].currentState?.validate() ?? false)) {
      _focus[0].requestFocus();
      return;
    }
    if (await ctr.verifyCurrentPassword() && mounted) {
      // The new-password fields enable on the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus[1].requestFocus();
      });
    }
  }

  Future<void> _submit() async {
    if (ctr.isSaving.value || !ctr.currentPasswordVerified.value) return;
    if (!(ctr.passwordFormKey.currentState?.validate() ?? false)) {
      final first = _keys.indexWhere(
        (key) => key.currentState?.hasError ?? false,
      );
      if (first >= 0) {
        _focus[first].requestFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Scrollable.ensureVisible(_keys[first].currentContext!);
        });
      }
      return;
    }
    FocusScope.of(context).unfocus();
    await ctr.onChangePassword(context);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final saving = ctr.isSaving.value;
    final verifying = ctr.isVerifying.value;
    final verified = ctr.currentPasswordVerified.value;
    final controllers = [
      ctr.currentPasswordCtrl,
      ctr.newPasswordCtrl,
      ctr.confirmPasswordCtrl,
    ];
    const labels = ['Current Password', 'New Password', 'Confirm New Password'];
    return ProfileFormLayout(
      title: 'Change Password',
      formKey: ctr.passwordFormKey,
      saving: saving,
      canSubmit: verified,
      onSubmit: _submit,
      saveLabel: 'Update Password',
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppFormSection(
              title: 'Current Password',
              children: [
                AppFormField(
                  wrapErrors: true,
                  label: labels[0],
                  controller: controllers[0],
                  fieldKey: _keys[0],
                  focusNode: _focus[0],
                  enabled: !saving && !verifying,
                  obscureText: _hidden[0],
                  trimValue: false,
                  maxLines: 1,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => ctr.resetPasswordVerification(),
                  onFieldSubmitted: (_) => _verify(),
                  suffix: IconButton(
                    tooltip: (_hidden[0] ? 'Show password' : 'Hide password')
                        .tr,
                    onPressed: saving
                        ? null
                        : () => setState(() => _hidden[0] = !_hidden[0]),
                    icon: Icon(
                      _hidden[0]
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                  validator: (value) => (value?.isEmpty ?? true)
                      ? 'Current password is required'.tr
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: saving || verifying || verified ? null : _verify,
                    icon: verifying
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            verified
                                ? Icons.check_circle_outline
                                : Icons.lock_outline,
                          ),
                    label: Text(
                      (verified
                              ? 'Current password verified'
                              : 'Verify Current Password')
                          .tr,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxl),
            AppFormSection(
              title: 'New Password',
              children: [
                for (var i = 1; i < 3; i++) ...[
                  AppFormField(
                    wrapErrors: true,
                    label: labels[i],
                    controller: controllers[i],
                    fieldKey: _keys[i],
                    focusNode: _focus[i],
                    enabled: verified && !saving,
                    obscureText: _hidden[i],
                    trimValue: false,
                    maxLines: 1,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: i == 2
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onChanged: i == 1
                        ? (_) => _keys[1].currentState?.validate()
                        : null,
                    onFieldSubmitted: (_) {
                      if (saving) return;
                      if (i == 2) {
                        _submit();
                      } else {
                        _focus[i + 1].requestFocus();
                      }
                    },
                    suffix: IconButton(
                      tooltip: (_hidden[i]
                              ? 'Show password'
                              : 'Hide password')
                          .tr,
                      onPressed: saving
                          ? null
                          : () => setState(() => _hidden[i] = !_hidden[i]),
                      icon: Icon(
                        _hidden[i]
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                    validator: (value) {
                      if (i == 1) {
                        return (value?.length ?? 0) < 8
                            ? 'Password must be at least 8 characters'.tr
                            : null;
                      }
                      return value != ctr.newPasswordCtrl.text
                          ? 'Passwords do not match'.tr
                          : null;
                    },
                  ),
                  if (i < 2) const SizedBox(height: AppSpacing.lg),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  });
}
