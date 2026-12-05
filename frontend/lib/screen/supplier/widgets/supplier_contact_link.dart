import 'package:flutter/material.dart';

class SupplierContactLink extends StatelessWidget {
  const SupplierContactLink({
    super.key,
    required this.value,
    required this.onTap,
  });

  final String? value;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return const Text('-');
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => onTap(text),
        child: Text(
          text,
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}
