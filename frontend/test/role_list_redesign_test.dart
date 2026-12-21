import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/role_controller.dart';
import 'package:frontend/screen/role/role_screen.dart';
import 'package:frontend/screen/role/widget/role_card_widget.dart';
import 'package:frontend/screen/role/widget/role_table_widget.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_search_field.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:get/get.dart';

import 'people_access_web_test_support.dart';

void main() {
  setUp(setUpPeopleWebTests);
  tearDown(Get.reset);

  Future<RoleController> seed() async {
    final service = FakeWebRoleService();
    final c = RoleController(service: service);
    await c.getRoles();
    final controller = Get.put<RoleController>(c);
    controller.roleList.assignAll(service.items);
    controller.searchRole('');
    return controller;
  }

  testWidgets('mobile role list uses a title-only app bar and icon add', (
    tester,
  ) async {
    await seed();
    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(390, 844),
    );

    final appBar = tester.widget<CustomAppBar>(find.byType(CustomAppBar));
    expect(appBar.title, 'Roles');
    expect(appBar.showRefresh, isFalse);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Role'), findsNothing);
    expect(find.byTooltip('Add Role'), findsOneWidget);
    expect(find.text('Roles'), findsOneWidget);
    expect(
      tester.widget<AppSearchField>(find.byType(AppSearchField)).title,
      'Search Roles',
    );

    final search = tester.getRect(find.byType(TextField));
    final add = tester.getRect(find.byTooltip('Add Role'));
    expect(add.left, greaterThanOrEqualTo(search.right));
    expect(add.center.dy, closeTo(search.center.dy, 0.1));
  });

  testWidgets('desktop role list uses a title-only header and icon add', (
    tester,
  ) async {
    await seed();
    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(1440, 900),
    );

    expect(find.byType(CustomAppBar), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    final header = tester.widget<AppPageHeader>(find.byType(AppPageHeader));
    expect(header.title, 'Roles');
    expect(header.subtitle, isNull);
    expect(header.actions, isNull);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Role'), findsNothing);
    expect(find.byTooltip('Add Role'), findsOneWidget);
    expect(find.text('Roles'), findsOneWidget);
    expect(find.text('2 Roles'), findsNothing);

    final search = tester.getRect(find.byType(TextField));
    final add = tester.getRect(find.byTooltip('Add Role'));
    expect(add.left, greaterThanOrEqualTo(search.right));
    expect(add.center.dy, closeTo(search.center.dy, 0.1));
  });

  testWidgets('empty no-match and load-error states use AppEmptyState', (
    tester,
  ) async {
    final c = await seed();
    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(390, 844),
    );

    c.roleList.clear();
    c.searchRole('');
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(
      tester.widget<AppEmptyState>(find.byType(AppEmptyState)).message,
      'No roles yet',
    );
    expect(find.text('No roles yet'), findsOneWidget);
    expect(find.byIcon(Icons.admin_panel_settings_outlined), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    c.roleList.assignAll([roleJson(1, 'Admin'), roleJson(2, 'Cashier')]);
    c.searchRole('missing');
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(
      tester.widget<AppEmptyState>(find.byType(AppEmptyState)).message,
      'No matching roles',
    );
    expect(find.text('No matching roles'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    c.roleList.clear();
    c.searchRole('');
    c.loadError.value = 'offline';
    await tester.pumpAndSettle();
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(
      tester.widget<AppEmptyState>(find.byType(AppEmptyState)).message,
      'Unable to load roles',
    );
    expect(find.text('Unable to load roles'), findsOneWidget);
    expect(find.text('Unable to refresh roles'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    final retry = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Retry'),
    );
    expect(retry.onPressed, isNotNull);
  });

  testWidgets('loading states keep spinner refresh bar and list', (
    tester,
  ) async {
    final c = await seed();
    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(390, 844),
    );

    c.roleList.clear();
    c.searchRole('');
    c.isListLoading.value = true;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(AppEmptyState), findsNothing);

    c.roleList.assignAll([roleJson(1, 'Admin'), roleJson(2, 'Cashier')]);
    c.searchRole('');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(RoleCardWidget), findsNWidgets(2));

    c.isListLoading.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(RoleCardWidget), findsNWidgets(2));
  });

  testWidgets('role list keeps card and table widgets responsive', (
    tester,
  ) async {
    await seed();
    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(390, 844),
    );
    expect(find.byType(RoleCardWidget), findsNWidgets(2));
    expect(find.byType(RoleTableWidget), findsNothing);
    expect(find.text('Admin'), findsOneWidget);

    await pumpPeopleHost(
      tester,
      home: RoleScreen(),
      route: '/role',
      size: const Size(1440, 900),
    );
    expect(find.byType(RoleTableWidget), findsOneWidget);
    expect(find.byType(RoleCardWidget), findsNothing);
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
  });
}
