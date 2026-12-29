import 'package:flutter/material.dart';
import 'package:frontend/controllers/currency_controller.dart';
import 'package:frontend/screen/currency/widget/currency_card_widget.dart';
import 'package:frontend/screen/currency/widget/currency_table_widget.dart';
import 'package:frontend/utils/role_access.dart';
import 'package:frontend/widget/app_cached_image.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:frontend/widget/search_widget.dart';
import 'package:get/get.dart';

class CurrencyScreen extends StatelessWidget {
  CurrencyScreen({super.key});

  final ctr = Get.put(CurrencyController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar(title: "Currency"),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            children: [
              SearchWidget(title: "Search Currency"),
              SizedBox(height: 12),
              Obx(() {
                if (ctr.isLoading.value) {
                  return SizedBox(
                    height: MediaQuery.of(context).size.height * 0.6,
                    child: const Center(child: CircularProgressIndicator()),
                  );
                }

                if (ctr.currencyList.isEmpty) {
                  return SizedBox(
                    height: MediaQuery.of(context).size.height * 0.7,
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AppCachedImage(
                            assetPath: 'assets/images/empty.png',
                            width: 120,
                            fit: BoxFit.contain,
                          ),
                          Text("No Currency Found".tr),
                        ],
                      ),
                    ),
                  );
                }

                if (ctr.searchCurrencyList.isEmpty) {
                  return SizedBox(
                    height: MediaQuery.of(context).size.height * 0.6,
                    child: Center(child: Text("Search Result Not Found".tr)),
                  );
                }

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final currencies = ctr.searchCurrencyList.toList();
                    final isMobile = constraints.maxWidth < 600;

                    if (isMobile) {
                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: currencies.length,
                        itemBuilder: (context, index) =>
                            CurrencyCardWidget(currency: currencies[index]),
                      );
                    }

                    return CurrencyTableWidget(currencies: currencies);
                  },
                );
              }),
            ],
          ),
        ),
      ),
      floatingActionButton: RoleAccess.canEdit('currency')
          ? FloatingActionButton(
              onPressed: () {
                ctr.addCurrency(context);
              },
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
