import 'credential_storage_io.dart'
    if (dart.library.js_interop) 'credential_storage_web.dart'
    as platform;

/// Almacenamiento de credenciales de autenticacion (Access Token, Refresh
/// Token, identificador de sesion).
///
/// Es el unico punto de la app que toca el mecanismo de persistencia de
/// credenciales; cambiarlo (por ejemplo, a una cookie `HttpOnly` en Web) no
/// requiere tocar BLoCs ni repositorios.
///
/// Garantias por plataforma:
/// - Android / iOS: `flutter_secure_storage` (Android Keystore con AES-GCM;
///   Keychain de iOS con accesibilidad `first_unlock_this_device`, sin
///   sincronizacion a otros dispositivos).
/// - Web: `window.localStorage`. **No es almacenamiento seguro**: cualquier
///   script que corra en el origen (por ejemplo, por un XSS) puede leer los
///   valores. No equivale a una cookie `HttpOnly`. Es una solucion transitoria
///   de desarrollo; ver `docs/auth-sessions.md`.
abstract class CredentialStorage {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);

  /// `true` si otras instancias de la app pueden leer y escribir este mismo
  /// almacenamiento a la vez (pestanas del mismo origen en Web). En Android /
  /// iOS hay una sola instancia y la copia en memoria es la referencia.
  bool get isShared;

  /// Claves modificadas por otra instancia de la app que comparte este
  /// almacenamiento (otra pestana del mismo origen en Web). En Android / iOS
  /// nunca emite: hay una sola instancia.
  Stream<String> get externalChanges;

  /// `true` si [synchronized] excluye tambien a las demas instancias (Web
  /// Locks disponibles). `false` si solo serializa dentro de esta instancia.
  bool get coordinatesInstances;

  /// Ejecuta [action] con exclusion mutua sobre [lockName] entre todas las
  /// instancias de la app que comparten el almacenamiento.
  ///
  /// En Web usa la Web Locks API (`navigator.locks`): el navegador libera el
  /// lock si la pestana se cierra mientras lo tiene. Sin Web Locks (contexto
  /// no seguro, navegador antiguo) y en Android / iOS la exclusion es solo
  /// dentro de esta instancia.
  Future<T> synchronized<T>(String lockName, Future<T> Function() action);
}

/// Implementacion de la plataforma actual.
CredentialStorage createPlatformCredentialStorage() =>
    platform.createCredentialStorage();
