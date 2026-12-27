import '../../../auth/domain/validation/registration_rules.dart';

/// Reglas del texto de los mensajes de una discussion.
///
/// Reproducen el `@MaxLength(4000)` del backend, comun al mensaje inicial, al
/// mensaje nuevo, al texto de un adjunto y a la edicion. El backend sigue
/// siendo quien decide; aca solo se evita enviar un texto que va a rechazar.
class DiscussionMessageRules {
  const DiscussionMessageRules._();

  static const int contentMaxLength = 4000;

  /// Mensaje de error si [value], sin espacios exteriores, supera el maximo, o
  /// `null` si no. No exige contenido: en un adjunto el texto es opcional.
  static String? validateContentLength(String? value) {
    final content = (value ?? '').trim();
    if (RegistrationRules.validatorLength(content) > contentMaxLength) {
      return 'El texto no puede superar los $contentMaxLength caracteres.';
    }

    return null;
  }
}
