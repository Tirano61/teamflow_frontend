import '../../domain/entities/discussion_message.dart';
import '../../domain/entities/discussion_message_page.dart';

/// Lectura de mensajes en curso (carga, pagina siguiente o refresh).
///
/// Anota las escrituras de la misma discussion que el backend confirmo
/// mientras la respuesta estaba pendiente: el `GET` pudo leer la base antes
/// que ellas, asi que se vuelven a aplicar sobre la pagina recibida. Sin esto,
/// un refresh haria desaparecer el mensaje recien enviado.
class DiscussionMessageListRequest {
  DiscussionMessageListRequest({
    required this.discussionId,
    required this.generation,
  });

  final String discussionId;

  /// Carga de la que depende la lectura; si ya no es la vigente, la respuesta
  /// se descarta.
  final int generation;

  final Map<String, DiscussionMessage> _created = {};
  final Map<String, DiscussionMessage> _updated = {};
  final Set<String> _deletedIds = {};

  void recordCreated(DiscussionMessage message) {
    _created[message.id] = message;
  }

  void recordUpdated(DiscussionMessage message) {
    _updated[message.id] = message;
  }

  void recordDeleted(String messageId) {
    _deletedIds.add(messageId);
  }

  DiscussionMessagePage applyConfirmedChanges(DiscussionMessagePage page) {
    if (_created.isEmpty && _updated.isEmpty && _deletedIds.isEmpty) {
      return page;
    }

    final byId = {for (final message in page.data) message.id: message};
    var total = page.total;

    for (final message in _created.values) {
      if (!byId.containsKey(message.id)) {
        byId[message.id] = message;
        // Si la respuesta ya lo contaba (esta en otra pagina), el total queda
        // uno por encima hasta la proxima lectura: a lo sumo se ofrece una
        // pagina de mas, nunca se oculta una.
        total += 1;
      }
    }
    for (final message in _updated.values) {
      if (byId.containsKey(message.id)) {
        byId[message.id] = message;
      }
    }
    for (final messageId in _deletedIds) {
      if (byId.remove(messageId) != null && total > 0) {
        total -= 1;
      }
    }

    return page.copyWith(
      data: byId.values.toList(growable: false),
      total: total,
      totalPages: (total / page.limit).ceil(),
    );
  }
}
