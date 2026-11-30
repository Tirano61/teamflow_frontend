import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'credential_storage.dart';
import 'serial_task_queue.dart';

CredentialStorage createCredentialStorage() => SecureCredentialStorage();

/// Credenciales en el almacenamiento seguro del sistema (Android Keystore /
/// Keychain de iOS).
///
/// Las escrituras y borrados se serializan: un `delete` pedido despues de un
/// `write` siempre se aplica despues, aunque el canal de plataforma sea
/// asincrono.
class SecureCredentialStorage implements CredentialStorage {
  SecureCredentialStorage({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Valores por defecto de la version 10: AES-GCM con la clave
            // envuelta por RSA-OAEP del Android Keystore. Si los datos no se
            // pueden descifrar (por ejemplo, tras restaurar un backup en otro
            // dispositivo) se borran en lugar de fallar.
            aOptions: AndroidOptions(),
            // Solo este dispositivo: no se copia a otros por iCloud Keychain
            // ni por backups cifrados.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;
  final SerialTaskQueue _writes = SerialTaskQueue();
  final SerialTaskQueue _locks = SerialTaskQueue();

  @override
  Future<String?> read(String key) =>
      _writes.run(() => _storage.read(key: key));

  @override
  Future<void> write(String key, String value) =>
      _writes.run(() => _storage.write(key: key, value: value));

  @override
  Future<void> delete(String key) =>
      _writes.run(() => _storage.delete(key: key));

  @override
  bool get isShared => false;

  @override
  Stream<String> get externalChanges => const Stream<String>.empty();

  @override
  bool get coordinatesInstances => true;

  /// Una sola instancia de la app por dispositivo: alcanza con serializar.
  @override
  Future<T> synchronized<T>(String lockName, Future<T> Function() action) =>
      _locks.run(action);
}
