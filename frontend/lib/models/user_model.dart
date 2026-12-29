class UserModel {
  final int? id;
  final String username;
  final String ?password;
  final String? email;
  final int roleId;
  final bool? disable;
  final Map<String, String> permissions;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const UserModel({
    this.id,
    required this.username,
    required this.password,
    this.email,
    required this.roleId,
    this.disable = true,
    this.permissions = const {},
    this.createdAt,
    this.updatedAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final raw = json['permissions'];
    return UserModel(
      id: json['id'] as int?,
      username: json['username'] as String,
      password: json['password'] as String,
      email: json['email'] as String?,
      roleId: json['role_id'] as int,
      disable: (json['disable'] as bool?) ?? true,
      permissions: raw is Map
          ? raw.map((key, value) => MapEntry(key.toString(), value.toString()))
          : const {},
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'password': password,
      'email': email,
      'role_id': roleId,
      'disable': disable,
      'permissions': permissions,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  UserModel copyWith({
    int? id,
    String? username,
    String? password,
    String? email,
    int? roleId,
    bool? disable,
    Map<String, String>? permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserModel(
      id: id ?? this.id,
      username: username ?? this.username,
      password: password ?? this.password,
      email: email ?? this.email,
      roleId: roleId ?? this.roleId,
      disable: disable ?? this.disable,
      permissions: permissions ?? this.permissions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() {
    return 'UserModel(id: $id, username: $username, email: $email, role_id: $roleId, password: $password)';
  }
}