import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/storage/credential_storage.dart';
import '../models/auth_session_model.dart';
import '../models/pending_session_revocation_model.dart';

/// Persistencia local de la sesion.
///
/// - Credenciales y datos del usuario: [CredentialStorage] (almacenamiento
///   seguro en Android / iOS, `localStorage` en Web), en una sola clave para
///   que cada escritura sea atomica tambien entre pestanas.
/// - Revocaciones pendientes: tambien en [CredentialStorage].
/// - `SharedPreferences` solo se usa para la marca de instalacion y para
///   borrar la sesion del formato antiguo; nunca guarda tokens.
abstract class AuthLocalDataSource {
  /// Se ejecuta una vez al arrancar, antes de leer la sesion.
  Future<void> initialize();

  /// `true` (una sola vez) si al arrancar habia una sesion del formato
  /// antiguo (JWT sin expiracion de `POST /auth/login`). Ya se borro: no se
  /// puede convertir en una sesion nueva sin las credenciales del usuario.
  bool takeLegacySessionDiscarded();

  /// Sesion persistida, o `null` si no hay o esta corrupta (en ese caso se
  /// borra). Lanza si el almacenamiento no se pudo leer.
  Future<AuthSessionModel?> readSession();

  Future<void> saveSession(AuthSessionModel session);

  Future<void> clearSession();

  /// Borra la sesion persistida solo si es [sessionId]. En Web otra pestana
  /// pudo haber guardado otra sesion, que no se toca.
  Future<void> clearSessionIfCurrent(String sessionId);

  /// Otra instancia (pestana) modifico la sesion persistida.
  Stream<void> get externalSessionChanges;

  /// Otras instancias (pestanas) comparten este almacenamiento.
  bool get isShared;

  /// `true` si [synchronizedRefresh] excluye a las demas instancias.
  bool get coordinatesInstances;

  /// Exclusion para renovar credenciales (una renovacion a la vez entre todas
  /// las instancias que comparten el almacenamiento).
  Future<T> synchronizedRefresh<T>(Future<T> Function() action);

  Future<List<PendingSessionRevocationModel>> readPendingRevocations();

  Future<void> addPendingRevocation(PendingSessionRevocationModel revocation);

  /// Quita [revocation] si sigue igual (misma sesion y mismo Refresh Token).
  /// Si mientras tanto se volvio a encolar con otro token, se conserva.
  Future<void> removePendingRevocation(
    PendingSessionRevocationModel revocation,
  );
}

class AuthLocalDataSourceImpl implements AuthLocalDataSource {
  AuthLocalDataSourceImpl({
    required CredentialStorage credentialStorage,
    required SharedPreferences sharedPreferences,
  }) : _credentialStorage = credentialStorage,
       _sharedPreferences = sharedPreferences;

  /// Sesion del formato nuevo (version 2).
  static const String _sessionKey = 'teamflow.auth.session';

  /// Revocaciones pendientes de sesiones cerradas sin conexion.
  static const String _pendingRevocationsKey =
      'teamflow.auth.pendingRevocations';

  /// Sesion del formato antiguo en `SharedPreferences` (JWT de
  /// `POST /auth/login`). Solo se lee para detectarla y borrarla.
  static const String _legacySessionKey = 'auth_session_json';

  /// Marca de que esta instalacion ya inicializo el almacenamiento de
  /// credenciales. El Keychain de iOS sobrevive a la desinstalacion de la
  /// app: sin la marca (instalacion nueva) se descartan credenciales de una
  /// instalacion anterior.
  static const String _installationMarkerKey = 'auth_credentials_initialized';

  static const String _refreshLockName = 'teamflow-auth-refresh';

  /// Tope de revocaciones pendientes: las mas viejas se descartan.
  static const int _maxPendingRevocations = 10;

  /// Una sesion sin uso vence a los 30 dias (backend): despues no hay nada
  /// que revocar.
  static const Duration _pendingRevocationMaxAge = Duration(days: 30);

  final CredentialStorage _credentialStorage;
  final SharedPreferences _sharedPreferences;

