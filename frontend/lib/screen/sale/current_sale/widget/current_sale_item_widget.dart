import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_form.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/widget/app_cached_image.dart';

class CurrentSaleItemWidget extends StatelessWidget {
  final String productName;
  final String imageUrl;
  final int quantity;
  final double unitPrice;
  final double subtotal;
  final Map<String, dynamic>? currency;
  final VoidCallback? onIncrease;
  final VoidCallback onDecrease;
  final VoidCallback? onRemove;
  final ValueChanged<int>? onQuantityChanged;
  final int maxQuantity;

  const CurrentSaleItemWidget({
    required this.productName,
    required this.imageUrl,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
    this.currency,
    required this.onIncrease,
    required this.onDecrease,
    this.onRemove,
    this.onQuantityChanged,
    this.maxQuantity = 0,
    super.key,
    this.enabled = true,
  });

  final bool enabled;

  Future<void> _editQuantity(BuildContext context) async {
    final controller = TextEditingController(text: '$quantity');
    final formKey = GlobalKey<FormState>();
    ModalRoute<dynamic>? route;
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        route = ModalRoute.of(dialogContext);
        void submit() {
          if (formKey.currentState!.validate()) {
            Navigator.of(dialogContext).pop(int.parse(controller.text.trim()));
          }
        }

        return AlertDialog(
          title: Text('Quantity'.tr),
          content: Form(
            key: formKey,
            child: AppFormField(
              label: 'Quantity',
              controller: controller,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => submit(),
              wrapErrors: true,
              validator: (value) {
                final entered = int.tryParse(value ?? '');
                if (entered == null || entered <= 0) {
                  return 'Enter a whole quantity greater than zero'.tr;
                }
                if (entered > maxQuantity) {
                  return 'Quantity exceeds available stock.'.tr;
                }
                return null;
              },
            ),
          ),
          actions: [
            AppFormActions(
              onCancel: () => Navigator.of(dialogContext).pop(),
              onSave: submit,
            ),
          ],
        );
      },
    );
    await route?.completed;
    controller.dispose();
    if (context.mounted && enabled && result != null) {
      onQuantityChanged?.call(result);
    }
  }

  @override
  Widget build(BuildContext context) => AppListCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          child: AppCachedImage(
            url: imageUrl,
            width: AppTokens.saleProductThumbnailSize,
            height: AppTokens.saleProductThumbnailSize,
            fit: BoxFit.cover,
            fallbackIcon: Icons.inventory_2_outlined,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(productName)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      CurrencyFormatter.format(subtotal, currency),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  IconButton(
                    tooltip: 'Decrease quantity'.tr,
                    onPressed: enabled ? onDecrease : null,
                    icon: const Icon(Icons.remove),
                  ),
                  TextButton(
                    onPressed: enabled && onQuantityChanged != null
                        ? () => _editQuantity(context)
                        : null,
                    child: Text('$quantity'),
                  ),
                  IconButton(
                    tooltip: 'Increase quantity'.tr,
                    onPressed: enabled ? onIncrease : null,
                    icon: const Icon(Icons.add),
                  ),
                  IconButton(
                    tooltip: 'Remove product'.tr,
                    onPressed: enabled ? onRemove : null,
                    color: Theme.of(context).colorScheme.error,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
