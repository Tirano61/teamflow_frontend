import '../../domain/entities/discussion_message.dart';

sealed class DiscussionMessageEvent {
  const DiscussionMessageEvent({required this.discussionId});

  /// Discussion para la que se pidio la operacion. Su resultado solo puede
  /// modificar el estado de esa discussion.
  final String discussionId;
}

class LoadDiscussionMessagesEvent extends DiscussionMessageEvent {
  const LoadDiscussionMessagesEvent({
    required super.discussionId,
    this.page = 1,
    this.limit = 50,
    this.type,
  });

  final int page;
  final int limit;
  final DiscussionMessageType? type;
}

class LoadMoreDiscussionMessagesEvent extends DiscussionMessageEvent {
  const LoadMoreDiscussionMessagesEvent({
    required super.discussionId,
    this.limit = 50,
    this.type,
  });

  final int limit;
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
