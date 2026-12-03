import '../error/exceptions.dart';

enum AuthSessionSignalType {
  /// Se intento una request protegida sin sesion.
  sessionRequired,

  /// La sesion de esta instancia dejo de ser valida (Refresh Token rechazado o
  /// 401 con un Access Token recien renovado). Las credenciales locales ya se
  /// borraron.
  sessionExpired,

  /// Otra instancia de la app que comparte el almacenamiento (otra pestana en
  /// Web) cerro la sesion o inicio otra. Las credenciales persistidas son de
  /// esa otra instancia: no se tocan.
  sessionEndedElsewhere,

  /// El backend confirmo el cambio de contrasena hecho desde esta sesion
  /// (`POST /me/password`) y revoco todas las sesiones del usuario, incluida
  /// esta. Las credenciales locales de esta sesion ya se borraron, sin
  /// `POST /auth/logout` ni revocacion pendiente: no hay nada que revocar.
  passwordChanged,
}

class AuthSessionSignal {
  const AuthSessionSignal({required this.type, required this.message});

  final AuthSessionSignalType type;
  final String message;
}

/// Resultado de [AuthTokenProvider.renewRejectedAccessToken].
sealed class AccessTokenRenewal {
  const AccessTokenRenewal();
}

/// Hay un Access Token vigente distinto del rechazado: reintentar con este.
class AccessTokenRenewed extends AccessTokenRenewal {
  const AccessTokenRenewed(this.accessToken);

  final String accessToken;
}

/// La sesion ya no es valida. Las credenciales locales se borraron y se emitio
/// la senal correspondiente.
class AccessTokenRenewalRejected extends AccessTokenRenewal {
  const AccessTokenRenewalRejected();
}

/// El token rechazado era de una sesion que ya no es la actual (logout,
/// cambio de cuenta): la request es obsoleta y no se reintenta.
class AccessTokenRenewalSuperseded extends AccessTokenRenewal {
  const AccessTokenRenewalSuperseded();
}

/// No se pudo renovar ahora (sin conexion, 5xx, 429). La sesion se conserva.
class AccessTokenRenewalUnavailable extends AccessTokenRenewal {
  const AccessTokenRenewalUnavailable(this.error);

  final DataException error;
}

/// Credenciales que el cliente HTTP inyecta en las rutas protegidas.
abstract class AuthTokenProvider {
  /// Access Token para una request protegida, o `null` sin sesion.
  ///
  /// Si el token esta por vencer lo renueva antes (una sola renovacion
  /// compartida por todas las requests que la necesiten). Puede lanzar
  /// [DataException]: [UnauthorizedSessionException] si la sesion ya no es
  /// valida, o el error de red / servidor si no se pudo renovar un token ya
  /// vencido.
  Future<String?> getAccessToken();

  /// Una request protegida recibio 401 con [rejectedAccessToken].
  ///
  /// Si otra request ya lo renovo devuelve el token nuevo sin volver a
  /// renovar; si no, renueva (una sola vez para todas las que lleguen con el
  /// mismo token).
  Future<AccessTokenRenewal> renewRejectedAccessToken(
    String rejectedAccessToken,
  );

  /// Un Access Token recien renovado tambien recibio 401: la sesion no es
  /// valida. Solo borra la sesion si [rejectedAccessToken] sigue siendo el
  /// actual (una respuesta tardia de otra sesion no la toca).
  Future<void> expireSession(String rejectedAccessToken);

  bool get hasAccessToken;

  Stream<AuthSessionSignal> get sessionSignals;

  void notifySessionRequired([String message]);
}
