import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/active_session.dart';
import '../../domain/usecases/get_active_sessions.dart';
import '../../domain/usecases/revoke_other_session.dart';
import 'active_sessions_event.dart';
import 'active_sessions_state.dart';
import 'profile_failure_messages.dart';

/// `Mis sesiones`: listado de sesiones activas propias y cierre de las de
/// otros dispositivos.
///
/// - Es global: no usa `organizationId` ni toca `OrganizationContext`.
/// - No duplica el estado de autenticacion: la sesion actual la identifica el
///   backend (`current`) y la cierra `AuthBloc` con el logout de siempre;
///   este bloc nunca la revoca ni borra credenciales.
/// - Una request por vez (carga, actualizacion o revocacion): evita
///   revocaciones duplicadas y que una lectura vieja vuelva a mostrar una
///   sesion recien cerrada.
/// - Resultado incierto de una revocacion: no se reintenta; se marca la
///   sesion y se ofrece actualizar el listado, que muestra si se cerro.
/// - Vive lo que dura la ruta (factory). Al cerrar sesion o cambiar de
///   cuenta la pila se reinicia y el bloc se descarta; ademas los casos de
///   uso no entregan respuestas de otra sesion.
class ActiveSessionsBloc
    extends Bloc<ActiveSessionsEvent, ActiveSessionsState> {
  ActiveSessionsBloc({
    required GetActiveSessions getActiveSessions,
    required RevokeOtherSession revokeOtherSession,
  }) : _getActiveSessions = getActiveSessions,
       _revokeOtherSession = revokeOtherSession,
       super(const ActiveSessionsState()) {
    on<ActiveSessionsLoadRequested>(_onLoadRequested);
    on<ActiveSessionsRefreshRequested>(_onRefreshRequested);
    on<ActiveSessionRevokeRequested>(_onRevokeRequested);
  }

  final GetActiveSessions _getActiveSessions;
  final RevokeOtherSession _revokeOtherSession;

  static const String _revokedMessage =
      'Sesión cerrada. Ese dispositivo tendrá que volver a iniciar sesión.';
  static const String _notFoundMessage =
      'Esa sesión ya no existe o ya se había cerrado. Actualizamos el '
      'listado.';
  static const String _outcomeUnknownMessage =
      'No pudimos confirmar si la sesión se cerró. No la volveremos a cerrar '
      'automáticamente: actualiza el listado para ver su estado.';
  static const String _confirmedClosedMessage =
      'La sesión ya no aparece entre tus sesiones activas.';
  static const String _stillActiveMessage =
      'La sesión todavía aparece activa. Si quieres cerrarla, inténtalo de '
      'nuevo.';

  Future<void> _onLoadRequested(
    ActiveSessionsLoadRequested event,
    Emitter<ActiveSessionsState> emit,
  ) async {
    if (state.loadStatus == ActiveSessionsLoadStatus.loaded) {
      return _onRefreshRequested(const ActiveSessionsRefreshRequested(), emit);
    }

    if (state.isBusy) {
      return;
    }

    emit(
      state.copyWith(
        loadStatus: ActiveSessionsLoadStatus.loading,
        loadErrorMessage: '',
      ),
    );

    final result = await _getActiveSessions();
    switch (result) {
      case Success<List<ActiveSession>>(:final data):
        emit(
          _withSessions(
            state.copyWith(
              loadStatus: ActiveSessionsLoadStatus.loaded,
              loadErrorMessage: '',
            ),
            data,
          ),
        );
      case FailureResult<List<ActiveSession>>(:final failure):
        emit(
          state.copyWith(
            loadStatus: ActiveSessionsLoadStatus.failure,
            loadErrorMessage: ProfileFailureMessages.forFailure(failure),
          ),
        );
    }
  }

  Future<void> _onRefreshRequested(
    ActiveSessionsRefreshRequested event,
    Emitter<ActiveSessionsState> emit,
  ) async {
    if (state.loadStatus != ActiveSessionsLoadStatus.loaded) {
      return _onLoadRequested(const ActiveSessionsLoadRequested(), emit);
    }

    if (state.isBusy) {
      return;
    }

    final clearRevocationResult =
        !event.keepRevocationResult && state.unconfirmedSessionId == null;
    emit(
      state.copyWith(
        isRefreshing: true,
        refreshErrorMessage: '',
        revocationStatus: clearRevocationResult
            ? SessionRevocationStatus.idle
            : null,
        revocationMessage: clearRevocationResult ? '' : null,
      ),
    );

    final result = await _getActiveSessions();
    switch (result) {
      case Success<List<ActiveSession>>(:final data):
        emit(
          _withSessions(
            state.copyWith(isRefreshing: false, refreshErrorMessage: ''),
            data,
          ),
        );
      case FailureResult<List<ActiveSession>>(:final failure):
        // El listado anterior sigue siendo el ultimo conocido.
        emit(
          state.copyWith(
            isRefreshing: false,
            refreshErrorMessage: ProfileFailureMessages.forFailure(failure),
          ),
        );
    }
  }

  Future<void> _onRevokeRequested(
    ActiveSessionRevokeRequested event,
    Emitter<ActiveSessionsState> emit,
  ) async {
    // Una revocacion por vez y nunca superpuesta a una carga: un segundo
    // toque (o un doble envio) no genera otra request.
    if (state.isBusy) {
      return;
    }

    ActiveSession? target;
    for (final session in state.sessions) {
      if (session.id == event.sessionId) {
        target = session;
        break;
      }
    }

    // Solo sesiones del ultimo listado, y nunca la actual (se cierra con el
    // logout de siempre).
    if (target == null || target.isCurrent) {
      return;
    }

    emit(
      state.copyWith(
        revocationStatus: SessionRevocationStatus.revoking,
        revokingSessionId: target.id,
        revocationMessage: '',
      ),
    );

    final result = await _revokeOtherSession(target.id);
    switch (result) {
      case Success<void>():
        emit(
          _revocationResult(
            SessionRevocationStatus.revoked,
            _revokedMessage,
            sessions: _without(target.id),
            clearUnconfirmed: true,
          ),
        );
        add(const ActiveSessionsRefreshRequested(keepRevocationResult: true));
      case FailureResult<void>(:final failure):
        if (failure is ServerFailure && failure.statusCode == 404) {
          emit(
            _revocationResult(
              SessionRevocationStatus.notFound,
              _notFoundMessage,
              sessions: _without(target.id),
              clearUnconfirmed: true,
            ),
          );
          add(const ActiveSessionsRefreshRequested(keepRevocationResult: true));
          return;
        }

        if (RevokeOtherSession.isOutcomeUncertain(failure)) {
          emit(
            _revocationResult(
              SessionRevocationStatus.outcomeUnknown,
              _outcomeUnknownMessage,
              unconfirmedSessionId: target.id,
            ),
          );
          return;
        }

        emit(
          _revocationResult(
            SessionRevocationStatus.rejected,
            ProfileFailureMessages.forFailure(failure),
          ),
        );
    }
  }

  /// Aplica un listado recibido. Si habia una revocacion sin confirmar,
  /// informa lo que muestra el listado nuevo.
  ActiveSessionsState _withSessions(
    ActiveSessionsState base,
    List<ActiveSession> received,
  ) {
    final sessions = _currentFirst(received);
    final unconfirmed = base.unconfirmedSessionId;
    if (unconfirmed == null) {
      return base.copyWith(sessions: sessions);
    }

    final stillActive = sessions.any((session) => session.id == unconfirmed);
    return base.copyWith(
      sessions: sessions,
      clearUnconfirmedSessionId: true,
      revocationStatus: stillActive
          ? SessionRevocationStatus.stillActive
          : SessionRevocationStatus.revoked,
      revocationMessage: stillActive
          ? _stillActiveMessage
          : _confirmedClosedMessage,
      revocationResultVersion: base.revocationResultVersion + 1,
    );
  }

  ActiveSessionsState _revocationResult(
    SessionRevocationStatus status,
    String message, {
    List<ActiveSession>? sessions,
    String? unconfirmedSessionId,
    bool clearUnconfirmed = false,
  }) {
    return state.copyWith(
      sessions: sessions,
      revocationStatus: status,
      clearRevokingSessionId: true,
      unconfirmedSessionId: unconfirmedSessionId,
      clearUnconfirmedSessionId: clearUnconfirmed,
      revocationMessage: message,
      revocationResultVersion: state.revocationResultVersion + 1,
    );
  }

  List<ActiveSession> _without(String sessionId) => state.sessions
      .where((session) => session.id != sessionId)
      .toList(growable: false);

  /// La sesion actual primero; el resto en el orden del backend (uso mas
  /// reciente primero).
  static List<ActiveSession> _currentFirst(List<ActiveSession> sessions) {
    return <ActiveSession>[
      ...sessions.where((session) => session.isCurrent),
      ...sessions.where((session) => !session.isCurrent),
    ];
  }
}
