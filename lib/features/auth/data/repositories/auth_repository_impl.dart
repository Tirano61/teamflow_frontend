import 'dart:async';

import '../../../../core/error/failure.dart';
import '../../../../core/error/failure_mapper.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/auth_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_data_source.dart';
import '../session/auth_session_manager.dart';
import '../session/session_revocation_queue.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({
    required AuthRemoteDataSource remoteDataSource,
    required AuthSessionManager sessionManager,
    required SessionRevocationQueue revocationQueue,
  }) : _remoteDataSource = remoteDataSource,
       _sessionManager = sessionManager,
       _revocationQueue = revocationQueue;

  final AuthRemoteDataSource _remoteDataSource;
  final AuthSessionManager _sessionManager;
  final SessionRevocationQueue _revocationQueue;

  @override
  Future<Result<AuthUser>> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final user = await _remoteDataSource.register(
        fullName: fullName,
        email: email,
        password: password,
      );
      return Success<AuthUser>(user.toEntity());
    } catch (error) {
      return FailureResult<AuthUser>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<AuthSession>> login({
    required String email,
    required String password,
  }) async {
    try {
      final session = await _remoteDataSource.loginWithSession(
        email: email,
        password: password,
      );

      // Una sesion anterior que siguiera abierta (no deberia: el login se
      // muestra sin sesion) se cierra y se revoca antes de reemplazarla.
      final previous = _sessionManager.currentSession;
      if (previous != null) {
        await _endAndRevoke();
      } else {
        await _revokeReplacedPersistedSession(session.sessionId);
      }

      await _sessionManager.startSession(session);
      return Success<AuthSession>(session.toEntity());
    } catch (error) {
      return FailureResult<AuthSession>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<AuthSession?>> restoreSession() async {
    if (_sessionManager.takeLegacySessionDiscarded() &&
        _sessionManager.currentSession == null) {
      return const FailureResult<AuthSession?>(SessionUpgradeRequiredFailure());
    }

    // Un logout que no llego a terminar (la app se cerro despues de
    // registrarlo) deja la sesion guardada con su revocacion pendiente: esa
    // sesion no se restaura.
    final stored = _sessionManager.currentSession;
    if (stored != null && await _revocationQueue.isPending(stored.sessionId)) {
      await _sessionManager.endSession();
      unawaited(_revocationQueue.flush());
      return const Success<AuthSession?>(null);
    }

    try {
      final session = await _sessionManager.restore();
      return Success<AuthSession?>(session?.toEntity());
    } catch (error) {
      return FailureResult<AuthSession?>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<void>> logout() async {
    try {
      await _endAndRevoke();
      return const Success<void>(null);
    } catch (error) {
      return FailureResult<void>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<void> recordLogoutIntent() async {
    final session = _sessionManager.currentSession;
    if (session == null) {
      return;
    }

    await _revocationQueue.enqueue(
      refreshToken: session.credentials.refreshToken,
      sessionId: session.sessionId,
    );
  }

  @override
  Future<void> retryPendingSessionRevocations() => _revocationQueue.flush();

  @override
  String? get currentSessionId => _sessionManager.currentSession?.sessionId;

  @override
  Future<void> endSessionRevokedByPasswordChange(String sessionId) async {
    await _sessionManager.endSessionRevokedByPasswordChange(sessionId);
  }

  @override
  void markPasswordChangeUnconfirmed(String sessionId) {
    _sessionManager.markPasswordChangeUnconfirmed(sessionId);
  }

  @override
  bool get hasUnconfirmedPasswordChange =>
      _sessionManager.hasUnconfirmedPasswordChange;

  /// En Web otra pestana pudo dejar guardada otra sesion (este navegador
  /// guarda una sola). El login nuevo la reemplaza: se revoca para que no
  /// quede activa en el backend sin nadie que tenga su Refresh Token. En
  /// Android / iOS lo guardado coincide con la memoria (sin sesion).
  Future<void> _revokeReplacedPersistedSession(String newSessionId) async {
    final replaced = await _sessionManager.readPersistedSession();
    if (replaced == null || replaced.sessionId == newSessionId) {
      return;
    }

    await _revocationQueue.enqueue(
      refreshToken: replaced.credentials.refreshToken,
      sessionId: replaced.sessionId,
    );
    unawaited(_revocationQueue.flush());
  }

  /// Cierra la sesion local y revoca la del backend.
  ///
  /// 1. Guarda la revocacion pendiente (con el Refresh Token, en el
  ///    almacenamiento de credenciales): si la app se cierra o no hay red, no
  ///    se pierde.
  /// 2. Cierra la sesion local (memoria y almacenamiento) e invalida las
  ///    renovaciones en curso.
  /// 3. Intenta `POST /auth/logout` en segundo plano. Si falla queda
  ///    pendiente y se reintenta al arrancar o despues del proximo login.
  Future<void> _endAndRevoke() async {
    final session = _sessionManager.currentSession;
    if (session != null) {
      await _revocationQueue.enqueue(
        refreshToken: session.credentials.refreshToken,
        sessionId: session.sessionId,
      );
    }

    await _sessionManager.endSession();

    if (session != null) {
      unawaited(_revocationQueue.flush());
    }
  }
}
