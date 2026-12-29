import 'package:flutter/material.dart';
import 'package:frontend/controllers/profile_controller.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/screen/profile/widget/card_personal_info_widget.dart';
import 'package:frontend/screen/profile/widget/card_profile_widget.dart';
import 'package:frontend/screen/profile/widget/setting_widget.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class ProfileScreen extends StatelessWidget {
  ProfileScreen({super.key});
  final ctr = Get.isRegistered<ProfileController>()
      ? Get.find<ProfileController>()
      : Get.put(ProfileController());

  @override
  Widget build(BuildContext context) => SafeArea(
    child: HomeTabLayout(
      title: 'Profile',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final summary = CardProfileWidget();
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardPersonalInfoWidget(),
              const SizedBox(height: AppSpacing.xxl),
              Obx(
                () => SettingWidget(
                  onChangePassword: ctr.role.value.trim().toLowerCase() == 'admin'
                      ? () => ctr.openChangePassword(context)
                      : null,
                  onLogout: ctr.onLogoutPress,
                ),
              ),
            ],
          );
          if (constraints.maxWidth < 900) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary,
                const SizedBox(height: 24),
                details,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 300, child: summary),
              const SizedBox(width: 24),
              Expanded(child: details),
            ],
          );
        },
      ),
    ),
  );
}
