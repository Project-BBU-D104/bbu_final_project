// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

final Color titleColor = Colors.white;

final MaterialColor successColor =
    createMaterialColor(HexColor.fromHex("#28a745"));

final MaterialColor darkColor =
    createMaterialColor(HexColor.fromHex("#000000"));
final MaterialColor secondaryColor =
    createMaterialColor(HexColor.fromHex("#0099ff"));

final String logoPath = "assets/icon/logo.jpg";

///get material hexcolor
MaterialColor createMaterialColor(Color color) {
  List<double> strengths = <double>[.05];
  final swatch = <int, Color>{};
  final int r = color.red, g = color.green, b = color.blue;
  for (int i = 1; i < 10; i++) {
    strengths.add(0.1 * i);
  }

  for (var strength in strengths) {
    final double ds = 0.5 - strength;
    swatch[(strength * 1000).round()] = Color.fromRGBO(
      r + ((ds < 0 ? r : (255 - r)) * ds).round(),
      g + ((ds < 0 ? g : (255 - g)) * ds).round(),
      b + ((ds < 0 ? b : (255 - b)) * ds).round(),
      1,
    );
  }

  return MaterialColor(color.value, swatch);
}

/// get hex color
extension HexColor on Color {
  static Color fromHex(String? hexString) {
    if ((hexString ?? "") != "") {
      try {
        final buffer = StringBuffer();
        if (hexString?.length == 6 || hexString?.length == 7) {
          buffer.write('ff');
        }
        buffer.write(hexString?.replaceFirst('#', ''));
        return Color(int.parse(buffer.toString(), radix: 16));
      } on Exception catch (_) {
        return Colors.transparent;
      }
    } else {
      return Colors.transparent;
    }
  }
}