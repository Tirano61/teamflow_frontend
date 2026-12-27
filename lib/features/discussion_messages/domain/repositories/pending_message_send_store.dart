import '../entities/discussion_message.dart';
import '../entities/pending_message_send.dart';

/// Aviso de que cambiaron los envios pendientes.
class PendingMessageSendsChange {
  const PendingMessageSendsChange({this.confirmedKey, this.confirmedMessage});

  /// Clave del envio que se confirmo, si el cambio es una confirmacion.
  final String? confirmedKey;

  /// Mensaje que devolvio el backend para [confirmedKey].
  final DiscussionMessage? confirmedMessage;
}

/// Envios sin resolver de la sesion actual.
///
/// Solo expone los del usuario autenticado y la organizacion activa. Vive en
/// memoria: sobrevive a la navegacion, no a un reinicio de la app.
abstract class PendingMessageSendStore {
  Stream<PendingMessageSendsChange> get changes;

  /// Registra una operacion nueva, con su clave, para el usuario y la
  /// organizacion actuales. Lanza la excepcion de sesion u organizacion
  /// correspondiente si falta alguno.
  PendingMessageSend create({
    required String discussionId,
    required DiscussionMessageType type,
    String? content,
    String? fileName,
    List<int>? fileBytes,
  });

  PendingMessageSend? find(String idempotencyKey);

  /// Envios de [discussionId] en el orden en que se crearon.
  List<PendingMessageSend> forDiscussion(String discussionId);

  /// Reemplaza el estado de una operacion. No tiene efecto si ya no esta.
  void update(PendingMessageSend send);

  /// Quita la operacion porque el backend la confirmo con [message].
  void confirm(String idempotencyKey, DiscussionMessage message);

  /// Olvida la operacion en este dispositivo. No cancela nada en el backend.
  void remove(String idempotencyKey);

  /// Olvida todo (cierre de sesion).
  void clear();
}
