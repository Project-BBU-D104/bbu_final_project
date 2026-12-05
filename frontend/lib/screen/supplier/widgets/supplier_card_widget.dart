import 'package:flutter/material.dart';
import 'package:frontend/controllers/supplier_controller.dart';
import 'package:frontend/global.dart';
import 'supplier_contact_link.dart';
import 'package:frontend/models/supplier_model.dart';
import 'package:frontend/ui/app_list_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/date_formatter.dart';
import 'package:frontend/utils/location_utils.dart';
import 'package:frontend/widget/status_widget.dart';
import 'package:get/get.dart';

class SupplierCardWidget extends StatelessWidget {
  const SupplierCardWidget({super.key, required this.item});
  final SupplierModel item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = item.status == true ? 'Active' : 'Inactive';
    return AppListCard(
      onTap: () => Get.find<SupplierController>().gotoSupplierDetail(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Tooltip(
                  message: item.name,
                  child: Text(
                    item.name.isEmpty ? '-' : item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: StatusWidget(text: status.tr, status: status),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SupplierContactLink(value: item.phone, onTap: callPhone),
          SupplierContactLink(value: item.email, onTap: openEmail),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Open location'.tr,
                onPressed: usableMapValue(item.map) == null
                    ? null
                    : () => openGoogleMap(item.map!),
                icon: const Icon(Icons.location_on_outlined),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  item.createdAt == null
                      ? '-'
                      : DateFormatter.formatDate(item.createdAt),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
