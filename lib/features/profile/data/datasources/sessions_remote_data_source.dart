import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../models/active_session_model.dart';

/// Sesiones propias del usuario autenticado (`/auth/sessions`).
///
/// Son globales: no llevan `organizationId` ni dependen de
/// `OrganizationContext`. El cliente HTTP inyecta el Access Token
/// (`auth/sessions` es una ruta `/auth` protegida) y resuelve los 401 con el
/// flujo de sesion de siempre (renovacion y, si falla, vuelta al login).
abstract class SessionsRemoteDataSource {
  /// `GET /auth/sessions`: solo sesiones activas.
  Future<List<ActiveSessionModel>> getActiveSessions();

  /// `DELETE /auth/sessions/{sessionId}`.
  ///
  /// - 204: revocada, o ya estaba revocada o vencida (el backend es
  ///   idempotente y no distingue).
  /// - 404 `Session not found`: no existe o es de otro usuario. Se propaga
  ///   como [HttpStatusException] con `statusCode` 404.
  /// - 5xx, sin conexion, timeout o respuesta ilegible: se propagan tal cual.
  ///   El resultado es incierto.
  Future<void> revokeSession(String sessionId);
}

class SessionsRemoteDataSourceImpl implements SessionsRemoteDataSource {
  SessionsRemoteDataSourceImpl({required RestClient restClient})
    : _restClient = restClient;

  final RestClient _restClient;

  @override
  Future<List<ActiveSessionModel>> getActiveSessions() async {
    final response = await _restClient.get<Object?>(ApiEndpoints.authSessions);
    final payload = response.data;

    if (payload is! List) {
      throw const DataParsingException(
        'Formato inesperado en el listado de sesiones.',
      );
    }

    return payload
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const DataParsingException(
              'Formato inesperado en el listado de sesiones.',
            );
          }

          return ActiveSessionModel.fromJson(item);
        })
        .toList(growable: false);
  }

  @override
  Future<void> revokeSession(String sessionId) async {
    // 204 sin cuerpo: no hay nada que interpretar.
    await _restClient.delete<Object?>(ApiEndpoints.authSessionById(sessionId));
  }
}
