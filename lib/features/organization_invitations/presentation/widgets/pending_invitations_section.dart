import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../../user_context/domain/entities/pending_invitation.dart';
import '../../../user_context/presentation/widgets/organization_role_chip.dart';
import '../bloc/organization_invitation_bloc.dart';
import '../bloc/organization_invitation_event.dart';
import '../bloc/organization_invitation_state.dart';

/// Listado de invitaciones pendientes con las acciones `Rechazar` y
/// `Aceptar`.
///
/// Es el unico lugar donde se pinta y se responde una invitacion: lo comparten
/// el onboarding (`NoOrganizationPage`) y la seleccion de organizacion
/// (`OrganizationSelectionPage`).
///
/// Requiere un `OrganizationInvitationBloc` en el arbol. Con cada resultado
/// avisa a `AuthBloc`, que es la unica fuente de verdad de organizaciones e
/// invitaciones:
/// - aceptacion: refresh de `/me/context`; la regla de 0 / 1 / varias
///   organizaciones se resuelve alli y la pantalla resultante la elige
///   `AuthGatePage`;
/// - rechazo: quita la invitacion de las pendientes y actualiza `/me/context`
///   sin cambiar la organizacion activa;
/// - error (incluido un resultado sin confirmar): actualiza `/me/context` para
///   mostrar el estado real de las invitaciones.
class PendingInvitationsSection extends StatelessWidget {
  const PendingInvitationsSection({
    super.key,
    required this.invitations,
    this.description,
  });

  final List<PendingInvitation> invitations;

  /// Texto opcional bajo el titulo de la seccion.
  final String? description;

  @override
  Widget build(BuildContext context) {
    // El listener queda montado aunque la lista se vacie: una respuesta que
    // llega despues de que la invitacion desaparecio igual se informa.
    return BlocListener<
      OrganizationInvitationBloc,
      OrganizationInvitationState
    >(
      listenWhen: (previous, current) => previous.status != current.status,
      listener: _onStatusChanged,
      child: invitations.isEmpty
          ? const SizedBox.shrink()
          : _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final descriptionText = description?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Invitaciones pendientes (${invitations.length})',
          style: textTheme.titleMedium,
        ),
        if (descriptionText.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(descriptionText, style: textTheme.bodySmall),
        ],
        const SizedBox(height: AppSpacing.md),
        for (final invitation in invitations) ...[
          _PendingInvitationCard(invitation: invitation),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );
  }

  void _onStatusChanged(
    BuildContext context,
    OrganizationInvitationState state,
  ) {
    final authBloc = context.read<AuthBloc>();

    switch (state.status) {
      case OrganizationInvitationStatus.success:
        _showMessage(context, 'Invitacion aceptada.');
        // El destino final (workspace, selector u onboarding) lo decide
        // el nuevo `/me/context`, no esta pantalla.
        authBloc.add(const AuthUserContextRefreshRequested());
      case OrganizationInvitationStatus.rejected:
        final rejected = state.rejectedInvitation;
        _showMessage(context, 'Invitacion rechazada.');
        if (rejected != null) {
          // Solo se aplica a la sesion en la que se confirmo el rechazo.
          authBloc.add(
            AuthPendingInvitationRejected(
              sessionId: state.processingSessionId,
              invitationId: rejected.invitationId,
            ),
          );
        }
      case OrganizationInvitationStatus.error:
        _showMessage(context, state.errorMessage);
        // La invitacion pudo dejar de ser valida (cancelada, vencida,
        // aceptada o rechazada en otro dispositivo) o el resultado quedo sin
        // confirmar: se pide la lista actualizada sin interrumpir la
        // pantalla. Si el fallo fue de red, la lista visible se conserva.
        authBloc.add(
          const AuthUserContextSyncRequested(
            UserContextSyncTrigger.actionResult,
          ),
        );
      case OrganizationInvitationStatus.initial:
      case OrganizationInvitationStatus.accepting:
      case OrganizationInvitationStatus.rejecting:
        break;
    }
  }

