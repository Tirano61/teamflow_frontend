/// Rol asignable a un miembro existente mediante
/// `PATCH /organizations/{organizationId}/members/{membershipId}/role`.
///
/// `OWNER` no esta en el enum a proposito: el backend lo rechaza con 400 y la
/// transferencia de ownership es un flujo aparte que todavia no existe. El rol
/// actual de un miembro sigue viajando como `String` en `Membership.role`
/// porque puede ser `OWNER`; este enum modela solo lo que se puede enviar.
///
/// Los helpers estaticos replican las reglas de permisos del backend para
/// decidir que acciones se pintan. Son control visual: la autoridad final es
/// el backend, que responde 403 si el rol no alcanza.
enum MembershipRole {
  member('MEMBER', 'Miembro'),
  developer('DEVELOPER', 'Desarrollador'),
  admin('ADMIN', 'Administrador');

  const MembershipRole(this.apiValue, this.label);

  /// Valor exacto que espera el backend en el body.
  final String apiValue;

  /// Texto visible en la UI.
  final String label;

  /// Rol de membresia que el backend nunca deja modificar desde este endpoint,
  /// sin importar quien haga el request.
  static const String ownerApiValue = 'OWNER';

  /// El rol asignable equivalente a [role], o `null` si no lo es.
  ///
  /// Devuelve `null` para `OWNER`, para un texto vacio y para cualquier rol
  /// que este frontend no conozca.
  static MembershipRole? fromApiValue(String role) {
    final normalized = role.trim().toUpperCase();

    for (final value in values) {
      if (value.apiValue == normalized) {
        return value;
      }
    }

    return null;
  }

  /// Texto visible de [role], tal como llega del backend.
  ///
  /// Incluye `OWNER`, que no es un valor del enum. Un rol que este frontend no
  /// conozca se muestra sin traducir.
  static String labelOf(String role) {
    if (role.trim().toUpperCase() == ownerApiValue) {
      return 'Propietario';
    }

    return fromApiValue(role)?.label ?? role.trim();
  }

  /// Roles que [actorRole] puede asignar en la organizacion activa.
  ///
  /// - `OWNER`: `ADMIN`, `DEVELOPER` y `MEMBER`.
  /// - `ADMIN`: `DEVELOPER` y `MEMBER`; no puede crear otros `ADMIN`.
  /// - Cualquier otro rol: ninguno, no puede administrar roles.
  static List<MembershipRole> assignableBy(String actorRole) {
    final normalized = actorRole.trim().toUpperCase();

    if (normalized == ownerApiValue) {
      return values;
    }

    if (normalized == admin.apiValue) {
      return const [member, developer];
    }

    return const [];
  }

  /// [actorRole] puede cambiar el rol de un miembro cuyo rol actual es
  /// [targetRole].
  ///
  /// En el backend el conjunto de roles modificables coincide con el de roles
  /// asignables para OWNER y para ADMIN, asi que alcanza con una regla: se
  /// puede editar a quien tiene un rol que ademas se podria volver a asignar.
  /// `OWNER` queda fuera porque no es un rol asignable.
  static bool canChangeRoleOf({
    required String actorRole,
    required String targetRole,
  }) {
    final target = fromApiValue(targetRole);
    if (target == null) {
      return false;
    }

    return assignableBy(actorRole).contains(target);
  }

  /// [actorRole] puede administrar miembros: listar
  /// `GET .../members/manage`, cambiar roles y suspender/reactivar.
  ///
  /// Solo `OWNER` y `ADMIN`. El resto de los roles recibe 403 del backend, asi
  /// que la entrada administrativa no se les pinta.
  static bool canManageMembers(String actorRole) {
    final normalized = actorRole.trim().toUpperCase();

    return normalized == ownerApiValue || normalized == admin.apiValue;
  }

