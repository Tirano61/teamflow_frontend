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
  const AuthLogoutRequested({this.infoMessage = ''});

  /// Aviso opcional para el login (por ejemplo, despues de un cambio de
  /// contrasena sin confirmar). Vacio en el logout de siempre.
  final String infoMessage;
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
/// hecho por el propio usuario (crear organizacion, aceptar invitacion,
/// abandonar o eliminar): la regla de 0 / 1 / varias organizaciones se
/// resuelve una sola vez dentro de `AuthBloc`. Mientras dura no hay
/// organizacion activa y, si falla, se muestra el error de contexto: despues
/// de abandonar o eliminar una organizacion no se puede seguir mostrando la
/// lista vieja. Para actualizar sin interrumpir, ver
/// [AuthUserContextSyncRequested].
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

/// Motivo de una actualizacion en segundo plano de `GET /me/context`.
enum UserContextSyncTrigger {
  /// La app volvio a primer plano (Android/iOS) o la pestana volvio a ser
  /// visible (Web).
  appResumed,

  /// Se abrio el selector de organizaciones o el onboarding sin
  /// organizacion.
  selectorOpened,

  /// El usuario pidio actualizar, o una accion detecto que la lista que ve
  /// puede estar desactualizada (por ejemplo, una invitacion que ya no es
  /// valida). No se limita por tiempo.
  manual,

  /// Termino (o quedo sin confirmar) una accion del usuario que cambia lo que
  /// devuelve `/me/context`: renombrar la organizacion, rechazar una
  /// invitacion o un fallo al responder una invitacion. No se limita por
  /// tiempo y, si ya hay una carga en curso (que pudo empezar antes de la
  /// accion), se encola una sola actualizacion para cuando termine en lugar
  /// de descartarse.
  actionResult,
}

/// Actualiza `GET /me/context` sin interrumpir lo que el usuario esta viendo.
///
/// A diferencia de [AuthUserContextRefreshRequested] (recarga despues de una
/// accion del propio usuario que cambia su pertenencia), esta actualizacion:
/// - no deja el Workspace sin organizacion mientras espera la respuesta;
/// - si falla, conserva el contexto anterior y solo informa el error;
/// - se descarta si ya hay una recarga en curso y se limita por tiempo segun
///   [trigger].
class AuthUserContextSyncRequested extends AuthEvent {
  const AuthUserContextSyncRequested(this.trigger);

  final UserContextSyncTrigger trigger;
}

/// El backend confirmo el renombrado de una organizacion
/// (`PATCH /organizations/{organizationId}` respondio 200).
///
/// Aplica el nombre de la respuesta al contexto en memoria (selector, AppBar,
/// Configuracion) sin cambiar la organizacion activa ni reiniciar el
/// Workspace, y pide una actualizacion de `/me/context` para confirmarlo.
///
/// [sessionId] es la sesion en la que se envio el renombrado: si ya no es la
/// actual (logout, sesion vencida, otra cuenta) el evento se descarta.
class AuthOrganizationRenamed extends AuthEvent {
  const AuthOrganizationRenamed({
    required this.sessionId,
    required this.organizationId,
    required this.name,
  });

  final String sessionId;

  /// `id` de la respuesta del backend, no el de la pantalla.
  final String organizationId;

  /// `name` de la respuesta del backend (ya recortado por el backend).
  final String name;
}

/// El backend confirmo el rechazo de una invitacion
/// (`POST /organization-invitations/{token}/reject` respondio 201).
///
/// Quita la invitacion de las pendientes en memoria (lista y contador) y pide
/// una actualizacion de `/me/context` para confirmarlo. No agrega memberships
/// ni cambia la organizacion activa.
///
/// [sessionId] es la sesion en la que se envio el rechazo: si ya no es la
/// actual el evento se descarta.
class AuthPendingInvitationRejected extends AuthEvent {
  const AuthPendingInvitationRejected({
    required this.sessionId,
    required this.invitationId,
  });

  final String sessionId;

  /// `invitationId` de la respuesta del backend.
  final String invitationId;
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

/// El backend confirmo el cambio de contrasena hecho desde esta sesion y
/// revoco todas las sesiones del usuario. Las credenciales locales ya se
/// borraron (sin `POST /auth/logout`): solo queda salir del estado
/// autenticado y volver al login.
class AuthPasswordChangedDetected extends AuthEvent {
  const AuthPasswordChangedDetected(this.message);

  final String message;
}
