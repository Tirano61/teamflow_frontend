import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../domain/entities/active_session.dart';
import '../bloc/active_sessions_bloc.dart';
import '../bloc/active_sessions_event.dart';
import '../bloc/active_sessions_state.dart';
import '../widgets/active_session_card.dart';
import '../widgets/profile_notice.dart';

/// `Mis sesiones` (desde `Mi perfil`): sesiones activas de la cuenta en
/// todos los dispositivos y navegadores.
///
/// - La sesion de este dispositivo aparece primero, marcada, y se cierra con
///   el logout de siempre (`AuthLogoutRequested`).
/// - Las demas se cierran con `DELETE /auth/sessions/{id}`, previa
///   confirmacion, sin afectar a la sesion actual ni a la organizacion
///   activa.
///
/// Es global: funciona con o sin organizacion activa y no usa
/// `organizationId`.
class ActiveSessionsPage extends StatelessWidget {
  const ActiveSessionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final busy = context.select<ActiveSessionsBloc, bool>(
      (bloc) => bloc.state.isBusy,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis sesiones'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: busy
                ? null
                : () => context.read<ActiveSessionsBloc>().add(
                    const ActiveSessionsRefreshRequested(),
                  ),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: const SafeArea(child: _ActiveSessionsBody()),
    );
  }
}

class _ActiveSessionsBody extends StatelessWidget {
  const _ActiveSessionsBody();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveSessionsBloc, ActiveSessionsState>(
      builder: (context, state) {
        if (state.loadStatus != ActiveSessionsLoadStatus.loaded) {
          if (state.loadStatus == ActiveSessionsLoadStatus.failure) {
            return _LoadErrorView(message: state.loadErrorMessage);
          }

          return const Center(child: CircularProgressIndicator());
        }

        final notice = _revocationNotice(context, state);

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                if (state.isRefreshing) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (state.refreshErrorMessage.isNotEmpty) ...[
                  ProfileNotice(
                    color: AppColors.warning,
                    icon: Icons.cloud_off_outlined,
                    message:
                        'No se pudo actualizar el listado. '
                        '${state.refreshErrorMessage}',
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (notice != null) ...[
                  notice,
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(
                  'Estos son los dispositivos y navegadores con tu cuenta '
                  'abierta. Si no reconoces alguno, cierra esa sesión: ese '
                  'dispositivo tendrá que volver a iniciar sesión.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (state.sessions.isEmpty)
                  const _EmptyMessage(
                    message: 'No hay sesiones activas para mostrar.',
                  )
                else
                  for (final session in state.sessions) ...[
                    ActiveSessionCard(
                      session: session,
                      isRevoking: state.revokingSessionId == session.id,
                      isUnconfirmed: state.unconfirmedSessionId == session.id,
                      actionsEnabled: !state.isBusy,
                      onClose: () => session.isCurrent
                          ? _confirmLogout(context)
                          : _confirmRevoke(context, session),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                if (state.sessions.isNotEmpty && !state.hasOtherSessions)
                  const _EmptyMessage(
                    message:
                        'No tienes sesiones abiertas en otros dispositivos.',
                  ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'La última actividad se registra al iniciar sesión y cada '
                  'vez que la app renueva la sesión, no en cada acción. La '
                  'plataforma la informa el propio dispositivo.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget? _revocationNotice(BuildContext context, ActiveSessionsState state) {
    final message = state.revocationMessage;
    if (message.isEmpty) {
      return null;
    }

    switch (state.revocationStatus) {
      case SessionRevocationStatus.revoked:
        return ProfileNotice(
          color: AppColors.success,
          icon: Icons.check_circle_outline,
          message: message,
        );
      case SessionRevocationStatus.notFound:
      case SessionRevocationStatus.stillActive:
        return ProfileNotice(
          color: AppColors.warning,
          icon: Icons.info_outline,
          message: message,
        );
      case SessionRevocationStatus.outcomeUnknown:
        return ProfileNotice(
          color: AppColors.warning,
          icon: Icons.help_outline,
          message: message,
          actionLabel: state.isRefreshing
              ? 'Actualizando...'
              : 'Actualizar listado',
          isActionBusy: state.isRefreshing,
          onAction: state.isBusy
              ? null
              : () => context.read<ActiveSessionsBloc>().add(
                  const ActiveSessionsRefreshRequested(),
                ),
        );
      case SessionRevocationStatus.rejected:
        return ProfileNotice(
          color: AppColors.error,
          icon: Icons.error_outline,
          message: message,
        );
      case SessionRevocationStatus.idle:
      case SessionRevocationStatus.revoking:
        return null;
    }
  }

  Future<void> _confirmRevoke(
    BuildContext context,
    ActiveSession session,
  ) async {
    final bloc = context.read<ActiveSessionsBloc>();
    final errorColor = Theme.of(context).colorScheme.error;
    final platform = ActiveSessionCard.platformName(session.platform);
    final label = session.label;
    final device = label == null ? platform : '$platform ($label)';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Cerrar sesión en otro dispositivo'),
        content: Text(
          'Vas a cerrar la sesión de $device iniciada el '
          '${ActiveSessionCard.formatDateTime(session.createdAt)}.\n\n'
          'Ese dispositivo tendrá que volver a iniciar sesión. Tu sesión en '
          'este dispositivo sigue abierta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: errorColor),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (confirmed != true || bloc.isClosed) {
      return;
    }

    bloc.add(ActiveSessionRevokeRequested(session.id));
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final authBloc = context.read<AuthBloc>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Cerrar sesión en este dispositivo'),
        content: const Text(
          'Vas a salir de TeamFlow en este dispositivo. Tus sesiones en otros '
          'dispositivos siguen abiertas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    // Mismo logout que el resto de la app: revoca la sesion en el backend,
    // desregistra el dispositivo y vuelve al login.
    authBloc.add(const AuthLogoutRequested());
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          const Icon(
            Icons.devices_outlined,
            size: 20,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _LoadErrorView extends StatelessWidget {
  const _LoadErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 40,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'No pudimos cargar tus sesiones',
                style: textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              if (message.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              ElevatedButton(
                onPressed: () => context.read<ActiveSessionsBloc>().add(
                  const ActiveSessionsLoadRequested(),
                ),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
