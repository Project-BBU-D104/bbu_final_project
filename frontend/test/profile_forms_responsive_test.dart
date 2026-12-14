import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/profile_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:get/get.dart';
import 'profile_widget_test.dart' show FakeStorageService, FakeProfileService;

void main() {
  setUpAll(() async {
    for (final font in ['NotoSans', 'NotoSansKhmer']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('fonts/$font.ttf'))).load();
    }
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    if (!locator.isRegistered<IStorageService>()) {
      locator.registerSingleton<IStorageService>(FakeStorageService());
    }
  });
  tearDown(Get.reset);
  for (final password in [false, true]) {
    for (final size in [
      const Size(360, 640),
      const Size(768, 1024),
      const Size(1440, 900),
    ]) {
      for (final locale in [
        const Locale('en', 'US'),
        const Locale('km', 'KH'),
      ]) {
        for (final dark in [false, true]) {
          for (final scale in [1.0, 2.0]) {
            testWidgets(
              'password=$password responsive $size $locale dark=$dark scale=$scale',
              (tester) async {
                tester.view.physicalSize = size;
                tester.view.devicePixelRatio = 1;
                addTearDown(tester.view.resetPhysicalSize);
                addTearDown(tester.view.resetDevicePixelRatio);
                final ctr = Get.put(
                  ProfileController(service: FakeProfileService()),
                );
                late BuildContext host;
                await tester.pumpWidget(
                  GetMaterialApp(
                    translations: AppTranslation(),
                    locale: locale,
                    theme: dark
                        ? AppTheme.dark(
                            fontFamily: locale.languageCode == 'km'
                                ? 'NotoSansKhmer'
                                : 'NotoSans',
                          )
                        : AppTheme.light(
                            fontFamily: locale.languageCode == 'km'
                                ? 'NotoSansKhmer'
                                : 'NotoSans',
                          ),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                    home: Builder(
                      builder: (context) {
                        host = context;
                        return const Scaffold();
                      },
                    ),
                  ),
                );
                if (password) {
                  ctr.openChangePassword(host);
                } else {
                  ctr.openEditProfile(host);
                }
                await tester.pumpAndSettle();
                if (password) {
                  ctr.currentPasswordCtrl.text = 'oldpass123';
                  await ctr.verifyCurrentPassword();
                  await tester.pumpAndSettle();
                }
                expect(tester.takeException(), isNull);
                for (final field in find.byType(AppFormField).evaluate()) {
                  final rect = tester.getRect(find.byWidget(field.widget));
                  expect(rect.left, greaterThanOrEqualTo(0));
                  expect(rect.right, lessThanOrEqualTo(size.width));
                }
                if (!password) {
                  final email = find.byWidgetPredicate(
                    (w) => w is AppFormField && w.label == 'Email Address',
                  );
                  final phone = find.byWidgetPredicate(
                    (w) => w is AppFormField && w.label == 'Phone Number',
                  );
                  final innerWidth = tester.getSize(find.byType(Form)).width;
                  expect(
                    tester.getTopLeft(email).dy == tester.getTopLeft(phone).dy,
                    innerWidth >= 560,
                  );
                } else {
                  expect(find.byTooltip('Show password'.tr), findsNWidgets(3));
                  expect(
                    find.text('Password must be at least 8 characters'.tr),
                    findsNothing,
                  );
                }
                expect(find.byTooltip('Close'.tr), findsOneWidget);
                expect(
                  find.byType(size.width < 840 ? BottomSheet : Dialog),
                  findsOneWidget,
                );
                for (final type in [FilledButton, OutlinedButton]) {
                  final target = find.byType(type).first;
                  await tester.ensureVisible(target);
                  await tester.pumpAndSettle();
                  final rect = tester.getRect(target);
                  expect(rect.left, greaterThanOrEqualTo(0));
                  expect(rect.right, lessThanOrEqualTo(size.width));
                  expect(rect.bottom, lessThanOrEqualTo(size.height));
                }
                if (size.width == 360) {
                  tester.view.viewInsets = const FakeViewPadding(bottom: 300);
                  addTearDown(tester.view.resetViewInsets);
                  final last = find.byWidgetPredicate(
                    (w) =>
                        w is TextField &&
                        w.controller ==
                            (password
                                ? ctr.confirmPasswordCtrl
                                : ctr.phoneCtrl),
                  );
                  await tester.ensureVisible(last);
                  await tester.showKeyboard(last);
                  await tester.pumpAndSettle();
                  ctr.nameCtrl.clear();
                  ctr.emailCtrl.text = 'invalid';
                  ctr.currentPasswordCtrl.clear();
                  ctr.newPasswordCtrl.text = '1234567';
                  ctr.confirmPasswordCtrl.text = 'different';
                  await tester.ensureVisible(find.byType(FilledButton));
                  await tester.tap(find.byType(FilledButton));
                  await tester.pumpAndSettle();
                  final errors = password
                      ? [
                          'Current password is required',
                          'Password must be at least 8 characters',
                          'Passwords do not match',
                        ]
                      : ['Name is required', 'Enter a valid email'];
                  for (final error in errors) {
                    final errorText = find.text(error.tr).last;
                    expect(errorText, findsOneWidget);
                    await tester.ensureVisible(errorText);
                    await tester.pumpAndSettle();
                    final paragraph = tester.renderObject<RenderParagraph>(
                      errorText,
                    );
                    expect(paragraph.didExceedMaxLines, isFalse, reason: error);
                    final rect = tester.getRect(errorText);
                    expect(rect.left, greaterThanOrEqualTo(0));
                    expect(rect.right, lessThanOrEqualTo(360));
                    expect(rect.top, greaterThanOrEqualTo(0));
                    expect(rect.bottom, lessThanOrEqualTo(340));
                  }
                }
                expect(tester.takeException(), isNull);
                await tester.pumpWidget(const SizedBox.shrink());
                await tester.pumpAndSettle();
              },
            );
          }
        }
      }
    }
  }
}
