import 'package:frontend/services/api_service.dart';
import 'package:frontend/global.dart' show storage;
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/services/main_service/system_configuration_service.dart';

typedef PurchaseFormSettings = ({
  int currencyId,
  List<Map<String, dynamic>> currencies,
  bool taxEnabled,
  bool allowDiscount,
});

class PurchaseService {
  final ApiService _api = ApiService();

  static const String endpoint = "purchase";

  Future<PurchaseFormSettings> loadFormSettings(int? savedId) async {
    final user = storage.lastUserLoginRead['user'];
    final id = int.tryParse(user?['system_configuration_id'].toString() ?? '');
    if (id == null) throw const FormatException('Missing system configuration');
    final config = await SystemConfigurationService()
        .getSystemConfigurationById(id);
    final rows = await CurrencyService().getCurrencies();
    bool enabled(dynamic value) => value == true || value == 1;
    return (
      currencyId:
          savedId ?? int.parse(config['default_currency']['id'].toString()),
      currencies: List<Map<String, dynamic>>.from(rows as List),
      taxEnabled: enabled(config['tax_enabled']),
      allowDiscount: enabled(config['allow_discount']),
    );
  }

  /// GET ALL Purchase
  Future<dynamic> getPurchases() async {
    return await _api.get(endpoint);
  }

  /// GET getPurchaseById
  Future<dynamic> getPurchaseById(int id) async {
    return await _api.getById(endpoint, id.toString());
  }

  /// Create Purchase
  Future<dynamic> createPurchase(Map<String, dynamic> data) async {
    return await _api.post(endpoint, data);
  }

  /// GET Recent Purchases
  Future<dynamic> getRecentPurchases() async {
    return await _api.get("$endpoint/recent");
  }

  /// UPDATE Purchase
  Future<dynamic> updatePurchase(int id, Map<String, dynamic> data) async {
    return await _api.put(endpoint, id.toString(), data);
  }

  /// DELETE Purchase
  Future<dynamic> deletePurchase(int id) async {
    return await _api.delete(endpoint, id.toString());
  }
}
