import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/usecases/request_password_recovery.dart';
import '../../domain/usecases/reset_password_with_code.dart';
import '../../domain/validation/password_recovery_rules.dart';
import 'password_recovery_event.dart';
import 'password_recovery_state.dart';

/// Recuperacion de contrasena por email (`/auth/password-recovery/*`).
///
/// Factory con alcance de la ruta: al salir de la pantalla se cierra y una
/// respuesta tardia ya no cambia nada. No toca `AuthBloc` ni la sesion: no
/// crea sesiones, no guarda tokens y no llama a `POST /auth/logout` (el
/// backend ya revoca todas las sesiones al confirmar el reset).
///
/// - Nunca reintenta solo ni encadena solicitudes.
/// - La espera de 60 segundos entre codigos es una ayuda de la interfaz con
///   el reloj local; el backend aplica sus propios cupos y puede descartar
///   una solicitud respondiendo igual (202).
/// - Un reset sin respuesta confirmada (sin conexion, timeout, 5xx o
///   respuesta ilegible) pudo aplicarse: el formulario queda bloqueado para
///   no enviarlo dos veces, y las salidas son probar el login o pedir otro
///   codigo. Los mensajes no afirman que la contrasena cambio ni que no.
///
/// El codigo y las contrasenas no se guardan en el estado.
class PasswordRecoveryBloc
    extends Bloc<PasswordRecoveryEvent, PasswordRecoveryState> {
  PasswordRecoveryBloc({
    required RequestPasswordRecovery requestPasswordRecovery,
    required ResetPasswordWithCode resetPasswordWithCode,
    DateTime Function()? clock,
  }) : _requestCode = requestPasswordRecovery,
       _resetPassword = resetPasswordWithCode,
       _now = clock ?? DateTime.now,
       super(const PasswordRecoveryState()) {
    on<PasswordRecoveryCodeRequested>(_onCodeRequested);
    on<PasswordRecoveryExistingCodeSelected>(_onExistingCodeSelected);
    on<PasswordRecoveryCodeResendRequested>(_onCodeResendRequested);
    on<PasswordRecoveryResetSubmitted>(_onResetSubmitted);
    on<PasswordRecoveryEmailChangeRequested>(_onEmailChangeRequested);
  }

  final RequestPasswordRecovery _requestCode;
  final ResetPasswordWithCode _resetPassword;
  final DateTime Function() _now;

  /// A partir de esta cantidad de codigos pedidos se sugiere esperar: el
  /// backend descarta en silencio las solicitudes que superan sus cupos.
  static const int manyRequestsThreshold = 3;

  static const String codeRequestedMessage =
      'Si existe una cuenta con ese correo, recibirás un código para '
      'recuperar tu contraseña. Puede tardar unos minutos: revisa también la '
      'carpeta de spam.';
  static const String codeResentMessage =
      'Si existe una cuenta con ese correo, recibirás un código nuevo. Usa el '
      'del correo más reciente: cuando llega, reemplaza a los anteriores.';
  static const String manyRequestsHint =
      'Ya pediste varios códigos. Por seguridad hay un límite de solicitudes '
      'y las que lo superan no envían correo: si no llega ninguno, revisa la '
      'carpeta de spam y espera un rato antes de pedir otro.';
  static const String recentRequestMessage =
      'Hace poco pediste un código para este correo. Revisa tu correo '
      '(también la carpeta de spam); podrás pedir otro cuando se habilite el '
      'reenvío.';
  static const String requestUncertainMessage =
      'No pudimos confirmar que recibimos tu solicitud. Puedes volver a '
      'intentarlo: si la anterior llegó, no se enviará otro código antes de '
      'un minuto. Si ya recibiste un código, puedes usarlo.';
  static const String requestRejectedMessage =
      'No se pudo enviar la solicitud. Inténtalo de nuevo más tarde.';

  /// El backend responde lo mismo a un codigo que la misma solicitud ya
  /// consumio: si la conexion se corta despues de aplicar el cambio, el
  /// navegador puede reenviar el POST por su cuenta (visto en Chrome) y ese
  /// segundo intento recibe este 400. Por eso el aviso no afirma que la
  /// contrasena no cambio.
  static const String invalidCodeMessage =
      'El código es incorrecto o venció. Revísalo o pide otro y usa el del '
      'correo más reciente.\n\nSi estás seguro de que el código era '
      'correcto, la contraseña pudo cambiar igual (por ejemplo, si la '
      'conexión falló): prueba iniciar sesión con la contraseña nueva.';
  static const String resetUncertainMessage =
      'No pudimos confirmar si tu contraseña cambió: la solicitud pudo no '
      'aplicarse, aplicarse o seguir procesándose. Para no enviarla dos '
      'veces, el formulario queda bloqueado.\n\nPrueba iniciar sesión con la '
      'contraseña nueva; si no funciona, con la anterior. Si ninguna '
      'funciona, pide otro código: el que usaste puede ya no servir.';
  static const String resetRejectedMessage =
      'No se pudo cambiar la contraseña. Inténtalo de nuevo más tarde.';

  Future<void> _onCodeRequested(
    PasswordRecoveryCodeRequested event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    if (state.isBusy || state.isCompleted) {
      return;
    }

    final email = event.email.trim();
    final validationError = PasswordRecoveryRules.validateEmail(email);
    if (validationError != null) {
      emit(
        _result(
          status: PasswordRecoveryStatus.rejected,
          message: validationError,
        ),
      );
      return;
    }

    final base = _forEmail(email);

    // La app ya pidio un codigo para este correo hace menos de un minuto (o
    // el backend pidio esperar): pasa al paso 2 sin otra solicitud.
    if (base.requestBlockedAfter(_now()) != null) {
      emit(
        _result(
          from: base,
          step: PasswordRecoveryStep.code,
          status: PasswordRecoveryStatus.idle,
          message: recentRequestMessage,
        ),
      );
      return;
    }

    await _request(base, emit);
  }

  void _onExistingCodeSelected(
    PasswordRecoveryExistingCodeSelected event,
    Emitter<PasswordRecoveryState> emit,
  ) {
    if (state.isBusy || state.isCompleted) {
      return;
    }

    final email = event.email.trim();
    final validationError = PasswordRecoveryRules.validateEmail(email);
    if (validationError != null) {
      emit(
        _result(
          status: PasswordRecoveryStatus.rejected,
          message: validationError,
        ),
      );
      return;
    }

    emit(
      _result(
        from: _forEmail(email),
        step: PasswordRecoveryStep.code,
        status: PasswordRecoveryStatus.idle,
        message: '',
      ),
    );
  }

  Future<void> _onCodeResendRequested(
    PasswordRecoveryCodeResendRequested event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    if (state.step != PasswordRecoveryStep.code || state.isBusy) {
      return;
    }

    // El boton ya esta deshabilitado: esto cubre un toque que llego justo
    // al vencer la espera.
    if (state.requestBlockedAfter(_now()) != null) {
      return;
    }

    await _request(state, emit);
  }

  /// Una sola solicitud, sin reintentos.
  Future<void> _request(
    PasswordRecoveryState base,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    emit(
      base.copyWith(status: PasswordRecoveryStatus.requestingCode, message: ''),
    );

    final result = await _requestCode(email: base.email);

    switch (result) {
      case Success<void>():
        final requestCount = state.requestCount + 1;
        final message = requestCount == 1
            ? codeRequestedMessage
            : codeResentMessage;
        emit(
          _result(
            step: PasswordRecoveryStep.code,
            status: PasswordRecoveryStatus.codeRequested,
            message: requestCount >= manyRequestsThreshold
                ? '$message\n\n$manyRequestsHint'
                : message,
            requestCount: requestCount,
            requestAvailableAt: _later(
              state.requestAvailableAt,
              _now().add(PasswordRecoveryRules.resendInterval),
            ),
            // Un codigo nuevo aceptado: el reset anterior sin confirmar ya no
            // impide usar el formulario.
            hasUnconfirmedReset: false,
          ),
        );
      case FailureResult<void>(:final failure):
        emit(_requestFailureState(failure));
    }
  }

  PasswordRecoveryState _requestFailureState(Failure failure) {
    if (failure is ValidationFailure) {
      return _result(
        status: PasswordRecoveryStatus.rejected,
        message: failure.message,
      );
    }

    if (failure is ServerFailure && failure.statusCode == 429) {
      final retryAfter = failure.retryAfter;
      return _result(
        status: PasswordRecoveryStatus.rateLimited,
        message: _rateLimitedMessage(retryAfter),
        requestAvailableAt: retryAfter == null || retryAfter <= Duration.zero
            ? null
            : _later(state.requestAvailableAt, _now().add(retryAfter)),
      );
    }

    if (_isDefiniteRejection(failure)) {
      return _result(
        status: PasswordRecoveryStatus.rejected,
        message: requestRejectedMessage,
      );
    }

    // 5xx, sin conexion, timeout, respuesta ilegible o error inesperado. Los
    // mensajes tecnicos del cliente HTTP no se muestran.
    return _result(
      status: PasswordRecoveryStatus.requestUncertain,
      message: requestUncertainMessage,
    );
  }

  Future<void> _onResetSubmitted(
    PasswordRecoveryResetSubmitted event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    if (state.step != PasswordRecoveryStep.code || state.isResetLocked) {
      return;
    }

    final blockedUntil = state.resetBlockedUntil;
    final now = _now();
    if (blockedUntil != null && now.isBefore(blockedUntil)) {
      emit(
        _result(
          status: PasswordRecoveryStatus.rateLimited,
          message: _rateLimitedMessage(blockedUntil.difference(now)),
        ),
      );
      return;
    }

    final validationError = PasswordRecoveryRules.validateReset(
      code: event.code,
      newPassword: event.newPassword,
      confirmation: event.confirmation,
    );
    if (validationError != null) {
      emit(
        _result(
          status: PasswordRecoveryStatus.rejected,
          message: validationError,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        status: PasswordRecoveryStatus.resetting,
        message: '',
        clearResetBlockedUntil: true,
      ),
    );

    final result = await _resetPassword(
      email: state.email,
      code: event.code,
      newPassword: event.newPassword,
    );

    switch (result) {
      case Success<void>():
        emit(
          _result(
            step: PasswordRecoveryStep.completed,
            status: PasswordRecoveryStatus.succeeded,
            message: '',
          ),
        );
      case FailureResult<void>(:final failure):
        emit(_resetFailureState(failure));
    }
  }

  PasswordRecoveryState _resetFailureState(Failure failure) {
    if (failure is InvalidRecoveryCodeFailure) {
      return _result(
        status: PasswordRecoveryStatus.invalidCode,
        message: invalidCodeMessage,
      );
    }

    if (failure is ValidationFailure) {
      return _result(
        status: PasswordRecoveryStatus.rejected,
        message: failure.message,
      );
    }

    if (failure is ServerFailure && failure.statusCode == 429) {
      final retryAfter = failure.retryAfter;
      return _result(
        status: PasswordRecoveryStatus.rateLimited,
        message: _rateLimitedMessage(retryAfter),
        resetBlockedUntil: retryAfter == null || retryAfter <= Duration.zero
            ? null
            : _now().add(retryAfter),
      );
    }

    if (_isDefiniteRejection(failure)) {
      return _result(
        status: PasswordRecoveryStatus.rejected,
        message: resetRejectedMessage,
      );
    }

    // Ningun 5xx es definitivo (un 502/504 de un proxy puede llegar con el
    // reset ya aplicado), y sin respuesta no se sabe nada.
    return _result(
      status: PasswordRecoveryStatus.resetUncertain,
      message: resetUncertainMessage,
      hasUnconfirmedReset: true,
    );
  }

  void _onEmailChangeRequested(
    PasswordRecoveryEmailChangeRequested event,
    Emitter<PasswordRecoveryState> emit,
  ) {
    if (state.step != PasswordRecoveryStep.code || state.isBusy) {
      return;
    }

    emit(
      _result(
        step: PasswordRecoveryStep.email,
        status: PasswordRecoveryStatus.idle,
        message: '',
      ),
    );
  }

  /// Estado base para [email]. Si es otra cuenta, no hereda la espera, el
  /// contador ni el bloqueo de un reset sin confirmar del correo anterior.
  PasswordRecoveryState _forEmail(String email) {
    final sameAccount =
        PasswordRecoveryRules.normalizeEmail(email) ==
        PasswordRecoveryRules.normalizeEmail(state.email);
    if (sameAccount) {
      return state.copyWith(email: email);
    }

    return state.copyWith(
      email: email,
      requestCount: 0,
      clearRequestAvailableAt: true,
      clearResetBlockedUntil: true,
      hasUnconfirmedReset: false,
    );
  }

  PasswordRecoveryState _result({
    PasswordRecoveryState? from,
    PasswordRecoveryStep? step,
    required PasswordRecoveryStatus status,
    required String message,
    int? requestCount,
    DateTime? requestAvailableAt,
    DateTime? resetBlockedUntil,
    bool? hasUnconfirmedReset,
  }) {
    final base = from ?? state;
    return base.copyWith(
      step: step,
      status: status,
      message: message,
      requestCount: requestCount,
      requestAvailableAt: requestAvailableAt,
      resetBlockedUntil: resetBlockedUntil,
      hasUnconfirmedReset: hasUnconfirmedReset,
      resultVersion: base.resultVersion + 1,
    );
  }

  /// El backend rechazo la request antes de aplicar nada: los 4xx. 401 y 403
  /// no estan en el contrato de estas rutas publicas, pero tambien son
  /// rechazos.
  static bool _isDefiniteRejection(Failure failure) {
    return failure is UnauthorizedFailure ||
        failure is PermissionDeniedFailure ||
        (failure is ServerFailure && failure.statusCode < 500);
  }

  static DateTime _later(DateTime? current, DateTime candidate) {
    if (current == null || candidate.isAfter(current)) {
      return candidate;
    }

    return current;
  }

  /// Sin `Retry-After` legible (Flutter Web: el backend no lo expone por
  /// CORS) no se inventa una espera exacta.
  static String _rateLimitedMessage(Duration? wait) {
    const prefix = 'Demasiados intentos.';
    if (wait == null || wait <= Duration.zero) {
      return '$prefix Espera unos minutos antes de volver a intentarlo.';
    }

    return '$prefix Vuelve a intentarlo en ${describeWait(wait)}.';
  }

  /// `45 segundos`, `1 minuto`, `13 minutos` (redondeado hacia arriba).
  static String describeWait(Duration wait) {
    if (wait.inSeconds < 60) {
      final seconds = wait.inSeconds < 1 ? 1 : wait.inSeconds;
      return seconds == 1 ? '1 segundo' : '$seconds segundos';
    }

    final minutes = (wait.inSeconds / 60).ceil();
    return minutes == 1 ? '1 minuto' : '$minutes minutos';
  }
}
