import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/network/auth_token_provider.dart';
import '../datasources/auth_local_data_source.dart';
import '../datasources/auth_remote_data_source.dart';
import '../models/auth_session_model.dart';
import '../models/session_credentials_model.dart';
import 'session_revocation_queue.dart';

/// Duena de la sesion autenticada en esta instancia de la app.
///
/// - Guarda la sesion en memoria y la persiste con [AuthLocalDataSource].
/// - Es el [AuthTokenProvider] del cliente HTTP: entrega el Access Token y lo
///   renueva con `POST /auth/refresh` antes de que venza (proactiva) o ante un
///   401 (reactiva).
/// - **Single-flight**: una sola renovacion a la vez por Refresh Token; todas
///   las requests que la necesiten esperan esa misma operacion. Entre
///   instancias que comparten almacenamiento (pestanas en Web) la exclusion la
///   da [AuthLocalDataSource.synchronizedRefresh] (Web Locks).
/// - **Generacion**: cada inicio o cierre de sesion incrementa [_generation].
///   Una renovacion que empezo en otra generacion (logout, cambio de cuenta)
///   descarta su resultado: no se guarda ni se usa.
///
/// Nunca escribe tokens en logs.
class AuthSessionManager implements AuthTokenProvider {
  AuthSessionManager({
    required AuthLocalDataSource localDataSource,
    required AuthRemoteDataSource Function() remoteDataSource,
    required SessionRevocationQueue revocationQueue,
  }) : _localDataSource = localDataSource,
       _remoteDataSource = remoteDataSource,
       _revocationQueue = revocationQueue;

  /// Se renueva cuando al Access Token le queda menos que esto.
  static const Duration refreshMargin = Duration(seconds: 60);

  /// Pausa antes de volver a intentar una renovacion fallida por red, por un
  /// 5xx o por un 429: evita reintentos en cadena de cada request.
  static const Duration _networkBackoff = Duration(seconds: 2);
  static const Duration _serverBackoff = Duration(seconds: 10);
  static const Duration _rateLimitBackoff = Duration(seconds: 30);

  /// Sin Web Locks, tras un 401 del refresh se espera hasta esto a que otra
  /// pestana guarde la rotacion que gano.
  static const Duration _otherInstanceRotationWait = Duration(seconds: 2);
  static const Duration _otherInstancePollInterval = Duration(
    milliseconds: 250,
  );

  static const String sessionExpiredMessage =
      'Tu sesion expiro o no es valida. Inicia sesion nuevamente.';
  static const String sessionRequiredMessage =
      'Sesion no iniciada. Inicia sesion para continuar.';
  static const String sessionEndedElsewhereMessage =
      'La sesion se cerro o cambio en otra pestana. Inicia sesion nuevamente.';
  static const String passwordChangedMessage =
      'Tu contraseña se cambió y se cerraron todas tus sesiones. '
      'Inicia sesión con la contraseña nueva.';

  /// La sesion se perdio despues de un cambio de contrasena cuyo resultado
  /// no se pudo confirmar (timeout, sin conexion, 5xx). Un 401 solo prueba
  /// que la sesion ya no vale (el cambio, otro cambio, un logout global...):
  /// el aviso no afirma cual contrasena quedo vigente.
  static const String passwordChangeUnconfirmedMessage =
      'Tu sesión ya no es válida y no pudimos confirmar si tu contraseña '
      'cambió. Inicia sesión con la contraseña nueva; si no funciona, prueba '
      'con la anterior.';

  final AuthLocalDataSource _localDataSource;
  final AuthRemoteDataSource Function() _remoteDataSource;
  final SessionRevocationQueue _revocationQueue;

  final StreamController<AuthSessionSignal> _signals =
      StreamController<AuthSessionSignal>.broadcast();

  /// Reloj monotono de esta ejecucion: no lo afectan cambios de hora.
  final Stopwatch _clock = Stopwatch()..start();

  AuthSessionModel? _session;
  int _generation = 0;

  Future<_RefreshOutcome>? _refreshInFlight;
  String? _refreshInFlightToken;

  /// Vencimiento del Access Token medido con [_clock], para tokens recibidos
  /// en esta ejecucion. Los leidos del almacenamiento usan el reloj local.
  String? _monotonicAccessToken;
  Duration _monotonicAccessExpiry = Duration.zero;

