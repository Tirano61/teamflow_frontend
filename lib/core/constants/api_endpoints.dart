/// Rutas de la API TeamFlow.
///
/// Hay dos familias de endpoints:
/// - Tenant: `/organizations/{organizationId}/workspace/...`
/// - Globales: `/workspace/...` (no pertenecen a una organizacion)
class ApiEndpoints {
  const ApiEndpoints._();

  // ---------------------------------------------------------------------------
  // Auth (publico)
  // ---------------------------------------------------------------------------

  /// Registro publico de usuarios. Crea la cuenta sin emitir credenciales:
  /// despues hay que iniciar sesion con [authSessionLogin].
  static const String authRegister = '/auth/register';

  /// Login con sesion: Access Token de 15 minutos + Refresh Token rotativo.
  static const String authSessionLogin = '/auth/session/login';

  /// Renovacion de credenciales con el Refresh Token del body.
  static const String authRefresh = '/auth/refresh';

  /// Revoca una sesion. Flutter lo llama solo con el Refresh Token del body
  /// (sin Access Token), asi funciona aunque el Access Token haya vencido.
  static const String authLogout = '/auth/logout';

  /// `POST /auth/password-recovery/request` (`{ email }`): responde 202 siempre
  /// igual, exista o no la cuenta. Publica: sin Access Token ni organizacion.
  static const String authPasswordRecoveryRequest =
      '/auth/password-recovery/request';

  /// `POST /auth/password-recovery/reset` (`{ email, code, newPassword }`):
  /// cambia la contrasena y revoca todas las sesiones del usuario. No emite
  /// credenciales. Publica: sin Access Token ni organizacion.
  static const String authPasswordRecoveryReset =
      '/auth/password-recovery/reset';

  // ---------------------------------------------------------------------------
  // Sesiones propias (autenticadas, sin organizationId)
  // ---------------------------------------------------------------------------

  /// `GET /auth/sessions`: sesiones **activas** del usuario autenticado, de la
  /// usada mas recientemente a la mas antigua. `current` marca la del Access
  /// Token enviado. Nunca incluye tokens ni hashes.
  static const String authSessions = '/auth/sessions';

  /// `DELETE /auth/sessions/{sessionId}`: revoca una sesion propia (204 sin
  /// cuerpo, tambien si ya estaba revocada o vencida). 404 si no existe o es
  /// de otro usuario (el backend no los distingue). Flutter lo usa solo para
  /// sesiones de otros dispositivos: la actual se cierra con el logout de
  /// siempre.
  static String authSessionById(String sessionId) =>
      '$authSessions/${Uri.encodeComponent(sessionId)}';

  // ---------------------------------------------------------------------------
  // Globales (autenticados, sin organizationId)
  // ---------------------------------------------------------------------------

  /// Contexto del usuario autenticado: `/me/context`.
  static const String me = '/me';

  static const String meContext = '$me/context';

  /// Perfil propio: `GET /me/profile` (consulta) y `PATCH /me/profile`
  /// (solo `fullName`). La identidad sale del Access Token.
  static const String meProfile = '$me/profile';

  /// `POST /me/password`: cambio de la contrasena propia. Revoca todas las
  /// sesiones del usuario, incluida la actual, y no emite credenciales.
  static const String mePassword = '$me/password';

  static const String globalWorkspace = '/workspace';

  static const String devices = '$globalWorkspace/devices';

  static const String notifications = '$globalWorkspace/notifications';

  static const String notificationsTest = '$notifications/test';

  // ---------------------------------------------------------------------------
  // Usuarios (autenticados, sin organizationId)
  // ---------------------------------------------------------------------------

  static const String users = '/users';

  /// `GET /users/search?q={query}&limit={limit}`.
  ///
  /// Busqueda global de usuarios registrados: no pertenece a ninguna
  /// organizacion, por lo que no recibe `organizationId`. `q` y `limit` viajan
  /// como query parameters del `RestClient` (el path no los puede llevar: el
  /// cliente escaparia el `?`).
  static const String userSearch = '$users/search';

