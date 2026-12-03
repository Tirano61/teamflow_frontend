import '../../../../core/error/exceptions.dart';
import '../../domain/entities/user_profile.dart';

/// Respuesta de `GET /me/profile` y `PATCH /me/profile`:
/// `{ id, email, fullName, createdAt }` (`createdAt` en ISO-8601, UTC).
class UserProfileModel {
  const UserProfileModel({
    required this.id,
    required this.email,
    required this.fullName,
    required this.createdAt,
  });

  final String id;
  final String email;
  final String fullName;
  final DateTime createdAt;

  factory UserProfileModel.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final email = json['email'];
    final fullName = json['fullName'];
    final createdAt = json['createdAt'] is String
        ? DateTime.tryParse(json['createdAt'] as String)
        : null;

    if (id is! String ||
        id.trim().isEmpty ||
        email is! String ||
        fullName is! String ||
        createdAt == null) {
      throw const DataParsingException(
        'Formato inesperado al obtener el perfil del usuario.',
      );
    }

    return UserProfileModel(
      id: id,
      email: email,
      fullName: fullName,
      createdAt: createdAt.toUtc(),
    );
  }

  UserProfile toEntity() {
    return UserProfile(
      id: id,
      email: email,
      fullName: fullName,
      createdAt: createdAt,
    );
  }
}
