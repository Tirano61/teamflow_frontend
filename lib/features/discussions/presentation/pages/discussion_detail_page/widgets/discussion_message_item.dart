import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_radius.dart';
import '../../../../../../core/theme/app_spacing.dart';
import '../../../../../discussion_messages/domain/entities/discussion_message.dart';
import '../discussion_detail_helpers.dart';
import 'discussion_message_actions_menu.dart';
import 'discussion_message_body.dart';
import 'discussion_message_inline_editor.dart';

const double _avatarRadius = 14;
const double _bubbleMaxWidth = 820;
const double _messageActionSlotWidth = 40;

/// Alto del menu y de un mensaje de una linea: asi los mensajes propios y los
/// ajenos, que no tienen menu, quedan igual de separados.
const double _messageMinHeight = 32;

/// Un mensaje de la conversacion, dibujado como el tramo que le toca de la
/// burbuja de su grupo: los de un mismo grupo se apilan sin separacion y solo
/// el primero lleva avatar, nombre y fecha.
///
/// El alto depende de [startsGroup] pero no de [endsGroup]: que llegue otro
/// mensaje al grupo no mueve los que ya estaban.
class DiscussionMessageItem extends StatelessWidget {
  const DiscussionMessageItem({
    required this.message,
    required this.startsGroup,
    required this.endsGroup,
    required this.canEdit,
    required this.canDelete,
    required this.isUpdating,
    required this.isDeleting,
    required this.isHovered,
    required this.isEditing,
    required this.editingController,
    required this.editingFocusNode,
    required this.isSubmittingEdit,
    required this.onHoverChanged,
    required this.onEdit,
    required this.onDelete,
    required this.onCancelEdit,
    required this.onSaveEdit,
    required this.onOpenAttachment,
    super.key,
  });

  final DiscussionMessage message;
  final bool startsGroup;
  final bool endsGroup;
  final bool canEdit;
  final bool canDelete;
  final bool isUpdating;
  final bool isDeleting;
  final bool isHovered;
  final bool isEditing;
  final TextEditingController? editingController;
  final FocusNode? editingFocusNode;
  final bool isSubmittingEdit;
  final ValueChanged<bool> onHoverChanged;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onCancelEdit;
  final VoidCallback onSaveEdit;
  final DiscussionAttachmentOpener onOpenAttachment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: startsGroup ? AppSpacing.sm : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _avatarRadius * 2,
            child: startsGroup ? _buildAvatar(context) : null,
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _bubbleMaxWidth),
              child: _buildBubbleSection(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar(BuildContext context) {
    final theme = Theme.of(context);

    return CircleAvatar(
      radius: _avatarRadius,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      child: Text(
        nameInitials(message.author.displayName),
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildBubbleSection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const corner = Radius.circular(AppRadius.card);

    return MouseRegion(
      onEnter: (_) => onHoverChanged(true),
      onExit: (_) => onHoverChanged(false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.vertical(
            top: startsGroup ? corner : Radius.zero,
            bottom: endsGroup ? corner : Radius.zero,
          ),
          boxShadow: [
            // Se superpone con el tramo siguiente: sin esto puede verse una
            // linea entre los dos cuando el borde no cae en un pixel entero.
            if (!endsGroup)
              BoxShadow(color: colors.surface, offset: const Offset(0, 1)),
          ],
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            startsGroup ? AppSpacing.sm : 0,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            color: isHovered && kIsWeb
                ? colors.surfaceContainerHighest.withValues(alpha: 0.6)
                : colors.surfaceContainerHighest.withValues(alpha: 0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (startsGroup) _buildHeader(context),
              _buildContent(context),
              if (isUpdating || isDeleting)
                const Padding(
                  padding: EdgeInsets.only(
                    top: AppSpacing.xs,
                    right: AppSpacing.sm,
                  ),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: Row(
        children: [
          Flexible(
            child: Text(
              message.author.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            formatShortDateTime(message.createdAt),
            style: textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final editingController = this.editingController;
    final editingFocusNode = this.editingFocusNode;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: _messageMinHeight),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            alignment: AlignmentDirectional.centerStart,
            child: isEditing &&
                    editingController != null &&
                    editingFocusNode != null
                ? DiscussionMessageInlineEditor(
                    controller: editingController,
                    focusNode: editingFocusNode,
                    isSubmitting: isSubmittingEdit,
                    onCancel: onCancelEdit,
                    onSave: onSaveEdit,
                  )
                : DiscussionMessageBody(
                    message: message,
                    onOpenAttachment: onOpenAttachment,
                  ),
          ),
        ),
        // En web, la hora de los mensajes sin encabezado aparece al pasar el
        // mouse.
        if (kIsWeb && !startsGroup)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.sm,
              top: AppSpacing.sm,
            ),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity: isHovered ? 1 : 0,
              child: Text(
                formatShortDateTime(message.createdAt),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
        _buildActionSlot(),
      ],
    );
  }

  Widget _buildActionSlot() {
    if (isEditing || !(canEdit || canDelete)) {
      return const SizedBox(width: _messageActionSlotWidth);
    }

    return SizedBox(
      width: _messageActionSlotWidth,
      height: _messageMinHeight,
      child: DiscussionMessageActionsMenu(
        canEdit: canEdit,
        canDelete: canDelete,
        isHovered: isHovered,
        isDeleting: isDeleting,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }
}
