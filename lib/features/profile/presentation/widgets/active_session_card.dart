import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../domain/entities/active_session.dart';

/// Una sesion activa de `Mis sesiones`.
///
/// Muestra solo datos que devuelve el backend: plataforma declarada,
/// etiqueta (si la hay), inicio, ultima actividad y vencimiento. Nunca el id
/// de la sesion ni credenciales.
class ActiveSessionCard extends StatelessWidget {
  const ActiveSessionCard({
    super.key,
    required this.session,
    required this.isRevoking,
    required this.isUnconfirmed,
    required this.actionsEnabled,
    required this.onClose,
  });

  final ActiveSession session;

  /// Su revocacion esta en curso.
  final bool isRevoking;

  /// Su revocacion quedo con resultado incierto.
  final bool isUnconfirmed;

  /// `false` mientras hay otra request en curso.
  final bool actionsEnabled;

  /// Cerrar la sesion (con confirmacion previa, a cargo de quien la recibe).
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final isCurrent = session.isCurrent;
    final label = session.label;

    return Card(
      shape: isCurrent
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: BorderSide(color: theme.colorScheme.primary),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  platformIcon(session.platform),
                  color: isCurrent
                      ? theme.colorScheme.primary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        platformName(session.platform),
                        style: textTheme.titleSmall,
                      ),
                      if (label != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          label,
                          style: textTheme.bodyMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (isCurrent)
                            _SessionChip(
                              label: 'Esta sesión',
                              color: theme.colorScheme.primary,
                            ),
                          isUnconfirmed
                              ? const _SessionChip(
                                  label: 'Cierre sin confirmar',
                                  color: AppColors.warning,
                                )
                              : const _SessionChip(
                                  label: 'Activa',
                                  color: AppColors.success,
                                ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _SessionDetail(
              label: 'Inicio de sesión',
              value: formatDateTime(session.createdAt),
            ),
            _SessionDetail(
              label: 'Última actividad',
              value: formatDateTime(session.lastUsedAt),
            ),
            _SessionDetail(label: 'Vence', value: _expirationText(session)),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: _CloseButton(
                isCurrent: isCurrent,
                isRevoking: isRevoking,
                enabled: actionsEnabled,
                onPressed: onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _expirationText(ActiveSession session) {
    final idle = formatDateTime(session.expiresAt);
    if (!session.expiresAt.isBefore(session.absoluteExpiresAt)) {
      return idle;
    }

    return '$idle si no se usa antes; como máximo el '
        '${formatDate(session.absoluteExpiresAt)}';
  }

  static IconData platformIcon(SessionPlatform platform) {
    switch (platform) {
      case SessionPlatform.android:
        return Icons.phone_android;
      case SessionPlatform.ios:
        return Icons.phone_iphone;
      case SessionPlatform.web:
        return Icons.language;
      case SessionPlatform.unknown:
        return Icons.devices_other;
    }
  }

  static String platformName(SessionPlatform platform) {
    switch (platform) {
      case SessionPlatform.android:
        return 'Android';
      case SessionPlatform.ios:
        return 'iOS';
      case SessionPlatform.web:
        return 'Navegador web';
      case SessionPlatform.unknown:
        return 'Dispositivo desconocido';
    }
  }

  /// `dd/mm/aaaa` en la hora local.
  static String formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');

    return '$day/$month/${local.year}';
  }

  /// `dd/mm/aaaa hh:mm` en la hora local.
  static String formatDateTime(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');

    return '${formatDate(local)} $hour:$minute';
  }
}

class _SessionChip extends StatelessWidget {
  const _SessionChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs / 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.chip),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _SessionDetail extends StatelessWidget {
  const _SessionDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label: ', style: textTheme.bodySmall),
            TextSpan(text: value, style: textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({
    required this.isCurrent,
    required this.isRevoking,
    required this.enabled,
    required this.onPressed,
  });

  final bool isCurrent;
  final bool isRevoking;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (isRevoking) {
      return TextButton.icon(
        onPressed: null,
        icon: const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: const Text('Cerrando sesión...'),
      );
    }

    if (isCurrent) {
      // La sesion de este dispositivo se cierra con el logout de siempre.
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.logout, size: 18),
        label: const Text('Cerrar sesión aquí'),
      );
    }

    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      onPressed: enabled ? onPressed : null,
      icon: const Icon(Icons.close, size: 18),
      label: const Text('Cerrar sesión'),
    );
  }
}
