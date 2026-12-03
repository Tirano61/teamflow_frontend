import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/password_change_result.dart';
import '../../domain/usecases/change_own_password.dart';
import '../../domain/usecases/check_session_after_password_change.dart';
import '../../domain/validation/profile_rules.dart';
import 'password_change_event.dart';
import 'password_change_state.dart';
import 'profile_failure_messages.dart';

/// Formulario de cambio de la contrasena propia (`POST /me/password`).
///
/// Solo maneja el estado del formulario. La sesion la cierra
/// [ChangeOwnPassword] al confirmarse el cambio (sin `POST /auth/logout`), y
/// la vuelta al login la hace `AuthBloc` por su senal de sesion.
///
/// Resultado incierto (timeout, sin conexion, 5xx, respuesta ilegible):
/// - nunca reintenta y no admite otro envio mientras la sesion siga siendo
///   la que envio el cambio, aunque se cierre y se vuelva a abrir la
///   pantalla: el cambio anterior pudo seguir procesandose;
/// - permite comprobar la sesion ([CheckSessionAfterPasswordChange]) las
///   veces que haga falta. Un 200 solo dice que la sesion seguia valida en
///   ese momento y un 401 solo que ya no lo es: ninguno dice cual contrasena
///   quedo vigente, y los mensajes no lo afirman;
/// - la salida segura es cerrar sesion e iniciarla de nuevo: el login es lo
///   que muestra cual contrasena vale.
///
/// Las contrasenas no se guardan en el estado ni se registran en logs.
class PasswordChangeBloc
    extends Bloc<PasswordChangeEvent, PasswordChangeState> {
  PasswordChangeBloc({
    required ChangeOwnPassword changeOwnPassword,
    required CheckSessionAfterPasswordChange checkSession,
  }) : _changeOwnPassword = changeOwnPassword,
       _checkSession = checkSession,
       super(
         changeOwnPassword.hasUnconfirmedChange
             ? const PasswordChangeState(
                 status: PasswordChangeStatus.outcomeUnknown,
                 message: _pendingFromEarlierMessage,
               )
             : const PasswordChangeState(),
       ) {
    on<PasswordChangeSubmitted>(_onSubmitted);
    on<PasswordChangeOutcomeCheckRequested>(_onOutcomeCheckRequested);
  }

  final ChangeOwnPassword _changeOwnPassword;
  final CheckSessionAfterPasswordChange _checkSession;

  /// Aviso del login cuando el usuario elige cerrar sesion con un cambio sin
  /// confirmar.
  static const String unconfirmedLogoutNotice =
      'Cerraste sesión sin poder confirmar el cambio de contraseña. Inicia '
      'sesión con la contraseña nueva; si no funciona, prueba con la '
      'anterior.';

  static const String _blockedHint =
      'Para no enviar otra solicitud mientras la anterior pudo seguir '
      'procesándose, el formulario queda bloqueado hasta que vuelvas a '
      'iniciar sesión.';
  static const String _outcomeUnknownMessage =
      'No pudimos confirmar si tu contraseña cambió: la solicitud pudo no '
      'aplicarse, aplicarse o seguir procesándose. $_blockedHint Puedes '
      'comprobar el estado de tu sesión o cerrar sesión.';
  static const String _pendingFromEarlierMessage =
      'Hay un cambio de contraseña sin confirmar en esta sesión. '
      '$_blockedHint Puedes comprobar el estado de tu sesión o cerrar sesión.';
  static const String _sessionStillActiveMessage =
      'Tu sesión sigue activa, pero eso no confirma si el cambio terminó: '
      'pudo no aplicarse o seguir procesándose. $_blockedHint Puedes '
      'comprobar de nuevo más tarde o cerrar sesión y entrar con la '
      'contraseña nueva; si no funciona, con la anterior.';
  static const String _sessionLostMessage =
      'Tu sesión ya no es válida. Inicia sesión nuevamente.';
  static const String _sessionLostAfterCheckMessage =
      'Tu sesión ya no es válida. Inicia sesión con la contraseña nueva; si '
      'no funciona, prueba con la anterior.';
  static const String _rejectedFallbackMessage =
      'No se pudo cambiar la contraseña. Revisa los datos e inténtalo de '
      'nuevo.';

  Future<void> _onSubmitted(
    PasswordChangeSubmitted event,
    Emitter<PasswordChangeState> emit,
  ) async {
    // Un envio por vez; despues de un resultado incierto hay que comprobar
    // la sesion antes de volver a enviar.
    if (state.isLocked) {
      return;
    }

    final blockedUntil = state.retryBlockedUntil;
    if (blockedUntil != null) {
      final remaining = blockedUntil.difference(DateTime.now());
      if (remaining > Duration.zero) {
        emit(
          _result(
            PasswordChangeStatus.rateLimited,
            ProfileFailureMessages.rateLimited(remaining),
          ),
        );
        return;
      }
    }

    final validationError = ProfileRules.validatePasswordChange(
      currentPassword: event.currentPassword,
      newPassword: event.newPassword,
      confirmation: event.confirmation,
    );
    if (validationError != null) {
      emit(_result(PasswordChangeStatus.rejected, validationError));
      return;
    }

    emit(
      state.copyWith(
        status: PasswordChangeStatus.submitting,
        message: '',
        clearRetryBlockedUntil: true,
      ),
    );

    final result = await _changeOwnPassword(
      currentPassword: event.currentPassword,
      newPassword: event.newPassword,
    );

    switch (result) {
      case Success<PasswordChangeResult>():
        emit(_result(PasswordChangeStatus.succeeded, ''));
      case FailureResult<PasswordChangeResult>(:final failure):
        emit(_stateForFailure(failure));
    }
  }

  PasswordChangeState _stateForFailure(Failure failure) {
    if (ChangeOwnPassword.isOutcomeUncertain(failure)) {
      return _result(
        PasswordChangeStatus.outcomeUnknown,
        _outcomeUnknownMessage,
      );
    }

    if (failure is UnauthorizedFailure || failure is SessionRequiredFailure) {
      return _result(PasswordChangeStatus.sessionLost, _sessionLostMessage);
    }

    if (failure is ValidationFailure) {
      return _result(PasswordChangeStatus.rejected, failure.message);
    }

    if (failure is ServerFailure && failure.statusCode == 409) {
      return _result(PasswordChangeStatus.conflict, failure.message);
    }

    if (failure is ServerFailure && failure.statusCode == 429) {
      final retryAfter = failure.retryAfter;
      return state.copyWith(
        status: PasswordChangeStatus.rateLimited,
        message: ProfileFailureMessages.rateLimited(retryAfter),
        retryBlockedUntil: retryAfter == null
            ? null
            : DateTime.now().add(retryAfter),
        clearRetryBlockedUntil: retryAfter == null,
        resultVersion: state.resultVersion + 1,
      );
    }

    // Otro 4xx (no documentado para esta ruta): el backend rechazo la
    // request sin cambiar nada.
    return _result(PasswordChangeStatus.rejected, _rejectedFallbackMessage);
  }

  Future<void> _onOutcomeCheckRequested(
    PasswordChangeOutcomeCheckRequested event,
    Emitter<PasswordChangeState> emit,
  ) async {
    // Una comprobacion a la vez; se puede repetir despues de un 200 o de un
    // error temporal.
    if (state.status != PasswordChangeStatus.outcomeUnknown &&
        state.status != PasswordChangeStatus.outcomeUnknownSessionActive) {
      return;
    }

    emit(state.copyWith(status: PasswordChangeStatus.checkingOutcome));

    final outcome = await _checkSession();
    switch (outcome) {
      case SessionCheckStillActive():
        emit(
          _result(
            PasswordChangeStatus.outcomeUnknownSessionActive,
            _sessionStillActiveMessage,
          ),
        );
      case SessionCheckSessionLost():
        // El flujo de sesion ya borro las credenciales de esta sesion (y solo
        // de esta) y `AuthBloc` vuelve al login con el aviso del cambio sin
        // confirmar. Si la sesion se reemplazo por otra, esa no se toca.
        emit(
          _result(
            PasswordChangeStatus.sessionLost,
            _sessionLostAfterCheckMessage,
          ),
        );
      case SessionCheckUnavailable(:final failure):
        // Error temporal: sigue incierto y la sesion no se cierra.
        emit(
          _result(
            PasswordChangeStatus.outcomeUnknown,
            'No se pudo comprobar el estado de tu sesión. '
            '${ProfileFailureMessages.forFailure(failure)}\n\n'
            '$_outcomeUnknownMessage',
          ),
        );
    }
  }

  PasswordChangeState _result(PasswordChangeStatus status, String message) {
    return state.copyWith(
      status: status,
      message: message,
      resultVersion: state.resultVersion + 1,
    );
  }
}
