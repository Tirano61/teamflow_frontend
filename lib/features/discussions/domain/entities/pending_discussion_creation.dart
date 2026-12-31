import 'discussion.dart';

/// Creacion de una discussion con su clave de idempotencia. El primer intento
/// y cada reintento mandan exactamente la misma clave y los mismos datos.
class PendingDiscussionCreation {
  const PendingDiscussionCreation({
    required this.idempotencyKey,
    required this.discussion,
    this.mayHaveBeenStored = false,
    this.canRetry = true,
  });

  final String idempotencyKey;
  final Discussion discussion;

  /// Algun intento pudo haberse guardado: no se sabe si la discussion existe.
  final bool mayHaveBeenStored;

  /// `false` si el backend respondio que la clave identifica otra solicitud.
  final bool canRetry;

  PendingDiscussionCreation unconfirmed({required bool canRetry}) {
    return PendingDiscussionCreation(
      idempotencyKey: idempotencyKey,
      discussion: discussion,
      mayHaveBeenStored: true,
      canRetry: canRetry,
    );
  }
}
