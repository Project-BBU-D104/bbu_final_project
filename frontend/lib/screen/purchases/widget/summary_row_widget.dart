import 'package:flutter/material.dart';
import 'package:frontend/utils/currency_formatter.dart';

class SummaryRowWidget extends StatelessWidget {
  final String label;
  final double value;
  final Map<String, dynamic>? currency;
  final bool bold;
  final Color? color;
  const SummaryRowWidget({
    super.key,
    required this.label,
    required this.value,
    required this.currency,
    this.bold = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value.isFinite && currency != null
                ? CurrencyFormatter.format(value, currency)
                : '—',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
