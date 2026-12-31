import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/organization/organization_context.dart';
import '../../domain/entities/discussion_message.dart';
import '../../domain/entities/pending_message_send.dart';
import '../../domain/repositories/pending_message_send_store.dart';

/// [PendingMessageSendStore] en memoria. Nunca escribe en disco ni en logs:
/// guarda textos y archivos privados.
class InMemoryPendingMessageSendStore implements PendingMessageSendStore {
  InMemoryPendingMessageSendStore({
    required OrganizationContext organizationContext,
    required String? Function() currentUserId,
  }) : _organizationContext = organizationContext,
       _currentUserId = currentUserId;

  static const Uuid _uuid = Uuid();

  final OrganizationContext _organizationContext;

  /// Usuario de la sesion vigente, o `null` si no hay sesion.
  final String? Function() _currentUserId;

  final StreamController<PendingMessageSendsChange> _changes =
      StreamController<PendingMessageSendsChange>.broadcast();

  /// Por clave, en orden de creacion.
  final Map<String, PendingMessageSend> _sends = {};

  @override
  Stream<PendingMessageSendsChange> get changes => _changes.stream;

  @override
  PendingMessageSend create({
    required String discussionId,
    required DiscussionMessageType type,
    String? content,
    String? fileName,
    List<int>? fileBytes,
  }) {
    final userId = _currentUserId();
    if (userId == null || userId.isEmpty) {
      throw const SessionNotStartedException(
        'Sesión no iniciada. Inicia sesión para continuar.',
      );
    }

    _forgetOtherUsers();
    final send = PendingMessageSend(
      idempotencyKey: _uuid.v4(),
      userId: userId,
      organizationId: _organizationContext.organizationId,
      discussionId: discussionId,
      type: type,
      content: content,
      fileName: fileName,
      fileBytes: fileBytes,
    );
    _sends[send.idempotencyKey] = send;
    _changes.add(const PendingMessageSendsChange());
    return send;
  }

  @override
  PendingMessageSend? find(String idempotencyKey) {
    _forgetOtherUsers();
    final send = _sends[idempotencyKey];
    return send != null && _isInActiveOrganization(send) ? send : null;
  }

  @override
  List<PendingMessageSend> forDiscussion(String discussionId) {
    _forgetOtherUsers();
    return List<PendingMessageSend>.unmodifiable(
      _sends.values.where(
        (send) =>
            send.discussionId == discussionId && _isInActiveOrganization(send),
      ),
    );
  }

  @override
  void update(PendingMessageSend send) {
    if (!_sends.containsKey(send.idempotencyKey)) {
      return;
    }

    _sends[send.idempotencyKey] = send;
    _changes.add(const PendingMessageSendsChange());
  }

  @override
  void confirm(String idempotencyKey, DiscussionMessage message) {
    if (_sends.remove(idempotencyKey) == null) {
      return;
    }

    _changes.add(
      PendingMessageSendsChange(
        confirmedKey: idempotencyKey,
        confirmedMessage: message,
      ),
    );
  }

  @override
  void remove(String idempotencyKey) {
    if (_sends.remove(idempotencyKey) != null) {
      _changes.add(const PendingMessageSendsChange());
    }
  }

  @override
  void clear() {
    if (_sends.isEmpty) {
      return;
    }

    _sends.clear();
    _changes.add(const PendingMessageSendsChange());
  }

  bool _isInActiveOrganization(PendingMessageSend send) =>
      send.organizationId == _organizationContext.organizationIdOrNull;

  /// Segunda barrera ademas de [clear]: nada de una cuenta queda disponible
  /// con otra, aunque el cierre de sesion todavia no se haya propagado.
  void _forgetOtherUsers() {
    final userId = _currentUserId();
    _sends.removeWhere((_, send) => send.userId != userId);
  }
}