  /// [actorRole] puede administrar los catalogos de la organizacion activa:
  /// crear, editar, activar/desactivar modulos, componentes y tags, y
  /// asociar/quitar componentes de un modulo.
  ///
  /// Solo `OWNER` y `ADMIN`. Coincide hoy con [canManageMembers], pero es otra
  /// regla del backend y puede evolucionar por separado. No depende del rol
  /// global `developer` del usuario.
  static bool canManageCatalogs(String actorRole) {
    final normalized = actorRole.trim().toUpperCase();

    return normalized == ownerApiValue || normalized == admin.apiValue;
  }

  /// [actorRole] tiene rol de gestion de Discussions en la organizacion
  /// activa: cambiar status, administrar asignaciones y modificar relaciones/
  /// contexto (modulos, componentes y tags), incluido el reemplazo de
  /// `moduleIds`/`componentIds`/`tagIds` en `PATCH .../discussions/:id`.
  ///
  /// `OWNER`, `ADMIN` y `DEVELOPER`. `MEMBER` participa (lee, crea, escribe
  /// mensajes y edita `title`/`type` de sus propias discussions) pero recibe
  /// 403 en estas operaciones. La regla de creador/autor no se deduce de aca:
  /// depende del usuario autenticado y la evalua quien pinta la accion. No
  /// depende del rol global `developer` del usuario.
  static bool canManageDiscussions(String actorRole) {
    final normalized = actorRole.trim().toUpperCase();

    return normalized == ownerApiValue ||
        normalized == admin.apiValue ||
        normalized == developer.apiValue;
  }

  /// [actorRole] puede abandonar voluntariamente la organizacion activa
  /// (`POST /organizations/{organizationId}/leave`).
  ///
  /// `ADMIN`, `DEVELOPER` y `MEMBER`. El `OWNER` no puede abandonar mientras
  /// siga siendo `OWNER` (409) y un rol desconocido tampoco ofrece la accion.
  /// No depende del rol global `developer` del usuario.
  static bool canLeaveOrganization(String actorRole) {
    return fromApiValue(actorRole) != null;
  }

  /// [actorRole] puede eliminar definitivamente la organizacion activa
  /// (`DELETE /organizations/{organizationId}`, previa verificacion por
  /// email).
  ///
  /// Solo `OWNER`. Es excluyente con [canLeaveOrganization]: el OWNER no puede
  /// abandonar y el resto de los roles no puede eliminar. No depende del rol
  /// global del usuario.
  static bool canDeleteOrganization(String actorRole) {
    return actorRole.trim().toUpperCase() == ownerApiValue;
  }

  /// [actorRole] puede renombrar la organizacion activa
  /// (`PATCH /organizations/{organizationId}`).
  ///
  /// Solo `OWNER`, como en el backend (`ADMIN`, `DEVELOPER` y `MEMBER`
  /// reciben 403). La membership `ACTIVE` la garantiza `/me/context`, que solo
  /// lista memberships activas. Es control visual: decide el backend.
  static bool canRenameOrganization(String actorRole) {
    return actorRole.trim().toUpperCase() == ownerApiValue;
  }

  /// [actorRole] puede suspender o reactivar un miembro cuyo rol actual es
  /// [targetRole] (`POST .../suspend` y `POST .../reactivate`).
  ///
  /// El alcance del backend es el mismo que el del cambio de rol: `OWNER`
  /// alcanza a `ADMIN`, `DEVELOPER` y `MEMBER`; `ADMIN` solo a `DEVELOPER` y
  /// `MEMBER`; el membership `OWNER` queda protegido para todos. La regla de
  /// auto-modificacion no se deduce de aca: depende del usuario autenticado y
  /// la evalua quien pinta la fila.
  static bool canChangeStatusOf({
    required String actorRole,
    required String targetRole,
  }) {
    final target = fromApiValue(targetRole);
    if (target == null) {
      return false;
    }

    return assignableBy(actorRole).contains(target);
  }
}
