import '../../../../core/error/result.dart';
import '../entities/active_session.dart';

/// Sesiones propias (`/auth/sessions`). La identidad sale del Access Token:
/// ningun metodo recibe `userId` ni `organizationId`.
abstract class SessionsRepository {
  /// `GET /auth/sessions`.
  Future<Result<List<ActiveSession>>> getActiveSessions();

  /// `DELETE /auth/sessions/{sessionId}`. No toca la sesion local.
  Future<Result<void>> revokeSession(String sessionId);
}
