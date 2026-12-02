enum RegistrationStatus {
  /// Formulario listo para enviar.
  idle,

  /// `POST /auth/register` en curso: bloquea nuevos envios.
  submitting,

  /// Cuenta creada. Sigue el login con `POST /auth/session/login`.
  succeeded,

  /// El correo ya pertenece a una cuenta.
  emailAlreadyRegistered,

  /// El backend respondio y no creo la cuenta (datos invalidos, rate limiting,
  /// error 500). Se puede corregir o reintentar.
  rejected,

  /// No se sabe si la cuenta se creo: sin conexion, timeout, respuesta
  /// ilegible o un 5xx que pudo venir de un proxy. No se reintenta solo.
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
