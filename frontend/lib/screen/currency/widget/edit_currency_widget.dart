import 'package:flutter/material.dart';
import 'package:frontend/screen/currency/widget/add_currency_widget.dart';

class EditCurrencyWidget extends StatelessWidget {
  const EditCurrencyWidget({super.key, required this.currencyId});

  final int currencyId;

  @override
  Widget build(BuildContext context) => CurrencyForm(currencyId: currencyId);
}
