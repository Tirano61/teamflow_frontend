/// Reglas del nombre de una organizacion al renombrarla.
///
/// Son las de `UpdateOrganizationDto` en el backend: string obligatorio, sin
/// restriccion de caracteres, entre [minLength] y [maxLength] caracteres
/// contados despues de recortar los espacios exteriores. El backend sigue
/// siendo quien decide (400 si no se cumplen); aca solo se evita enviar un
/// nombre que va a rechazar.
class OrganizationNameRules {
  const OrganizationNameRules._();

  static const int minLength = 2;
  static const int maxLength = 120;

  /// Nombre tal como se envia: sin espacios exteriores.
  static String normalize(String raw) => raw.trim();

  /// Motivo por el que [raw] no es un nombre valido, o `null` si lo es.
  static String? validate(String raw) {
    final name = normalize(raw);

    if (name.isEmpty) {
      return 'El nombre de la organizacion es obligatorio.';
    }

    if (name.length < minLength) {
      return 'El nombre debe tener al menos $minLength caracteres.';
    }

    if (name.length > maxLength) {
      return 'El nombre puede tener como maximo $maxLength caracteres.';
    }

    return null;
  }
}
