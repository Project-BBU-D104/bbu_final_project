import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/user_controller.dart';
import 'package:frontend/screen/user/user_screen.dart';
import 'package:frontend/screen/user/widget/user_card_list_widget.dart';
import 'package:frontend/screen/user/widget/user_table_list_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

import 'people_access_web_test_support.dart';

void main() {
  setUp(setUpPeopleWebTests);
  tearDown(Get.reset);

  Future<UserController> openUsers(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    List<Map<String, dynamic>>? items,
    bool failGet = false,
  }) async {
    final service = FakeWebUserService();
    if (items != null) service.items = items;
    service.failGet = failGet;
    final controller = Get.put(
      UserController(
        service: service,
        systemConfigurationCtr: NoopSystemConfigurationController(),
      ),
    );
    await pumpPeopleHost(tester, home: UserScreen(), size: size);
    if (failGet) {
      await controller.getUserList();
      await tester.pumpAndSettle();
    } else {
      controller.userList.assignAll(items ?? service.items);
      controller.searchUser('');
      controller.loadError.value = null;
      await tester.pumpAndSettle();
    }
    return controller;
  }

  void expectSearchAndAddOnSameRow(WidgetTester tester) {
    final search = tester.getRect(find.byType(TextField));
    final add = tester.getRect(find.byTooltip('Add User'));
    expect(add.left, greaterThanOrEqualTo(search.right));
    expect(add.center.dy, closeTo(search.center.dy, 1));
  }

  testWidgets('mobile user list has a title-only app bar and icon add', (
    tester,
  ) async {
    await openUsers(tester);
    final appBar = tester.widget<CustomAppBar>(find.byType(CustomAppBar));
    expect(appBar.title, 'Users');
    expect(appBar.showRefresh, isFalse);
    expect(find.byType(AppPageHeader), findsNothing);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add User'), findsNothing);
    expect(find.byTooltip('Add User'), findsOneWidget);
    final search = tester.widget<AppSearchField>(find.byType(AppSearchField));
    expect(search.title, 'Search Users');
    expectSearchAndAddOnSameRow(tester);
  });

  testWidgets('desktop user list has a title-only page header', (tester) async {
    await openUsers(tester, size: const Size(1440, 900));
    final header = tester.widget<AppPageHeader>(find.byType(AppPageHeader));
    expect(header.title, 'Users');
    expect(header.subtitle, isNull);
    expect(header.actions, isNull);
    expect(header.leading, isNotNull);
    expect(find.byType(CustomAppBar), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add User'), findsNothing);
    expect(find.byTooltip('Add User'), findsOneWidget);
    expect(find.textContaining('Users'), findsWidgets);
    expect(find.text('2 Users'), findsNothing);
    expectSearchAndAddOnSameRow(tester);
  });

  testWidgets('empty, no-match and load-error states use AppEmptyState', (
    tester,
  ) async {
    final c = await openUsers(tester);

    c.loadError.value = 'Exception: offline';
    await tester.pumpAndSettle();
    expect(find.text('Unable to refresh users'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(AppEmptyState), findsNothing);

    c.userList.clear();
    c.searchUser('');
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text('Unable to load users'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    c.loadError.value = null;
    c.userList.assignAll([userJson(1, 'Alice')]);
    c.searchUser('missing');
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text('No matching users'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(
      tester.widget<AppEmptyState>(find.byType(AppEmptyState)).icon,
      Icons.people_outline,
    );

    c.userList.clear();
    c.searchUser('');
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text('No users yet'), findsOneWidget);
    expect(find.byIcon(Icons.people_outline), findsOneWidget);
  });

  testWidgets('user list keeps initial and refresh loading indicators', (
    tester,
  ) async {
    final c = await openUsers(tester);
    expect(find.byType(UserCardListWidget), findsWidgets);

    c.isListLoading.value = true;
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(UserCardListWidget), findsWidgets);

    c.userList.clear();
    c.searchUser('');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    c.isListLoading.value = false;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('user list switches between table and cards by width', (
    tester,
  ) async {
    await openUsers(tester, size: const Size(1440, 900));
    expect(find.byType(UserTableListWidget), findsOneWidget);
    expect(find.byType(UserCardListWidget), findsNothing);

    await openUsers(tester, size: const Size(390, 844));
    expect(find.byType(UserCardListWidget), findsWidgets);
    expect(find.byType(UserTableListWidget), findsNothing);
  });
}
