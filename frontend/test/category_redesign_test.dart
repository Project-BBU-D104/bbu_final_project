import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/category_controller.dart';
import 'package:frontend/screen/category/category_screen.dart';
import 'package:frontend/screen/category/widget/add_category_widget.dart';
import 'package:frontend/screen/category/widget/card_category_widget.dart';
import 'package:frontend/screen/category/widget/edit_category_widget.dart';
import 'package:frontend/screen/category/widget/table_category_widget.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:frontend/utils/date_formatter.dart';
import 'package:get/get.dart';
import 'category_test_support.dart';

void main() {
  setUp(setUpCategoryTests);
  tearDown(Get.reset);

  Future<CategoryController> seed([FakeCategoryService? service]) async {
    final c = CategoryController(service: service ?? FakeCategoryService());
    await c.getCategory();
    return Get.put<CategoryController>(c);
  }

  test('category text colors meet contrast requirements in both themes', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + 0.05) / ((x < y ? x : y) + 0.05);
    }

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      for (final color in [
        theme.colorScheme.onSurface,
        theme.colorScheme.onSurfaceVariant,
        theme.colorScheme.primary,
        theme.colorScheme.error,
      ]) {
        expect(contrast(color, theme.cardColor), greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('category list adapts to usable width', (tester) async {
    await seed();
    await pumpCategoryHost(
      tester,
      home: CategoryScreen(),
      size: const Size(900, 900),
    );
    expect(find.byType(CategoryCardWidget), findsNWidgets(2));
    expect(find.byType(CategoryTableWidget), findsNothing);
    expect(find.byTooltip('Add Category'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Add Category'), findsNothing);
    expect(find.text('Manage product categories.'), findsNothing);
    expect(find.text('Everyday goods'), findsNothing);
    final search = tester.getRect(find.byType(TextField));
    final add = tester.getRect(find.byTooltip('Add Category'));
    expect(add.left, greaterThan(search.right));
    expect(add.center.dy, closeTo(search.center.dy, 0.1));
    await pumpCategoryHost(
      tester,
      home: CategoryScreen(),
      size: const Size(1440, 900),
    );
    expect(find.byType(CategoryTableWidget), findsOneWidget);
  });

  testWidgets('desktop category header shows only the title', (tester) async {
    await seed();
    await pumpCategoryHost(
      tester,
      home: CategoryScreen(),
      size: const Size(1440, 900),
    );
    expect(find.text('Categories'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Add Category'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
    expect(find.text('Manage product categories.'), findsNothing);
  });

  testWidgets('loading error empty and no-match states are distinct', (
    tester,
  ) async {
    final c = await seed();
    await pumpCategoryHost(tester, home: CategoryScreen());
    c.loadError.value = 'Unable to load categories. Please try again.';
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    c.loadError.value = '';
    c.searchCategory('missing');
    await tester.pumpAndSettle();
    expect(find.text('No matching categories'), findsOneWidget);
    c.categoryList.clear();
    c.searchCategory('');
    await tester.pumpAndSettle();
    expect(find.text('No categories yet'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsNothing);
  });

  testWidgets('list cards hide description and created date', (tester) async {
    final c = await seed();
    c.categoryList.assignAll([
      categoryJson(1, 'Alpha', description: 'Secondary description'),
    ]);
    c.searchCategory('');
    await pumpCategoryHost(tester, home: CategoryScreen());
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Secondary description'), findsNothing);
    expect(
      find.text(DateFormatter.formatDate(DateTime.parse('2026-01-02T00:00:00'))),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('category rows are keyboard accessible', (tester) async {
    await seed();
    await pumpCategoryHost(tester, home: CategoryScreen());
    Focus.of(tester.element(find.text('Alpha'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EditCategoryWidget), findsOneWidget);
    expect(find.byType(CategoryScreen), findsOneWidget);
  });

  testWidgets('Khmer long category content reflows in both themes', (
    tester,
  ) async {
    final c = await seed();
    for (final dark in [false, true]) {
      c.categoryList[0] = {
        ...c.categoryList.first,
        'name': 'ប្រភេទផលិតផល ' * 12,
        'description': 'ការពិពណ៌នា ' * 20,
      };
      c.searchCategory('');
      await pumpCategoryHost(
        tester,
        home: CategoryScreen(),
        dark: dark,
        locale: const Locale('km', 'KH'),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    }
  });

  test('canWrite is limited to Admin and Stock Manager', () {
    final c = CategoryController(service: FakeCategoryService());
    for (final role in ['Admin', 'Stock Manager']) {
      categoryTestStorage.role = role;
      expect(c.canWrite, isTrue, reason: role);
    }
    for (final role in ['Supervisor', 'Cashier']) {
      categoryTestStorage.role = role;
      expect(c.canWrite, isFalse, reason: role);
    }
  });

  testWidgets('cashier sees categories read-only', (tester) async {
    final service = FakeCategoryService();
    final c = await seed(service);
    categoryTestStorage.role = 'Cashier';

    await pumpCategoryHost(tester, home: CategoryScreen());
    expect(find.byTooltip('Add Category'), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    final context = tester.element(find.byType(CategoryScreen));
    c.addCategory(context);
    await tester.pumpAndSettle();
    expect(find.byType(AddCategoryWidget), findsNothing);
    await c.onEditCategory(1, context);
    await tester.pumpAndSettle();
    expect(find.byType(EditCategoryWidget), findsNothing);
    await c.onDeleteCategory(1, context);
    await tester.pumpAndSettle();
    expect(find.text('Ok'), findsNothing);
    expect(service.deleteCalls, 0);

    await pumpCategoryHost(
      tester,
      home: CategoryScreen(),
      size: const Size(1440, 900),
    );
    expect(find.byType(CategoryTableWidget), findsOneWidget);
    expect(find.text('Actions'), findsNothing);
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.byType(EditCategoryWidget), findsNothing);
  });

  testWidgets('category controls are labeled, sized, and themed', (
    tester,
  ) async {
    await seed();
    final semantics = tester.ensureSemantics();
    await pumpCategoryHost(tester, home: CategoryScreen(), dark: true);
    final card = tester.widget<Card>(find.byType(Card).first);
    final theme = Theme.of(tester.element(find.byType(CategoryScreen)));
    expect(card.color, theme.cardColor);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}
