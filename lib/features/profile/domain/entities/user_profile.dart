/// Perfil propio del usuario autenticado (`GET /me/profile`).
///
/// Es global: no depende de la organizacion activa. Solo trae los datos que
/// documenta el backend; nunca contrasenas, tokens ni roles.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    required this.createdAt,
  });

  final String id;
  final String email;
  final String fullName;

  /// Alta de la cuenta (UTC).
  final DateTime createdAt;

  UserProfile copyWith({String? fullName}) {
    return UserProfile(
      id: id,
      email: email,
      fullName: fullName ?? this.fullName,
      createdAt: createdAt,
    );
  }
}
