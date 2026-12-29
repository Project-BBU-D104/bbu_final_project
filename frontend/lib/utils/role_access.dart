import 'package:frontend/locator.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/services/storage_service.dart';

/// Reads the permissions returned by the backend at login.
///
/// Sessions created before permissions existed have no `permissions` map; they
/// fall back to the old role-name rules until the user logs in again.
class RoleAccess {
  RoleAccess._();

  static const List<({String key, String label})> modules = [
    (key: 'supplier', label: 'Supplier'),
    (key: 'customer', label: 'Customer'),
    (key: 'unit', label: 'Unit'),
    (key: 'category', label: 'Category'),
    (key: 'product', label: 'Product'),
    (key: 'warehouse', label: 'Warehouse'),
    (key: 'stock_adjustment', label: 'Stock Adjustment'),
    (key: 'stock_transfer', label: 'Stock Transfer'),
    (key: 'purchase', label: 'Purchase'),
    (key: 'purchase_request', label: 'Purchase Request'),
    (key: 'purchase_payment', label: 'Purchase Payment'),
    (key: 'sale', label: 'Sale'),
    (key: 'report', label: 'Report'),
    (key: 'role', label: 'Role Management'),
    (key: 'user', label: 'User Management'),
    (key: 'system_configuration', label: 'Configuration Management'),
    (key: 'currency', label: 'Currency'),
    (key: 'payment_type', label: 'Payment Type'),
    (key: 'audit_logs', label: 'Audit Logs'),
  ];

  static const List<({String label, List<String> modules})> permissionGroups = [
    (
      label: 'Master Data',
      modules: ['supplier', 'customer', 'unit', 'category', 'product', 'warehouse'],
    ),
    (label: 'Stock', modules: ['stock_adjustment', 'stock_transfer']),
    (
      label: 'Purchasing',
      modules: ['purchase', 'purchase_request', 'purchase_payment'],
    ),
    (label: 'Sales', modules: ['sale']),
    (label: 'Reports', modules: ['report']),
    (
      label: 'Administration',
      modules: [
        'role',
        'user',
        'system_configuration',
        'currency',
        'payment_type',
        'audit_logs',
      ],
    ),
  ];

  static const Map<String, String> routeModules = {
    AppRoutes.supplier: 'supplier',
    AppRoutes.customer: 'customer',
    AppRoutes.unit: 'unit',
    AppRoutes.category: 'category',
    AppRoutes.product: 'product',
    AppRoutes.warehouse: 'warehouse',
    AppRoutes.warehouseStock: 'warehouse',
    AppRoutes.warehouseDetail: 'warehouse',
    AppRoutes.stockAdjustment: 'stock_adjustment',
    AppRoutes.stockAdjustmentDetail: 'stock_adjustment',
    AppRoutes.stockTransfer: 'stock_transfer',
    AppRoutes.stockTransferDetail: 'stock_transfer',
    AppRoutes.purchase: 'purchase',
    AppRoutes.purchaseDetail: 'purchase',
    AppRoutes.purchaseReqest: 'purchase_request',
    AppRoutes.purchasePayment: 'purchase_payment',
    AppRoutes.saleList: 'sale',
    AppRoutes.saleListDetail: 'sale',
    AppRoutes.sale: 'sale',
    AppRoutes.currentSale: 'sale',
    AppRoutes.salePayment: 'sale',
    AppRoutes.paymentSuccess: 'sale',
    AppRoutes.supplierDetail: 'supplier',
    AppRoutes.productCardDetail: 'product',
    AppRoutes.role: 'role',
    AppRoutes.permission: 'role',
    AppRoutes.rolePermission: 'role',
    AppRoutes.user: 'user',
    AppRoutes.userDetail: 'user',
    AppRoutes.systemConfiguration: 'system_configuration',
    AppRoutes.systemConfigurationDetail: 'system_configuration',
    AppRoutes.currency: 'currency',
    AppRoutes.paymentType: 'payment_type',
    AppRoutes.auditLogs: 'audit_logs',
    AppRoutes.auditLogDetail: 'audit_logs',
    AppRoutes.saleReport: 'report',
    AppRoutes.salePaymentReport: 'report',
    AppRoutes.purchaseReport: 'report',
    AppRoutes.purchasePaymentReport: 'report',
    AppRoutes.stockLedgerReport: 'report',
    AppRoutes.profitAndLossReport: 'report',
  };

  // Routes that are not tied to a permission module.
  static const Set<String> publicRoutes = {
    AppRoutes.landing,
    AppRoutes.login,
    AppRoutes.home,
  };

  // Route-specific minimum: the POS sale screen edits data even though Sale
  // List only needs view access.
  static const Map<String, String> routeMinLevel = {
    AppRoutes.sale: 'edit',
    AppRoutes.currentSale: 'edit',
    AppRoutes.salePayment: 'edit',
    AppRoutes.paymentSuccess: 'edit',
  };

  static const Map<String, int> _rank = {
    'none': 0,
    'view': 1,
    'edit': 2,
    'full': 3,
  };

