import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/presentation/bloc/auth_event.dart';
import '../../../auth/presentation/bloc/auth_state.dart';

/// Barra fina bajo la AppBar mientras se actualiza `/me/context`.
///
/// Reserva siempre su altura para que la pantalla no salte al aparecer. No
/// bloquea nada: el contexto anterior sigue visible y utilizable.
class UserContextSyncProgressBar extends StatelessWidget
    implements PreferredSizeWidget {
  const UserContextSyncProgressBar({super.key});

  static const double _height = 2;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final isBusy = context.select<AuthBloc, bool>(
      (bloc) => bloc.state.isUserContextBusy,
    );

    return SizedBox(
      height: _height,
      child: isBusy ? const LinearProgressIndicator(minHeight: _height) : null,
    );
  }
}

/// Accion de AppBar para pedir el contexto actualizado a mano.
class UserContextRefreshButton extends StatelessWidget {
  const UserContextRefreshButton({super.key});

  @override
  Widget build(BuildContext context) {
    final isBusy = context.select<AuthBloc, bool>(
      (bloc) => bloc.state.isUserContextBusy,
    );

    return IconButton(
      tooltip: 'Actualizar',
      onPressed: isBusy
          ? null
          : () => context.read<AuthBloc>().add(
              const AuthUserContextSyncRequested(UserContextSyncTrigger.manual),
            ),
      icon: const Icon(Icons.refresh),
    );
  }
}

/// Aviso recuperable cuando fallo la ultima actualizacion en segundo plano.
///
/// La lista que se ve debajo es la ultima valida: el aviso solo explica que
/// puede no estar al dia y ofrece reintentar.
class UserContextSyncErrorBanner extends StatelessWidget {
  const UserContextSyncErrorBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      buildWhen: (previous, current) =>
          previous.userContextSyncErrorMessage !=
              current.userContextSyncErrorMessage ||
          previous.isUserContextBusy != current.isUserContextBusy,
      builder: (context, state) {
        final detail = state.userContextSyncErrorMessage.trim();
        if (detail.isEmpty) {
          return const SizedBox.shrink();
        }

        final textTheme = Theme.of(context).textTheme;
        final colorScheme = Theme.of(context).colorScheme;

        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.cloud_off_outlined, color: colorScheme.error),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No pudimos actualizar tus organizaciones',
                          style: textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Se muestra la ultima informacion disponible. '
                          '$detail',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  TextButton(
                    onPressed: state.isUserContextBusy
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const AuthUserContextSyncRequested(
                              UserContextSyncTrigger.manual,
                            ),
                          ),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
