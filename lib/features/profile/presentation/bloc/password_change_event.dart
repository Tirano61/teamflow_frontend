sealed class PasswordChangeEvent {
  const PasswordChangeEvent();
}

/// Enviar el formulario (`POST /me/password`).
///
/// Las contrasenas solo viven en este evento mientras se procesa: el bloc no
/// las guarda en su estado. `toString` no las incluye.
class PasswordChangeSubmitted extends PasswordChangeEvent {
  const PasswordChangeSubmitted({
    required this.currentPassword,
    required this.newPassword,
    required this.confirmation,
  });

  final String currentPassword;
  final String newPassword;
  final String confirmation;

  @override
  String toString() => 'PasswordChangeSubmitted(<redacted>)';
}

/// Despues de un resultado incierto: comprobar si la sesion sigue valida
/// (`GET /me/profile`) para saber si el cambio se aplico.
class PasswordChangeOutcomeCheckRequested extends PasswordChangeEvent {
  const PasswordChangeOutcomeCheckRequested();
}
