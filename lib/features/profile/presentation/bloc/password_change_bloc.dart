import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/password_change_result.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/usecases/change_own_password.dart';
import '../../domain/usecases/get_own_profile.dart';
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
/// Nunca reintenta solo. Ante un resultado incierto bloquea el formulario y
/// ofrece comprobar la sesion: `GET /me/profile` con 200 significa que el
/// cambio no se aplico; un 401 (la sesion se revoco) lleva al login por el
/// flujo de sesion de siempre.
///
/// Las contrasenas no se guardan en el estado ni se registran en logs.
class PasswordChangeBloc
    extends Bloc<PasswordChangeEvent, PasswordChangeState> {
  PasswordChangeBloc({
    required ChangeOwnPassword changeOwnPassword,
    required GetOwnProfile getOwnProfile,
  }) : _changeOwnPassword = changeOwnPassword,
       _getOwnProfile = getOwnProfile,
       super(const PasswordChangeState()) {
    on<PasswordChangeSubmitted>(_onSubmitted);
    on<PasswordChangeOutcomeCheckRequested>(_onOutcomeCheckRequested);
  }

  final ChangeOwnPassword _changeOwnPassword;
  final GetOwnProfile _getOwnProfile;

  static const String _outcomeUnknownMessage =
      'No pudimos confirmar si tu contraseña cambió. No la vuelvas a enviar '
      'todavía: primero comprueba el estado de tu sesión. Si la sesión se '
      'cerró, el cambio se aplicó y tendrás que iniciar sesión con la '
      'contraseña nueva.';
  static const String _outcomeNotAppliedMessage =
      'Tu sesión sigue activa, así que la contraseña no cambió. Puedes volver '
      'a intentarlo. Si más tarde se te pide iniciar sesión, prueba primero '
      'con la contraseña nueva.';
  static const String _sessionLostMessage =
      'Tu sesión ya no es válida. Inicia sesión nuevamente.';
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
    if (state.status != PasswordChangeStatus.outcomeUnknown) {
      return;
    }

    emit(state.copyWith(status: PasswordChangeStatus.checkingOutcome));

    final result = await _getOwnProfile();
    switch (result) {
      case Success<UserProfile>():
        emit(
          _result(
            PasswordChangeStatus.outcomeNotApplied,
            _outcomeNotAppliedMessage,
          ),
        );
      case FailureResult<UserProfile>(:final failure):
        if (failure is UnauthorizedFailure ||
            failure is SessionRequiredFailure) {
          // La sesion se revoco: lo mas probable es que el cambio se haya
          // aplicado. El flujo de sesion ya borro las credenciales y
          // `AuthBloc` vuelve al login con el aviso correspondiente.
          emit(_result(PasswordChangeStatus.sessionLost, _sessionLostMessage));
          return;
        }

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