  Duration _refreshBlockedUntil = Duration.zero;
  DataException? _lastRefreshError;

  /// Sesion desde la que se envio un cambio de contrasena sin respuesta
  /// confirmada. Si esa sesion se pierde despues, el aviso lo explica. Solo
  /// en memoria: nunca guarda contrasenas.
  String? _unconfirmedPasswordChangeSessionId;

  StreamSubscription<void>? _externalChangesSubscription;

  /// Lee la sesion persistida. Se llama una vez al arrancar.
  Future<void> initialize() async {
    try {
      _session = await _localDataSource.readSession();
    } catch (_) {
      _debugLog('stored session could not be read');
      _session = null;
    }

    _externalChangesSubscription ??= _localDataSource.externalSessionChanges
        .listen((_) => unawaited(_onExternalSessionChange()));
  }

  AuthSessionModel? get currentSession => _session;

  /// Sesion guardada en el almacenamiento (en Web puede ser de otra pestana),
  /// o `null` si no hay o no se pudo leer.
  Future<AuthSessionModel?> readPersistedSession() async {
    try {
      return await _localDataSource.readSession();
    } catch (_) {
      return null;
    }
  }

  bool takeLegacySessionDiscarded() =>
      _localDataSource.takeLegacySessionDiscarded();

  /// Sesion recien iniciada con `POST /auth/session/login`.
  Future<void> startSession(AuthSessionModel session) async {
    _generation++;
    _resetRefreshState();
    _unconfirmedPasswordChangeSessionId = null;

    try {
      await _localDataSource.saveSession(session);
    } catch (_) {
      // Sigue valida en memoria; no sobrevivira a un reinicio.
      _debugLog('new session could not be persisted');
    }

    _session = session;
    _trackMonotonicExpiry(session.credentials);
  }

  /// Cierra la sesion local de inmediato (memoria y almacenamiento) e invalida
  /// cualquier renovacion en curso. Devuelve la sesion que estaba activa.
  Future<AuthSessionModel?> endSession() async {
    final ended = _session;
    _generation++;
    _session = null;
    _resetRefreshState();

    if (ended == null) {
      return null;
    }

    try {
      await _localDataSource.clearSessionIfCurrent(ended.sessionId);
    } catch (_) {
      _debugLog('stored session could not be cleared');
    }

    return ended;
  }

  /// El backend confirmo el cambio de contrasena enviado desde [sessionId] y
  /// revoco todas las sesiones del usuario.
  ///
  /// Si [sessionId] sigue siendo la sesion actual, la cierra localmente igual
  /// que [endSession] (memoria, almacenamiento si sigue siendo la guardada,
  /// renovaciones en curso descartadas por la generacion) y emite
  /// [AuthSessionSignalType.passwordChanged]. No encola ninguna revocacion ni
  /// llama al backend: la sesion ya esta revocada y un `POST /auth/logout`
  /// solo podria fallar.
  ///
  /// Si mientras viajaba la request se cerro la sesion o se inicio otra (otra
  /// cuenta, u otra sesion en otra pestana), no toca nada: las credenciales
  /// actuales no son las de la sesion revocada. Devuelve `true` si cerro la
  /// sesion.
  Future<bool> endSessionRevokedByPasswordChange(String sessionId) async {
    final session = _session;
    if (session == null || session.sessionId != sessionId) {
      return false;
    }

    _generation++;
    _session = null;
    _resetRefreshState();
    _unconfirmedPasswordChangeSessionId = null;

    try {
      await _localDataSource.clearSessionIfCurrent(sessionId);
    } catch (_) {
      _debugLog('stored session could not be cleared');
    }

    _debugLog('session ended after password change');
    _emit(AuthSessionSignalType.passwordChanged, passwordChangedMessage);
    return true;
  }

  /// Un cambio de contrasena enviado desde [sessionId] termino sin respuesta
  /// confirmada. No cambia la sesion: si el cambio no se aplico, sigue
  /// sirviendo. Si el backend la revoco, la siguiente request lo detecta por
  /// el flujo normal (401 y refresh rechazado) y el aviso de sesion vencida
  /// lo explica con [passwordChangeUnconfirmedMessage].
  void markPasswordChangeUnconfirmed(String sessionId) {
    if (_session?.sessionId == sessionId) {
      _unconfirmedPasswordChangeSessionId = sessionId;
    }
  }

