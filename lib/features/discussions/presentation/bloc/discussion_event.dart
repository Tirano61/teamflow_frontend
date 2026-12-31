import '../../domain/entities/discussion.dart';
import '../../domain/entities/discussion_changes.dart';
import '../../domain/entities/discussion_filters.dart';

sealed class DiscussionEvent {
  const DiscussionEvent();
}

/// Pide la primera pagina del listado.
///
/// - Con filtros distintos a los vigentes reinicia el recorrido: descarta las
///   discussions y el cursor anteriores.
/// - Con los mismos filtros y [silent] en `false` (refresh explicito) reemplaza
///   el listado por la primera pagina, mostrando las anteriores mientras tanto.
/// - Con los mismos filtros y [silent] en `true` (notificaciones o cambios que
///   no se pueden reconciliar localmente) actualiza contadores y la cabecera
///   del listado sin descartar las paginas siguientes ya cargadas ni su cursor.
class LoadDiscussionsEvent extends DiscussionEvent {
  const LoadDiscussionsEvent({
    this.filters = const DiscussionFilters(),
    this.silent = false,
    this.currentUserId,
    this.isCursorRecovery = false,
  });

  final DiscussionFilters filters;
  final bool silent;

  /// Usuario autenticado, para decidir localmente `mine`/`assignedToMe`.
  final String? currentUserId;

  /// La recarga la pide el bloc porque el backend rechazo el cursor. No
  /// habilita otra recarga automatica: sin este limite, un backend que
  /// rechaza todos los cursores dejaria el listado recargando sin fin.
  final bool isCursorRecovery;
}

/// Pide la pagina siguiente del recorrido vigente (scroll infinito o
/// reintento). Se ignora si ya hay una en curso o no hay mas paginas.
class LoadNextDiscussionsPageEvent extends DiscussionEvent {
  const LoadNextDiscussionsPageEvent({this.status});

  /// Columna del kanban que pide mas. Se usa el mismo recorrido (sin
  /// filtro `status`), pero se siguen pidiendo paginas, una por vez y con
  /// un maximo por pedido, hasta que esa columna sume algunas discussions o
  /// se complete. `null`: una sola pagina.
  final DiscussionRecordStatus? status;
}

class LoadDiscussionEvent extends DiscussionEvent {
  const LoadDiscussionEvent(this.id);

  final String id;
}

class MarkDiscussionAsReadEvent extends DiscussionEvent {
  const MarkDiscussionAsReadEvent(this.discussionId);

  final String discussionId;
}

class CreateDiscussionEvent extends DiscussionEvent {
  const CreateDiscussionEvent(this.discussion);

  final Discussion discussion;
}

/// Repite `DiscussionState.pendingCreation` con su clave y sus datos.
class RetryDiscussionCreationEvent extends DiscussionEvent {
  const RetryDiscussionCreationEvent();
}

/// Olvida `DiscussionState.pendingCreation` en el dispositivo. No elimina la
/// discussion si el backend llego a guardarla.
class DiscardDiscussionCreationEvent extends DiscussionEvent {
  const DiscardDiscussionCreationEvent();
}

class UpdateDiscussionEvent extends DiscussionEvent {
  const UpdateDiscussionEvent({
    required this.discussionId,
    required this.changes,
  });

  final String discussionId;

  /// Solo los campos modificados (ver [DiscussionChanges]). Incluir
  /// `moduleIds`/`componentIds`/`tagIds` requiere rol de gestion: quien
  /// despacha lo decide con `DiscussionPermissions.canManageContext`. Sin
  /// cambios no se envia el PATCH.
  final DiscussionChanges changes;
}

/// Discussion que el backend ya confirmo en otra ruta (respuesta del `POST` o
/// `PATCH` del editor). Se incorpora al estado sin volver a pedirla.
class DiscussionSavedEvent extends DiscussionEvent {
  const DiscussionSavedEvent(this.discussion, {this.created = false});

  final Discussion discussion;

  /// `true` si viene del `POST` de creacion (el creador es el usuario
  /// autenticado y la respuesta ya trae `isUnread`).
  final bool created;
}

class SelectDiscussionEvent extends DiscussionEvent {
  const SelectDiscussionEvent(this.discussionId);

  final String? discussionId;
}

class LoadAssignableDevelopersEvent extends DiscussionEvent {
  const LoadAssignableDevelopersEvent({this.forceReload = false});

  final bool forceReload;
}

class ChangeDiscussionStatusEvent extends DiscussionEvent {
  const ChangeDiscussionStatusEvent({
    required this.discussionId,
    required this.status,
  });

  final String discussionId;
  final DiscussionRecordStatus status;
}

class AddDiscussionAssignmentsEvent extends DiscussionEvent {
  const AddDiscussionAssignmentsEvent({
    required this.discussionId,
    required this.developerUserIds,
  });

  final String discussionId;
  final List<String> developerUserIds;
}

class ReplaceDiscussionAssignmentsEvent extends DiscussionEvent {
  const ReplaceDiscussionAssignmentsEvent({
    required this.discussionId,
    required this.developerUserIds,
  });

  final String discussionId;
  final List<String> developerUserIds;
}

class RemoveDiscussionAssignmentEvent extends DiscussionEvent {
  const RemoveDiscussionAssignmentEvent({
    required this.discussionId,
    required this.developerUserId,
  });

  final String discussionId;
  final String developerUserId;
}

class AssignDiscussionToMeEvent extends DiscussionEvent {
  const AssignDiscussionToMeEvent({
    required this.discussionId,
    required this.currentDeveloperUserId,
  });

  final String discussionId;
  final String currentDeveloperUserId;
}

class ClearDiscussionOperationMessageEvent extends DiscussionEvent {
  const ClearDiscussionOperationMessageEvent();
}
