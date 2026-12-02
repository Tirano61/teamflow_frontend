/// Reglas del formulario de registro.
///
/// Reproducen `CreateUserDto` del backend (`POST /auth/register`) para avisar
/// antes de enviar. El backend sigue siendo quien decide: si rechaza algo que
/// aca paso, la UI muestra su 400 traducido.
///
/// Cada validador devuelve el mensaje de error o `null` si el valor es valido.
class RegistrationRules {
  const RegistrationRules._();

  /// `@MinLength(6)` / `@MaxLength(50)` del backend.
  static const int passwordMinLength = 6;
  static const int passwordMaxLength = 50;

  /// Mismo patron que `@Matches` en `CreateUserDto.password`, sin cambios: en
  /// la practica pide una mayuscula, una minuscula y un numero o un simbolo
  /// (cualquier caracter que no sea letra, digito ni `_`). El backend lo
  /// evalua sin anclar al inicio (`RegExp.test`), igual que [RegExp.hasMatch].
  static final RegExp _passwordPattern = RegExp(
    r'(?:(?=.*\d)|(?=.*\W+))(?![.\n])(?=.*[A-Z])(?=.*[a-z]).*$',
  );

  /// Chequeo de formato basico (algo@dominio.tld, sin espacios). El backend
  /// valida con `@IsEmail()`, que es mas estricto: si rechaza el correo, la
  /// UI lo informa con el 400.
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? validateFullName(String? value) {
    if ((value ?? '').trim().isEmpty) {
      return 'Ingresa tu nombre completo.';
    }

    return null;
  }

  static String? validateEmail(String? value) {
    final email = (value ?? '').trim();
    if (email.isEmpty) {
      return 'Ingresa tu correo electrónico.';
    }

    if (!_emailPattern.hasMatch(email)) {
      return 'Ingresa un correo electrónico válido.';
    }

    return null;
  }

  /// La contrasena no se recorta: el backend tampoco lo hace.
  static String? validatePassword(String? value) {
    final password = value ?? '';
    if (password.isEmpty) {
      return 'Ingresa una contraseña.';
    }

    final length = _validatorLength(password);
    if (length < passwordMinLength || length > passwordMaxLength) {
      return 'Debe tener entre $passwordMinLength y $passwordMaxLength '
          'caracteres.';
    }

    if (!_passwordPattern.hasMatch(password)) {
      return 'Debe incluir una mayúscula, una minúscula y un número o un '
          'símbolo.';
    }

    return null;
  }

  static String? validatePasswordConfirmation(
    String? password,
    String? confirmation,
  ) {
    if ((confirmation ?? '').isEmpty) {
      return 'Repite la contraseña.';
    }

    if (confirmation != password) {
      return 'Las contraseñas no coinciden.';
    }

    return null;
  }

  /// Primer error del formulario completo, o `null` si todo es valido.
  static String? validateAll({
    required String fullName,
    required String email,
    required String password,
    required String passwordConfirmation,
  }) {
    return validateFullName(fullName) ??
        validateEmail(email) ??
        validatePassword(password) ??
        validatePasswordConfirmation(password, passwordConfirmation);
  }

  /// Longitud como la cuenta `@MinLength`/`@MaxLength` (validator.js
  /// `isLength`): puntos de codigo, sin contar los selectores de variacion
  /// U+FE0E / U+FE0F.
  static int _validatorLength(String value) {
    return value.runes.where((rune) => rune != 0xFE0E && rune != 0xFE0F).length;
  }
}
