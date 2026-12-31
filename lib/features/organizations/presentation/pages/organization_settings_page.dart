import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../../memberships/domain/entities/membership_role.dart';
import '../../../memberships/presentation/bloc/membership_bloc.dart';
import '../../../memberships/presentation/bloc/membership_event.dart';
import '../../../memberships/presentation/bloc/membership_state.dart';
import '../../../organization_invitations/presentation/widgets/invite_member_action.dart';
import '../../../user_context/domain/entities/user_organization.dart';
import '../../../user_context/presentation/widgets/active_organization_action.dart';
import '../../../user_context/presentation/widgets/organization_role_chip.dart';
import '../bloc/organization_deletion_bloc.dart';
import '../bloc/organization_deletion_state.dart';
import '../widgets/delete_organization_action.dart';
import '../widgets/rename_organization_dialog.dart';

/// Configuracion de la organizacion activa.
///
/// Es un concentrador de navegacion y de las opciones personales de la
/// membresia. La organizacion sobre la que opera es siempre la activa, leida de
/// `AuthState.activeOrganization` (que resuelve `activeOrganizationId` contra
/// el `/me/context` ya cargado). No guarda ningun `organizationId` propio, asi
/// que no puede quedar apuntando a una organizacion vieja: al cambiar de
/// organizacion la pila se reinicia sobre `home` y esta ruta se descarta.
///
/// Se abre para cualquier Membership ACTIVE y cada seccion se decide por el
/// `MembershipRole` de la organizacion activa (nunca por el rol global):
///
/// - OWNER/ADMIN: General, catalogos y miembros. En General solo el OWNER
///   puede cambiar el nombre (`PATCH /organizations/{organizationId}`); el
///   slug no se edita.
/// - ADMIN/DEVELOPER/MEMBER: `Abandonar organizacion` en la Zona de peligro.
/// - OWNER: `Eliminar organizacion` en la Zona de peligro (no puede abandonar
///   sin transferir la propiedad).
///
/// Es control visual: la autoridad final es el backend, que responde 403 en
/// cada endpoint administrativo, 409 si el OWNER intenta abandonar y 403 si
/// alguien que no es OWNER intenta eliminar.
///
/// Abandonar y eliminar siguen el mismo camino que cualquier cambio de
/// pertenencia: con el exito de `POST .../leave` o el 204 de `DELETE
/// /organizations/{organizationId}` se pide `AuthUserContextRefreshRequested`
/// y `AuthBloc` resuelve la nueva organizacion activa. El reinicio de la pila
/// lo hace el listener central de `app.dart` cuando cambia (o se pierde) la
/// organizacion activa; esta pantalla no navega por su cuenta.
class OrganizationSettingsPage extends StatelessWidget {
  const OrganizationSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final organization = authState.activeOrganization;
    final role = organization?.role ?? '';

    // Desde que se confirma el abandono hasta que `AuthBloc` termina de
    // recargar `/me/context` la pantalla no se puede cerrar: el reinicio de la
    // navegacion lo decide el resultado del contexto.
    final isLeaving = context.select<MembershipBloc, bool>(
      (bloc) =>
          bloc.state.leaveStatus != LeaveOrganizationStatus.idle &&
          bloc.state.leaveStatus != LeaveOrganizationStatus.error,
    );

    // Mismo criterio para la eliminacion: durante el `DELETE` y despues del
    // 204, hasta que `/me/context` resuelva el destino.
    final isDeleting = context.select<OrganizationDeletionBloc, bool>(
      (bloc) =>
          bloc.state.status == OrganizationDeletionStatus.deleting ||
          bloc.state.status == OrganizationDeletionStatus.deleted,
    );

