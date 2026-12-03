import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../entities/password_change_result.dart';
import '../repositories/profile_repository.dart';

/// Cambio de la contrasena propia (`POST /me/password`).
///
/// Une el perfil con la sesion sin mezclar sus estados:
/// - 200: el backend ya revoco todas las sesiones del usuario. Se cierra la
///   sesion local desde la que se envio (solo si sigue siendo la actual), sin
///   `POST /auth/logout` ni revocacion pendiente, y `AuthBloc` vuelve al
///   login. No se intenta renovar ni emitir tokens.
/// - Resultado incierto ([isOutcomeUncertain]): no se toca la sesion ni se
///   reintenta. Se marca la sesion para que, si el backend ya la revoco, el
///   aviso de sesion vencida explique que la contrasena probablemente cambio.
/// - Cualquier otro error: el backend no cambio nada (o la sesion ya no era
///   valida y la cerro el flujo de sesion de siempre).
///
/// Las contrasenas solo viajan en el body de la request; no se guardan ni se
/// registran.
class ChangeOwnPassword {
  const ChangeOwnPassword({
    required ProfileRepository profileRepository,
    required AuthRepository authRepository,
  }) : _profileRepository = profileRepository,
       _authRepository = authRepository;

  final ProfileRepository _profileRepository;
  final AuthRepository _authRepository;

  Future<Result<PasswordChangeResult>> call({
    required String currentPassword,
    required String newPassword,
  }) async {
    // Sesion con la que viaja la request: la respuesta solo puede cerrar esa.
    // Si mientras tanto se inicio otra (otra cuenta), no se toca.
    final sessionId = _authRepository.currentSessionId;
    if (sessionId == null) {
      return const FailureResult<PasswordChangeResult>(
        SessionRequiredFailure(),
      );
    }

    final result = await _profileRepository.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );

    switch (result) {
      case Success<PasswordChangeResult>():
        await _authRepository.endSessionRevokedByPasswordChange(sessionId);
      case FailureResult<PasswordChangeResult>(:final failure):
        if (isOutcomeUncertain(failure)) {
          _authRepository.markPasswordChangeUnconfirmed(sessionId);
        }
    }

    return result;
  }

  /// No se sabe si el cambio se aplico: sin conexion, timeout, cualquier 5xx
  /// (un proxy puede responder 502/504 con la request ya procesada),
  /// respuesta ilegible (tambien un 2xx) o error inesperado.
  ///
  /// Los 4xx son definitivos: el backend rechazo la request sin cambiar nada
  /// (400, 409, 429) o la sesion ya no era valida (401, que resuelve el flujo
  /// de sesion).
  static bool isOutcomeUncertain(Failure failure) {
    if (failure is ServerFailure) {
      return failure.statusCode >= 500;
    }

    return failure is NetworkFailure ||
        failure is ParsingFailure ||
        failure is UnknownFailure;
  }
}
