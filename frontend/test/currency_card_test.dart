import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/screen/currency/widget/currency_card_widget.dart';
import 'package:frontend/screen/currency/widget/edit_currency_widget.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/themes/app_theme.dart';
import 'package:frontend/utils/date_formatter.dart';
import 'package:get/get.dart';

Map<String, dynamic> currencyJson({
  Object id = 1,
  String name = 'US Dollar',
  String symbol = '\$',
  String code = 'USD',
  Object exchangeRate = 4100,
  bool isDefault = true,
  String? createdAt = '2026-01-02T00:00:00',
}) => {
  'id': id,
  'name': name,
  'symbol': symbol,
  'code': code,
  'exchange_rate': exchangeRate,
  'is_default': isDefault,
  'status': true,
  'created_at': createdAt,
};

class FakeCurrencyService implements CurrencyService {
  List<Map<String, dynamic>> items = [currencyJson()];
  int getByIdCalls = 0, deleteCalls = 0;

  @override
  Future<dynamic> getCurrencies() async => items;

  @override
  Future<dynamic> getCurrencyById(int id) async {
    getByIdCalls++;
    return items.firstWhere((c) => c['id'] == id);
  }

  @override
  Future<dynamic> createCurrency(Map<String, dynamic> data) async => data;

  @override
  Future<dynamic> updateCurrency(int id, Map<String, dynamic> data) async =>
      data;

  @override
  Future<dynamic> deleteCurrency(int id) async {
    deleteCalls++;
    items = items.where((c) => c['id'] != id).toList();
    return true;
  }
}

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    Get.testMode = true;
  });
  tearDown(Get.reset);

  Future<FakeCurrencyService> seed() async {
    final service = FakeCurrencyService();
    Get.put(CurrencyController(service: service));
    return service;
  }

  Future<void> pumpCard(
    WidgetTester tester,
    Map<String, dynamic> currency, {
    Size size = const Size(390, 844),
    bool dark = false,
    Locale locale = const Locale('en', 'US'),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: locale,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        defaultTransition: Transition.noTransition,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            children: [CurrencyCardWidget(currency: currency)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Get.updateLocale(locale);
    await tester.pumpAndSettle();
  }

  testWidgets('card shows name, rate and default badge only', (tester) async {
    await seed();
    await pumpCard(tester, currencyJson());
    expect(find.text('US Dollar'), findsOneWidget);
    expect(find.text('Exchange rate: 4100'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(
      find.text(DateFormatter.formatDate(DateTime.parse('2026-01-02T00:00:00'))),
      findsNothing,
    );
    expect(find.text('DEFAULT'), findsNothing);

    await pumpCard(tester, currencyJson(isDefault: false));
    expect(find.text('Default'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overflow menu edits and deletes', (tester) async {
    final service = await seed();
    // Wide window: the legacy edit sheet's checkbox rows do not reflow.
    await pumpCard(tester, currencyJson(), size: const Size(600, 844));

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(service.getByIdCalls, 1);
    expect(find.byType(EditCurrencyWidget), findsOneWidget);
    Navigator.of(tester.element(find.byType(EditCurrencyWidget))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(service.deleteCalls, 0);
    await tester.tap(find.text('Ok'));
    await tester.pumpAndSettle();
    expect(service.deleteCalls, 1);
  });

  testWidgets('non-int id taps are safe', (tester) async {
    final service = await seed();
    await pumpCard(tester, currencyJson(id: 'not-an-int'));
    await tester.tap(find.text('US Dollar'));
    await tester.pumpAndSettle();
    expect(service.getByIdCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Khmer long name reflows in both themes', (tester) async {
    await seed();
    for (final dark in [false, true]) {
      await pumpCard(
        tester,
        currencyJson(name: 'រូបិយប័ណ្ណ ' * 12),
        dark: dark,
        locale: const Locale('km', 'KH'),
        textScale: 2,
      );
      expect(find.text('លំនាំដើម'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}