  /// La sesion actual envio un cambio de contrasena que sigue sin confirmar.
  /// Dura lo que dura la sesion en memoria: iniciar otra la descarta.
  bool get hasUnconfirmedPasswordChange {
    final session = _session;
    return session != null &&
        session.sessionId == _unconfirmedPasswordChangeSessionId;
  }

  /// Mensaje al perder [sessionId] por un rechazo del backend.
  String _sessionLostMessage(String sessionId) {
    if (_unconfirmedPasswordChangeSessionId == sessionId) {
      _unconfirmedPasswordChangeSessionId = null;
      return passwordChangeUnconfirmedMessage;
    }

    return sessionExpiredMessage;
  }

  /// Sesion persistida, renovada si el Access Token vencio o esta por vencer.
  ///
  /// - `null`: no hay sesion.
  /// - Lanza [UnauthorizedSessionException] si el backend rechazo el Refresh
  ///   Token (las credenciales ya se borraron).
  /// - Sin conexion o con el backend caido devuelve la sesion igual: sus
  ///   credenciales pueden seguir sirviendo y la proxima request reintenta.
  Future<AuthSessionModel?> restore() async {
    final session = _session;
    if (session == null || !_needsRefresh(session)) {
      return session;
    }

    final outcome = await _refresh();
    switch (outcome) {
      case _Rejected():
        throw const UnauthorizedSessionException(sessionExpiredMessage);
      case _Renewed():
      case _Superseded():
      case _Unavailable():
        return _session;
    }
  }

  @override
  Future<String?> getAccessToken() async {
    final session = _session;
    if (session == null) {
      return null;
    }

    if (!_needsRefresh(session)) {
      return session.credentials.accessToken;
    }

    final outcome = await _refresh();
    switch (outcome) {
      case _Renewed(:final accessToken):
        return accessToken;
      case _Rejected():
      case _Superseded():
        throw const UnauthorizedSessionException(sessionExpiredMessage);
      case _Unavailable(:final error):
        // Todavia no vencio: se usa el actual y se renueva en la proxima.
        final current = _session;
        if (current != null &&
            current.sessionId == session.sessionId &&
            !_isExpired(current)) {
          return current.credentials.accessToken;
        }
        throw error;
    }
  }

  @override
  Future<AccessTokenRenewal> renewRejectedAccessToken(
    String rejectedAccessToken,
  ) async {
    final session = _session;
    if (session == null) {
      return const AccessTokenRenewalSuperseded();
    }

    if (session.credentials.accessToken != rejectedAccessToken) {
      // El token rechazado no es el actual: o se renovo mientras la request
      // viajaba (misma sesion), o era de una sesion anterior.
      final rejectedSessionId = SessionCredentialsModel.sessionIdOfAccessToken(
        rejectedAccessToken,
      );
      if (rejectedSessionId != session.sessionId) {
        return const AccessTokenRenewalSuperseded();
      }

      try {
        final current = await getAccessToken();
        return current == null
            ? const AccessTokenRenewalSuperseded()
            : AccessTokenRenewed(current);
      } on UnauthorizedSessionException {
        return const AccessTokenRenewalRejected();
      } on DataException catch (error) {
        return AccessTokenRenewalUnavailable(error);
      }
    }

    final outcome = await _refresh(rejectedAccessToken: rejectedAccessToken);
    switch (outcome) {
      case _Renewed(:final accessToken):
        return AccessTokenRenewed(accessToken);
      case _Rejected():
        return const AccessTokenRenewalRejected();
      case _Superseded():
        return const AccessTokenRenewalSuperseded();
      case _Unavailable(:final error):
        return AccessTokenRenewalUnavailable(error);
    }
  }

  @override
  Future<void> expireSession(String rejectedAccessToken) async {
    final session = _session;
    if (session == null ||
        session.credentials.accessToken != rejectedAccessToken) {
      return;
    }

    _generation++;
    _session = null;
    _resetRefreshState();

    try {
      await _localDataSource.clearSessionIfCurrent(session.sessionId);
    } catch (_) {
      _debugLog('stored session could not be cleared');
    }

    _emit(
      AuthSessionSignalType.sessionExpired,
      _sessionLostMessage(session.sessionId),
    );
  }

