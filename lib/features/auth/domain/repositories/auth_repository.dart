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
}
