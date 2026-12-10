Map<String, dynamic>? purchaseCurrency(Map<String, dynamic> purchase) {
  final currency = purchase['currency'];
  if (currency is Map) {
    return Map<String, dynamic>.from(currency);
  }
  if (purchase['currency_code'] == null &&
      purchase['currency_symbol'] == null) {
    return null;
  }
  return {
    'code': purchase['currency_code'],
    'symbol': purchase['currency_symbol'],
  };
}
