import '../../../auth/domain/validation/registration_rules.dart';

/// Reglas del texto y de los adjuntos de los mensajes de una discussion.
///
/// Las del texto reproducen el `@MaxLength(4000)` del backend, comun al mensaje inicial, al
/// mensaje nuevo, al texto de un adjunto y a la edicion. El backend sigue
/// siendo quien decide; aca solo se evita enviar algo que va a rechazar.
class DiscussionMessageRules {
  const DiscussionMessageRules._();

  static const int contentMaxLength = 4000;

  /// Limite por archivo del backend: el valor por defecto de
  /// `WORKSPACE_ATTACHMENT_MAX_FILE_SIZE_BYTES`. El backend no lo informa: si se
  /// configura otro, hay que cambiarlo tambien aca.
  static const int attachmentMaxBytes = 25 * 1024 * 1024;

  /// Mensaje de error si [value], sin espacios exteriores, supera el maximo, o
  /// `null` si no. No exige contenido: en un adjunto el texto es opcional.
  static String? validateContentLength(String? value) {
    final content = (value ?? '').trim();
    if (RegistrationRules.validatorLength(content) > contentMaxLength) {
      return 'El texto no puede superar los $contentMaxLength caracteres.';
    }

    return null;
  }

  /// Mensaje de error si un adjunto de [sizeBytes] es demasiado grande, o
  /// `null` si no. El backend tambien rechaza el que mide justo el maximo.
  /// Se controla lo que se va a enviar, no el original de una imagen que se
  /// reduce antes.
  static String? validateAttachmentSize(int sizeBytes) {
    if (sizeBytes >= attachmentMaxBytes) {
      const maxMegabytes = attachmentMaxBytes ~/ (1024 * 1024);
      return 'El archivo es demasiado grande para enviarlo. '
          'El máximo es de $maxMegabytes MB.';
    }

    return null;
  }
}
