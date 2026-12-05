sealed class PasswordRecoveryEvent {
  const PasswordRecoveryEvent();
}

/// Paso 1: pedir un codigo para [email].
class PasswordRecoveryCodeRequested extends PasswordRecoveryEvent {
  const PasswordRecoveryCodeRequested({required this.email});

  final String email;
}

/// Paso 1: el usuario ya tiene un codigo para [email] (por ejemplo, volvio al
/// flujo despues de pedirlo). Pasa al paso 2 sin otra solicitud.
class PasswordRecoveryExistingCodeSelected extends PasswordRecoveryEvent {
  const PasswordRecoveryExistingCodeSelected({required this.email});

  final String email;
}

/// Paso 2: pedir otro codigo para el mismo correo.
class PasswordRecoveryCodeResendRequested extends PasswordRecoveryEvent {
  const PasswordRecoveryCodeResendRequested();
}

/// Paso 2: cambiar la contrasena con el codigo.
///
/// El codigo y las contrasenas solo viven en este evento mientras dura la
/// request: el estado no los guarda y el `toString` por defecto no muestra
/// campos.
class PasswordRecoveryResetSubmitted extends PasswordRecoveryEvent {
  const PasswordRecoveryResetSubmitted({
    required this.code,
    required this.newPassword,
    required this.confirmation,
  });

  final String code;
  final String newPassword;
  final String confirmation;
}

/// Paso 2: volver al paso 1 para corregir el correo.
class PasswordRecoveryEmailChangeRequested extends PasswordRecoveryEvent {
  const PasswordRecoveryEmailChangeRequested();
}
