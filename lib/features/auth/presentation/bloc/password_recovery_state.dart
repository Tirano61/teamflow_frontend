/// Paso visible del flujo.
enum PasswordRecoveryStep {
  /// Paso 1: correo para pedir el codigo.
  email,

  /// Paso 2: codigo, contrasena nueva y confirmacion.
  code,

  /// Contrasena cambiada: solo queda volver al login.
  completed,
}

enum PasswordRecoveryStatus {
  /// Sin resultado que mostrar.
  idle,

  /// `POST /auth/password-recovery/request` en curso (primera solicitud o
  /// reenvio): bloquea otra solicitud.
  requestingCode,

  /// El backend acepto la solicitud (202 generico). No confirma que la cuenta
  /// exista ni que el correo haya salido.
  codeRequested,

  /// La solicitud no tuvo respuesta confirmada (sin conexion, timeout, 5xx o
  /// respuesta ilegible). Se puede volver a pedir a mano: el backend no emite
  /// dos codigos para la misma cuenta en menos de 60 segundos.
  requestUncertain,

  /// `POST /auth/password-recovery/reset` en curso: bloquea otro envio y la
  /// salida de la pantalla.
  resetting,

  /// 400 `Invalid or expired recovery code`. El backend no dice la causa.
  invalidCode,

  /// El backend rechazo la request sin cambiar nada (validacion, contrasena
  /// igual a la actual, otro 4xx) o los datos no pasaron la validacion
  /// local.
  rejected,

  /// 429. Si se conoce `Retry-After`, la accion queda bloqueada hasta
  /// entonces.
  rateLimited,

  /// No se sabe si la contrasena cambio (sin conexion, timeout, 5xx o
  /// respuesta ilegible): el backend pudo aplicarlo. El formulario queda
  /// bloqueado y no se reintenta solo; las salidas son probar el login o
  /// pedir otro codigo.
  resetUncertain,

  /// 200: contrasena cambiada y sesiones revocadas por el backend.
  succeeded,
}

/// Estado del flujo de recuperacion.
///
/// Nunca guarda el codigo ni las contrasenas: solo el correo, que hace falta
/// en los dos pasos y para volver al login.
class PasswordRecoveryState {
  const PasswordRecoveryState({
    this.step = PasswordRecoveryStep.email,
    this.status = PasswordRecoveryStatus.idle,
    this.email = '',
    this.message = '',
    this.requestCount = 0,
    this.requestAvailableAt,
    this.resetBlockedUntil,
    this.hasUnconfirmedReset = false,
    this.resultVersion = 0,
  });

  final PasswordRecoveryStep step;
  final PasswordRecoveryStatus status;

  /// Correo del paso 2 (recortado), tal como lo escribio el usuario.
  final String email;

  /// Mensaje para el usuario del ultimo resultado. Vacio si no hay nada que
  /// mostrar. Nunca incluye codigos ni contrasenas.
  final String message;

  /// Solicitudes aceptadas (202) para [email] en este flujo.
  final int requestCount;

  /// Antes de este momento la app no envia otra solicitud para [email]: 60
  /// segundos desde la ultima aceptada, o el `Retry-After` de un 429 si es
  /// mayor. Es una ayuda de la interfaz con el reloj local; el backend aplica
  /// sus propios limites y puede descartar una solicitud en silencio.
  final DateTime? requestAvailableAt;

  /// `Retry-After` de un 429 del reset, si se pudo leer.
  final DateTime? resetBlockedUntil;

  /// Un reset de [email] quedo sin respuesta confirmada: el backend pudo
  /// aplicarlo y consumir el codigo. Mientras siga asi el formulario no
  /// admite otro envio, aunque cambie [status] (por ejemplo, un reenvio que
  /// falla). Se limpia solo cuando el backend acepta pedir un codigo nuevo
  /// para [email] o el usuario pasa a otro correo.
  final bool hasUnconfirmedReset;

  /// Cambia con cada resultado, para que la pantalla reaccione una sola vez.
  final int resultVersion;

  bool get isRequestingCode => status == PasswordRecoveryStatus.requestingCode;

  bool get isResetting => status == PasswordRecoveryStatus.resetting;

  bool get isBusy => isRequestingCode || isResetting;

  bool get isCompleted => step == PasswordRecoveryStep.completed;

  /// El formulario del paso 2 no admite otro envio.
  bool get isResetLocked => isBusy || hasUnconfirmedReset || isCompleted;

  /// Momento desde el que la app vuelve a ofrecer pedir un codigo, o `null`
  /// si ya puede.
  DateTime? requestBlockedAfter(DateTime now) {
    final availableAt = requestAvailableAt;
    if (availableAt == null || !now.isBefore(availableAt)) {
      return null;
    }

    return availableAt;
  }

  PasswordRecoveryState copyWith({
    PasswordRecoveryStep? step,
    PasswordRecoveryStatus? status,
    String? email,
    String? message,
    int? requestCount,
    DateTime? requestAvailableAt,
    bool clearRequestAvailableAt = false,
    DateTime? resetBlockedUntil,
    bool clearResetBlockedUntil = false,
    bool? hasUnconfirmedReset,
    int? resultVersion,
  }) {
    return PasswordRecoveryState(
      step: step ?? this.step,
      status: status ?? this.status,
      email: email ?? this.email,
      message: message ?? this.message,
      requestCount: requestCount ?? this.requestCount,
      requestAvailableAt: clearRequestAvailableAt
          ? null
          : requestAvailableAt ?? this.requestAvailableAt,
      resetBlockedUntil: clearResetBlockedUntil
          ? null
          : resetBlockedUntil ?? this.resetBlockedUntil,
      hasUnconfirmedReset: hasUnconfirmedReset ?? this.hasUnconfirmedReset,
      resultVersion: resultVersion ?? this.resultVersion,
    );
  }
}
