import 'package:intl/intl.dart';
import 'package:get/get.dart';

class CurrencyFormatter {
  static String format(double amount, Map<String, dynamic>? currency) {
    if (currency == null) {
      return amount.toStringAsFixed(2);
    }

    final String symbol = currency['symbol'] ?? '';
    // `code` is the ISO code ("KHR"); `name` is the display name. Some payloads
    // (CurrencySimple) only send `name`.
    final String code = (currency['code'] ?? currency['name'] ?? '').toString();

    final int decimalDigits = code.toUpperCase() == 'KHR' ? 0 : 2;

    return NumberFormat.currency(
      symbol: symbol,
      decimalDigits: decimalDigits,
    ).format(amount);
  }
}

String? purchaseCurrencyCode(Map<String, dynamic> purchase) {
  final currency = purchase['currency'];
  if (purchase['currency_id'] == null || currency is! Map) return null;
  final code = currency['code']?.toString().trim();
  return code == null || code.isEmpty ? null : code;
}

String formatPurchaseAmount(Object? value, Map<String, dynamic> purchase) {
  final amount = double.tryParse(value.toString());
  if (amount == null || !amount.isFinite) return '—';
  final units = purchaseCurrencyCode(purchase) ?? 'Currency unrecorded'.tr;
  return '${NumberFormat.decimalPatternDigits(decimalDigits: 2).format(amount)} $units';
}