  // ---------------------------------------------------------------------------
  // Invitaciones (autenticadas, sin organizationId)
  // ---------------------------------------------------------------------------

  static const String organizationInvitations = '/organization-invitations';

  /// `POST /organization-invitations/{token}/accept`.
  ///
  /// El usuario autenticado debe tener el mismo email que la invitacion.
  static String organizationInvitationAccept(String token) =>
      '$organizationInvitations/${Uri.encodeComponent(token)}/accept';

  /// `POST /organization-invitations/{token}/reject`.
  ///
  /// Solo el destinatario de la invitacion puede rechazarla (`PENDING ->
  /// REJECTED`). Sin body; no crea ni modifica memberships.
  static String organizationInvitationReject(String token) =>
      '$organizationInvitations/${Uri.encodeComponent(token)}/reject';

  // ---------------------------------------------------------------------------
  // Base tenant
  // ---------------------------------------------------------------------------

  /// Coleccion de organizaciones.
  ///
  /// `POST /organizations` crea una organizacion nueva y deja al usuario
  /// autenticado como `OWNER`.
  static const String organizations = '/organizations';

  /// `/organizations/{organizationId}`
  ///
  /// `PATCH` renombra la organizacion (body `{ "name" }`, 200 con
  /// `id`, `name`, `slug` y `role`). Solo el `OWNER` con membership `ACTIVE`;
  /// el slug no cambia.
  ///
  /// `DELETE` elimina definitivamente la organizacion (204, sin body). Solo
  /// el `OWNER` con una SecurityVerification `DELETE_ORGANIZATION` ya
  /// verificada; la autorizacion la busca el backend, no viaja en el request.
  static String organizationById(String organizationId) =>
      '$organizations/${Uri.encodeComponent(organizationId)}';

  /// `POST /organizations/{organizationId}/security-verifications`
  ///
  /// Envia un codigo de 6 digitos al email del usuario autenticado para una
  /// operacion sensible (`purpose`). Invalida las verificaciones abiertas
  /// anteriores del mismo usuario + organizacion + purpose.
  static String organizationSecurityVerifications(String organizationId) =>
      '${organizationById(organizationId)}/security-verifications';

  /// `POST /organizations/{organizationId}/security-verifications/{verificationId}/verify`
  ///
  /// Verifica el codigo recibido por email. No ejecuta ni consume la
  /// operacion sensible: solo deja la autorizacion `VERIFIED`.
  static String organizationSecurityVerificationVerify(
    String organizationId,
    String verificationId,
  ) =>
      '${organizationSecurityVerifications(organizationId)}'
      '/${Uri.encodeComponent(verificationId)}/verify';

  /// `/organizations/{organizationId}/members`
  ///
  /// Devuelve los miembros ACTIVE de la organizacion. Requiere membership
  /// ACTIVE del usuario autenticado en esa misma organizacion.
  static String organizationMembers(String organizationId) =>
      '${organizationById(organizationId)}/members';

  /// `/organizations/{organizationId}/members/manage`
  ///
  /// Listado administrativo: devuelve los memberships ACTIVE **y** SUSPENDED
  /// de la organizacion. Solo OWNER/ADMIN con membership ACTIVE pueden usarlo;
  /// DEVELOPER y MEMBER reciben 403. `manage` es un segmento fijo y no
  /// colisiona con las rutas `.../members/{membershipId}/...`.
  static String organizationMembersManage(String organizationId) =>
      '${organizationMembers(organizationId)}/manage';

  /// `PATCH /organizations/{organizationId}/members/{membershipId}/role`
  ///
  /// Cambia el rol de un miembro ACTIVE de la organizacion. Solo OWNER/ADMIN
  /// pueden usarlo y `OWNER` no es un rol asignable. No crea ni elimina
  /// memberships, no toca `status` y no transfiere ownership.
  static String organizationMemberRole(
    String organizationId,
    String membershipId,
  ) =>
      '${organizationMembers(organizationId)}'
      '/${Uri.encodeComponent(membershipId)}/role';

