import 'package:flutter/material.dart';
import 'package:frontend/constants/constant.dart';
import 'package:frontend/controllers/login_controller.dart';
import 'package:frontend/controllers/theme_controller.dart';
import 'package:frontend/screen/auth/widget/input_login_widget.dart';
import 'package:frontend/ui/app_section_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/widget/dailog_select_language_widget.dart';
import 'package:get/get.dart';

class LoginScreen extends StatelessWidget {
  LoginScreen({super.key});
  final LoginController controller = Get.isRegistered<LoginController>()
      ? Get.find<LoginController>()
      : Get.put(LoginController());
  final _formKey = GlobalKey<FormState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppTokens.authCardMaxWidth,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _AuthPreferences(),
                  const SizedBox(height: AppSpacing.md),
                  const _BrandIdentity(),
                  const SizedBox(height: AppSpacing.xxl),
                  AppSectionCard(
                    child: _LoginForm(
                      controller: controller,
                      formKey: _formKey,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthPreferences extends StatelessWidget {
  const _AuthPreferences();

  @override
  Widget build(BuildContext context) {
    final themeController = Get.find<ThemeController>();
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        spacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            onPressed: () => Get.dialog(const DialogSelectLanguageWidget()),
            icon: const Icon(Icons.language_outlined),
            label: Text('Language'.tr),
          ),
          Obx(
            () => IconButton(
              onPressed: themeController.toggleTheme,
              tooltip:
                  (themeController.isDark.value
                          ? 'Switch to light mode'
                          : 'Switch to dark mode')
                      .tr,
              isSelected: themeController.isDark.value,
              icon: Icon(
                themeController.isDark.value
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginForm extends StatelessWidget {
  const _LoginForm({required this.controller, required this.formKey});
  final LoginController controller;
  final GlobalKey<FormState> formKey;

  void _submit() {
    if (controller.isLoading.value || controller.lockoutSecondsLeft.value > 0) {
      return;
    }
    controller.submitted.value = true;
    if (formKey.currentState?.validate() != true) {
      (controller.usernameController.text.trim().isEmpty
              ? controller.usernameFocus
              : controller.passwordFocus)
          .requestFocus();
      return;
    }
    controller.onLogin();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Welcome back'.tr,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xxl),
            Obx(
              () => InputLoginWidget(
                controller: controller.usernameController,
                enabled:
                    !controller.isLoading.value &&
                    controller.lockoutSecondsLeft.value <= 0,
                focusNode: controller.usernameFocus,
                label: 'Username'.tr,
                hint: 'Enter your username'.tr,
                icon: Icons.person_outline,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => controller.passwordFocus.requestFocus(),
                autofillHints: const [AutofillHints.username],
                autovalidateMode: controller.submitted.value
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Enter your username'.tr
                    : null,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Obx(
              () => InputLoginWidget(
                controller: controller.passwordController,
                enabled:
                    !controller.isLoading.value &&
                    controller.lockoutSecondsLeft.value <= 0,
                keyboardType: TextInputType.visiblePassword,
                focusNode: controller.passwordFocus,
                label: 'Password'.tr,
                hint: 'Enter your password'.tr,
                icon: Icons.lock_outline,
                obscureText: controller.obscurePassword.value,
                onTogglePassword: controller.togglePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                autovalidateMode: controller.submitted.value
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                validator: (value) =>
                    (value ?? '').isEmpty ? 'Enter your password'.tr : null,
                onSubmitted: (_) => _submit(),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Obx(
                () => TextButton(
                  onPressed: controller.isLoading.value
                      ? null
                      : () => _showRecoveryDialog(context),
                  child: Text('Forgot password?'.tr),
                ),
              ),
            ),
            Obx(
              () => controller.errorMessage.value.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusControl,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.error_outline,
                                  color: colors.onErrorContainer,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  controller.lockoutSecondsLeft.value > 0
                                      ? '${'Too many failed attempts. Try again in'.tr} ${_formatCountdown(controller.lockoutSecondsLeft.value)}'
                                      : controller.errorMessage.value.tr,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Obx(() {
              final loading = controller.isLoading.value;
              final disabled =
                  loading || controller.lockoutSecondsLeft.value > 0;
              return Semantics(
                liveRegion: true,
                child: FilledButton(
                  onPressed: disabled ? null : _submit,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (loading) ...[
                        SizedBox(
                          width: AppSpacing.xl,
                          height: AppSpacing.xl,
                          child: ExcludeSemantics(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Flexible(
                        child: Text(
                          (loading ? 'Signing in…' : 'Sign in').tr,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showRecoveryDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('Password recovery'.tr),
        content: Text(
          'Contact your administrator to reset your password in User Management.'
              .tr,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('Close'.tr),
          ),
        ],
      ),
    );
  }
}

String _formatCountdown(int seconds) {
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder';
}

class _BrandIdentity extends StatelessWidget {
  const _BrandIdentity();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        ClipOval(
          child: Image.asset(
            logoPath,
            width: AppTokens.authLogoSize,
            height: AppTokens.authLogoSize,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Text(
            'InventoryFlow',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
