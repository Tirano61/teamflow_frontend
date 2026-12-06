import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/router/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../domain/entities/user_profile.dart';
import '../bloc/password_change_bloc.dart';
import '../bloc/password_change_state.dart';
import '../bloc/profile_bloc.dart';
import '../bloc/profile_event.dart';
import '../bloc/profile_state.dart';
import '../widgets/full_name_section.dart';
import '../widgets/password_change_section.dart';
import '../widgets/profile_notice.dart';

/// `Mi perfil`: datos de la cuenta, edicion del nombre, cambio de
/// contrasena y acceso a `Mis sesiones`.
///
/// Es global: funciona con o sin organizacion activa y no usa
/// `organizationId`. Los blocs viven lo que dura la ruta.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        // Nombre guardado: aviso y actualizacion de `/me/context` en segundo
        // plano (sin interrumpir ni cambiar la organizacion activa), para que
        // el nombre nuevo llegue al resto de la app.
        BlocListener<ProfileBloc, ProfileState>(
          listenWhen: (previous, current) =>
              previous.saveResultVersion != current.saveResultVersion &&
              current.saveStatus == ProfileSaveStatus.saved,
          listener: (context, state) {
            AppRouter.scaffoldMessengerKey.currentState
              ?..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(state.saveMessage)));
            context.read<AuthBloc>().add(
              const AuthUserContextSyncRequested(UserContextSyncTrigger.manual),
            );
          },
        ),
      ],
      child: BlocBuilder<PasswordChangeBloc, PasswordChangeState>(
        buildWhen: (previous, current) =>
            previous.isSubmitting != current.isSubmitting ||
            previous.isCheckingOutcome != current.isCheckingOutcome,
        builder: (context, passwordState) {
          final profileBusy = context.select<ProfileBloc, bool>(
            (bloc) => bloc.state.isBusy,
          );
          final passwordBusy =
              passwordState.isSubmitting || passwordState.isCheckingOutcome;

          return PopScope<Object?>(
            // Mientras viaja el cambio de contrasena no se sale: su
            // resultado decide si la sesion sigue (dura como maximo el
            // timeout del cliente HTTP).
            canPop: !passwordBusy,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Mi perfil'),
                actions: [
                  IconButton(
                    tooltip: 'Actualizar',
                    onPressed: profileBusy || passwordBusy
                        ? null
                        : () => context.read<ProfileBloc>().add(
                            const ProfileRefreshRequested(),
                          ),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              body: const SafeArea(child: _ProfileBody()),
            ),
          );
        },
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ProfileBloc, ProfileState>(
      buildWhen: (previous, current) =>
          previous.loadStatus != current.loadStatus ||
          previous.profile != current.profile ||
          previous.isRefreshing != current.isRefreshing ||
          previous.refreshErrorMessage != current.refreshErrorMessage ||
          previous.loadErrorMessage != current.loadErrorMessage,
      builder: (context, state) {
        final profile = state.profile;

        if (profile == null) {
          if (state.loadStatus == ProfileLoadStatus.failure) {
            return _ProfileLoadErrorView(message: state.loadErrorMessage);
          }

          return const Center(child: CircularProgressIndicator());
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                        'No se pudo actualizar el perfil. '
                        '${state.refreshErrorMessage}',
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                _ProfileSection(
                  title: 'Datos de la cuenta',
                  child: _AccountDetails(profile: profile),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _ProfileSection(
                  title: 'Nombre',
                  child: FullNameSection(),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _ProfileSection(
                  title: 'Contraseña',
                  child: PasswordChangeSection(),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _ProfileSection(
                  title: 'Sesiones',
                  child: _SessionsEntry(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Acceso a `Mis sesiones`.
class _SessionsEntry extends StatelessWidget {
  const _SessionsEntry();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Revisa en qué dispositivos y navegadores está abierta tu cuenta y '
          'cierra las sesiones que no reconozcas.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: () =>
                Navigator.pushNamed(context, AppRoutes.profileSessions),
            icon: const Icon(Icons.devices_outlined, size: 18),
            label: const Text('Mis sesiones'),
          ),
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

class _AccountDetails extends StatelessWidget {
  const _AccountDetails({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final fullName = profile.fullName.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DetailRow(
          icon: Icons.person_outline,
          label: 'Nombre completo',
          value: fullName.isEmpty ? 'Sin nombre' : fullName,
        ),
        const SizedBox(height: AppSpacing.md),
        _DetailRow(
          icon: Icons.mail_outline,
          label: 'Correo electrónico',
          value: profile.email,
          hint: 'El correo no se puede modificar.',
        ),
        const SizedBox(height: AppSpacing.md),
        _DetailRow(
          icon: Icons.event_outlined,
          label: 'Miembro desde',
          value: _formatDate(profile.createdAt),
        ),
      ],
    );
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');

    return '$day/$month/${local.year}';
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.hint,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hintText = hint;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              SelectableText(value, style: textTheme.bodyLarge),
              if (hintText != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(hintText, style: textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileLoadErrorView extends StatelessWidget {
  const _ProfileLoadErrorView({required this.message});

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
                'No pudimos cargar tu perfil',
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
                onPressed: () => context.read<ProfileBloc>().add(
                  const ProfileLoadRequested(),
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
