import '../../../../core/error/failure.dart';
import '../../../../core/error/failure_mapper.dart';
import '../../../../core/error/result.dart';
import '../entities/discussion_message.dart';
import '../entities/pending_message_send.dart';
import '../repositories/pending_message_send_store.dart';
import 'create_discussion_message.dart';
import 'upload_discussion_message_attachment.dart';

/// Resultado de un intento de envio.
sealed class MessageSendOutcome {
  const MessageSendOutcome();
}

/// El backend respondio 201: mensaje recien creado o, en un reintento, el que
/// ya habia creado un intento anterior. Para el cliente es lo mismo.
class MessageSendConfirmed extends MessageSendOutcome {
  const MessageSendConfirmed(this.message);

  final DiscussionMessage message;
}

/// El intento fallo. [send] sigue registrada, con el estado que corresponde.
class MessageSendFailed extends MessageSendOutcome {
  const MessageSendFailed(this.send, this.failure);

  final PendingMessageSend send;
  final Failure failure;
}

/// No se envio nada: la operacion ya tiene un intento en curso.
class MessageSendAlreadyInProgress extends MessageSendOutcome {
  const MessageSendAlreadyInProgress();
}

/// No se envio nada: la operacion no existe en la sesion y organizacion
/// actuales, o ya no admite reintentos.
class MessageSendUnavailable extends MessageSendOutcome {
  const MessageSendUnavailable();
}

/// Unico camino para enviar mensajes, de texto o con archivo.
///
/// [prepare] crea la operacion con su clave de idempotencia. [call] ejecuta
/// un intento con los datos guardados: el primero y cada reintento explicito
/// mandan exactamente lo mismo. Nunca reintenta por su cuenta.
class SendDiscussionMessage {
  SendDiscussionMessage({
    required CreateDiscussionMessage createDiscussionMessage,
    required UploadDiscussionMessageAttachment uploadAttachment,
    required PendingMessageSendStore pendingSends,
  }) : _createDiscussionMessage = createDiscussionMessage,
       _uploadAttachment = uploadAttachment,
       _pendingSends = pendingSends;

  final CreateDiscussionMessage _createDiscussionMessage;
  final UploadDiscussionMessageAttachment _uploadAttachment;
  final PendingMessageSendStore _pendingSends;

  /// Claves con una request en curso.
  final Set<String> _inFlight = {};

  Result<PendingMessageSend> prepareText({
    required String discussionId,
    required String content,
  }) {
    return _prepare(
      () => _pendingSends.create(
        discussionId: discussionId,
        type: DiscussionMessageType.text,
        content: content.trim(),
      ),
    );
  }

  Result<PendingMessageSend> prepareAttachment({
    required String discussionId,
    required DiscussionMessageType type,
    required String fileName,
    required List<int> fileBytes,
    String? content,
  }) {
    return _prepare(
      () => _pendingSends.create(
        discussionId: discussionId,
        type: type,
        content: content?.trim(),
        fileName: fileName.trim(),
        fileBytes: fileBytes,
      ),
    );
  }

  Result<PendingMessageSend> _prepare(PendingMessageSend Function() create) {
    try {
      return Success<PendingMessageSend>(create());
    } catch (error) {
      return FailureResult<PendingMessageSend>(mapExceptionToFailure(error));
    }
  }

  Future<MessageSendOutcome> call(String idempotencyKey) async {
    if (_inFlight.contains(idempotencyKey)) {
      return const MessageSendAlreadyInProgress();
    }

    final send = _pendingSends.find(idempotencyKey);
    if (send == null || !(send.isSending || send.canRetry)) {
      return const MessageSendUnavailable();
    }

    _inFlight.add(idempotencyKey);
    if (!send.isSending) {
      _pendingSends.update(send.withStatus(PendingMessageSendStatus.sending));
    }

    final Result<DiscussionMessage> result;
    try {
      result = await _request(send);
    } finally {
      _inFlight.remove(idempotencyKey);
    }

    switch (result) {
      case Success<DiscussionMessage>(:final data):
        _pendingSends.confirm(idempotencyKey, data);
        return MessageSendConfirmed(data);
      case FailureResult<DiscussionMessage>(:final failure):
        final status = _statusAfter(failure, send);
        final failed = send.withStatus(
          status,
          mayHaveBeenStored:
              send.mayHaveBeenStored ||
              status == PendingMessageSendStatus.uncertain,
          failureMessage: failure.message,
        );
        _pendingSends.update(failed);
        return MessageSendFailed(failed, failure);
    }
  }

  Future<Result<DiscussionMessage>> _request(PendingMessageSend send) {
    final fileBytes = send.fileBytes;
    if (fileBytes == null) {
      return _createDiscussionMessage(
        CreateDiscussionMessageParams(
          discussionId: send.discussionId,
          content: send.content ?? '',
          type: send.type,
          idempotencyKey: send.idempotencyKey,
        ),
      );
    }

    return _uploadAttachment(
      UploadDiscussionMessageAttachmentParams(
        discussionId: send.discussionId,
        type: send.type,
        fileName: send.fileName ?? '',
        fileBytes: fileBytes,
        content: send.content,
        idempotencyKey: send.idempotencyKey,
      ),
    );
  }

  static PendingMessageSendStatus _statusAfter(
    Failure failure,
    PendingMessageSend send,
  ) {
    if (failure is IdempotencyConflictFailure) {
      return PendingMessageSendStatus.conflict;
    }
    if (failure is SentMessageDeletedFailure) {
      return PendingMessageSendStatus.deleted;
    }

    // Despues de un intento incierto, el rechazo de este no dice nada sobre
    // aquel: el backend valida sesion y permisos antes de mirar la clave.
    return !send.mayHaveBeenStored && _isDefinitiveRejection(failure)
        ? PendingMessageSendStatus.rejected
        : PendingMessageSendStatus.uncertain;
  }

  /// Solo es definitivo el rechazo que el backend respondio con un 4xx o el
  /// que ocurrio antes de enviar la request. Un corte, un timeout, un 5xx o
  /// una respuesta ilegible pueden llegar despues de guardar el mensaje.
  static bool _isDefinitiveRejection(Failure failure) {
    if (failure is ServerFailure) {
      return failure.statusCode < 500;
    }

    return failure is ValidationFailure ||
        failure is SessionRequiredFailure ||
        failure is UnauthorizedFailure ||
        failure is PermissionDeniedFailure ||
        failure is OrganizationRequiredFailure;
  }
}