    return MultiBlocListener(
      listeners: [
        BlocListener<MembershipBloc, MembershipState>(
          listenWhen: (previous, current) =>
              previous.leaveStatus != current.leaveStatus,
          listener: _onLeaveStatusChanged,
        ),
        BlocListener<OrganizationDeletionBloc, OrganizationDeletionState>(
          listenWhen: (previous, current) => previous.status != current.status,
          listener: _onDeletionStatusChanged,
        ),
      ],
      child: PopScope(
        canPop: !isLeaving && !isDeleting,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Configuración de organización'),
            actions: const [ActiveOrganizationAction()],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: _buildBody(
                context,
                organization: organization,
                role: role,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onLeaveStatusChanged(BuildContext context, MembershipState state) {
    switch (state.leaveStatus) {
      case LeaveOrganizationStatus.success:
        // El backend ya saco la organizacion de las memberships ACTIVE: la
        // lista y la organizacion activa las vuelve a resolver `AuthBloc`
        // contra `/me/context`, nunca esta pantalla.
        context.read<AuthBloc>().add(const AuthUserContextRefreshRequested());
      case LeaveOrganizationStatus.error:
        final message = state.leaveErrorMessage.trim();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                message.isEmpty
                    ? 'No se pudo abandonar la organización.'
                    : message,
              ),
            ),
          );
      case LeaveOrganizationStatus.idle:
      case LeaveOrganizationStatus.leaving:
        break;
    }
  }

  void _onDeletionStatusChanged(
    BuildContext context,
    OrganizationDeletionState state,
  ) {
    switch (state.status) {
      // 204, o el flujo termino sin eliminacion confirmada: 403 en algun paso
      // (permisos u organizacion cambiaron) o resultado del `DELETE` sin
      // confirmar, en el que la organizacion pudo haber desaparecido.
      case OrganizationDeletionStatus.deleted:
      case OrganizationDeletionStatus.aborted:
        // Ni la lista de organizaciones ni la organizacion activa se corrigen
        // a mano: las vuelve a resolver `AuthBloc` contra `/me/context`. Si
        // la organizacion ya no aparece, el listener central reinicia la pila
        // y cierra esta pantalla junto con sus blocs.
        context.read<AuthBloc>().add(const AuthUserContextRefreshRequested());
      case OrganizationDeletionStatus.idle:
      case OrganizationDeletionStatus.requestingCode:
      case OrganizationDeletionStatus.awaitingCode:
      case OrganizationDeletionStatus.verifyingCode:
      case OrganizationDeletionStatus.verified:
      case OrganizationDeletionStatus.deleting:
        break;
    }
  }

