import 'discussion_message.dart';

enum PendingMessageSendStatus {
  /// Hay un intento en curso (o a punto de empezar).
  sending,

  /// Ningun intento se confirmo y alguno pudo llegar a guardarse.
  uncertain,

  /// Rechazo definitivo: ningun intento pudo guardarse.
  rejected,

  /// 409: la clave ya identifica otra solicitud. No se puede reintentar.
  conflict,

  /// 410: el mensaje se habia guardado y su autor lo elimino. No se reenvia.
  deleted,
}

/// Operacion logica de envio de un mensaje (texto o adjunto).
///
/// La identifica [idempotencyKey], que se genera una sola vez y viaja en todos
/// los intentos. El backend la liga a la discussion, el tipo, el texto y el
/// archivo exacto, por eso esos datos no cambian: un contenido distinto es
/// siempre otra operacion, con otra clave.
class PendingMessageSend {
  const PendingMessageSend({
    required this.idempotencyKey,
    required this.userId,
    required this.organizationId,
    required this.discussionId,
    required this.type,
    this.content,
    this.fileName,
    this.fileBytes,
    this.status = PendingMessageSendStatus.sending,
    this.mayHaveBeenStored = false,
    this.failureMessage = '',
  });

  /// UUID v4 del header `Idempotency-Key`.
  final String idempotencyKey;

  final String userId;
  final String organizationId;
  final String discussionId;
  final DiscussionMessageType type;

  /// Texto del mensaje o epigrafe del adjunto.
  final String? content;
  final String? fileName;
  final List<int>? fileBytes;

  final PendingMessageSendStatus status;

  /// Algun intento termino sin confirmacion. Desde entonces el rechazo de un
  /// reintento (401, 403, 404, 429...) no prueba que el mensaje no exista.
  final bool mayHaveBeenStored;

  /// Motivo del ultimo intento fallido.
  final String failureMessage;

  bool get isAttachment => fileBytes != null;

  bool get isSending => status == PendingMessageSendStatus.sending;

  bool get canRetry =>
      status == PendingMessageSendStatus.uncertain ||
      status == PendingMessageSendStatus.rejected;

  /// Unico cambio posible: el estado. La identidad y los datos no se tocan.
  PendingMessageSend withStatus(
    PendingMessageSendStatus status, {
    bool? mayHaveBeenStored,
    String failureMessage = '',
  }) {
    return PendingMessageSend(
      idempotencyKey: idempotencyKey,
      userId: userId,
      organizationId: organizationId,
      discussionId: discussionId,
      type: type,
      content: content,
      fileName: fileName,
      fileBytes: fileBytes,
      status: status,
      mayHaveBeenStored: mayHaveBeenStored ?? this.mayHaveBeenStored,
      failureMessage: failureMessage,
    );
  }
}
