/// Respuesta 200 de `POST /me/password`.
///
/// El backend ya revoco todas las sesiones del usuario (incluida la actual) y
/// no emite credenciales nuevas.
class PasswordChangeResult {
  const PasswordChangeResult({required this.revokedSessions});

  /// Sesiones activas revocadas (al menos 1: la actual).
  final int revokedSessions;
}
