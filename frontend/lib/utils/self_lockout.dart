import 'package:frontend/utils/role_access.dart';

/// Detects edits that would remove the signed-in user's own access to the
/// role and user management screens.
class SelfLockout {
  SelfLockout._();

  static const _rank = {'none': 0, 'view': 1, 'edit': 2, 'full': 3};
  static const _managedModules = ['role', 'user'];

  static String _level(Object? value) {
    final level = value?.toString().trim().toLowerCase() ?? 'none';
    return _rank.containsKey(level) ? level : 'none';
  }

  static bool isEditingOwnUser(int? userId) {
    final currentId = RoleAccess.currentUser?['id'];
    return userId != null &&
        currentId != null &&
        userId.toString() == currentId.toString();
  }

  static bool isEditingOwnRole({int? roleId, String? roleName}) {
    final current = RoleAccess.currentUser;
    if (current == null) return false;
    final storedRole = current['role'];
    if (storedRole is Map) {
      final storedId = storedRole['id'];
      if (roleId != null &&
          storedId != null &&
          roleId.toString() == storedId.toString()) {
        return true;
      }
      final storedName = storedRole['name']?.toString().trim().toLowerCase();
      return storedName != null &&
          storedName.isNotEmpty &&
          storedName == roleName?.trim().toLowerCase();
    }
    final storedName = storedRole?.toString().trim().toLowerCase();
    return storedName != null &&
        storedName.isNotEmpty &&
        storedName == roleName?.trim().toLowerCase();
  }

  static bool roleWouldLockOut(Map<String, String> newPermissions) {
    for (final module in _managedModules) {
      final current = _level(RoleAccess.levelFor(module));
      final next = _level(newPermissions[module]);
      if (_rank[current]! > _rank[next]!) return true;
    }
    return false;
  }

  static bool userWouldLockOut({
    required int? userId,
    required String? selectedRoleId,
    required Map<String, String> overrides,
    required List<Map<String, dynamic>> roles,
  }) {
    if (!isEditingOwnUser(userId)) return false;
    final current = RoleAccess.currentUser;
    final storedRole = current?['role'];
    String? storedRoleId;
    String? storedRoleName;
    if (storedRole is Map) {
      storedRoleId = storedRole['id']?.toString();
      storedRoleName = storedRole['name']?.toString().trim().toLowerCase();
    } else {
      storedRoleName = storedRole?.toString().trim().toLowerCase();
      if (storedRoleName != null && storedRoleName.isNotEmpty) {
        for (final role in roles) {
          if (role['name']?.toString().trim().toLowerCase() ==
              storedRoleName) {
            storedRoleId = role['id']?.toString();
            break;
          }
        }
      }
    }
    if (selectedRoleId != null) {
      if (storedRoleId != null) {
        if (selectedRoleId != storedRoleId) return true;
      } else if (storedRoleName != null && storedRoleName.isNotEmpty) {
        for (final role in roles) {
          if (role['id']?.toString() == selectedRoleId) {
            final selected = role['name']?.toString().trim().toLowerCase();
            if (selected != null && selected != storedRoleName) return true;
            break;
          }
        }
      }
    }
    for (final module in _managedModules) {
      final override = overrides[module];
      if (override == null) continue;
      final currentLevel = _level(RoleAccess.levelFor(module));
      if (_rank[currentLevel]! > _rank[_level(override)]!) return true;
    }
    return false;
  }
}
