import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/services/storage_service.dart';

class RoleAccess {
  RoleAccess._();

  static const Map<String, Set<String>> routeRoles = {
    AppRoutes.supplier: {'stock manager'},
    AppRoutes.customer: {'cashier'},
    AppRoutes.unit: {},
    AppRoutes.category: {'cashier', 'stock manager'},
    AppRoutes.product: {'cashier', 'stock manager'},
    AppRoutes.warehouse: {'stock manager'},
    AppRoutes.warehouseStock: {'stock manager'},
    AppRoutes.stockAdjustment: {'stock manager'},
    AppRoutes.stockTransfer: {'stock manager'},
    AppRoutes.purchase: {'stock manager'},
    AppRoutes.purchaseReqest: {'stock manager'},
    AppRoutes.purchasePayment: {'stock manager'},
    AppRoutes.saleList: {'cashier'},
    AppRoutes.sale: {'cashier'},
    AppRoutes.salePayment: {'cashier'},
    AppRoutes.role: {},
    AppRoutes.user: {},
    AppRoutes.systemConfiguration: {},
    AppRoutes.currency: {},
    AppRoutes.paymentType: {},
  };

  static bool canAccessRoute(String route) {
    final role = locator<IStorageService>()
        .currentUserRole
        .trim()
        .toLowerCase();
    if (role == 'admin' || role == 'owner') return true;

    return routeRoles[route]?.contains(role) ?? false;
  }
}
