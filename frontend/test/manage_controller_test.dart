import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/controllers/manage_controller.dart';
import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:get/get.dart';

import 'manage_access_test.dart' show FakeStorageService;

const manageRoutes = [
  AppRoutes.supplier,
  AppRoutes.customer,
  AppRoutes.unit,
  AppRoutes.category,
  AppRoutes.product,
  AppRoutes.warehouse,
  AppRoutes.warehouseStock,
  AppRoutes.stockAdjustment,
  AppRoutes.stockTransfer,
  AppRoutes.purchase,
  AppRoutes.purchaseReqest,
  AppRoutes.purchasePayment,
  AppRoutes.saleList,
  AppRoutes.sale,
  AppRoutes.salePayment,
  AppRoutes.role,
  AppRoutes.user,
  AppRoutes.permission,
  AppRoutes.rolePermission,
  AppRoutes.systemConfiguration,
  AppRoutes.currency,
  AppRoutes.paymentType,
  AppRoutes.auditLogs,
];

void main() {
  final storage = FakeStorageService();

  setUpAll(() {
    locator.registerSingleton<IStorageService>(storage);
  });

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  ManageController controllerFor(String role) {
    storage.role = role;
    return ManageController();
  }

  for (final role in ['admin', 'owner']) {
    test('$role can access every Manage route', () {
      final controller = controllerFor(role);
      for (final route in manageRoutes) {
        expect(
          controller.canAccessRoute(route),
          isTrue,
          reason: '$role should access $route',
        );
      }
    });
  }

  test('supervisor can access audit logs only', () {
    final controller = controllerFor('supervisor');
    for (final route in manageRoutes) {
      expect(
        controller.canAccessRoute(route),
        route == AppRoutes.auditLogs,
        reason: 'supervisor access to $route',
      );
    }
  });

  test('cashier can access sale, customer, category, and product routes', () {
    final controller = controllerFor('cashier');
    final allowed = {
      AppRoutes.saleList,
      AppRoutes.sale,
      AppRoutes.salePayment,
      AppRoutes.customer,
      AppRoutes.category,
      AppRoutes.product,
    };
    for (final route in manageRoutes) {
      expect(
        controller.canAccessRoute(route),
        allowed.contains(route),
        reason: 'cashier access to $route',
      );
    }
  });

  test('stock manager can access stock, purchase, and product routes', () {
    final controller = controllerFor('stock manager');
    final allowed = {
      AppRoutes.supplier,
      AppRoutes.category,
      AppRoutes.product,
      AppRoutes.warehouse,
      AppRoutes.warehouseStock,
      AppRoutes.stockAdjustment,
      AppRoutes.stockTransfer,
      AppRoutes.purchase,
      AppRoutes.purchaseReqest,
      AppRoutes.purchasePayment,
    };
    for (final route in manageRoutes) {
      expect(
        controller.canAccessRoute(route),
        allowed.contains(route),
        reason: 'stock manager access to $route',
      );
    }
  });
}
