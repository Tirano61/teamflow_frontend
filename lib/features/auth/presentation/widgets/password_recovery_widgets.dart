import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';

/// Aviso de resultado del flujo de recuperacion (mismo estilo que los avisos
/// del registro y del perfil).
class PasswordRecoveryNotice extends StatelessWidget {
  const PasswordRecoveryNotice({
    super.key,
    required this.color,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final action = actionLabel;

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
          if (action != null && onAction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onAction, child: Text(action)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mostrar u ocultar una contrasena.
class PasswordRecoveryVisibilityToggle extends StatelessWidget {
  const PasswordRecoveryVisibilityToggle({
    super.key,
    required this.obscured,
    required this.onPressed,
  });

  final bool obscured;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: obscured ? 'Mostrar contraseña' : 'Ocultar contraseña',
      onPressed: onPressed,
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      ),
    );
  }
}

/// Boton `Reenviar codigo` con la cuenta regresiva de la espera.
///
/// La cuenta usa el reloj local y es solo una ayuda: el backend aplica sus
/// propios limites. El widget no decide nada; solo se redibuja cada segundo
/// mientras [availableAt] esta en el futuro.
class ResendCodeButton extends StatefulWidget {
  const ResendCodeButton({
    super.key,
    required this.availableAt,
    required this.isSending,
    required this.enabled,
    required this.onPressed,
  });

  /// Desde cuando se puede pedir otro codigo, o `null` si ya se puede.
  final DateTime? availableAt;
  final bool isSending;

  /// `false` si otra accion esta en curso.
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<ResendCodeButton> createState() => _ResendCodeButtonState();
}

class _ResendCodeButtonState extends State<ResendCodeButton> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant ResendCodeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.availableAt != widget.availableAt) {
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Duration? get _remaining {
    final availableAt = widget.availableAt;
    if (availableAt == null) {
      return null;
    }

    final remaining = availableAt.difference(DateTime.now());
    return remaining > Duration.zero ? remaining : null;
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_remaining == null) {
      return;
    }

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }

      setState(() {});
      if (_remaining == null) {
        _ticker?.cancel();
        _ticker = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _remaining;
    final String label;
    if (widget.isSending) {
      label = 'Enviando código...';
    } else if (remaining != null) {
      label = 'Reenviar código en ${_format(remaining)}';
    } else {
      label = 'Reenviar código';
    }

    return TextButton(
      onPressed: widget.enabled && !widget.isSending && remaining == null
          ? widget.onPressed
          : null,
      child: Text(label),
    );
  }

  /// `0:42`, `12:05` (segundos redondeados hacia arriba).
  static String _format(Duration remaining) {
    final totalSeconds = (remaining.inMilliseconds / 1000).ceil();
    final minutes = totalSeconds ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
