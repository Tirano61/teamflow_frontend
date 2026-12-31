import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../../auth/presentation/bloc/auth_state.dart';
import '../../../organization_invitations/presentation/bloc/organization_invitation_bloc.dart';
import '../../../organization_invitations/presentation/widgets/pending_invitations_section.dart';
import '../../../organizations/presentation/bloc/organization_bloc.dart';
import '../../../organizations/presentation/widgets/create_organization_action.dart';
import '../../../profile/presentation/widgets/profile_action.dart';
import '../../domain/entities/pending_invitation.dart';
import '../../domain/entities/user_organization.dart';
import '../widgets/organization_role_chip.dart';
import '../widgets/user_context_sync_status.dart';

/// Contexto desde el que se abre [OrganizationSelectionPage].
///
/// La lista de organizaciones, las invitaciones pendientes y el evento de
/// seleccion son los mismos en ambos modos; solo cambian los textos, la accion
/// de cerrar sesion y el marcado de la organizacion activa.
enum OrganizationSelectionMode {
  /// Paso posterior al login: todavia no hay organizacion activa.
  postLogin,

  /// Cambio de organizacion desde el Workspace: ya hay una organizacion activa.
  switchOrganization,
}

/// Seleccion de organizacion activa y punto de acceso a `Crear organizacion`.
///
/// En [OrganizationSelectionMode.postLogin] la decision de mostrar esta
/// pantalla la toma `PostAuthDestinationResolver`; en
/// [OrganizationSelectionMode.switchOrganization] se abre como ruta desde el
/// flujo principal, tambien cuando el usuario tiene una sola organizacion:
/// crear otra no depende de cuantas tenga ni del rol que tenga en la activa.
/// En los dos casos aca solo se lista el contexto y se emite el evento de
/// seleccion. Aceptar una invitacion o crear una organizacion no eligen
/// organizacion por el usuario: solo recargan el contexto y esta pantalla
/// vuelve a resolverse con la lista nueva.
///
/// Al abrirse pide a `AuthBloc` una actualizacion de `/me/context` en segundo
/// plano: la lista visible es la ultima valida y se reemplaza cuando llega la
/// nueva (organizaciones, roles e invitaciones). Si falla, la lista se
/// conserva y se ofrece reintentar.
class OrganizationSelectionPage extends StatelessWidget {
  const OrganizationSelectionPage({
    super.key,
    this.mode = OrganizationSelectionMode.postLogin,
  });

  final OrganizationSelectionMode mode;

  @override
  Widget build(BuildContext context) {
    // Crear organizacion y aceptar invitaciones estan disponibles en los dos
    // modos: desde el Workspace tambien se puede sumar una organizacion. Los
    // dos blocs son factory: se cierran con la ruta y no dejan estado de una
    // creacion o aceptacion anterior.
    return MultiBlocProvider(
      providers: [
        BlocProvider<OrganizationBloc>(create: (_) => sl<OrganizationBloc>()),
        BlocProvider<OrganizationInvitationBloc>(
          create: (_) => sl<OrganizationInvitationBloc>(),
        ),
      ],
      child: _OrganizationSelectionView(mode: mode),
    );
  }
}

class _OrganizationSelectionView extends StatefulWidget {
  const _OrganizationSelectionView({required this.mode});

  final OrganizationSelectionMode mode;

  @override
  State<_OrganizationSelectionView> createState() =>
      _OrganizationSelectionViewState();
}

