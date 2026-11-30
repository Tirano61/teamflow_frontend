import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'credential_storage.dart';
import 'serial_task_queue.dart';

CredentialStorage createCredentialStorage() =>
    WebLocalStorageCredentialStorage();

/// Credenciales en `window.localStorage`.
///
/// **Riesgo**: `localStorage` es legible por cualquier script del origen. Un
/// XSS puede robar el Refresh Token y mantener la sesion hasta que se revoque.
/// No equivale a una cookie `HttpOnly` (que el JavaScript no puede leer). Se
/// usa como solucion transitoria de desarrollo; el reemplazo previsto es una
/// cookie `HttpOnly` emitida por el backend, que solo cambia esta clase.
///
/// `localStorage` es compartido por todas las pestanas del origen:
/// - [externalChanges] emite cuando otra pestana escribe o borra una clave
///   (evento `storage`, que el navegador no envia a la pestana que escribio);
/// - [synchronized] usa la Web Locks API para que dos pestanas no roten el
///   mismo Refresh Token a la vez.
class WebLocalStorageCredentialStorage implements CredentialStorage {
  WebLocalStorageCredentialStorage() {
    web.window.addEventListener('storage', _onStorageEvent.toJS);
  }

  /// Clave emitida cuando otra pestana vacio todo el `localStorage`.
  static const String allKeys = '*';

  final StreamController<String> _externalChanges =
      StreamController<String>.broadcast();
  final SerialTaskQueue _localLocks = SerialTaskQueue();

  late final bool _hasWebLocks = (web.window.navigator as JSObject).has(
    'locks',
  );

  web.Storage get _localStorage => web.window.localStorage;

  @override
  Future<String?> read(String key) async => _localStorage.getItem(key);

  @override
  Future<void> write(String key, String value) async {
    _localStorage.setItem(key, value);
  }

  @override
  Future<void> delete(String key) async {
    _localStorage.removeItem(key);
  }

  @override
  bool get isShared => true;

  @override
  Stream<String> get externalChanges => _externalChanges.stream;

  @override
  bool get coordinatesInstances => _hasWebLocks;

  @override
  Future<T> synchronized<T>(String lockName, Future<T> Function() action) {
    if (!_hasWebLocks) {
      return _localLocks.run(action);
    }

    final completer = Completer<T>();

    // El navegador concede el lock (exclusivo por defecto) y lo retiene hasta
    // que se resuelve la promesa que devuelve el callback. Si la pestana se
    // cierra, lo libera solo.
    JSPromise<JSAny?> onGranted(JSAny? lock) {
      return () async {
        try {
          completer.complete(await action());
        } catch (error, stackTrace) {
          completer.completeError(error, stackTrace);
        }
      }().toJS;
    }

    web.window.navigator.locks
        .request(lockName, onGranted.toJS)
        .toDart
        .then<void>(
          (_) {},
          onError: (Object error) {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('No se pudo obtener el lock $lockName.'),
              );
            }
          },
        );

    return completer.future;
  }

  void _onStorageEvent(web.Event event) {
    final storageEvent = event as web.StorageEvent;
    final key = storageEvent.key;

    // `key == null` es un `localStorage.clear()` de otra pestana.
    _externalChanges.add(key ?? allKeys);
  }
}
