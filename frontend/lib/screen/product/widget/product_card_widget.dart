import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:frontend/controllers/product_controller.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/widget/app_cached_image.dart';
import 'package:get/get.dart';

class ProductCardWidget extends StatelessWidget {
  final Map<String, dynamic> product;

  const ProductCardWidget({super.key, required this.product});

  void _open() => Get.find<ProductController>().gotoProductDetail(product);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = (product['name'] ?? '').toString().trim();
    final stock = num.tryParse((product['stock_qty'] ?? '').toString());
    final stockQty = stock != null && stock.isFinite
        ? stock.toInt().toString()
        : '0';
    return Semantics(
      button: true,
      label: name,
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
            _open();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: AppListCard(
          onTap: _open,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: AppTokens.productCardThumbnailSize,
                height: AppTokens.productCardThumbnailSize,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppTokens.radiusControl),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTokens.radiusControl),
                  child: AppCachedImage(
                    url: product['photo']?.toString(),
                    width: AppTokens.productCardThumbnailSize,
                    height: AppTokens.productCardThumbnailSize,
                    fallbackIcon: Icons.inventory_2_outlined,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tooltip(
                      message: name,
                      child: Text(
                        name.isEmpty ? '-' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Stock: @qty'.trParams({'qty': stockQty}),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
