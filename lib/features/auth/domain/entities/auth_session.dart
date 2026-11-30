import 'auth_user.dart';

/// Sesion autenticada vista desde la presentacion.
///
/// No contiene tokens: el Access Token se renueva cada pocos minutos y lo
/// inyecta el cliente HTTP; la presentacion nunca lo necesita.
class AuthSession {
  const AuthSession({required this.sessionId, required this.user});

  /// Sesion del backend (`auth_sessions.id`). Es del usuario, no de una
  /// organizacion: cambiar de organizacion no la cambia.
  final String sessionId;
  final AuthUser user;
}
