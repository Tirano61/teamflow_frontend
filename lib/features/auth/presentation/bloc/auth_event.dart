sealed class AuthEvent {
  const AuthEvent();
}

class AuthBootstrapRequested extends AuthEvent {
  const AuthBootstrapRequested();
}

class AuthLoginSubmitted extends AuthEvent {
  const AuthLoginSubmitted({required this.email, required this.password});

  final String email;
  final String password;
}

class AuthLogoutRequested extends AuthEvent {
  const AuthLogoutRequested();
}

/// El usuario eligio una organizacion en `OrganizationSelectionPage`.
class AuthOrganizationSelected extends AuthEvent {
  const AuthOrganizationSelected(this.organizationId);

  final String organizationId;
}

/// El usuario creo una organizacion (`POST /organizations`).
///
/// No la da por activa: deja el id como preferencia y recarga `/me/context`,
/// que es quien confirma la membership y devuelve el rol real asignado por el
/// backend. Si la organizacion no aparece en el contexto, no se cambia de
/// organizacion activa.
class AuthOrganizationCreated extends AuthEvent {
  const AuthOrganizationCreated(this.organizationId);

  final String organizationId;
}

/// Recarga de `GET /me/context` y de la organizacion activa derivada de el.
///
/// Es la accion reutilizable que dispara cualquier cambio de pertenencia
/// (crear organizacion, aceptar invitacion): la regla de 0 / 1 / varias
/// organizaciones se resuelve una sola vez dentro de `AuthBloc`.
class AuthUserContextRefreshRequested extends AuthEvent {
  const AuthUserContextRefreshRequested();
}

/// Reintento manual de `GET /me/context` tras un fallo de carga.
///
/// Es un [AuthUserContextRefreshRequested] con otro nombre de intencion: lo
/// atiende el mismo handler para no duplicar la logica de resolucion.
class AuthUserContextRetryRequested extends AuthUserContextRefreshRequested {
  const AuthUserContextRetryRequested();
}

class AuthSessionRequiredDetected extends AuthEvent {
  const AuthSessionRequiredDetected(this.message);

  final String message;
}

class AuthSessionExpiredDetected extends AuthEvent {
  const AuthSessionExpiredDetected(this.message);

  final String message;
}

/// Otra pestana (Web) cerro la sesion o inicio otra. La sesion persistida es
/// de esa pestana: esta solo deja de estar autenticada.
class AuthSessionEndedElsewhereDetected extends AuthEvent {
  const AuthSessionEndedElsewhereDetected(this.message);

  final String message;
}
