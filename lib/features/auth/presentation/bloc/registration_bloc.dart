import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/auth_user.dart';
import '../../domain/usecases/register_usecase.dart';
import '../../domain/validation/registration_rules.dart';
import 'registration_event.dart';
import 'registration_state.dart';

/// Registro de cuentas nuevas (`POST /auth/register`).
///
/// No autentica: el backend no emite credenciales al registrar. Tampoco
/// navega ni toca `AuthBloc`; la pagina vuelve al login y el usuario inicia
/// sesion con `POST /auth/session/login` como cualquier otro.
///
/// Nunca reintenta solo: ante un resultado incierto la UI deja comprobarlo
/// iniciando sesion o reenviar a mano (si la cuenta ya existia, el backend
/// responde que el correo esta registrado y no se duplica).
class RegistrationBloc extends Bloc<RegistrationEvent, RegistrationState> {
  RegistrationBloc({required RegisterUseCase registerUseCase})
    : _register = registerUseCase,
      super(const RegistrationState()) {
    on<RegistrationSubmitted>(_onSubmitted);
  }

  final RegisterUseCase _register;

  static const String _outcomeUnknownMessage =
      'No pudimos confirmar si tu cuenta se creó. Antes de volver a '
      'intentarlo, prueba iniciar sesión con este correo y contraseña.';

  Future<void> _onSubmitted(
    RegistrationSubmitted event,
    Emitter<RegistrationState> emit,
  ) async {
    // Un envio por vez, y ninguno despues de crear la cuenta.
    if (state.isSubmitting || state.isSucceeded) {
      return;
    }

    final validationError = RegistrationRules.validateAll(
      fullName: event.fullName,
      email: event.email,
      password: event.password,
      passwordConfirmation: event.passwordConfirmation,
    );
    if (validationError != null) {
      emit(
        state.copyWith(
          status: RegistrationStatus.rejected,
          message: validationError,
        ),
      );
      return;
    }

    emit(state.copyWith(status: RegistrationStatus.submitting, message: ''));

    final result = await _register(
      fullName: event.fullName,
      email: event.email,
      password: event.password,
    );

    switch (result) {
      case Success<AuthUser>(:final data):
        emit(
          state.copyWith(
            status: RegistrationStatus.succeeded,
            message: '',
            registeredEmail: data.email,
          ),
        );
      case FailureResult<AuthUser>(:final failure):
        emit(_stateForFailure(failure));
    }
  }

  RegistrationState _stateForFailure(Failure failure) {
    if (failure is EmailAlreadyRegisteredFailure) {
      return state.copyWith(
        status: RegistrationStatus.emailAlreadyRegistered,
        message: failure.message,
      );
    }

    // El backend rechazo la request antes de guardar nada: la cuenta no se
    // creo. Son los 4xx (validacion, 429; 401 y 403 no estan en el contrato
    // de esta ruta publica, pero tambien son rechazos).
    //
    // Ningun 5xx es definitivo: un 500 puede llegar despues de que el usuario
    // ya se guardo, y 502/503/504 pueden venir de un proxy con la request ya
    // procesada. Se tratan como resultado incierto.
    final isDefiniteRejection =
        failure is ValidationFailure ||
        failure is UnauthorizedFailure ||
        failure is PermissionDeniedFailure ||
        (failure is ServerFailure && failure.statusCode < 500);
    if (isDefiniteRejection) {
      return state.copyWith(
        status: RegistrationStatus.rejected,
        message: failure.message,
      );
    }

    // 5xx, red, timeout, respuesta ilegible o error inesperado. Los mensajes
    // tecnicos del cliente HTTP y del backend no se muestran.
    return state.copyWith(
      status: RegistrationStatus.outcomeUnknown,
      message: _outcomeUnknownMessage,
    );
  }
}
