import '../../../../core/error/result.dart';
import '../entities/discussion_message.dart';
import '../entities/discussion_message_page.dart';

abstract class DiscussionMessageRepository {
  /// Pagina [page] de la conversacion.
  ///
  /// Con `null` trae los mensajes mas recientes: la ultima pagina y, si no esta
  /// completa, tambien la anterior, numeradas como la mas antigua de las dos.
  Future<Result<DiscussionMessagePage>> getMessagesByDiscussion({
    required String discussionId,
    required int? page,
    int limit = 50,
    DiscussionMessageType? type,
  });

  Future<Result<DiscussionMessage>> createMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String content,
    required String idempotencyKey,
  });

  Future<Result<DiscussionMessage>> createAttachmentMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String fileName,
    required List<int> fileBytes,
    required String idempotencyKey,
    String? content,
  });

  Future<Result<DiscussionMessage>> updateMessage({
    required String discussionId,
    required String messageId,
    required String content,
  });

  Future<Result<void>> deleteMessage({
    required String discussionId,
    required String messageId,
  });
}
