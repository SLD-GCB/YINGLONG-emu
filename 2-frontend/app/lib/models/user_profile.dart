/// One local player profile shown in the users page and the launch picker.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.color,
    this.lastUsed,
  });

  final String id;
  final String name;
  final int color;
  final int? lastUsed;

  UserProfile copyWith({String? name, int? color, int? lastUsed}) {
    return UserProfile(
      id: id,
      name: name ?? this.name,
      color: color ?? this.color,
      lastUsed: lastUsed ?? this.lastUsed,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        if (lastUsed != null) 'lastUsed': lastUsed,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '玩家',
      color: (json['color'] as num?)?.toInt() ?? 0,
      lastUsed: (json['lastUsed'] as num?)?.toInt(),
    );
  }
}