  static const Map<String, Set<String>> _legacyRouteRoles = {
    AppRoutes.supplier: {'stock manager'},
    AppRoutes.customer: {'cashier'},
    AppRoutes.unit: {},
    AppRoutes.category: {'cashier', 'stock manager'},
    AppRoutes.product: {'cashier', 'stock manager'},
    AppRoutes.warehouse: {'stock manager'},
    AppRoutes.warehouseStock: {'stock manager'},
    AppRoutes.warehouseDetail: {'stock manager'},
    AppRoutes.stockAdjustment: {'stock manager'},
    AppRoutes.stockAdjustmentDetail: {'stock manager'},
    AppRoutes.stockTransfer: {'stock manager'},
    AppRoutes.stockTransferDetail: {'stock manager'},
    AppRoutes.purchase: {'stock manager'},
    AppRoutes.purchaseDetail: {'stock manager'},
    AppRoutes.purchaseReqest: {'stock manager'},
    AppRoutes.purchasePayment: {'stock manager'},
    AppRoutes.supplierDetail: {'stock manager'},
    AppRoutes.productCardDetail: {'cashier', 'stock manager'},
    AppRoutes.saleList: {'cashier'},
    AppRoutes.saleListDetail: {'cashier'},
    AppRoutes.sale: {'cashier'},
    AppRoutes.currentSale: {'cashier'},
    AppRoutes.salePayment: {'cashier'},
    AppRoutes.paymentSuccess: {'cashier'},
    AppRoutes.role: {},
    AppRoutes.permission: {},
    AppRoutes.rolePermission: {},
    AppRoutes.user: {},
    AppRoutes.userDetail: {},
    AppRoutes.systemConfiguration: {},
    AppRoutes.systemConfigurationDetail: {},
    AppRoutes.currency: {},
    AppRoutes.paymentType: {},
    AppRoutes.auditLogs: {'supervisor'},
    AppRoutes.auditLogDetail: {'supervisor'},
    AppRoutes.saleReport: {'supervisor'},
    AppRoutes.salePaymentReport: {'supervisor'},
    AppRoutes.purchaseReport: {'supervisor'},
    AppRoutes.purchasePaymentReport: {'supervisor'},
    AppRoutes.stockLedgerReport: {'supervisor'},
    AppRoutes.profitAndLossReport: {'supervisor'},
  };

  static const Map<String, Set<String>> _legacyViewRoles = {
    'supplier': {'stock manager'},
    'customer': {'cashier'},
    'unit': {},
    'category': {'cashier', 'stock manager'},
    'product': {'cashier', 'stock manager'},
    'warehouse': {'stock manager'},
    'stock_adjustment': {'stock manager'},
    'stock_transfer': {'stock manager'},
    'purchase': {'stock manager'},
    'purchase_request': {'stock manager'},
    'purchase_payment': {'stock manager'},
    'sale': {'cashier'},
    'report': {'supervisor'},
    'role': {},
    'user': {},
    'system_configuration': {},
    'currency': {},
    'payment_type': {},
    'audit_logs': {'supervisor'},
  };

  static const Map<String, Set<String>> _legacyEditModules = {
    'stock manager': {
      'supplier',
      'category',
      'product',
      'warehouse',
      'stock_adjustment',
      'stock_transfer',
      'purchase',
      'purchase_request',
      'purchase_payment',
    },
    'cashier': {'customer', 'sale'},
  };

  static IStorageService? get _storage =>
      locator.isRegistered<IStorageService>()
      ? locator<IStorageService>()
      : null;

  static Map<String, dynamic>? _currentUser() {
    try {
      final user = _storage?.lastUserLoginRead['user'];
      return user is Map ? Map<String, dynamic>.from(user) : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? get currentUser => _currentUser();

  static bool get hasStoredPermissions {
    final permissions = _currentUser()?['permissions'];
    return permissions is Map;
  }

  static String _normalize(Object? value) {
    final level = value?.toString().trim().toLowerCase() ?? 'none';
    return _rank.containsKey(level) ? level : 'none';
  }

  static String _legacyRole() {
    try {
      return (_storage?.currentUserRole ?? '').trim().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  static String _legacyLevel(String module) {
    final role = _legacyRole();
    if (role == 'admin' || role == 'owner') return 'full';
    if ((_legacyEditModules[role] ?? const {}).contains(module)) return 'full';
    if ((_legacyViewRoles[module] ?? const {}).contains(role)) return 'view';
    return 'none';
  }

  static String levelFor(String module) {
    if (hasStoredPermissions) {
      final permissions = _currentUser()!['permissions'] as Map;
      return _normalize(permissions[module]);
    }
    return _legacyLevel(module);
  }

  static bool canView(String module) =>
      _rank[levelFor(module)]! >= _rank['view']!;

  // Legacy sessions had no per-action gates on most screens, so keep them
  // visible until the user logs in and receives a permissions map.
  static bool canEdit(String module) =>
      !hasStoredPermissions || _rank[levelFor(module)]! >= _rank['edit']!;

  static bool canFull(String module) {
    if (hasStoredPermissions) {
      return _rank[levelFor(module)]! >= _rank['full']!;
    }
    final role = _legacyRole();
    if (role == 'admin' || role == 'owner') return true;
    if (module == 'purchase_request') return false;
    const knownRoles = {'stock manager', 'cashier', 'supervisor'};
    if (!knownRoles.contains(role)) return true;
    return (_legacyEditModules[role] ?? const {}).contains(module);
  }

  static bool legacyCanEdit(String module) {
    final role = _legacyRole();
    if (role == 'admin' || role == 'owner') return true;
    return (_legacyEditModules[role] ?? const {}).contains(module);
  }

  static bool canAccessRoute(String route) {
    if (publicRoutes.contains(route)) return true;
    final module = routeModules[route];
    if (!hasStoredPermissions) {
      final role = _legacyRole();
      if (role == 'admin' || role == 'owner') return true;
      return _legacyRouteRoles[route]?.contains(role) ?? false;
    }
    if (module == null) return false;
    final required = routeMinLevel[route] ?? 'view';
    return _rank[levelFor(module)]! >= _rank[required]!;
  }
}
