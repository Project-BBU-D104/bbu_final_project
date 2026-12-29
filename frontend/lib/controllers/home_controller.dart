import 'package:flutter/material.dart';
import 'package:frontend/controllers/dashboard_controller.dart';
import 'package:frontend/global.dart';
import 'package:frontend/routes/app_routes.dart';
import 'package:frontend/screen/dashboard/dashboard_screen.dart';
import 'package:frontend/screen/home/home_content.dart';
import 'package:frontend/screen/manage/manage_screen.dart';
import 'package:frontend/screen/profile/profile_screen.dart';
import 'package:frontend/screen/report/report_screen.dart';
import 'package:frontend/services/main_service/home_service.dart';
import 'package:frontend/services/main_service/purchase/purchase_service.dart';
import 'package:frontend/services/main_service/sale_service.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';

class HomeController extends GetxController {
  HomeController({HomeService? homeService, SaleService? saleService})
    : service = homeService ?? HomeService(),
      saleService = saleService ?? SaleService();

  RxInt selectedIndex = 0.obs;
  final PageController pageController = PageController();

  final Rxn<Map<String, dynamic>> welcomePage = Rxn<Map<String, dynamic>>();

  final HomeService service;
  final SaleService saleService;
  final purchaseService = PurchaseService();
  final openingPurchaseId = RxnInt();
  final openingSaleId = RxnInt();
  final purchasesLoading = true.obs;
  final salesLoading = true.obs;
  final purchasesError = false.obs;
  final salesError = false.obs;

  @override
  void onInit() {
    super.onInit();
    refreshHome();
  }

  Future<void> refreshHome() async {
    onWelcome();
    await Future.wait([getRecentPurchase(), getRecentSale()]);
  }

  bool get canViewReport => RoleAccess.hasStoredPermissions
      ? RoleAccess.canView('report')
      : (storage.hasRole('Admin') || storage.hasRole('Supervisor'));

  bool get canViewRecentPurchase => RoleAccess.canAccessRoute(AppRoutes.purchase);

  bool get canViewRecentSale => RoleAccess.canAccessRoute(AppRoutes.saleList);

  @override
  void onReady() {
    super.onReady();
    final tab = Get.arguments;
    if (tab is int && tab >= 0 && tab < (canViewReport ? 5 : 3)) {
      onTabChanged(tab);
    }
  }

  final RxList<Map<String, dynamic>> recentPurchaseList =
      <Map<String, dynamic>>[].obs;
  final RxList<Map<String, dynamic>> recentSaleList =
      <Map<String, dynamic>>[].obs;

  Future<void> getRecentPurchase() async {
    purchasesLoading.value = true;
    purchasesError.value = false;
    try {
      final resp = await service.getRecentPrucases();
      recentPurchaseList.value = List<Map<String, dynamic>>.from(resp as List);
    } catch (_) {
      purchasesError.value = true;
    } finally {
      purchasesLoading.value = false;
    }
  }

  Future<void> getRecentSale() async {
    salesLoading.value = true;
    salesError.value = false;
    try {
      final resp = await service.getRecentSales();
      recentSaleList.value = List<Map<String, dynamic>>.from(resp as List);
    } catch (_) {
      salesError.value = true;
    } finally {
      salesLoading.value = false;
    }
  }

  Future<void> openRecentPurchase(Map<String, dynamic> order) => _openOrder(
    order['purchase_id'],
    openingPurchaseId,
    purchaseService.getPurchaseById,
    AppRoutes.purchaseDetail,
    'Unable to open purchase. Please try again.',
  );

  Future<void> openRecentSale(Map<String, dynamic> order) => _openOrder(
    order['sale_id'],
    openingSaleId,
    saleService.getSaleById,
    AppRoutes.saleListDetail,
    'Unable to open sale. Please try again.',
  );

  Future<void> _openOrder(
    dynamic rawId,
    RxnInt openingId,
    Future<dynamic> Function(int) fetch,
    String route,
    String errorMessage,
  ) async {
    if (openingId.value != null) return;
    final id = int.tryParse(rawId?.toString() ?? '');
    if (id == null || id <= 0) {
      ToastWidget.show(
        message: errorMessage.tr,
        type: ToastType.error,
      );
      return;
    }
    final origin = Get.currentRoute;
    openingId.value = id;
    try {
      final response = await fetch(id);
      if (response is! Map || response['id']?.toString() != id.toString()) {
        throw const FormatException('Invalid order details');
      }
      if (!isClosed && Get.currentRoute == origin) {
        Get.toNamed(
          route,
          arguments: Map<String, dynamic>.from(response),
        );
      }
    } catch (_) {
      if (!isClosed && Get.currentRoute == origin) {
        ToastWidget.show(
          message: errorMessage.tr,
          type: ToastType.error,
        );
      }
    } finally {
      if (!isClosed) openingId.value = null;
    }
  }

  void onWelcome() {
    final welcome = storage.lastUserLoginRead;

    if (welcome.isEmpty) return;

    welcomePage.value = welcome["user"] as Map<String, dynamic>?;
  }

  void onTabChanged(int index) {
    if (index != selectedIndex.value) {
      selectedIndex.value = index;
      pageController.jumpToPage(index);

      // Refresh the dashboard whenever the user opens its tab.
      if (canViewReport && index == 1) {
        Get.find<DashboardController>().getDashboardData();
      }
    }
  }

  void onPageChanged(int index) {
    selectedIndex.value = index;
  }

  @override
  void onClose() {
    pageController.dispose();
    super.onClose();
  }

  List<Widget> get tabPages => [
    HomeContent(),
    if (canViewReport) DashboardScreen(),
    ManageScreen(),
    if (canViewReport) ReportScreen(),
    ProfileScreen(),
  ];

  // quick action
  void gotoCategory() {
    Get.toNamed(AppRoutes.category);
  }

  void gotoProduct() {
    Get.toNamed(AppRoutes.product);
  }

  void gotoSupplier() {
    Get.toNamed(AppRoutes.supplier);
  }

  void gotoSale() {
    Get.toNamed(AppRoutes.sale);
  }
}
