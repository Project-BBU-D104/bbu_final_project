import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('checkout writes and cleanup affect only the active scope', () async {
    const first = 'https://pos.test|1';
    const second = 'https://pos.test|2';
    const original = {
      'request': {'checkout_id': 'original'},
    };
    SharedPreferences.setMockInitialValues({
      'pendingCheckouts': jsonEncode({first: original}),
    });
    await StorageService.loadPendingCheckouts();
    final tab = StorageService();
    final otherTab = StorageService();

    expect(await tab.readPendingCheckout(first), original);
    await otherTab.writePendingCheckout(second, original);
    final preferences = await SharedPreferences.getInstance();
    expect(jsonDecode(preferences.getString('pendingCheckouts')!), {
      first: original,
    });
    await tab.writePendingCheckout(first, null);
    expect(await otherTab.readPendingCheckout(first), isNull);
    expect(await tab.readPendingCheckout(second), original);
  });
}
