import 'package:frontend/widget/app_cached_image.dart';
import 'package:flutter/material.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';

class CardItemWidget extends StatelessWidget {
  const CardItemWidget({
    super.key,
    required this.product,
    required this.quantity,
    this.currency,
    this.naturalGrid = false,
    required this.onTap,
  });
  final Map<String, dynamic> product;
  final int quantity;
  final Map<String, dynamic>? currency;
  final bool naturalGrid;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final photo = product['photo']?.toString() ?? '';
    final price = CurrencyFormatter.format(
      double.tryParse(product['sale_price']?.toString() ?? '') ?? 0,
      currency,
    );
    final stock = SaleController.stockQuantity(product);
    final soldOut = stock == 0;
    final canAdd = quantity < stock;
    final name = product['name']?.toString() ?? '';
    final VoidCallback? handleTap = soldOut
        ? () => ToastWidget.show(
            title: name,
            message: 'Sold out'.tr,
            type: ToastType.warning,
          )
        : canAdd
        ? onTap
        : null;
    return Semantics(
      button: true,
      excludeSemantics: true,
      enabled: handleTap != null,
      onTap: handleTap,
      value: [price, if (soldOut) 'Sold out'.tr].join(', '),
      label: canAdd
          ? 'Add @name, quantity @quantity'.trParams({
              'name': name,
              'quantity': '$quantity',
            })
          : name,
      child: AppListCard(
        margin: EdgeInsets.zero,
        onTap: handleTap,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final grid = bounds.hasBoundedHeight;
            final image = AppCachedImage(
              url: photo,
              fit: BoxFit.contain,
              fallbackIcon: Icons.inventory_2_outlined,
            );
            final name = Text(
              product['name']?.toString() ?? '',
              maxLines: grid ? 2 : null,
              overflow: grid ? TextOverflow.ellipsis : null,
            );
            final quantityChip = AppStatusBadge(
              label: '$quantity',
              compact: true,
              maxLines: 1,
              tone: AppStatusTone.success,
            );
            if (grid || naturalGrid) {
              final imageWithQuantity = Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  if (quantity > 0)
                    Positioned(top: 0, right: 0, child: quantityChip),
                ],
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (grid)
                    Expanded(child: imageWithQuantity)
                  else
                    SizedBox(
                      height: AppTokens.saleGridImageHeight,
                      width: double.infinity,
                      child: imageWithQuantity,
                    ),
                  name,
                  Text(price),
                  if (soldOut) Text('Sold out'.tr),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.square(
                  dimension: AppTokens.saleProductThumbnailSize,
                  child: image,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: name),
                          if (quantity > 0) ...[
                            const SizedBox(width: AppSpacing.sm),
                            quantityChip,
                          ],
                        ],
                      ),
                      Text(price),
                      if (soldOut) Text('Sold out'.tr),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
