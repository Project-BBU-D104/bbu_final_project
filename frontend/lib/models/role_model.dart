class RoleModel {
  final int? id;
  final String name;
  final String description;
  final bool? isActive;
  final Map<String, String> permissions;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const RoleModel({
    this.id,
    required this.name,
    required this.description,
    this.isActive,
    this.permissions = const {},
    this.createdAt,
    this.updatedAt,
  });

  factory RoleModel.fromJson(Map<String, dynamic> json) {
    final raw = json['permissions'];
    return RoleModel(
      id: json['id'] as int?,
      name: json['name'] as String,
      description: json['description'] as String,
      isActive: json['is_active'] as bool?,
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
      'name': name,
      'description': description,
      'is_active': isActive,
      'permissions': permissions,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  RoleModel copyWith({
    int? id,
    String? name,
    String? description,
    bool? isActive,
    Map<String, String>? permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RoleModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      permissions: permissions ?? this.permissions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() {
    return 'RoleModel(id: $id, name: $name, is_active: $isActive, description: $description)';
  }
}