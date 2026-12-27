import '../../domain/entities/pending_message_send.dart';
import '../../domain/usecases/send_discussion_message.dart';
import 'discussion_message_event.dart';

enum DiscussionMessageOperationOutcome {
  /// El backend confirmo la operacion.
  confirmed,

  /// La operacion fallo.
  rejected,

  /// Envio sin confirmacion: el backend pudo haber guardado el mensaje.
  uncertain,

  /// Envio que no se puede repetir: su clave ya identifica otra solicitud
  /// (409) o el mensaje se guardo y despues se elimino (410).
  unrepeatable,
}

/// Resultado de una operacion concreta sobre los mensajes.
///
/// Cada operacion informa el suyo, asi el error de una (por ejemplo cargar
/// mas mensajes) no se confunde con el resultado de otra que estaba en curso
/// (por ejemplo un envio). [request] es el mismo evento que la inicio: quien
/// lo despacho lo reconoce con `identical`.
class DiscussionMessageOperationResult {
  const DiscussionMessageOperationResult.confirmed(this.request)
    : outcome = DiscussionMessageOperationOutcome.confirmed,
      message = '',
      idempotencyKey = null;

  const DiscussionMessageOperationResult.rejected(this.request, this.message)
    : outcome = DiscussionMessageOperationOutcome.rejected,
      idempotencyKey = null;

  const DiscussionMessageOperationResult._(
    this.request,
    this.outcome,
    this.message,
    this.idempotencyKey,
  );

  /// Resultado de un envio (texto o adjunto) que termino con [failure].
  factory DiscussionMessageOperationResult.sendFailure(
    DiscussionMessageEvent request,
    MessageSendFailed failed,
  ) {
    return DiscussionMessageOperationResult._(
      request,
      switch (failed.send.status) {
        PendingMessageSendStatus.rejected =>
          DiscussionMessageOperationOutcome.rejected,
        PendingMessageSendStatus.conflict || PendingMessageSendStatus.deleted =>
          DiscussionMessageOperationOutcome.unrepeatable,
        PendingMessageSendStatus.sending || PendingMessageSendStatus.uncertain =>
          DiscussionMessageOperationOutcome.uncertain,
      },
      failed.failure.message,
      failed.send.idempotencyKey,
    );
  }

  final DiscussionMessageEvent request;
  final DiscussionMessageOperationOutcome outcome;

  /// Detalle del fallo; vacio si la operacion se confirmo.
  final String message;

  /// Clave del envio fallido, para reintentarlo como la misma operacion.
  final String? idempotencyKey;

  bool get isConfirmed =>
      outcome == DiscussionMessageOperationOutcome.confirmed;

  bool get isUncertain =>
      outcome == DiscussionMessageOperationOutcome.uncertain;

  /// El envio quedo entre los pendientes con su contenido original.
  bool get isHeldAsPending =>
      isUncertain || outcome == DiscussionMessageOperationOutcome.unrepeatable;
}
