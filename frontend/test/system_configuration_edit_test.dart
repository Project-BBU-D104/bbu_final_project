import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/system_configuration_controller.dart';
import 'package:frontend/screen/system_configuration/widget/edit_system_configuration_widget.dart';
import 'package:get/get.dart';

class FakeConfigurationController extends SystemConfigurationController {
  FakeConfigurationController() {
    currencies.assignAll([
      {'id': 1, 'name': 'Riel', 'code': 'KHR'},
      {'id': 2, 'name': 'Dollar', 'code': 'USD'},
    ]);
    warehouses.assignAll([
      {'id': 3, 'name': 'Main'},
    ]);
  }

  Map<String, dynamic>? saved;

  @override
  Future<void> getSystemConfigurations() async {}

  @override
  Future<void> loadConfigurationOptions() async {}

  @override
  Future<bool> updateSystemConfiguration(
    Map<String, dynamic> configuration,
    Map<String, dynamic> data,
  ) async {
    saved = data;
    return false;
  }
}

void main() {
  setUp(() => dotenv.testLoad(fileInput: 'API_URL=http://localhost:8000'));
  tearDown(Get.reset);

  testWidgets('edit displays and preserves nested configured defaults', (
    tester,
  ) async {
    final controller = Get.put<SystemConfigurationController>(
      FakeConfigurationController(),
    ) as FakeConfigurationController;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: EditSystemConfigurationWidget(
            configuration: {
              'id': 1,
              'company_name': 'Shop',
              'default_currency_id': 1,
              'default_currency': {'id': 2, 'name': 'Dollar'},
              'default_warehouse': {'id': 3, 'name': 'Main'},
              // The selected payment type can be inactive and absent from options.
              'default_payment_type': {'id': 4, 'name': 'Bank'},
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dollar (USD)'), findsOneWidget);
    expect(find.text('Riel (KHR)'), findsNothing);
    expect(find.text('Main'), findsOneWidget);
    expect(find.text('Bank'), findsOneWidget);
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(controller.saved?['default_currency_id'], 2);
    expect(controller.saved?['default_warehouse_id'], 3);
    expect(controller.saved?['default_payment_type_id'], 4);
  });

  testWidgets('missing currency does not silently select the first option', (
    tester,
  ) async {
    final controller = Get.put<SystemConfigurationController>(
      FakeConfigurationController(),
    ) as FakeConfigurationController;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: EditSystemConfigurationWidget(
            configuration: {'id': 1, 'company_name': 'Shop'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Select currency'), findsOneWidget);
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(controller.saved, isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('edit accepts flat IDs and lets the user change currency', (
    tester,
  ) async {
    final controller = Get.put<SystemConfigurationController>(
      FakeConfigurationController(),
    ) as FakeConfigurationController;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: EditSystemConfigurationWidget(
            configuration: {
              'id': 1,
              'company_name': 'Shop',
              'default_currency_id': 2,
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Dollar (USD)'));
    await tester.tap(find.text('Dollar (USD)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riel (KHR)').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(controller.saved?['default_currency_id'], 1);
  });
}
