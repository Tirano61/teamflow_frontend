import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../repositories/sessions_repository.dart';

/// Cierra una sesion propia de **otro** dispositivo
/// (`DELETE /auth/sessions/{sessionId}`).
///
/// - Nunca revoca la sesion local: aunque el backend lo permite, la sesion de
///   este dispositivo se cierra con el logout de siempre (`AuthBloc`), que
///   ademas desregistra el dispositivo FCM y limpia las credenciales.
/// - No toca la sesion local, las credenciales guardadas ni la organizacion
///   activa: la sesion revocada es de otro dispositivo, que la pierde en su
///   proxima request.
/// - Si mientras viajaba la request se cerro la sesion local o se inicio otra
///   (otra cuenta), el resultado no se entrega como propio
///   ([SessionRequiredFailure]).
/// - No reintenta: ante un resultado incierto ([isOutcomeUncertain]) quien
///   llama ofrece actualizar el listado.
class RevokeOtherSession {
  const RevokeOtherSession({
    required SessionsRepository sessionsRepository,
    required AuthRepository authRepository,
  }) : _sessionsRepository = sessionsRepository,
       _authRepository = authRepository;

  final SessionsRepository _sessionsRepository;
  final AuthRepository _authRepository;

  static const String currentSessionMessage =
      'Para cerrar la sesión de este dispositivo usa «Cerrar sesión».';

  Future<Result<void>> call(String targetSessionId) async {
    final sessionId = _authRepository.currentSessionId;
    if (sessionId == null) {
      return const FailureResult<void>(SessionRequiredFailure());
    }

    final target = targetSessionId.trim();
    if (target.isEmpty) {
      return const FailureResult<void>(ValidationFailure());
    }

    if (target == sessionId) {
      return const FailureResult<void>(
        ValidationFailure(currentSessionMessage),
      );
    }

    final result = await _sessionsRepository.revokeSession(target);

    if (_authRepository.currentSessionId != sessionId) {
      return const FailureResult<void>(SessionRequiredFailure());
    }

    return result;
  }

  /// No se sabe si la sesion se revoco: sin conexion, timeout, cualquier 5xx
  /// (un proxy puede responder 502/504 con la request ya procesada),
  /// respuesta ilegible o error inesperado.
  static bool isOutcomeUncertain(Failure failure) {
    if (failure is ServerFailure) {
      return failure.statusCode >= 500;
    }

    return failure is NetworkFailure ||
        failure is ParsingFailure ||
        failure is UnknownFailure;
  }
}
