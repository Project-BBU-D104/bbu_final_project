import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/localization/app_translation.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:get/get.dart';

class RecordingCurrencyService implements CurrencyService {
  final writes = <Map<String, dynamic>>[];
  static const currency = {
    'id': 1,
    'code': 'USD',
    'name': 'Dollar',
    'symbol': r'$',
    'exchange_rate': 1,
    'is_default': true,
    'status': false,
  };

  @override
  Future<dynamic> getCurrencies() async => [currency];
  @override
  Future<dynamic> getCurrencyById(int id) async => currency;
  @override
  Future<dynamic> createCurrency(Map<String, dynamic> data) async =>
      writes.add(data);
  @override
  Future<dynamic> updateCurrency(int id, Map<String, dynamic> data) async =>
      writes.add(data);
  @override
  Future<dynamic> deleteCurrency(int id) async {}
}

void main() {
  setUp(() {
    dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000');
    Get.testMode = true;
  });
  tearDown(Get.reset);

  Future<void> openForm(
    WidgetTester tester,
    CurrencyController controller,
    bool edit,
  ) async {
    Get.put<CurrencyController>(controller);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslation(),
        locale: const Locale('en', 'US'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => edit
                  ? controller.editCurrency(context, 1)
                  : controller.addCurrency(context),
              child: const Text('Open form'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    if (!edit) {
      controller.currencyCodeController.text = 'TEST';
      controller.currencyNameController.text = 'Test';
      controller.currencySymbolController.text = 'T';
    }
  }

  for (final edit in [false, true]) {
    final action = edit ? 'Update' : 'Save';
    testWidgets('$action rejects invalid rates without writing', (
      tester,
    ) async {
      final service = RecordingCurrencyService();
      final controller = CurrencyController(service: service);
      await openForm(tester, controller, edit);
      for (final value in [
        '',
        '0',
        '-1',
        'NaN',
        'Infinity',
        '-Infinity',
        '1e309',
      ]) {
        controller.currencyRateController.text = value;
        await tester.ensureVisible(find.text(action));
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(service.writes, isEmpty, reason: 'Rate "$value" must fail');
        expect(
          find.text('Enter a finite exchange rate greater than zero.'),
          findsOneWidget,
        );
      }
    });

    for (final isDefault in [false, true]) {
      testWidgets('$action sends default $isDefault independently of status', (
        tester,
      ) async {
        final service = RecordingCurrencyService();
          final controller = CurrencyController(service: service);
        await openForm(tester, controller, edit);
        final defaultLabel = find.text('Set as default currency');
        final statusLabel = find.text('Status');
        if (edit) {
          expect(controller.currencyRateController.text, '1');
          expect(controller.isDefault.value, isTrue);
          expect(controller.isActive.value, isFalse);
        }
        if (isDefault != edit) {
          await tester.ensureVisible(defaultLabel);
          await tester.tap(defaultLabel);
          await tester.pump();
        }
        if (!isDefault) {
          await tester.ensureVisible(statusLabel);
          await tester.tap(statusLabel);
          await tester.pump();
        }
        controller.currencyRateController.text = ' 0.25 ';
        await tester.ensureVisible(find.text(action));
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(service.writes.single['exchange_rate'], 0.25);
        expect(service.writes.single['is_default'], isDefault);
        expect(service.writes.single['status'], !isDefault);
      });
    }
  }
}
