import 'package:flutter/material.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';

String reportCurrency(Object? source) {
  if (source is! Map) return '';
  final code = source['currency_code'] ?? source['code'];
  if (code != null && code.toString().trim().isNotEmpty) {
    return code.toString().trim().toUpperCase();
  }
  return (source['currency_symbol'] ?? source['symbol'] ?? '')
      .toString()
      .trim();
}

mixin ReportCurrencyFilter<T extends StatefulWidget> on State<T> {
  String selectedCurrency = '';
  Map<String, String> _configuredCurrencies = {};

  Map<String, String> reportMoneyCurrency(Object? source) {
    final code = reportCurrency(source);
    final symbol = source is Map
        ? (source['currency_symbol'] ?? source['symbol'] ?? '')
              .toString()
              .trim()
        : '';
    final configured = _configuredCurrencies[code] ?? '';
    return {
      'code': code,
      'symbol': symbol.isNotEmpty
          ? symbol
          : configured.isNotEmpty
          ? configured
          : code,
    };
  }

  @override
  void initState() {
    super.initState();
    _loadCurrencies();
  }

  Future<void> _loadCurrencies() async {
    try {
      final response = await CurrencyService().getCurrencies();
      if (!mounted || response is! List) return;
      setState(
        () => _configuredCurrencies = {
          for (final c in response.whereType<Map>())
            reportCurrency(c): (c['symbol'] ?? '').toString().trim(),
        },
      );
    } catch (error) {
      if (mounted) {
        ToastWidget.show(message: error.toString(), type: ToastType.error);
      }
    }
  }

  Widget currencyDropdown(Iterable<String> transactionCurrencies) {
    final options = {
      ..._configuredCurrencies.keys,
      ...transactionCurrencies,
      selectedCurrency,
    }.where((code) => code.isNotEmpty).toList()..sort();
    return DropdownButtonFormField<String>(
      initialValue: selectedCurrency,
      decoration: InputDecoration(labelText: 'Currency'.tr),
      items: [
        DropdownMenuItem(value: '', child: Text('All currencies'.tr)),
        for (final code in options)
          DropdownMenuItem(value: code, child: Text(code)),
      ],
      onChanged: (value) => setState(() => selectedCurrency = value ?? ''),
    );
  }
}