class _OrganizationSelectionViewState
    extends State<_OrganizationSelectionView> {
  bool get _isSwitching =>
      widget.mode == OrganizationSelectionMode.switchOrganization;

  @override
  void initState() {
    super.initState();
    // Abrir el selector pide el contexto actualizado. AuthBloc lo descarta si
    // ya hay una carga en curso o si el contexto se acaba de cargar (por
    // ejemplo, el selector posterior al login).
    context.read<AuthBloc>().add(
      const AuthUserContextSyncRequested(UserContextSyncTrigger.selectorOpened),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final authState = context.watch<AuthBloc>().state;
    final userContext = authState.userContext;
    final organizations =
        userContext?.organizations ?? const <UserOrganization>[];
    final pendingInvitations =
        userContext?.pendingInvitations ?? const <PendingInvitation>[];
    final canSwitch = authState.canSwitchOrganization;

    // Mientras se recarga `/me/context` (por ejemplo tras crear una
    // organizacion) la lista todavia es la vieja: elegir ahora competiria con
    // la organizacion que esta por quedar activa. Tampoco se cambia de
    // organizacion mientras se acepta o rechaza una invitacion: el cambio
    // cierra esta pantalla y su bloc, y el resultado (y la actualizacion de
    // las invitaciones que pide) se perderia.
    final isRespondingInvitation = context
        .select<OrganizationInvitationBloc, bool>(
          (bloc) => bloc.state.isResponding,
        );
    final isRefreshingContext =
        authState.isUserContextLoading || isRespondingInvitation;

    // Solo se marca una organizacion activa en el cambio desde el Workspace:
    // despues del login todavia no hay ninguna elegida.
    final activeOrganizationId = _isSwitching
        ? authState.activeOrganizationId
        : '';

    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(
          _isSwitching && canSwitch ? 'Cambiar organización' : 'Organizaciones',
        ),
        bottom: const UserContextSyncProgressBar(),
        actions: [
          const UserContextRefreshButton(),
          if (!_isSwitching) const ProfileAction(),
          if (!_isSwitching)
            IconButton(
              tooltip: 'Cerrar sesión',
              onPressed: () {
                context.read<AuthBloc>().add(const AuthLogoutRequested());
              },
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Text(
                _headline(canSwitch: canSwitch),
                style: textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _description(canSwitch: canSwitch),
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.lg),
              const UserContextSyncErrorBanner(),
              for (final organization in organizations) ...[
                _OrganizationCard(
                  organization: organization,
                  isActive: organization.id == activeOrganizationId,
                  onTap: isRefreshingContext
                      ? null
                      : () => _onOrganizationTap(
                          context,
                          organization: organization,
                          activeOrganizationId: activeOrganizationId,
                        ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              // Antes de `Crear organizacion`: en pantallas chicas una
              // invitacion nueva queda a la vista sin desplazarse hasta el
              // final.
              if (pendingInvitations.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                PendingInvitationsSection(
                  invitations: pendingInvitations,
                  description: _isSwitching
                      ? 'Al aceptar una invitación se suma esa organización a '
                            'tu lista. Tu organización actual no cambia.'
                      : 'Al aceptar una invitación se suma esa organización a '
                            'tu lista.',
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              // Crear una organizacion no depende de cuantas tenga el usuario
              // ni del rol que tenga en la activa: el creador queda como OWNER
              // de la nueva, y eso lo decide el backend.
              Text('Crear una organización', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Tu organización actual no cambia hasta que la nueva esté '
                'creada y confirmada.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              const CreateOrganizationAction(),
            ],
          ),
        ),
      ),
    );

    if (!_isSwitching) {
      return scaffold;
    }

    // Modo cambio: esta pantalla es una ruta apilada sobre el Workspace. Si
    // `/me/context` falla (por ejemplo al recargarlo despues de crear una
    // organizacion) ya no queda lista que mostrar, asi que se cierra el
    // selector y decide `AuthGatePage`, que muestra el error recuperable con
    // su reintento de contexto. La organizacion ya creada no se vuelve a crear.
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (previous, current) =>
          previous.userContext != null && current.userContext == null,
      listener: (context, state) => Navigator.of(context).maybePop(),
      child: scaffold,
    );
  }

  String _headline({required bool canSwitch}) {
    if (!_isSwitching) {
      return 'Selecciona una organización';
    }

    return canSwitch ? 'Cambia de organización' : 'Tus organizaciones';
  }

  String _description({required bool canSwitch}) {
    if (!_isSwitching) {
      return 'Tu cuenta pertenece a varias organizaciones. '
          'Elige con cuál quieres trabajar.';
    }

    if (canSwitch) {
      return 'Se abrirá el espacio de trabajo de la organización que elijas. '
          'La organización actual está marcada.';
    }

    return 'Por ahora trabajas en una sola organización, la marcada como '
        'activa.';
  }

  void _onOrganizationTap(
    BuildContext context, {
    required UserOrganization organization,
    required String activeOrganizationId,
  }) {
    // Volver a elegir la organizacion activa solo cierra el selector: no se
    // reinicia el Workspace por una seleccion que no cambia nada.
    if (organization.id == activeOrganizationId) {
      Navigator.of(context).pop();
      return;
    }

    // La navegacion posterior no se decide aca: al cambiar la organizacion
    // activa, el listener central de `MyApp` reinicia la pila sobre el
    // Workspace y cierra este selector.
    context.read<AuthBloc>().add(AuthOrganizationSelected(organization.id));
  }
}

class _OrganizationCard extends StatelessWidget {
  const _OrganizationCard({
    required this.organization,
    required this.onTap,
    this.isActive = false,
  });

  final UserOrganization organization;

  /// `null` deshabilita la tarjeta: se usa mientras se recarga el contexto.
  final VoidCallback? onTap;

  /// La organizacion es la que esta activa en el Workspace.
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final name = organization.displayName;
    final slug = organization.slug.trim();

    return Card(
      shape: isActive
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: BorderSide(color: colorScheme.primary),
            )
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppRadius.button),
                ),
                child: Icon(
                  Icons.apartment_outlined,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Organización sin nombre' : name,
                      style: textTheme.titleMedium,
                    ),
                    if (isActive) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Organización activa',
                        style: textTheme.labelSmall?.copyWith(
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                    if (slug.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text('@$slug', style: textTheme.bodySmall),
                    ],
                    if (organization.role.trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      OrganizationRoleChip(role: organization.role),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                isActive
                    ? Icons.check_circle_rounded
                    : Icons.arrow_forward_rounded,
                color: colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
