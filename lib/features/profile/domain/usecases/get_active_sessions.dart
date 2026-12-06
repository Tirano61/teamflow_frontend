import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../entities/active_session.dart';
import '../repositories/sessions_repository.dart';

/// Listado de las sesiones activas propias (`GET /auth/sessions`).
///
/// El listado es de la sesion con la que viaja la request. Si mientras tanto
/// se cerro la sesion o se inicio otra (otra cuenta, otra pestana en Web), la
/// respuesta no se entrega: podria ser de otra cuenta. Se informa como
/// [SessionRequiredFailure] y la vuelta al login la resuelve `AuthBloc`.
class GetActiveSessions {
  const GetActiveSessions({
    required SessionsRepository sessionsRepository,
    required AuthRepository authRepository,
  }) : _sessionsRepository = sessionsRepository,
       _authRepository = authRepository;

  final SessionsRepository _sessionsRepository;
  final AuthRepository _authRepository;

  Future<Result<List<ActiveSession>>> call() async {
    final sessionId = _authRepository.currentSessionId;
    if (sessionId == null) {
      return const FailureResult<List<ActiveSession>>(SessionRequiredFailure());
    }

    final result = await _sessionsRepository.getActiveSessions();

    if (_authRepository.currentSessionId != sessionId) {
      return const FailureResult<List<ActiveSession>>(SessionRequiredFailure());
    }

    if (result case Success<List<ActiveSession>>(:final data)) {
      // `current` lo calcula el backend con el Access Token recibido: si no
      // coincide con la sesion local, la respuesta no es de esta sesion.
      final mismatched = data.any(
        (session) => session.isCurrent && session.id != sessionId,
      );
      if (mismatched) {
        return const FailureResult<List<ActiveSession>>(
          SessionRequiredFailure(),
        );
      }
    }

    return result;
  }
}