  Widget _buildBody(
    BuildContext context, {
    required UserOrganization? organization,
    required String role,
  }) {
    // Sin organizacion activa no hay nada que configurar. Puede pasar si la
    // ruta se abre justo mientras se recarga `/me/context`.
    if (organization == null) {
      return const _SettingsMessage(
        icon: Icons.apartment_outlined,
        message:
            'No hay una organización activa. Elegí una organización para '
            'configurarla.',
      );
    }

    final canDelete = MembershipRole.canDeleteOrganization(role);
    final canRename = MembershipRole.canRenameOrganization(role);
    final canManageMembers = MembershipRole.canManageMembers(role);
    final canManageCatalogs = MembershipRole.canManageCatalogs(role);
    final canLeave = MembershipRole.canLeaveOrganization(role);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        _OrganizationHeaderCard(organization: organization),
        if (canManageMembers) ...[
          const SizedBox(height: AppSpacing.xl),
          _SettingsSection(
            title: 'General',
            description: canRename
                ? 'Datos de la organización. Como propietario puedes cambiar '
                      'el nombre; el identificador no se modifica.'
                : 'Datos de la organización. Solo el propietario puede '
                      'cambiar el nombre; el identificador no se modifica.',
            children: [
              if (canRename)
                _EditableRow(
                  icon: Icons.badge_outlined,
                  label: 'Nombre',
                  value: organization.name,
                  actionTooltip: 'Cambiar nombre',
                  onTap: () => showRenameOrganizationDialog(context),
                )
              else
                _ReadOnlyRow(
                  icon: Icons.badge_outlined,
                  label: 'Nombre',
                  value: organization.name,
                ),
              _ReadOnlyRow(
                icon: Icons.link_rounded,
                label: 'Identificador',
                value: organization.slug,
              ),
            ],
          ),
        ],
        if (canManageCatalogs) ...[
          const SizedBox(height: AppSpacing.xl),
          _SettingsSection(
            title: 'Módulos, componentes y etiquetas',
            description:
                'Catálogos de la organización activa. Un módulo de trabajo puede '
                'tener varios componentes y un componente puede pertenecer a '
                'varios módulos. La relación se administra desde cualquiera de '
                'los dos lados. Desactivar no elimina: se puede reactivar.',
            children: [
              _SettingsTile(
                icon: Icons.widgets_outlined,
                title: 'Módulos de trabajo',
                subtitle: 'Catálogo de módulos y sus componentes asociados',
                onTap: () =>
                    Navigator.pushNamed(context, AppRoutes.workModules),
              ),
              _SettingsTile(
                icon: Icons.donut_small_outlined,
                title: 'Componentes',
                subtitle: 'Catálogo de componentes y los módulos que los usan',
                onTap: () => Navigator.pushNamed(context, AppRoutes.components),
              ),
              _SettingsTile(
                icon: Icons.sell_outlined,
                title: 'Etiquetas',
                subtitle: 'Etiquetas de la organización para clasificar',
                onTap: () => Navigator.pushNamed(context, AppRoutes.tags),
              ),
            ],
          ),
        ],
        if (canManageMembers) ...[
          const SizedBox(height: AppSpacing.xl),
          _SettingsSection(
            title: 'Miembros',
            description:
                'Administración de las membresías de la organización activa. El '
                'directorio general sigue estando fuera de la configuración: es '
                'informativo para todos los miembros.',
            children: [
              _SettingsTile(
                icon: Icons.manage_accounts_outlined,
                title: 'Administrar miembros',
                subtitle: 'Roles, suspensiones y reactivaciones',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.organizationMembersManage,
                ),
              ),
              _SettingsTile(
                icon: Icons.person_add_alt_1_outlined,
                title: 'Invitar miembro',
                subtitle:
                    'Buscar un usuario registrado y enviarle una invitación',
                onTap: () => InviteMemberAction.openInviteFlow(context),
              ),
              _SettingsTile(
                icon: Icons.outgoing_mail,
                title: 'Invitaciones enviadas',
                subtitle:
                    'Estado de las invitaciones y cancelación de pendientes',
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.organizationInvitations,
                ),
              ),
            ],
          ),
        ],
        // Visible para todos los roles: su contenido cambia segun el rol
        // (abandonar para ADMIN/DEVELOPER/MEMBER, eliminar para OWNER).
        const SizedBox(height: AppSpacing.xl),
        _DangerZoneSection(
          organizationName: organization.displayName,
          // La confirmacion por nombre usa el nombre real, nunca el slug.
          deleteConfirmationName: organization.name.trim(),
          canDelete: canDelete,
          canLeave: canLeave,
        ),
      ],
    );
  }
}

/// Identifica la organizacion que se esta configurando.
///
/// Nombre, slug y rol salen del contexto ya cargado: no dispara ninguna
/// llamada extra.
class _OrganizationHeaderCard extends StatelessWidget {
  const _OrganizationHeaderCard({required this.organization});

  final UserOrganization organization;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final name = organization.displayName;
    final slug = organization.slug.trim();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.apartment_outlined, color: colorScheme.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'Organización sin nombre' : name,
                    style: textTheme.titleMedium,
                  ),
                  if (slug.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      slug,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (organization.role.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    OrganizationRoleChip(role: organization.role),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bloque de configuracion: titulo, aclaracion y las entradas de la seccion.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.children,
    this.description,
  });

  final String title;
  final String? description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final detail = description?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: textTheme.titleSmall),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            detail,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: children),
        ),
      ],
    );
  }
}

/// Entrada de configuracion que abre una pantalla ya existente.
class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

/// Dato de la organizacion que el usuario actual puede editar.
///
/// El valor sale siempre del contexto ya cargado: al confirmarse el cambio se
/// repinta con el dato nuevo sin recargar la pantalla.
class _EditableRow extends StatelessWidget {
  const _EditableRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.actionTooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String actionTooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = value.trim();
    final primary = Theme.of(context).colorScheme.primary;

    return ListTile(
      leading: Icon(icon, color: primary),
      title: Text(label),
      subtitle: Text(text.isEmpty ? 'Sin definir' : text),
      trailing: IconButton(
        tooltip: actionTooltip,
        icon: Icon(Icons.edit_outlined, color: primary),
        onPressed: onTap,
      ),
      onTap: onTap,
    );
  }
}

/// Dato de la organizacion que el usuario actual no puede editar.
class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = value.trim();

    return ListTile(
      leading: Icon(
        icon,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(label),
      subtitle: Text(text.isEmpty ? 'Sin definir' : text),
    );
  }
}

