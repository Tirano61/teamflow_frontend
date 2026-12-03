import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../entities/user_profile.dart';
import '../repositories/profile_repository.dart';

/// Resultado de comprobar la sesion despues de un cambio de contrasena
/// incierto. Ninguno dice si la contrasena cambio: la API no lo permite.
sealed class SessionCheckOutcome {
  const SessionCheckOutcome();
}

/// `GET /me/profile` respondio 200: la sesion sigue valida **en ese momento**.
/// El cambio anterior pudo no haberse aplicado, o seguir procesandose.
class SessionCheckStillActive extends SessionCheckOutcome {
  const SessionCheckStillActive();
}

/// La sesion ya no es valida (401 y refresh rechazado), o mientras se
/// comprobaba se cerro o se reemplazo por otra (otra cuenta, otra pestana).
/// La vuelta al login la resuelve el flujo de sesion existente.
class SessionCheckSessionLost extends SessionCheckOutcome {
  const SessionCheckSessionLost();
}

/// No se pudo comprobar (sin conexion, timeout, 5xx, respuesta ilegible): el
/// resultado sigue incierto y la sesion no se toca.
class SessionCheckUnavailable extends SessionCheckOutcome {
  const SessionCheckUnavailable(this.failure);

  final Failure failure;
}

/// Comprobacion de la sesion despues de un `POST /me/password` incierto, con
/// el procedimiento que documenta el backend (`GET /me/profile`).
///
/// Solo informa el estado de la sesion. Si la sesion cambio mientras viajaba
/// la request, el resultado no es de la sesion que envio el cambio y se
/// informa como perdida (nunca como "sigue activa").
class CheckSessionAfterPasswordChange {
  const CheckSessionAfterPasswordChange({
    required ProfileRepository profileRepository,
    required AuthRepository authRepository,
  }) : _profileRepository = profileRepository,
       _authRepository = authRepository;

  final ProfileRepository _profileRepository;
  final AuthRepository _authRepository;

  Future<SessionCheckOutcome> call() async {
    final sessionId = _authRepository.currentSessionId;
    if (sessionId == null) {
      return const SessionCheckSessionLost();
    }

    final result = await _profileRepository.getProfile();

    if (_authRepository.currentSessionId != sessionId) {
      return const SessionCheckSessionLost();
    }

    switch (result) {
      case Success<UserProfile>():
        return const SessionCheckStillActive();
      case FailureResult<UserProfile>(:final failure):
        if (failure is UnauthorizedFailure ||
            failure is SessionRequiredFailure) {
          return const SessionCheckSessionLost();
        }
        return SessionCheckUnavailable(failure);
    }
  }
}
