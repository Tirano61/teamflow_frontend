sealed class RegistrationEvent {
  const RegistrationEvent();
}

/// El usuario confirmo el formulario de registro.
///
/// La contrasena solo vive en memoria mientras dura la request: no se guarda
/// ni se registra en logs (el `toString` por defecto no muestra campos).
class RegistrationSubmitted extends RegistrationEvent {
  const RegistrationSubmitted({
    required this.fullName,
    required this.email,
    required this.password,
    required this.passwordConfirmation,
  });

  final String fullName;
  final String email;
  final String password;
  final String passwordConfirmation;
}