/// `Zona de peligro` de la organizacion activa.
///
/// Reune dos acciones de alcance distinto, y el texto de cada una lo deja
/// explicito:
///
/// - `Abandonar organizacion` (ADMIN/DEVELOPER/MEMBER): afecta solo a la
///   membresia del usuario actual; la organizacion y sus datos siguen
///   existiendo.
/// - `Eliminar organizacion` (OWNER): elimina la organizacion y todos sus
///   datos para todos los miembros, con verificacion por email
///   ([DeleteOrganizationTile]).
///
/// Son excluyentes: el OWNER no ve `Abandonar` (el backend responde 409
/// mientras siga siendo OWNER y la transferencia de propiedad todavia no
/// existe) y el resto de los roles no ve `Eliminar`.
class _DangerZoneSection extends StatelessWidget {
  const _DangerZoneSection({
    required this.organizationName,
    required this.deleteConfirmationName,
    required this.canDelete,
    required this.canLeave,
  });

  final String organizationName;
  final String deleteConfirmationName;
  final bool canDelete;
  final bool canLeave;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final tiles = <Widget>[
      if (canLeave) _LeaveOrganizationTile(organizationName: organizationName),
      if (canDelete)
        DeleteOrganizationTile(organizationName: deleteConfirmationName),
    ];

    // Un rol que este frontend no conoce no tiene ninguna accion para ofrecer.
    if (tiles.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Zona de peligro',
          style: textTheme.titleSmall?.copyWith(color: colorScheme.error),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          canDelete
              ? 'Acción irreversible. Eliminar afecta a toda la organización y '
                    'a todos sus miembros. Como propietario no puedes '
                    'abandonarla: para eso primero tendrías que transferir la '
                    'propiedad.'
              : 'Abandonar afecta solo a tu membresía: la organización y sus '
                    'datos siguen existiendo. Solo el propietario puede '
                    'eliminar la organización.',
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: tiles),
        ),
      ],
    );
  }
}

/// `Abandonar organizacion` del usuario actual.
///
/// Pide confirmacion antes de emitir `LeaveOrganizationRequested` y, mientras
/// el abandono y la recarga posterior de `/me/context` estan en curso, queda
/// deshabilitada con un indicador de progreso: no hay doble submit. Si el
/// backend falla se vuelve a habilitar para reintentar.
class _LeaveOrganizationTile extends StatelessWidget {
  const _LeaveOrganizationTile({required this.organizationName});

  final String organizationName;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final leaveStatus = context.select<MembershipBloc, LeaveOrganizationStatus>(
      (bloc) => bloc.state.leaveStatus,
    );
    final isBusy =
        leaveStatus == LeaveOrganizationStatus.leaving ||
        leaveStatus == LeaveOrganizationStatus.success;

    return ListTile(
      enabled: !isBusy,
      leading: Icon(Icons.logout_rounded, color: colorScheme.error),
      title: Text(
        'Abandonar organización',
        style: TextStyle(color: isBusy ? null : colorScheme.error),
      ),
      subtitle: Text(
        leaveStatus == LeaveOrganizationStatus.success
            ? 'Actualizando tus organizaciones...'
            : 'Pierdes el acceso a esta organización. La organización y sus '
                  'datos no se eliminan.',
      ),
      trailing: isBusy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: isBusy ? null : () => _confirmAndLeave(context),
    );
  }

  Future<void> _confirmAndLeave(BuildContext context) async {
    final bloc = context.read<MembershipBloc>();
    final name = organizationName.trim();
    final target = name.isEmpty ? 'esta organización' : name;
    final errorColor = Theme.of(context).colorScheme.error;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(
          name.isEmpty ? 'Abandonar organización' : 'Abandonar $name',
        ),
        content: Text(
          'Vas a abandonar $target.\n\n'
          'Perderás el acceso a ella y dejará de aparecer entre tus '
          'organizaciones. La organización y sus datos no se eliminan.\n\n'
          'Solo podrás volver si alguien de la organización te envía una '
          'nueva invitación.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: errorColor),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Abandonar organización'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    bloc.add(const LeaveOrganizationRequested());
  }
}

/// Estado vacio de la pantalla: sin organizacion activa.
class _SettingsMessage extends StatelessWidget {
  const _SettingsMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
