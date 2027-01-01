import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_spacing.dart';
import '../../../../../../core/widgets/load_error_state.dart';
import '../../../../../discussion_messages/domain/entities/discussion_message.dart';
import '../../../../../discussion_messages/domain/entities/discussion_message_page.dart';
import '../../../../../discussion_messages/presentation/bloc/discussion_message_state.dart';
import '../discussion_detail_helpers.dart';
import 'discussion_message_body.dart';
import 'discussion_message_item.dart';

/// Notifica el hover sobre un mensaje concreto de la conversacion.
typedef DiscussionMessageHoverChanged = void Function(
  String messageId,
  bool hovering,
);

/// Mensajes de un tema, del mas antiguo al mas reciente. Se abre en el mas
/// reciente y pide los anteriores al acercarse al principio.
///
/// Necesita una `key` por discussion: recuerda desde que mensaje se abrio.
class DiscussionConversationList extends StatefulWidget {
  const DiscussionConversationList({
    required this.messageState,
    required this.currentUserId,
    required this.scrollController,
    required this.hoveredMessageId,
    required this.editingMessageId,
    required this.editingController,
    required this.editingFocusNode,
    required this.isSubmittingEdit,
    required this.onMessageHoverChanged,
    required this.onRetryLoad,
    required this.onLoadPrevious,
    required this.onEditMessage,
    required this.onDeleteMessage,
    required this.onCancelEdit,
    required this.onSaveEdit,
    required this.onOpenAttachment,
    super.key,
  });

  final DiscussionMessageState messageState;
  final String? currentUserId;
  final ScrollController scrollController;
  final String? hoveredMessageId;
  final String? editingMessageId;
  final TextEditingController? editingController;
  final FocusNode? editingFocusNode;
  final bool isSubmittingEdit;
  final DiscussionMessageHoverChanged onMessageHoverChanged;
  final VoidCallback onRetryLoad;
  final VoidCallback onLoadPrevious;
  final ValueChanged<DiscussionMessage> onEditMessage;
  final ValueChanged<DiscussionMessage> onDeleteMessage;
  final VoidCallback onCancelEdit;
  final ValueChanged<DiscussionMessage> onSaveEdit;
  final DiscussionAttachmentOpener onOpenAttachment;

  @override
  State<DiscussionConversationList> createState() =>
      _DiscussionConversationListState();
}

class _DiscussionConversationListState
    extends State<DiscussionConversationList> {
  final Key _olderMessagesKey = UniqueKey();

  /// Mensaje mas reciente cuando se mostro la conversacion. Los posteriores van
  /// en la lista de abajo.
  DiscussionMessage? _anchorMessage;

  /// Fallo la ultima carga de anteriores: solo se repite con el boton, para no
  /// insistir con cada desplazamiento.
  bool _previousLoadFailed = false;

  @override
  void didUpdateWidget(covariant DiscussionConversationList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousState = oldWidget.messageState;
    final currentState = widget.messageState;

    if (currentState.messages.isEmpty) {
      _anchorMessage = null;
    }
    if (currentState.page.page != previousState.page.page) {
      _previousLoadFailed = false;
    } else if (previousState.isLoadingMore && !currentState.isLoadingMore) {
      _previousLoadFailed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final messageState = widget.messageState;
    if (messageState.status == DiscussionMessageStatus.loading &&
        messageState.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final messages = messageState.messages;
    if (messages.isEmpty &&
        messageState.status == DiscussionMessageStatus.error) {
      return LoadErrorState(
        message: 'No se pudieron cargar los mensajes.',
        onRetry: widget.onRetryLoad,
      );
    }

    if (messages.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: Text(
            'No hay mensajes en este tema todavía.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    final anchorMessage = _anchorMessage ??= messages.last;
    final newerStart = messages.indexWhere(
      (message) =>
          DiscussionMessagePage.compareByChronology(message, anchorMessage) > 0,
    );
    final olderCount = newerStart < 0 ? messages.length : newerStart;
    final hasPrevious = messageState.page.hasPrevious;

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        // El desplazamiento 0 es el limite entre las dos listas, apoyado en el
        // borde inferior. La de arriba crece hacia arriba y la de abajo hacia
        // abajo: sumar mensajes en cualquiera no mueve lo que se esta leyendo.
        //
        // Es `reverse` y no `anchor: 1`: con un `anchor` distinto de 0, Flutter
        // calcula mal a donde desplazarse para mostrar un campo enfocado y deja
        // el editor de un mensaje tapado por el teclado.
        child: CustomScrollView(
          controller: widget.scrollController,
          reverse: true,
          center: _olderMessagesKey,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              sliver: SliverList.builder(
                itemCount: messages.length - olderCount,
                itemBuilder: (context, index) =>
                    _buildMessage(messages, olderCount + index),
              ),
            ),
            SliverPadding(
              key: _olderMessagesKey,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                0,
              ),
              sliver: SliverList.builder(
                itemCount: olderCount + (hasPrevious ? 1 : 0),
                itemBuilder: (context, index) => index == olderCount
                    ? _buildPreviousMessagesButton()
                    : _buildMessage(messages, olderCount - 1 - index),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _onScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth == 0 &&
        metrics.axis == Axis.vertical &&
        !_previousLoadFailed &&
        !widget.messageState.isLoadingMore &&
        widget.messageState.page.hasPrevious &&
        metrics.extentAfter < metrics.viewportDimension) {
      widget.onLoadPrevious();
    }
    return false;
  }

  Widget _buildPreviousMessagesButton() {
    final isLoading = widget.messageState.isLoadingMore;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Align(
        alignment: Alignment.center,
        child: OutlinedButton(
          onPressed: isLoading ? null : widget.onLoadPrevious,
          child: Text(isLoading ? 'Cargando...' : 'Cargar anteriores'),
        ),
      ),
    );
  }

  Widget _buildMessage(List<DiscussionMessage> messages, int index) {
    final messageState = widget.messageState;
    final currentUserId = widget.currentUserId;
    final message = messages[index];
    final previous = index > 0 ? messages[index - 1] : null;
    final next = index + 1 < messages.length ? messages[index + 1] : null;
    final isOwnMessage =
        currentUserId != null && message.author.id == currentUserId;

    return DiscussionMessageItem(
      message: message,
      startsGroup: !isConsecutiveMessage(previous, message),
      endsGroup: next == null || !isConsecutiveMessage(message, next),
      canEdit: isOwnMessage && message.type == DiscussionMessageType.text,
      canDelete: isOwnMessage,
      isUpdating: messageState.isUpdating &&
          messageState.updatingMessageId == message.id,
      isDeleting: messageState.deletingMessageId == message.id,
      isHovered: widget.hoveredMessageId == message.id,
      isEditing: widget.editingMessageId == message.id,
      editingController: widget.editingController,
      editingFocusNode: widget.editingFocusNode,
      isSubmittingEdit: widget.isSubmittingEdit,
      onHoverChanged: (hovering) =>
          widget.onMessageHoverChanged(message.id, hovering),
      onEdit: () => widget.onEditMessage(message),
      onDelete: () => widget.onDeleteMessage(message),
      onCancelEdit: widget.onCancelEdit,
      onSaveEdit: () => widget.onSaveEdit(message),
      onOpenAttachment: widget.onOpenAttachment,
    );
  }
}
