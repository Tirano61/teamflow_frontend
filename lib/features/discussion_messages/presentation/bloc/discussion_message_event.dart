import '../../domain/entities/discussion_message.dart';

sealed class DiscussionMessageEvent {
  const DiscussionMessageEvent({required this.discussionId});

  /// Discussion para la que se pidio la operacion. Su resultado solo puede
  /// modificar el estado de esa discussion.
  final String discussionId;
}

/// Abre la conversacion por sus mensajes mas recientes.
class LoadDiscussionMessagesEvent extends DiscussionMessageEvent {
  const LoadDiscussionMessagesEvent({
    required super.discussionId,
    this.limit = 50,
    this.type,
  });

  final int limit;
  final DiscussionMessageType? type;
}

/// Suma la pagina anterior (mas antigua) a las que ya se muestran.
class LoadPreviousDiscussionMessagesEvent extends DiscussionMessageEvent {
  const LoadPreviousDiscussionMessagesEvent({
    required super.discussionId,
    this.type,
  });

  final DiscussionMessageType? type;
}

class RefreshDiscussionMessagesEvent extends DiscussionMessageEvent {
  const RefreshDiscussionMessagesEvent({
    required super.discussionId,
    this.limit = 50,
    this.type,
  });

  final int limit;
  final DiscussionMessageType? type;
}

class CreateDiscussionMessageEvent extends DiscussionMessageEvent {
  const CreateDiscussionMessageEvent({
    required super.discussionId,
    required this.content,
    this.type = DiscussionMessageType.text,
  });

  final String content;
  final DiscussionMessageType type;
}

class CreateDiscussionAttachmentMessageEvent extends DiscussionMessageEvent {
  const CreateDiscussionAttachmentMessageEvent({
    required super.discussionId,
    required this.type,
    required this.fileName,
    required this.fileBytes,
    this.content,
  });

  final DiscussionMessageType type;
  final String fileName;
  final List<int> fileBytes;
  final String? content;
}

/// Reintento explicito de un envio pendiente: misma clave y mismos datos. No
/// lleva contenido; los datos son los que guardo la operacion original.
class RetryPendingMessageSendEvent extends DiscussionMessageEvent {
  const RetryPendingMessageSendEvent({
    required super.discussionId,
    required this.idempotencyKey,
  });

  final String idempotencyKey;
}

/// Olvida un envio pendiente en este dispositivo. No elimina el mensaje si el
/// backend llego a guardarlo.
class DiscardPendingMessageSendEvent extends DiscussionMessageEvent {
  const DiscardPendingMessageSendEvent({
    required super.discussionId,
    required this.idempotencyKey,
  });

  final String idempotencyKey;
}

/// El composer que despacho [request] se cerro sin conocer su resultado. El
/// envio sigue, y si falla queda pendiente en lugar de perderse.
class DetachMessageSendEvent extends DiscussionMessageEvent {
  DetachMessageSendEvent(this.request)
    : super(discussionId: request.discussionId);

  final DiscussionMessageEvent request;
}

/// Interno del bloc: cambiaron los envios pendientes.
class PendingMessageSendsChangedEvent extends DiscussionMessageEvent {
  const PendingMessageSendsChangedEvent({
    required super.discussionId,
    this.confirmedMessage,
  });

  /// Mensaje confirmado por un envio que no inicio este bloc.
  final DiscussionMessage? confirmedMessage;
}

class UpdateDiscussionMessageEvent extends DiscussionMessageEvent {
  const UpdateDiscussionMessageEvent({
    required super.discussionId,
    required this.messageId,
    required this.content,
  });

  final String messageId;
  final String content;
}

class DeleteDiscussionMessageEvent extends DiscussionMessageEvent {
  const DeleteDiscussionMessageEvent({
    required super.discussionId,
    required this.messageId,
  });

  final String messageId;
}
