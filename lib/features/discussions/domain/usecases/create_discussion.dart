import 'package:uuid/uuid.dart';

import '../../../../core/error/definitive_rejection.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../entities/discussion.dart';
import '../entities/pending_discussion_creation.dart';
import '../repositories/discussion_repository.dart';

/// Resultado de un intento de creacion.
sealed class DiscussionCreationOutcome {
  const DiscussionCreationOutcome();
}

/// El backend respondio 201: discussion recien creada o, en un reintento, la
/// que ya habia creado un intento anterior. Para el cliente es lo mismo.
class DiscussionCreationConfirmed extends DiscussionCreationOutcome {
  const DiscussionCreationConfirmed(this.discussion);

  final Discussion discussion;
}

/// Seguro que no se creo: el proximo intento es una operacion nueva.
class DiscussionCreationRejected extends DiscussionCreationOutcome {
  const DiscussionCreationRejected(this.failure);

  final Failure failure;
}

/// La discussion pudo haberse creado. Repetir [creation] no la duplica.
class DiscussionCreationUnconfirmed extends DiscussionCreationOutcome {
  const DiscussionCreationUnconfirmed(this.creation, this.failure);

  final PendingDiscussionCreation creation;
  final Failure failure;
}

/// Crea discussions con las mismas reglas que `SendDiscussionMessage`:
/// [prepare] genera la clave una sola vez y [call] hace un intento. Nunca
/// reintenta por su cuenta.
class CreateDiscussion {
  const CreateDiscussion(this._repository);

  static const Uuid _uuid = Uuid();

  final DiscussionRepository _repository;

  PendingDiscussionCreation prepare(Discussion discussion) {
    return PendingDiscussionCreation(
      idempotencyKey: _uuid.v4(),
      discussion: discussion,
    );
  }

  Future<DiscussionCreationOutcome> call(
    PendingDiscussionCreation creation,
  ) async {
    final result = await _repository.createDiscussion(
      creation.discussion,
      idempotencyKey: creation.idempotencyKey,
    );

    switch (result) {
      case Success<Discussion>(:final data):
        return DiscussionCreationConfirmed(data);
      case FailureResult<Discussion>(:final failure):
        if (failure is IdempotencyConflictFailure) {
          return DiscussionCreationUnconfirmed(
            creation.unconfirmed(canRetry: false),
            failure,
          );
        }

        // Despues de un intento incierto, el rechazo de este no dice nada
        // sobre aquel: el backend valida sesion y permisos antes de la clave.
        if (!creation.mayHaveBeenStored && isDefinitiveRejection(failure)) {
          return DiscussionCreationRejected(failure);
        }
        return DiscussionCreationUnconfirmed(
          creation.unconfirmed(canRetry: true),
          failure,
        );
    }
  }
}
