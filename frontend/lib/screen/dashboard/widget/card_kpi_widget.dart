import 'package:flutter/material.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

class CardKpiWidget extends StatelessWidget {
  const CardKpiWidget({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.status,
    this.featured = false,
  });
  final IconData icon;
  final String title;
  final String value;
  final String? status;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: theme.cardColor,
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        side: BorderSide(
          color: colors.onSurface.withValues(alpha: AppTokens.borderAlpha),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(featured ? AppSpacing.xl : AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      colors.primary.withValues(
                        alpha: AppTokens.iconBadgeAlpha,
                      ),
                      theme.cardColor,
                    ),
                    borderRadius: BorderRadius.circular(
                      AppTokens.radiusControl,
                    ),
                  ),
                  child: Icon(icon, color: colors.primary),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title.tr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: featured ? AppSpacing.lg : AppSpacing.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style:
                    (featured
                            ? theme.textTheme.headlineMedium
                            : theme.textTheme.headlineSmall)
                        ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (status != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                status!.tr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
