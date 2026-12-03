enum PasswordChangeStatus {
  /// Formulario listo para enviar.
  idle,

  /// `POST /me/password` en curso: bloquea nuevos envios.
  submitting,

  /// El backend rechazo la request sin cambiar nada (contrasena actual
  /// incorrecta, contrasena nueva invalida o igual a la actual) o los datos
  /// no pasaron la validacion local. La sesion sigue valida.
  rejected,

  /// 429: demasiados intentos. Los envios quedan bloqueados hasta
  /// `retryBlockedUntil`, si el backend informo la espera.
  rateLimited,

  /// 409: la contrasena cambio por otra request. Se vuelve al login.
  conflict,

  /// No se sabe si la contrasena cambio (sin conexion, timeout, 5xx o
  /// respuesta ilegible). No se reintenta solo: hay que comprobar la sesion.
  outcomeUnknown,

  /// Comprobando la sesion despues de un resultado incierto.
  checkingOutcome,

  /// La comprobacion encontro la sesion valida: el cambio no se aplico. Se
  /// puede volver a intentar.
  outcomeNotApplied,

  /// La sesion ya no es valida (401). La vuelta al login la resuelve el flujo
  /// de sesion de `AuthBloc`.
  sessionLost,

  /// Contrasena cambiada. La sesion local ya se cerro y `AuthBloc` vuelve al
  /// login.
  succeeded,
}

class PasswordChangeState {
  const PasswordChangeState({
    this.status = PasswordChangeStatus.idle,
    this.message = '',
    this.retryBlockedUntil,
    this.resultVersion = 0,
  });

  final PasswordChangeStatus status;

  /// Mensaje para el usuario del ultimo resultado. Nunca incluye contrasenas.
  final String message;

  /// Hasta cuando no se envia otro intento despues de un 429.
  final DateTime? retryBlockedUntil;

  /// Cambia con cada resultado, para limpiar el formulario una sola vez.
  final int resultVersion;

  bool get isSubmitting => status == PasswordChangeStatus.submitting;

  bool get isCheckingOutcome => status == PasswordChangeStatus.checkingOutcome;

  /// El formulario no admite envios: hay una request en curso, el resultado
  /// anterior hay que comprobarlo primero, o la sesion ya termino.
  bool get isLocked =>
      isSubmitting ||
      isCheckingOutcome ||
      status == PasswordChangeStatus.outcomeUnknown ||
      status == PasswordChangeStatus.conflict ||
      status == PasswordChangeStatus.sessionLost ||
      status == PasswordChangeStatus.succeeded;

  PasswordChangeState copyWith({
    PasswordChangeStatus? status,
    String? message,
    DateTime? retryBlockedUntil,
    bool clearRetryBlockedUntil = false,
    int? resultVersion,
  }) {
    return PasswordChangeState(
      status: status ?? this.status,
      message: message ?? this.message,
      retryBlockedUntil: clearRetryBlockedUntil
          ? null
          : retryBlockedUntil ?? this.retryBlockedUntil,
      resultVersion: resultVersion ?? this.resultVersion,
    );
  }
}
