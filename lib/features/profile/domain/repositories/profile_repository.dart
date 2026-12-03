import '../../../../core/error/result.dart';
import '../entities/password_change_result.dart';
import '../entities/user_profile.dart';

/// Recursos globales `/me` del usuario autenticado. Ninguno recibe
/// `organizationId` ni `userId`: la identidad sale del Access Token.
abstract class ProfileRepository {
  /// `GET /me/profile`.
  Future<Result<UserProfile>> getProfile();

  /// `PATCH /me/profile` con `{ "fullName": ... }`. No revoca sesiones.
  Future<Result<UserProfile>> updateFullName(String fullName);

  /// `POST /me/password`. No toca la sesion local: eso lo decide quien llama
  /// segun el resultado.
  Future<Result<PasswordChangeResult>> changePassword({
    required String currentPassword,
    required String newPassword,
  });
}
