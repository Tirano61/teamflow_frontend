enum RegistrationStatus {
  /// Formulario listo para enviar.
  idle,

  /// `POST /auth/register` en curso: bloquea nuevos envios.
  submitting,

  /// Cuenta creada. Sigue el login con `POST /auth/session/login`.
  succeeded,

  /// El correo ya pertenece a una cuenta.
  emailAlreadyRegistered,

  /// El backend rechazo la request (4xx: datos invalidos, rate limiting) y no
  /// creo la cuenta. Se puede corregir o reintentar.
  rejected,

  /// No se sabe si la cuenta se creo: cualquier 5xx (incluido el 500), sin
  /// conexion, timeout o respuesta ilegible. No se reintenta solo.
  outcomeUnknown,
}

class RegistrationState {
  const RegistrationState({
    this.status = RegistrationStatus.idle,
    this.message = '',
    this.registeredEmail = '',
  });

  final RegistrationStatus status;

  /// Mensaje para el usuario del ultimo resultado. Vacio si no hay nada que
  /// mostrar.
  final String message;

  /// Email de la cuenta creada, como lo guardo el backend (normalizado).
  final String registeredEmail;

  bool get isSubmitting => status == RegistrationStatus.submitting;

  bool get isSucceeded => status == RegistrationStatus.succeeded;

  RegistrationState copyWith({
    RegistrationStatus? status,
    String? message,
    String? registeredEmail,
  }) {
    return RegistrationState(
      status: status ?? this.status,
      message: message ?? this.message,
      registeredEmail: registeredEmail ?? this.registeredEmail,
    );
  }
}