  /// `POST /organizations/{organizationId}/members/{membershipId}/suspend`
  ///
  /// Pasa el `status` del membership de `ACTIVE` a `SUSPENDED`. No elimina el
  /// membership ni toca `role`, `joinedAt` o `user`. Solo OWNER/ADMIN; el
  /// membership `OWNER` y el propio del requester estan protegidos (403).
  static String organizationMemberSuspend(
    String organizationId,
    String membershipId,
  ) =>
      '${organizationMembers(organizationId)}'
      '/${Uri.encodeComponent(membershipId)}/suspend';

  /// `POST /organizations/{organizationId}/members/{membershipId}/reactivate`
  ///
  /// Pasa el `status` del membership de `SUSPENDED` a `ACTIVE` conservando el
  /// rol que tenia. Mismas reglas de permisos que `suspend`.
  static String organizationMemberReactivate(
    String organizationId,
    String membershipId,
  ) =>
      '${organizationMembers(organizationId)}'
      '/${Uri.encodeComponent(membershipId)}/reactivate';

  /// `POST /organizations/{organizationId}/leave`
  ///
  /// Abandono voluntario de la organizacion por el usuario autenticado: su
  /// Membership pasa de `ACTIVE` a `LEFT`. Sin body; el usuario sale del JWT.
  /// El `OWNER` no puede abandonar (409).
  static String organizationLeave(String organizationId) =>
      '${organizationById(organizationId)}/leave';

  /// `/organizations/{organizationId}/invitations`
  ///
  /// `POST` crea una invitacion para un usuario ya registrado (`userId` +
  /// `role`). `GET` devuelve las invitaciones enviadas por esa organizacion,
  /// mas recientes primero. Solo OWNER/ADMIN de esa organizacion pueden
  /// usarlos.
  static String organizationInvitationsByOrganization(String organizationId) =>
      '${organizationById(organizationId)}/invitations';

  /// `POST /organizations/{organizationId}/invitations/{invitationId}/cancel`
  ///
  /// Sin body. Solo OWNER/ADMIN y solo sobre una invitacion `PENDING`: el
  /// backend responde 409 si ya no lo esta.
  static String organizationInvitationCancel(
    String organizationId,
    String invitationId,
  ) =>
      '${organizationInvitationsByOrganization(organizationId)}'
      '/${Uri.encodeComponent(invitationId)}/cancel';

  /// `/organizations/{organizationId}/workspace`
  static String workspace(String organizationId) =>
      '${organizationById(organizationId)}/workspace';

  // ---------------------------------------------------------------------------
  // Modules
  // ---------------------------------------------------------------------------

  static String modules(String organizationId) =>
      '${workspace(organizationId)}/modules';

  static String modulesAll(String organizationId) =>
      '${modules(organizationId)}/all';

  static String moduleById(String organizationId, String moduleId) =>
      '${modules(organizationId)}/$moduleId';

  static String moduleAllById(String organizationId, String moduleId) =>
      '${modulesAll(organizationId)}/$moduleId';

  static String moduleActiveById(String organizationId, String moduleId) =>
      '${moduleById(organizationId, moduleId)}/active';

  /// `/organizations/{organizationId}/workspace/modules/{moduleId}/components`
  static String moduleComponents(String organizationId, String moduleId) =>
      '${moduleById(organizationId, moduleId)}/components';

  static String moduleComponentByIds(
    String organizationId,
    String moduleId,
    String componentId,
  ) => '${moduleComponents(organizationId, moduleId)}/$componentId';

  // ---------------------------------------------------------------------------
  // Components
  // ---------------------------------------------------------------------------

  static String components(String organizationId) =>
      '${workspace(organizationId)}/components';

  static String componentsAll(String organizationId) =>
      '${components(organizationId)}/all';

  static String componentById(String organizationId, String componentId) =>
      '${components(organizationId)}/$componentId';

