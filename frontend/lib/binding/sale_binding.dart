import 'package:frontend/controllers/customer_controller.dart';
import 'package:frontend/controllers/image_upload_controller.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:get/get.dart';

class SaleBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<SaleController>(() => SaleController());
    Get.lazyPut<CustomerController>(() => CustomerController());
    Get.lazyPut(() => ImageUploadController());
  }
}
