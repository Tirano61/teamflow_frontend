import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_spacing.dart';
import '../../../../../discussion_messages/domain/entities/discussion_message.dart';
import '../../../../../discussion_messages/domain/entities/pending_message_send.dart';

/// Franja sobre el composer con los envios de la discussion que no se
/// confirmaron. Cada uno conserva su contenido original, independiente de lo
/// que haya ahora en el composer.
class DiscussionPendingSends extends StatelessWidget {
  const DiscussionPendingSends({
    required this.sends,
    required this.onRetry,
    required this.onDiscard,
    super.key,
  });

  final List<PendingMessageSend> sends;
  final ValueChanged<PendingMessageSend> onRetry;
  final ValueChanged<PendingMessageSend> onDiscard;

  /// Con varios pendientes la franja se desplaza en lugar de tapar la
  /// conversacion.
  static const double _maxHeight = 180;

  @override
  Widget build(BuildContext context) {
    if (sends.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxHeight: _maxHeight),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outline)),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        itemCount: sends.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, index) => _PendingSendTile(
          key: ValueKey<String>(sends[index].idempotencyKey),
          send: sends[index],
          onRetry: () => onRetry(sends[index]),
          onDiscard: () => onDiscard(sends[index]),
        ),
      ),
    );
  }
}

class _PendingSendTile extends StatelessWidget {
  const _PendingSendTile({
    required this.send,
    required this.onRetry,
    required this.onDiscard,
    super.key,
  });

  final PendingMessageSend send;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = send.content?.trim() ?? '';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (send.isAttachment)
            Row(
              children: [
                Icon(_attachmentIcon(send.type), size: 18),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    send.fileName ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          if (content.isNotEmpty)
            Text(content, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            _statusText(send),
            style: theme.textTheme.bodySmall?.copyWith(
              color: send.isSending ? null : theme.colorScheme.error,
            ),
          ),
          if (send.isSending)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else
            Wrap(
              children: [
                if (send.canRetry)
                  TextButton(
                    onPressed: onRetry,
                    child: const Text('Reintentar'),
                  ),
                TextButton(
                  onPressed: onDiscard,
                  child: const Text('Descartar'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static String _statusText(PendingMessageSend send) {
    return switch (send.status) {
      PendingMessageSendStatus.sending => 'Enviando...',
      PendingMessageSendStatus.uncertain =>
        'No pudimos confirmar si se envió. Reintentar no lo duplica.',
      PendingMessageSendStatus.rejected =>
        'No se envió. ${send.failureMessage}'.trim(),
      PendingMessageSendStatus.conflict ||
      PendingMessageSendStatus.deleted => send.failureMessage,
    };
  }

  static IconData _attachmentIcon(DiscussionMessageType type) {
    return switch (type) {
      DiscussionMessageType.image => Icons.image_outlined,
      DiscussionMessageType.audio => Icons.audiotrack_outlined,
      DiscussionMessageType.video => Icons.videocam_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
  }
}
