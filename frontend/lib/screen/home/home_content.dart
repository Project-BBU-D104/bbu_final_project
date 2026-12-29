import 'package:flutter/material.dart';
import 'package:frontend/controllers/home_controller.dart';
import 'package:frontend/screen/home/widget/home_tab_layout.dart';
import 'package:frontend/screen/home/widget/quick_action_widget.dart';
import 'package:frontend/screen/home/widget/recent_purchase_order_widget.dart';
import 'package:frontend/screen/home/widget/recent_sale_widget.dart';
import 'package:frontend/screen/home/widget/welcome_widget.dart';
import 'package:get/get.dart';

class HomeContent extends StatelessWidget {
  const HomeContent({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<HomeController>();
    final showRecentSale = controller.canViewRecentSale;
    final showRecentPurchase = controller.canViewRecentPurchase;
    return RefreshIndicator(
      onRefresh: controller.refreshHome,
      child: HomeTabLayout(
        title: 'Home',
        subtitle: 'Your daily inventory workspace.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WelcomeWidget(),
            const SizedBox(height: 32),
            QuickActionWidget(),
            const SizedBox(height: 32),
            LayoutBuilder(
              builder: (context, constraints) {
                final cards = [
                  if (showRecentSale) RecentStockOutWidget(),
                  if (showRecentPurchase) RecentStockInWidget(),
                ];
                if (cards.isEmpty) return const SizedBox.shrink();
                if (constraints.maxWidth < 900) {
                  return Column(
                    children: [
                      for (var i = 0; i < cards.length; i++) ...[
                        if (i > 0) const SizedBox(height: 24),
                        cards[i],
                      ],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 24),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
