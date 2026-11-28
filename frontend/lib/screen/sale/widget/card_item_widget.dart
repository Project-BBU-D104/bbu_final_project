import 'package:frontend/widget/app_cached_image.dart';
import 'package:flutter/material.dart';
import 'package:frontend/controllers/sale/sale_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_status_badge.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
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
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final photo = product['photo']?.toString() ?? '';
    final price = CurrencyFormatter.format(
      double.tryParse(product['sale_price']?.toString() ?? '') ?? 0,
      currency,
    );
    final rows = SaleController.warehouses(product);
    final soldOut = rows.isNotEmpty && rows.every((row) => row['qty'] <= 0);
    final stock = rows.isEmpty
        ? 'Warehouse availability unavailable'.tr
        : soldOut
        ? 'Sold out'.tr
        : rows.length == 1
        ? '${rows.first['warehouse_name']} · ${rows.first['qty']}'
        : 'Available: @qty'.trParams({
            'qty': rows
                .fold<int>(0, (total, row) => total + (row['qty'] as int))
                .toString(),
          });
    final tap = rows.isEmpty || soldOut ? null : onTap;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: tap,
      value: [price, stock].join(', '),
      label: 'Add @name, quantity @quantity'.trParams({
        'name': product['name']?.toString() ?? '',
        'quantity': '$quantity',
      }),
      child: AppListCard(
        margin: EdgeInsets.zero,
        onTap: tap,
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
                  Text(
                    stock,
                    maxLines: grid ? 1 : null,
                    overflow: grid ? TextOverflow.ellipsis : null,
                  ),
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
                      Text(
                        stock,
                        maxLines: grid ? 1 : null,
                        overflow: grid ? TextOverflow.ellipsis : null,
                      ),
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
