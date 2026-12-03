import '../../../auth/domain/validation/registration_rules.dart';

/// Reglas del perfil propio y del cambio de contrasena.
///
/// Reproducen `UpdateProfileDto` y `ChangeOwnPasswordDto` del backend para
/// avisar antes de enviar. El backend sigue siendo quien decide: si rechaza
/// algo que aca paso, la UI muestra su 400 traducido.
///
/// Cada validador devuelve el mensaje de error o `null` si el valor es valido.
class ProfileRules {
  const ProfileRules._();

  /// `@MaxLength(100)` de `fullName` en `PATCH /me/profile`.
  static const int fullNameMaxLength = 100;

  /// Caracteres de control (saltos de linea, tabulaciones, NUL): el backend
  /// los rechaza en `fullName`.
  static final RegExp _controlCharacter = RegExp(r'\p{Cc}', unicode: true);

  /// Nombre tal como lo guarda el backend: sin espacios exteriores.
  static String normalizeFullName(String value) => value.trim();

  static String? validateFullName(String? value) {
    final fullName = normalizeFullName(value ?? '');
    if (fullName.isEmpty) {
      return 'Ingresa tu nombre completo.';
    }

    if (RegistrationRules.validatorLength(fullName) > fullNameMaxLength) {
      return 'Debe tener como máximo $fullNameMaxLength caracteres.';
    }

    if (_controlCharacter.hasMatch(fullName)) {
      return 'No puede contener saltos de línea ni tabulaciones.';
    }

    return null;
  }

  /// La contrasena actual solo es obligatoria: no se le aplica la politica de
  /// complejidad (debe aceptar cualquier contrasena vigente).
  static String? validateCurrentPassword(String? value) {
    if ((value ?? '').isEmpty) {
      return 'Ingresa tu contraseña actual.';
    }

    return null;
  }

  /// Mismas reglas que el registro (`IsAccountPassword` en el backend) y
  /// distinta de la actual.
  static String? validateNewPassword(String? currentPassword, String? value) {
    final error = RegistrationRules.validatePassword(value);
    if (error != null) {
      return error;
    }

    if (value == currentPassword) {
      return 'La contraseña nueva debe ser distinta de la actual.';
    }

    return null;
  }

  static String? validateNewPasswordConfirmation(
    String? newPassword,
    String? confirmation,
  ) {
    if ((confirmation ?? '').isEmpty) {
      return 'Repite la contraseña nueva.';
    }

    if (confirmation != newPassword) {
      return 'Las contraseñas nuevas no coinciden.';
    }

    return null;
  }

  /// Primer error del formulario de contrasena, o `null` si todo es valido.
  static String? validatePasswordChange({
    required String currentPassword,
    required String newPassword,
    required String confirmation,
  }) {
    return validateCurrentPassword(currentPassword) ??
        validateNewPassword(currentPassword, newPassword) ??
        validateNewPasswordConfirmation(newPassword, confirmation);
  }
}
