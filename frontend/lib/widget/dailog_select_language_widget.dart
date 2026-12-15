import 'package:flutter/material.dart';
import 'package:frontend/controllers/language_controller.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class DialogSelectLanguageWidget extends StatelessWidget {
  const DialogSelectLanguageWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<LanguageController>();
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppTokens.languageDialogMaxWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Select Language'.tr,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              for (final language in [
                (code: 'km', name: 'ខ្មែរ'),
                (code: 'en', name: 'English'),
              ])
                Obx(() {
                  final selected =
                      controller.locale.value.languageCode == language.code;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    selected: selected,
                    title: Text(language.name),
                    trailing: selected ? const Icon(Icons.check) : null,
                    onTap: () {
                      controller.changeLanguage(language.code);
                      Get.back();
                    },
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
