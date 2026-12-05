/// Como termino el flujo de recuperacion.
enum PasswordRecoveryExit {
  /// El usuario volvio al login sin terminar.
  cancelled,

  /// El backend confirmo el cambio de contrasena (200).
  succeeded,

  /// El reset quedo sin respuesta confirmada: la contrasena pudo cambiar.
  outcomeUnknown,
}

/// Resultado de la ruta de recuperacion para el login.
///
/// Viaja en memoria como resultado de `Navigator.pop` (no en la URL). Solo
/// lleva el correo, para precargarlo; nunca el codigo ni contrasenas.
class PasswordRecoveryRouteResult {
  const PasswordRecoveryRouteResult({required this.email, required this.exit});

  final String email;
  final PasswordRecoveryExit exit;
}
