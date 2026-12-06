/// Plataforma que declaro el cliente al iniciar la sesion. El backend no la
/// verifica: es solo informativa.
enum SessionPlatform { android, ios, web, unknown }

/// Sesion activa del usuario autenticado (`GET /auth/sessions`).
///
/// Solo trae lo que devuelve el backend: nunca tokens, hashes, IP ni
/// identificadores de hardware. [id] se usa para revocarla y no se muestra.
class ActiveSession {
  const ActiveSession({
    required this.id,
    required this.platform,
    required this.label,
    required this.createdAt,
    required this.lastUsedAt,
    required this.expiresAt,
    required this.absoluteExpiresAt,
    required this.isCurrent,
  });

  final String id;
  final SessionPlatform platform;

  /// Etiqueta libre del cliente, si la envio. Flutter no envia ninguna.
  final String? label;

  /// Inicio de sesion (UTC).
  final DateTime createdAt;

  /// Ultimo login o renovacion valida (UTC). No cambia en cada request.
  final DateTime lastUsedAt;

  /// Vencimiento por inactividad (UTC). Cada renovacion lo extiende, sin
  /// superar [absoluteExpiresAt].
  final DateTime expiresAt;

  /// Vencimiento absoluto (UTC): ninguna renovacion lo extiende.
  final DateTime absoluteExpiresAt;

  /// Es la sesion del Access Token con el que se pidio el listado.
  final bool isCurrent;
}
