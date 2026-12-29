import 'package:frontend/global.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:frontend/utils/token_utils.dart';

class ProfileService {
  ProfileService({ApiService? api, IStorageService? storageService})
    : _api = api ?? ApiService(),
      _storage = storageService ?? storage;

  final ApiService _api;
  final IStorageService _storage;

  Future<dynamic> getMe() async {
    return await _api.get('profile/me', forceRefresh: true);
  }

  /// Role permissions can change after login; refresh the stored session.
  Future<void> refreshStoredPermissions() async {
    final me = await getMe();
    if (me is! Map) return;
    final login = Map<String, dynamic>.from(_storage.lastUserLoginRead);
    final rawUser = login['user'];
    if (rawUser is! Map) return;
    final user = Map<String, dynamic>.from(rawUser);
    user['role'] = me['role'];
    user['permissions'] = me['permissions'];
    login['user'] = user;
    await _storage.lastUserLoginWrite(data: login);
  }

  /// Only call the endpoint when a usable session token is present.
  Future<void> refreshStoredPermissionsIfValid() async {
    if (!TokenUtils.hasValidSession(_storage.lastUserLoginRead)) return;
    await refreshStoredPermissions();
  }

  Future<dynamic> updateProfile(Map<String, dynamic> data) async {
    return await _api.put('profile', 'me', data);
  }

  Future<dynamic> changePassword(Map<String, dynamic> data) async {
    return await _api.post('profile/change-password', data);
  }

  Future<dynamic> verifyPassword(Map<String, dynamic> data) async {
    return await _api.post('profile/verify-password', data);
  }
}