  @override
  bool get hasAccessToken => _session != null;

  @override
  Stream<AuthSessionSignal> get sessionSignals => _signals.stream;

  @override
  void notifySessionRequired([String message = sessionRequiredMessage]) {
    _emit(AuthSessionSignalType.sessionRequired, message);
  }

  /// Renovacion compartida: si ya hay una en curso para el mismo Refresh
  /// Token, se devuelve esa misma operacion.
  Future<_RefreshOutcome> _refresh({String? rejectedAccessToken}) {
    final session = _session;
    if (session == null) {
      return Future<_RefreshOutcome>.value(const _Superseded());
    }

    final presentedRefreshToken = session.credentials.refreshToken;
    final inFlight = _refreshInFlight;
    if (inFlight != null && _refreshInFlightToken == presentedRefreshToken) {
      return inFlight;
    }

    final lastError = _lastRefreshError;
    if (lastError != null && _clock.elapsed < _refreshBlockedUntil) {
      return Future<_RefreshOutcome>.value(_Unavailable(lastError));
    }

    final generation = _generation;
    late final Future<_RefreshOutcome> operation;
    operation = _localDataSource
        .synchronizedRefresh(
          () => _refreshExclusively(
            session: session,
            generation: generation,
            rejectedAccessToken: rejectedAccessToken,
          ),
        )
        .catchError((Object error) {
          _debugLog('refresh failed unexpectedly');
          return _unavailable(
            error is DataException
                ? error
                : const NetworkException('No se pudo renovar la sesion.'),
            _networkBackoff,
          );
        })
        .whenComplete(() {
          if (identical(_refreshInFlight, operation)) {
            _refreshInFlight = null;
            _refreshInFlightToken = null;
          }
        });

    _refreshInFlight = operation;
    _refreshInFlightToken = presentedRefreshToken;
    return operation;
  }

  /// Cuerpo de la renovacion. Corre con exclusion entre instancias.
  Future<_RefreshOutcome> _refreshExclusively({
    required AuthSessionModel session,
    required int generation,
    required String? rejectedAccessToken,
  }) async {
    if (generation != _generation) {
      return const _Superseded();
    }

    var current = session;

    // Almacenamiento compartido (Web): otra pestana pudo renovar, cerrar la
    // sesion o iniciar otra mientras se esperaba el lock.
    if (_localDataSource.isShared) {
      final AuthSessionModel? persisted;
      try {
        persisted = await _localDataSource.readSession();
      } catch (_) {
        return _unavailable(
          const NetworkException('No se pudo leer la sesion guardada.'),
          _networkBackoff,
        );
      }

      if (generation != _generation) {
        return const _Superseded();
      }

      if (persisted == null || persisted.sessionId != session.sessionId) {
        _endSessionElsewhere(generation);
        return const _Superseded();
      }

      if (persisted.credentials.refreshToken !=
          session.credentials.refreshToken) {
        current = persisted;
        _adopt(persisted);
        if (persisted.credentials.accessToken != rejectedAccessToken &&
            !_needsRefresh(persisted)) {
          return _Renewed(persisted.credentials.accessToken);
        }
      }
    }

    final SessionCredentialsModel renewed;
    try {
      renewed = await _remoteDataSource().refresh(
        refreshToken: current.credentials.refreshToken,
      );
    } on HttpStatusException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 400) {
        return _onRefreshRejected(current, generation);
      }