  void _showMessage(BuildContext context, String message) {
    final text = message.trim();
    if (text.isEmpty) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

class _PendingInvitationCard extends StatelessWidget {
  const _PendingInvitationCard({required this.invitation});

  final PendingInvitation invitation;

  String get _organizationName {
    final name = invitation.organizationName.trim();
    return name.isEmpty ? invitation.organizationSlug.trim() : name;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final name = _organizationName;
    final slug = invitation.organizationSlug.trim();
    final expiresAt = invitation.expiresAt;

    // Mientras `/me/context` se esta recargando la lista todavia es la vieja:
    // responder otra invitacion ahora perderia el refresh siguiente.
    final isRefreshingContext = context
        .watch<AuthBloc>()
        .state
        .isUserContextLoading;

    return BlocBuilder<OrganizationInvitationBloc, OrganizationInvitationState>(
      builder: (context, state) {
        final isAcceptingThis = state.isAcceptingToken(invitation.token);
        final isRejectingThis = state.isRejectingToken(invitation.token);
        // Mientras hay una respuesta en curso se bloquean las dos acciones de
        // todas las filas, pero el loading solo se ve en el boton pulsado.
        final isBlocked = state.isResponding || isRefreshingContext;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Organizacion sin nombre' : name,
                  style: textTheme.titleMedium,
                ),
                if (slug.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text('@$slug', style: textTheme.bodySmall),
                ],
                if (invitation.role.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  OrganizationRoleChip(role: invitation.role),
                ],
                if (expiresAt != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Vence el ${_formatDate(expiresAt)}',
                    style: textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.error,
                      ),
                      onPressed: isBlocked
                          ? null
                          : () => _confirmAndReject(context),
                      child: isRejectingThis
                          ? const _ButtonProgress()
                          : const Text('Rechazar'),
                    ),
                    ElevatedButton(
                      onPressed: isBlocked
                          ? null
                          : () =>
                                context.read<OrganizationInvitationBloc>().add(
                                  AcceptOrganizationInvitationRequested(
                                    invitation.token,
                                  ),
                                ),
                      child: isAcceptingThis
                          ? const _ButtonProgress()
                          : const Text('Aceptar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Pide confirmacion antes de rechazar: es una respuesta final y la
  /// organizacion tendria que volver a invitar al usuario.
  Future<void> _confirmAndReject(BuildContext context) async {
    final invitationBloc = context.read<OrganizationInvitationBloc>();
    final authBloc = context.read<AuthBloc>();
    final sessionId = authBloc.state.session?.sessionId ?? '';
    final name = _organizationName;
    final target = name.isEmpty ? 'esta organizacion' : '"$name"';
    final errorColor = Theme.of(context).colorScheme.error;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Rechazar invitacion'),
        content: Text(
          'Vas a rechazar la invitacion a $target.\n\n'
          'No se te agregara a la organizacion y la invitacion dejara de '
          'estar pendiente. Si mas adelante quieres unirte, alguien de la '
          'organizacion tendra que enviarte una invitacion nueva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: errorColor),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Rechazar invitacion'),
          ),
        ],
      ),
    );

    if (confirmed != true || invitationBloc.isClosed) {
      return;
    }

    // Mientras el dialogo estaba abierto pudo empezar otra respuesta, cerrarse
    // la sesion, cambiar de cuenta o desaparecer la invitacion (actualizacion
    // del contexto): en ese caso no se envia nada.
    final authState = authBloc.state;
    final isStillPending =
        authState.userContext?.pendingInvitations.any(
          (pending) => pending.token == invitation.token,
        ) ??
        false;
    if (invitationBloc.state.isResponding ||
        !authState.isAuthenticated ||
        authState.session?.sessionId != sessionId ||
        !isStillPending) {
      return;
    }

    invitationBloc.add(
      RejectOrganizationInvitationRequested(
        token: invitation.token,
        sessionId: sessionId,
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');

    return '$day/$month/${local.year}';
  }
}

/// Indicador de progreso del tamano del texto de un boton.
class _ButtonProgress extends StatelessWidget {
  const _ButtonProgress();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 16,
      width: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}
