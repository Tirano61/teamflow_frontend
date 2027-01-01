import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_spacing.dart';

/// Espacio que se deja a la vista debajo del cursor: el borde del campo y los
/// botones. Sin esto el teclado puede tapar `Guardar`.
const double _actionsRevealExtent = 72;

class DiscussionMessageInlineEditor extends StatelessWidget {
  const DiscussionMessageInlineEditor({
    required this.controller,
    required this.focusNode,
    required this.isSubmitting,
    required this.onCancel,
    required this.onSave,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSubmitting;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          minLines: 1,
          maxLines: 8,
          // `readOnly` y no `enabled`: deshabilitar el campo le quita el foco y
          // lo pasa al composer, y un error de guardado lo dejaria ahi.
          readOnly: isSubmitting,
          scrollPadding: const EdgeInsets.fromLTRB(
            20,
            20,
            20,
            _actionsRevealExtent,
          ),
          decoration: const InputDecoration(
            hintText: 'Editar mensaje...',
            isDense: true,
          ),
          onSubmitted: (_) => onSave(),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: isSubmitting ? null : onCancel,
              child: const Text('Cancelar'),
            ),
            const SizedBox(width: AppSpacing.xs),
            FilledButton(
              onPressed: isSubmitting ? null : onSave,
              child: const Text('Guardar'),
            ),
          ],
        ),
      ],
    );
  }
}
