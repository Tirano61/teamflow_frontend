import '../../../../core/error/result.dart';
import '../entities/auth_session.dart';
import '../entities/auth_user.dart';

abstract class AuthRepository {
  /// Crea una cuenta (`POST /auth/register`) y devuelve el usuario creado.
  ///
  /// No inicia sesion ni toca la sesion actual: el backend no emite
  /// credenciales al registrar. Para entrar hay que llamar a [login].
  Future<Result<AuthUser>> register({
    required String fullName,
    required String email,
    required String password,
  });

  /// Inicia una sesion nueva (`POST /auth/session/login`).
  Future<Result<AuthSession>> login({
    required String email,
    required String password,
  });

  /// Restaura la sesion guardada, renovandola si hace falta.
  ///
  /// - `Success(null)`: no hay sesion.
  /// - `SessionUpgradeRequiredFailure`: habia una sesion del formato antiguo;
  ///   ya se descarto y hay que iniciar sesion de nuevo.
  /// - `UnauthorizedFailure`: el backend rechazo la sesion guardada.
  /// - Sin conexion devuelve la sesion: sus credenciales pueden seguir siendo
  ///   validas.
  Future<Result<AuthSession?>> restoreSession();

  /// Cierra la sesion local de inmediato y la revoca en el backend sin
  /// bloquear (queda pendiente si no hay conexion).
  Future<Result<void>> logout();

  /// Registra de forma persistente que el usuario pidio cerrar la sesion
  /// actual, antes de los pasos que pueden demorar (desregistro FCM). Si la
  /// app se cierra en el medio, la sesion no se restaura al volver a abrirla y
  /// su revocacion sigue pendiente.
  Future<void> recordLogoutIntent();

  /// Reintenta las revocaciones de sesiones cerradas sin conexion. No lanza.
  Future<void> retryPendingSessionRevocations();

  /// Id de la sesion local actual, o `null` sin sesion. No expone tokens.
  String? get currentSessionId;

  /// El backend confirmo un cambio de contrasena enviado desde [sessionId] y
  /// revoco todas las sesiones del usuario. Cierra la sesion local solo si
  /// sigue siendo [sessionId], sin `POST /auth/logout` ni revocacion
  /// pendiente, y avisa a `AuthBloc` para volver al login.
  Future<void> endSessionRevokedByPasswordChange(String sessionId);

  /// Un cambio de contrasena enviado desde [sessionId] quedo sin respuesta
  /// confirmada. La sesion no se toca; si despues el backend la rechaza, el
  /// aviso explica que no se pudo confirmar el cambio.
  void markPasswordChangeUnconfirmed(String sessionId);

  /// La sesion actual tiene un cambio de contrasena sin confirmar. Sirve para
  /// no ofrecer otro envio mientras el anterior pudo seguir procesandose.
  bool get hasUnconfirmedPasswordChange;
}