  static String componentAllById(String organizationId, String componentId) =>
      '${componentsAll(organizationId)}/$componentId';

  static String componentActiveById(
    String organizationId,
    String componentId,
  ) => '${componentById(organizationId, componentId)}/active';

  /// `/organizations/{organizationId}/workspace/components/{componentId}/modules`
  static String componentModules(String organizationId, String componentId) =>
      '${componentById(organizationId, componentId)}/modules';

  // ---------------------------------------------------------------------------
  // Tags
  // ---------------------------------------------------------------------------

  static String tags(String organizationId) =>
      '${workspace(organizationId)}/tags';

  static String tagsAll(String organizationId) => '${tags(organizationId)}/all';

  static String tagById(String organizationId, String tagId) =>
      '${tags(organizationId)}/$tagId';

  static String tagActiveById(String organizationId, String tagId) =>
      '${tagById(organizationId, tagId)}/active';

  // ---------------------------------------------------------------------------
  // Developers
  // ---------------------------------------------------------------------------

  static String developers(String organizationId) =>
      '${workspace(organizationId)}/developers';

  // ---------------------------------------------------------------------------
  // Discussions
  // ---------------------------------------------------------------------------

  static String discussions(String organizationId) =>
      '${workspace(organizationId)}/discussions';

  static String discussionById(String organizationId, String discussionId) =>
      '${discussions(organizationId)}/$discussionId';

  static String discussionStatusById(
    String organizationId,
    String discussionId,
  ) => '${discussionById(organizationId, discussionId)}/status';

  static String discussionReadById(
    String organizationId,
    String discussionId,
  ) => '${discussionById(organizationId, discussionId)}/read';

  static String discussionAssignmentsById(
    String organizationId,
    String discussionId,
  ) => '${discussionById(organizationId, discussionId)}/assignments';

  static String discussionAssignmentByIds(
    String organizationId,
    String discussionId,
    String developerUserId,
  ) =>
      '${discussionAssignmentsById(organizationId, discussionId)}/$developerUserId';

  // ---------------------------------------------------------------------------
  // Discussion context (modules / components / tags)
  // ---------------------------------------------------------------------------

  /// `discussions/{discussionId}/modules`
  static String discussionModules(String organizationId, String discussionId) =>
      '${discussionById(organizationId, discussionId)}/modules';

  /// `discussions/{discussionId}/modules/{moduleId}`
  static String discussionModuleByIds(
    String organizationId,
    String discussionId,
    String moduleId,
  ) => '${discussionModules(organizationId, discussionId)}/$moduleId';

  /// `discussions/{discussionId}/components`
  static String discussionComponents(
    String organizationId,
    String discussionId,
  ) => '${discussionById(organizationId, discussionId)}/components';

  /// `discussions/{discussionId}/components/{componentId}`
  static String discussionComponentByIds(
    String organizationId,
    String discussionId,
    String componentId,
  ) => '${discussionComponents(organizationId, discussionId)}/$componentId';

  /// `discussions/{discussionId}/tags`
  static String discussionTags(String organizationId, String discussionId) =>
      '${discussionById(organizationId, discussionId)}/tags';

  /// `discussions/{discussionId}/tags/{tagId}`
  static String discussionTagByIds(
    String organizationId,
    String discussionId,
    String tagId,
  ) => '${discussionTags(organizationId, discussionId)}/$tagId';

  // ---------------------------------------------------------------------------
  // Discussion messages
  // ---------------------------------------------------------------------------

  static String discussionMessagesByDiscussionId(
    String organizationId,
    String discussionId,
  ) => '${discussionById(organizationId, discussionId)}/messages';

  static String discussionMessageFilesByDiscussionId(
    String organizationId,
    String discussionId,
  ) =>
      '${discussionMessagesByDiscussionId(organizationId, discussionId)}/files';

  static String discussionMessageByIds(
    String organizationId,
    String discussionId,
    String messageId,
  ) =>
      '${discussionMessagesByDiscussionId(organizationId, discussionId)}/$messageId';
}
