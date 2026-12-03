import 'package:flutter/material.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';

/// Aviso de resultado dentro de una seccion del perfil (mismo estilo que los
/// avisos del registro).
class ProfileNotice extends StatelessWidget {
  const ProfileNotice({
    super.key,
    required this.color,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.isActionBusy = false,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  final Color color;
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Muestra un indicador en la accion mientras corre (y deshabilita la
  /// secundaria).
  final bool isActionBusy;

  /// Segunda salida opcional, a la izquierda de la principal.
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final action = actionLabel;
    final secondary = secondaryActionLabel;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              children: [
                if (secondary != null)
                  TextButton(
                    onPressed: isActionBusy ? null : onSecondaryAction,
                    child: Text(secondary),
                  ),
                isActionBusy
                    ? TextButton.icon(
                        onPressed: null,
                        icon: const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        label: Text(action),
                      )
                    : TextButton(onPressed: onAction, child: Text(action)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
