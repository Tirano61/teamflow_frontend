import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/serial_task_queue.dart';
import '../datasources/auth_local_data_source.dart';
import '../datasources/auth_remote_data_source.dart';
import '../models/pending_session_revocation_model.dart';

/// Revocacion en el backend (`POST /auth/logout` con el Refresh Token) de
/// sesiones que ya se cerraron localmente.
///
/// La sesion se cierra en la app de inmediato; la revocacion se intenta
/// despues, sin bloquear la UI ni un login nuevo. Antes de intentarla queda
/// persistida en [AuthLocalDataSource] (almacenamiento de credenciales, nunca
/// `SharedPreferences`), asi una falla de red, un 5xx o cerrar la app no la
/// pierden. Se reintenta al arrancar y despues de cada login.
///
/// El Refresh Token guardado solo se usa para revocar; nunca para pedir
/// credenciales. El backend acepta tanto el token vigente de la sesion como el
/// inmediatamente anterior, asi que tambien revoca una sesion cuyo token se
/// roto despues de encolar la revocacion.
class SessionRevocationQueue {
  SessionRevocationQueue({
    required AuthLocalDataSource localDataSource,
    required AuthRemoteDataSource Function() remoteDataSource,
  }) : _localDataSource = localDataSource,
       _remoteDataSource = remoteDataSource;

  static const Duration _requestTimeout = Duration(seconds: 10);

  final AuthLocalDataSource _localDataSource;

  /// Se resuelve al usarse: el cliente HTTP depende del gestor de sesion, que
  /// depende de esta cola.
  final AuthRemoteDataSource Function() _remoteDataSource;

  final SerialTaskQueue _queue = SerialTaskQueue();

  /// Persiste la revocacion de la sesion. Termina cuando quedo guardada (no
  /// espera al backend).
  Future<void> enqueue({
    required String refreshToken,
    required String sessionId,
  }) {
    return _queue.run(() async {
      try {
        await _localDataSource.addPendingRevocation(
          PendingSessionRevocationModel(
            refreshToken: refreshToken,
            sessionId: sessionId,
            queuedAt: DateTime.now(),
          ),
        );
      } catch (_) {
        // Sin almacenamiento disponible igual se intenta una vez (abajo).
        _debugLog('pending revocation could not be persisted');
        unawaited(
          _revokeOnce(refreshToken: refreshToken, sessionId: sessionId),
        );
      }
    });
  }

  /// Intenta todas las revocaciones pendientes. No lanza.
  Future<void> flush() {
    return _queue.run(() async {
      List<PendingSessionRevocationModel> pending;
      try {
        pending = await _localDataSource.readPendingRevocations();
      } catch (_) {
        return;
      }

      for (final revocation in pending) {
        final done = await _revokeOnce(
          refreshToken: revocation.refreshToken,
          sessionId: revocation.sessionId,
        );
        if (!done) {
          // Sin red o con el backend caido no tiene sentido seguir: quedan
          // todas para el proximo intento.
          return;
        }

        try {
          await _localDataSource.removePendingRevocation(revocation.sessionId);
        } catch (_) {
          return;
        }
      }
    });
  }

  /// `true` si la revocacion termino (revocada, ya estaba revocada o es
  /// imposible de completar); `false` si conviene reintentarla.
  Future<bool> _revokeOnce({
    required String refreshToken,
    required String sessionId,
  }) async {
    try {
      await _remoteDataSource()
          .revokeSession(refreshToken: refreshToken)
          .timeout(_requestTimeout);
      _debugLog('session revoked in backend');
      return true;
    } on HttpStatusException catch (error) {
      // 400: token mal formado, nunca va a funcionar. El backend no responde
      // 401 cuando el body trae `refreshToken`. 429 y 5xx se reintentan.
      final retry = error.statusCode == 429 || error.statusCode >= 500;
      _debugLog('session revocation failed: HTTP ${error.statusCode}');
      return !retry;
    } on TimeoutException {
      _debugLog('session revocation timed out');
      return false;
    } on NetworkException {
      _debugLog('session revocation failed: network');
      return false;
    } catch (_) {
      _debugLog('session revocation failed');
      return false;
    }
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint('[AUTH] $message');
    }
  }
}
