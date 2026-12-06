sealed class ActiveSessionsEvent {
  const ActiveSessionsEvent();
}

/// Carga inicial de `GET /auth/sessions`, o reintento despues de un fallo.
class ActiveSessionsLoadRequested extends ActiveSessionsEvent {
  const ActiveSessionsLoadRequested();
}

/// Actualizacion manual: conserva el listado visible mientras espera.
class ActiveSessionsRefreshRequested extends ActiveSessionsEvent {
  const ActiveSessionsRefreshRequested();
}

/// Cerrar la sesion de otro dispositivo, ya confirmado por el usuario.
class ActiveSessionRevokeRequested extends ActiveSessionsEvent {
  const ActiveSessionRevokeRequested(this.sessionId);

  final String sessionId;
}
