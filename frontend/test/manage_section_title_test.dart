import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/manage_controller.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:get/get.dart';
import 'manage_access_test.dart' show FakeStorageService;

void main() {
  final fake = FakeStorageService();

  setUpAll(() {
    if (!locator.isRegistered<IStorageService>()) {
      locator.registerSingleton<IStorageService>(fake);
    }
  });

  tearDown(() {
    Get.reset();
  });

  String sectionTitleFor(String role) {
    fake.role = role;
    return ManageController().accessibleSections.first['title'] as String;
  }

  test('admin sees the full supplier and customer section title', () {
    expect(sectionTitleFor('admin'), 'Supplier & Customer Management');
  });

  test('cashier sees only the customer section title', () {
    expect(sectionTitleFor('cashier'), 'Customer Management');
  });

  test('stock manager sees only the supplier section title', () {
    expect(sectionTitleFor('stock manager'), 'Supplier Management');
  });
}
