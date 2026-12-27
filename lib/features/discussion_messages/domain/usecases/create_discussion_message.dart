import '../../../../core/error/result.dart';
import '../entities/discussion_message.dart';
import '../repositories/discussion_message_repository.dart';

class CreateDiscussionMessageParams {
  const CreateDiscussionMessageParams({
    required this.discussionId,
    required this.content,
    required this.idempotencyKey,
    this.type = DiscussionMessageType.text,
  });

  final String discussionId;
  final String content;
  final DiscussionMessageType type;

  /// Identidad del envio: la misma en todos sus intentos.
  final String idempotencyKey;
}

class CreateDiscussionMessage {
  const CreateDiscussionMessage(this._repository);

  final DiscussionMessageRepository _repository;

  Future<Result<DiscussionMessage>> call(CreateDiscussionMessageParams params) {
    return _repository.createMessage(
      discussionId: params.discussionId,
      type: params.type,
      content: params.content,
      idempotencyKey: params.idempotencyKey,
    );
  }
}
