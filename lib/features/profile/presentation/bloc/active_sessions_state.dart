import '../../domain/entities/active_session.dart';

enum ActiveSessionsLoadStatus {
  initial,

  /// Primera carga (o reintento tras un fallo) sin listado visible.
  loading,
  loaded,

  /// No hay listado que mostrar: se ofrece reintentar.
  failure,
}

enum SessionRevocationStatus {
  idle,

  /// `DELETE /auth/sessions/{id}` en curso: bloquea otras revocaciones,
  /// cargas y actualizaciones.
  revoking,

  /// El backend confirmo la revocacion (204).
  revoked,

  /// 404: la sesion ya no existe (o no es de esta cuenta).
  notFound,

  /// El backend la rechazo, o la sesion local ya no es valida. No se cerro.
  rejected,

  /// No se sabe si se cerro (sin conexion, timeout, 5xx). No se reintenta
  /// solo: actualizar el listado lo muestra.
  outcomeUnknown,

  /// Despues de un resultado incierto, el listado actualizado todavia la
  /// muestra activa. Se puede volver a intentar a mano.
  stillActive,
}

class ActiveSessionsState {
  const ActiveSessionsState({
    this.loadStatus = ActiveSessionsLoadStatus.initial,
    this.sessions = const <ActiveSession>[],
    this.loadErrorMessage = '',
    this.isRefreshing = false,
    this.refreshErrorMessage = '',
    this.revocationStatus = SessionRevocationStatus.idle,
    this.revokingSessionId,
    this.unconfirmedSessionId,
    this.revocationMessage = '',
    this.revocationResultVersion = 0,
  });

  final ActiveSessionsLoadStatus loadStatus;

  /// Ultimo listado recibido del backend, con la sesion actual primero. No se
  /// guarda en almacenamiento.
  final List<ActiveSession> sessions;

  final String loadErrorMessage;

  /// Actualizacion manual (o posterior a una revocacion) en curso con el
  /// listado visible.
  final bool isRefreshing;

  /// Fallo de la ultima actualizacion: el listado anterior sigue visible.
  final String refreshErrorMessage;

  final SessionRevocationStatus revocationStatus;

  /// Sesion cuya revocacion esta en curso.
  final String? revokingSessionId;

  /// Sesion cuya revocacion quedo con resultado incierto, hasta que una
  /// actualizacion del listado muestre su estado.
  final String? unconfirmedSessionId;

  final String revocationMessage;

  /// Cambia con cada resultado de revocacion, para avisos de una sola vez.
  final int revocationResultVersion;

  bool get isLoading => loadStatus == ActiveSessionsLoadStatus.loading;

  bool get isRevoking => revocationStatus == SessionRevocationStatus.revoking;

  /// Hay una request en curso: no se superponen cargas y revocaciones (una
  /// lectura vieja podria volver a mostrar una sesion recien cerrada).
  bool get isBusy => isLoading || isRefreshing || isRevoking;

  bool get hasOtherSessions => sessions.any((session) => !session.isCurrent);

  ActiveSessionsState copyWith({
    ActiveSessionsLoadStatus? loadStatus,
    List<ActiveSession>? sessions,
    String? loadErrorMessage,
    bool? isRefreshing,
    String? refreshErrorMessage,
    SessionRevocationStatus? revocationStatus,
    String? revokingSessionId,
    bool clearRevokingSessionId = false,
    String? unconfirmedSessionId,
    bool clearUnconfirmedSessionId = false,
    String? revocationMessage,
    int? revocationResultVersion,
  }) {
    return ActiveSessionsState(
      loadStatus: loadStatus ?? this.loadStatus,
      sessions: sessions ?? this.sessions,
      loadErrorMessage: loadErrorMessage ?? this.loadErrorMessage,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      refreshErrorMessage: refreshErrorMessage ?? this.refreshErrorMessage,
      revocationStatus: revocationStatus ?? this.revocationStatus,
      revokingSessionId: clearRevokingSessionId
          ? null
          : revokingSessionId ?? this.revokingSessionId,
      unconfirmedSessionId: clearUnconfirmedSessionId
          ? null
          : unconfirmedSessionId ?? this.unconfirmedSessionId,
      revocationMessage: revocationMessage ?? this.revocationMessage,
      revocationResultVersion:
          revocationResultVersion ?? this.revocationResultVersion,
    );
  }
}
