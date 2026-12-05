import 'registration_rules.dart';

/// Reglas de la recuperacion de contrasena.
///
/// El correo y la contrasena nueva usan las mismas reglas que el registro y
/// el cambio de contrasena ([RegistrationRules], igual que
/// `IsAccountPassword` en el backend). Solo el codigo es propio de este flujo.
///
/// Cada validador devuelve el mensaje de error o `null` si el valor es valido.
class PasswordRecoveryRules {
  const PasswordRecoveryRules._();

  static const int codeLength = 6;

  /// `^\d{6}$` del backend: seis digitos ASCII, con ceros a la izquierda.
  static final RegExp _codePattern = RegExp(r'^[0-9]{6}$');

  /// Vencimiento del codigo en el backend (`expires_at`).
  static const Duration codeLifetime = Duration(minutes: 10);

  /// Espera minima del backend entre dos codigos de la misma cuenta. En la
  /// app es solo una ayuda: el backend decide en silencio.
  static const Duration resendInterval = Duration(seconds: 60);

  static String? validateEmail(String? value) =>
      RegistrationRules.validateEmail(value);

  static String? validateCode(String? value) {
    final code = value ?? '';
    if (code.isEmpty) {
      return 'Ingresa el código que recibiste por correo.';
    }

    if (!_codePattern.hasMatch(code)) {
      return 'El código tiene $codeLength dígitos.';
    }

    return null;
  }

  static String? validateNewPassword(String? value) =>
      RegistrationRules.validatePassword(value);

  static String? validateNewPasswordConfirmation(
    String? newPassword,
    String? confirmation,
  ) =>
      RegistrationRules.validatePasswordConfirmation(newPassword, confirmation);

  /// Primer error del formulario del reset, o `null` si todo es valido.
  static String? validateReset({
    required String code,
    required String newPassword,
    required String confirmation,
  }) {
    return validateCode(code) ??
        validateNewPassword(newPassword) ??
        validateNewPasswordConfirmation(newPassword, confirmation);
  }

  /// Comparacion de correos como la hace el backend (sin espacios exteriores
  /// y en minusculas), para saber si el usuario cambio de cuenta.
  static String normalizeEmail(String value) => value.trim().toLowerCase();
}