      return _onRefreshServerError(error);
    } on NetworkException catch (error) {
      _debugLog('refresh failed: network');
      return _unavailable(error, _networkBackoff);
    } on DataException catch (error) {
      // Respuesta 2xx ilegible: el backend pudo haber rotado igual. La
      // proxima renovacion lo confirmara con un 401.
      _debugLog('refresh failed: unreadable response');
      return _unavailable(error, _serverBackoff);
    }

    // Logout o cambio de cuenta durante la renovacion: el resultado no se
    // guarda ni se usa (el logout revoca la sesion con su Refresh Token, que
    // el backend reconoce aunque se haya rotado).
    if (generation != _generation) {
      return const _Superseded();
    }

    final AuthSessionModel updated;
    try {
      updated = current.withCredentials(renewed);
    } on DataException catch (error) {
      return _unavailable(error, _serverBackoff);
    }

    // Web: mientras viajaba la request, otra pestana pudo cerrar la sesion o
    // guardar otra (login de otra cuenta). Guardar ahora pisaria esa sesion:
    // se descarta el resultado y esta pestana sale de la sesion.
    if (_localDataSource.isShared) {
      final AuthSessionModel? persisted;
      try {
        persisted = await _localDataSource.readSession();
      } catch (_) {
        return _unavailable(
          const NetworkException('No se pudo leer la sesion guardada.'),
          _networkBackoff,
        );
      }

      if (generation != _generation) {
        return const _Superseded();
      }

      if (persisted == null || persisted.sessionId != current.sessionId) {
        _endSessionElsewhere(generation);
        return const _Superseded();
      }
    }

    // Primero se persiste: el Refresh Token anterior ya no sirve.
    try {
      await _localDataSource.saveSession(updated);
    } catch (_) {
      _debugLog('renewed session could not be persisted');
    }

    if (generation != _generation) {
      return const _Superseded();
    }

    _session = updated;
    _trackMonotonicExpiry(updated.credentials);
    _lastRefreshError = null;
    _refreshBlockedUntil = Duration.zero;
    _debugLog('session renewed');
    return _Renewed(updated.credentials.accessToken);
  }

  /// `POST /auth/refresh` respondio 401 (token inexistente, ya usado, sesion
  /// revocada o vencida, usuario inactivo) o 400 (token mal formado).
  Future<_RefreshOutcome> _onRefreshRejected(
    AuthSessionModel session,
    int generation,
  ) async {
    _debugLog('refresh rejected by backend');

    // Sin Web Locks otra pestana pudo ganar la rotacion: se espera un momento
    // a que guarde su resultado antes de dar la sesion por perdida.
    if (_localDataSource.isShared && !_localDataSource.coordinatesInstances) {
      final rotated = await _awaitRotationByOtherInstance(session, generation);
      if (rotated != null) {
        return _Renewed(rotated.credentials.accessToken);
      }

      if (generation != _generation) {
        return const _Superseded();
      }
    }

    if (generation != _generation) {
      return const _Superseded();
    }

    _generation++;
    _session = null;
    _resetRefreshState();

    try {
      await _localDataSource.clearSessionIfCurrent(session.sessionId);
    } catch (_) {
      _debugLog('stored session could not be cleared');
    }

    // Si el rechazo es porque el token ya se habia usado (respuesta perdida),
    // la sesion sigue activa en el backend sin nadie que tenga su token: se
    // revoca con el token anterior, que el backend todavia reconoce. Solo con
    // exclusion garantizada: sin ella el token pudo haberlo rotado otra
    // pestana que sigue usando la sesion.
    if (!_localDataSource.isShared || _localDataSource.coordinatesInstances) {
      unawaited(
        _revocationQueue
            .enqueue(
              refreshToken: session.credentials.refreshToken,
              sessionId: session.sessionId,
            )
            .then((_) => _revocationQueue.flush()),
      );
    }

    _emit(
      AuthSessionSignalType.sessionExpired,
      _sessionLostMessage(session.sessionId),
    );
    return const _Rejected();
  }

  _RefreshOutcome _onRefreshServerError(HttpStatusException error) {
    _debugLog('refresh failed: HTTP ${error.statusCode}');

    if (error.statusCode == 429) {
      return _unavailable(
        const HttpStatusException(
          statusCode: 429,
          message:
              'Demasiados intentos de renovar la sesion. '
              'Intenta nuevamente en unos minutos.',
        ),
        _rateLimitBackoff,
      );
    }

    if (error.statusCode >= 500) {
      return _unavailable(
        HttpStatusException(
          statusCode: error.statusCode,
          message:
              'El servidor no pudo renovar la sesion. '
              'Intenta nuevamente en unos instantes.',
        ),
        _serverBackoff,
      );
    }

    return _unavailable(error, _serverBackoff);
  }

  Future<AuthSessionModel?> _awaitRotationByOtherInstance(
    AuthSessionModel session,
    int generation,
  ) async {
    final deadline = _clock.elapsed + _otherInstanceRotationWait;

    while (_clock.elapsed < deadline) {
      await Future<void>.delayed(_otherInstancePollInterval);
      if (generation != _generation) {
        return null;
      }

      final AuthSessionModel? persisted;
      try {
        persisted = await _localDataSource.readSession();
      } catch (_) {
        return null;
      }

      if (persisted == null || persisted.sessionId != session.sessionId) {
        // Otra pestana cerro la sesion o inicio otra mientras tanto.
        _endSessionElsewhere(generation);
        return null;
      }

      if (persisted.credentials.refreshToken !=
          session.credentials.refreshToken) {
        _adopt(persisted);
        return persisted;
      }
    }

    return null;
  }

  /// Otra pestana modifico la sesion persistida (Web).
  Future<void> _onExternalSessionChange() async {
    final generation = _generation;
    if (_session == null) {
      return;
    }

    final AuthSessionModel? persisted;
    try {
      persisted = await _localDataSource.readSession();
    } catch (_) {
      return;
    }

    final mine = _session;
    if (generation != _generation || mine == null) {
      return;
    }

    if (persisted == null || persisted.sessionId != mine.sessionId) {
      _endSessionElsewhere(generation);
      return;
    }

    if (persisted.credentials.refreshToken != mine.credentials.refreshToken) {
      _adopt(persisted);
    }
  }

  /// Otra instancia cerro la sesion o guardo otra. Lo persistido es de esa
  /// instancia y no se toca.
  void _endSessionElsewhere(int generation) {
    if (generation != _generation) {
      return;
    }

    _generation++;
    _session = null;
    _resetRefreshState();
    _debugLog('session ended by another instance');
    _emit(
      AuthSessionSignalType.sessionEndedElsewhere,
      sessionEndedElsewhereMessage,
    );
  }

  /// Credenciales renovadas por otra instancia de la misma sesion.
  void _adopt(AuthSessionModel persisted) {
    _session = persisted;
    _monotonicAccessToken = null;
    _lastRefreshError = null;
    _refreshBlockedUntil = Duration.zero;
    _debugLog('session renewed by another instance adopted');
  }

  _Unavailable _unavailable(DataException error, Duration backoff) {
    _lastRefreshError = error;
    _refreshBlockedUntil = _clock.elapsed + backoff;
    return _Unavailable(error);
  }

  void _resetRefreshState() {
    _refreshInFlight = null;
    _refreshInFlightToken = null;
    _lastRefreshError = null;
    _refreshBlockedUntil = Duration.zero;
    _monotonicAccessToken = null;
  }

  void _trackMonotonicExpiry(SessionCredentialsModel credentials) {
    _monotonicAccessToken = credentials.accessToken;
    _monotonicAccessExpiry =
        _clock.elapsed +
        credentials.accessTokenLocalExpiresAt.difference(DateTime.now());
  }

  Duration _remainingLifetime(AuthSessionModel session) {
    final credentials = session.credentials;
    if (_monotonicAccessToken == credentials.accessToken) {
      return _monotonicAccessExpiry - _clock.elapsed;
    }

    return credentials.accessTokenLocalExpiresAt.difference(DateTime.now());
  }

  bool _needsRefresh(AuthSessionModel session) =>
      _remainingLifetime(session) <= refreshMargin;

  bool _isExpired(AuthSessionModel session) =>
      _remainingLifetime(session) <= Duration.zero;

  void _emit(AuthSessionSignalType type, String message) {
    _signals.add(AuthSessionSignal(type: type, message: message));
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint('[AUTH] $message');
    }
  }
}

sealed class _RefreshOutcome {
  const _RefreshOutcome();
}

class _Renewed extends _RefreshOutcome {
  const _Renewed(this.accessToken);

  final String accessToken;
}

class _Rejected extends _RefreshOutcome {
  const _Rejected();
}

class _Superseded extends _RefreshOutcome {
  const _Superseded();
}

class _Unavailable extends _RefreshOutcome {
  const _Unavailable(this.error);

  final DataException error;
}