  bool _legacySessionDiscarded = false;

  @override
  Future<void> initialize() async {
    if (_sharedPreferences.containsKey(_legacySessionKey)) {
      _legacySessionDiscarded = true;
      await _sharedPreferences.remove(_legacySessionKey);
    }

    if (_sharedPreferences.getBool(_installationMarkerKey) != true) {
      await _deleteIgnoringErrors(_sessionKey);
      await _deleteIgnoringErrors(_pendingRevocationsKey);
      await _sharedPreferences.setBool(_installationMarkerKey, true);
    }
  }

  @override
  bool takeLegacySessionDiscarded() {
    final discarded = _legacySessionDiscarded;
    _legacySessionDiscarded = false;
    return discarded;
  }

  @override
  Future<AuthSessionModel?> readSession() async {
    final raw = await _credentialStorage.read(_sessionKey);
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AuthSessionModel.fromStorageJson(decoded);
      }
    } catch (_) {
      // Formato desconocido o corrupto: se trata como sin sesion.
    }

    _debugLog('stored session unreadable, discarded');
    await _deleteIgnoringErrors(_sessionKey);
    return null;
  }

  @override
  Future<void> saveSession(AuthSessionModel session) {
    return _credentialStorage.write(
      _sessionKey,
      jsonEncode(session.toStorageJson()),
    );
  }

  @override
  Future<void> clearSession() => _credentialStorage.delete(_sessionKey);

  @override
  Future<void> clearSessionIfCurrent(String sessionId) async {
    AuthSessionModel? stored;
    try {
      stored = await readSession();
    } catch (_) {
      stored = null;
    }

    if (stored == null || stored.sessionId == sessionId) {
      await clearSession();
    }
  }

  @override
  Stream<void> get externalSessionChanges => _credentialStorage.externalChanges
      .where((key) => key == _sessionKey || key == '*')
      .map((_) {});

  @override
  bool get isShared => _credentialStorage.isShared;

  @override
  bool get coordinatesInstances => _credentialStorage.coordinatesInstances;

  @override
  Future<T> synchronizedRefresh<T>(Future<T> Function() action) {
    return _credentialStorage.synchronized(_refreshLockName, action);
  }

  @override
  Future<List<PendingSessionRevocationModel>> readPendingRevocations() async {
    final items = PendingSessionRevocationModel.listFromStorage(
      await _credentialStorage.read(_pendingRevocationsKey),
    );
    final oldest = DateTime.now().subtract(_pendingRevocationMaxAge);
    return items
        .where((item) => item.queuedAt.isAfter(oldest))
        .toList(growable: false);
  }

  @override
  Future<void> addPendingRevocation(
    PendingSessionRevocationModel revocation,
  ) async {
    final items = <PendingSessionRevocationModel>[
      ...(await readPendingRevocations()).where(
        (item) => item.sessionId != revocation.sessionId,
      ),
      revocation,
    ];
    final kept = items.length > _maxPendingRevocations
        ? items.sublist(items.length - _maxPendingRevocations)
        : items;

    await _credentialStorage.write(
      _pendingRevocationsKey,
      PendingSessionRevocationModel.listToStorage(kept),
    );
  }

  @override
  Future<void> removePendingRevocation(
    PendingSessionRevocationModel revocation,
  ) async {
    final items = (await readPendingRevocations())
        .where(
          (item) =>
              item.sessionId != revocation.sessionId ||
              item.refreshToken != revocation.refreshToken,
        )
        .toList(growable: false);

    if (items.isEmpty) {
      await _credentialStorage.delete(_pendingRevocationsKey);
      return;
    }

    await _credentialStorage.write(
      _pendingRevocationsKey,
      PendingSessionRevocationModel.listToStorage(items),
    );
  }

  Future<void> _deleteIgnoringErrors(String key) async {
    try {
      await _credentialStorage.delete(key);
    } catch (_) {
      _debugLog('credential storage delete failed');
    }
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint('[AUTH] $message');
    }
  }
}
