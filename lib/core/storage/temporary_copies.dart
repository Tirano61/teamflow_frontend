import 'temporary_copies_io.dart'
    if (dart.library.js_interop) 'temporary_copies_web.dart'
    as platform;

/// Copias de archivos que el selector o la recepcion de contenido compartido
/// dejan en el almacenamiento temporal de la app.
///
/// El contenido se sube (y se reintenta) desde memoria, asi que la copia sobra
/// en cuanto se leyo o se descarto. En Android la crea `file_picker` en
/// `cache/file_picker/<milisegundos>/` y `receive_sharing_intent` en `cache/`;
/// en iOS, `file_picker` en `tmp/`. En Web y escritorio no hay copias: la ruta,
/// si existe, es la del archivo del usuario.
abstract class TemporaryCopies {
  /// Borra las copias de [paths]. Una ruta que no este exactamente donde los
  /// plugins dejan sus copias se ignora: puede ser el archivo original. Nunca
  /// lanza.
  Future<void> delete(Iterable<String?> paths);

  /// Borra las copias del selector que quedaron de ejecuciones anteriores.
  /// Nunca lanza.
  Future<void> deletePickerLeftovers();
}

/// Implementacion de la plataforma actual.
TemporaryCopies createPlatformTemporaryCopies() =>
    platform.createTemporaryCopies();
