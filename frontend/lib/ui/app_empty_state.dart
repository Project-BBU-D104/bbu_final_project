import 'package:flutter/material.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:get/get.dart';

/// The shared "nothing here yet" block.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.message,
    this.icon = Icons.business_outlined,
    this.showCard = true,
    this.opacity = 1,
  });

  final String message;
  final IconData icon;
  final bool showCard;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: colors.onSurfaceVariant),
        const SizedBox(height: AppSpacing.lg),
        Text(
          message.tr,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
      ],
    );
    final presentation = showCard
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(AppTokens.radiusCard),
              border: Border.all(
                color: colors.onSurface.withValues(alpha: AppTokens.borderAlpha),
              ),
            ),
            child: content,
          )
        : content;

    return Opacity(
      opacity: opacity,
      child: showCard
          ? presentation
          : Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: presentation,
            ),
    );
  }
}
