sealed class ActiveSessionsEvent {
  const ActiveSessionsEvent();
}

/// Carga inicial de `GET /auth/sessions`, o reintento despues de un fallo.
class ActiveSessionsLoadRequested extends ActiveSessionsEvent {
  const ActiveSessionsLoadRequested();
}

/// Actualizacion del listado: conserva el listado visible mientras espera.
class ActiveSessionsRefreshRequested extends ActiveSessionsEvent {
  const ActiveSessionsRefreshRequested({this.keepRevocationResult = false});

  /// `true` en la actualizacion que sigue a una revocacion: su aviso sigue
  /// visible. Una actualizacion manual lo descarta, salvo que la revocacion
  /// haya quedado sin confirmar (el listado nuevo es el que la resuelve).
  final bool keepRevocationResult;
}

/// Cerrar la sesion de otro dispositivo, ya confirmado por el usuario.
class ActiveSessionRevokeRequested extends ActiveSessionsEvent {
  const ActiveSessionRevokeRequested(this.sessionId);

  final String sessionId;
}
