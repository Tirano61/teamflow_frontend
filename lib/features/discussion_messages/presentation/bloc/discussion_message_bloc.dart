import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/discussion_message.dart';
import '../../domain/entities/discussion_message_page.dart';
import '../../domain/usecases/create_discussion_message.dart' as create_uc;
import '../../domain/usecases/delete_discussion_message.dart' as delete_uc;
import '../../domain/usecases/get_discussion_messages.dart' as get_uc;
import '../../domain/usecases/upload_discussion_message_attachment.dart'
  as upload_attachment_uc;
import '../../domain/usecases/update_discussion_message.dart' as update_uc;
import '../../domain/validation/discussion_message_rules.dart';
import 'discussion_message_event.dart';
import 'discussion_message_list_request.dart';
import 'discussion_message_operation_result.dart';
import 'discussion_message_state.dart';

class DiscussionMessageBloc
    extends Bloc<DiscussionMessageEvent, DiscussionMessageState> {
  DiscussionMessageBloc({
    required get_uc.GetDiscussionMessages getDiscussionMessages,
    required create_uc.CreateDiscussionMessage createDiscussionMessage,
    required upload_attachment_uc.UploadDiscussionMessageAttachment
    uploadDiscussionMessageAttachment,
    required update_uc.UpdateDiscussionMessage updateDiscussionMessage,
    required delete_uc.DeleteDiscussionMessage deleteDiscussionMessage,
  }) : _getDiscussionMessages = getDiscussionMessages,
       _createDiscussionMessage = createDiscussionMessage,
       _uploadDiscussionMessageAttachment = uploadDiscussionMessageAttachment,
       _updateDiscussionMessage = updateDiscussionMessage,
       _deleteDiscussionMessage = deleteDiscussionMessage,
       super(const DiscussionMessageState()) {
    on<LoadDiscussionMessagesEvent>(_onLoadDiscussionMessages);
    on<LoadMoreDiscussionMessagesEvent>(_onLoadMoreDiscussionMessages);
     on<RefreshDiscussionMessagesEvent>(_onRefreshDiscussionMessages);
    on<CreateDiscussionMessageEvent>(_onCreateDiscussionMessage);
    on<CreateDiscussionAttachmentMessageEvent>(
      _onCreateDiscussionAttachmentMessage,
    );
    on<UpdateDiscussionMessageEvent>(_onUpdateDiscussionMessage);
    on<DeleteDiscussionMessageEvent>(_onDeleteDiscussionMessage);
  }

  final get_uc.GetDiscussionMessages _getDiscussionMessages;
  final create_uc.CreateDiscussionMessage _createDiscussionMessage;
  final upload_attachment_uc.UploadDiscussionMessageAttachment
  _uploadDiscussionMessageAttachment;
  final update_uc.UpdateDiscussionMessage _updateDiscussionMessage;
  final delete_uc.DeleteDiscussionMessage _deleteDiscussionMessage;

  /// Carga vigente. Cambia con cada carga inicial: las lecturas iniciadas
  /// antes (de otra discussion o de la misma) se descartan al responder.
  int _loadGeneration = 0;

  /// Lecturas pendientes de respuesta.
  final Set<DiscussionMessageListRequest> _pendingReads = {};

  /// Envio en curso de la discussion activa. Un envio que quedo atras al
  /// cambiar de discussion no puede liberar ni bloquear el composer actual.
  DiscussionMessageEvent? _activeSend;
  UpdateDiscussionMessageEvent? _activeUpdate;

  Future<void> _onLoadDiscussionMessages(
    LoadDiscussionMessagesEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (event.page == 1 &&
        state.status == DiscussionMessageStatus.loading &&
        state.activeDiscussionId == event.discussionId) {
      return;
    }

    final changesDiscussion = state.activeDiscussionId != event.discussionId;
    final shouldReset = changesDiscussion || event.page == 1;

    _loadGeneration += 1;
    if (changesDiscussion) {
      _activeSend = null;
      _activeUpdate = null;
    }

    emit(
      state.copyWith(
        status: DiscussionMessageStatus.loading,
        activeDiscussionId: event.discussionId,
        page: shouldReset
            ? DiscussionMessagePage.empty.copyWith(limit: event.limit)
            : state.page,
        errorMessage: '',
        isLoadingMore: false,
        isRefreshing: false,
        isSending: _activeSend != null,
        isUpdating: _activeUpdate != null,
        clearUpdatingMessageId: _activeUpdate == null,
        clearDeletingMessageId: changesDiscussion,
      ),
    );

    final read = _startRead(event.discussionId);
    final result = await _fetchPage(
      read,
      page: event.page,
      limit: event.limit,
      type: event.type,
    );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      final page = read.applyConfirmedChanges(result.data);
      final sortedData = _sortByBackendChronology(page.data);

      if (kDebugMode) {
        debugPrint(
          '[DISCUSSION] state updated - ${_timestampNow()} - '
          'discussionId=${event.discussionId} messages=${sortedData.length}',
        );
      }

      emit(
        state.copyWith(
          status: DiscussionMessageStatus.success,
          page: page.copyWith(data: sortedData),
          errorMessage: '',
        ),
      );
      return;
    }

    if (result is FailureResult<DiscussionMessagePage>) {
      emit(
        state.copyWith(
          status: DiscussionMessageStatus.error,
          errorMessage: result.failure.message,
          operationResult: DiscussionMessageOperationResult.rejected(
            event,
            result.failure.message,
          ),
        ),
      );
    }
  }

  Future<void> _onRefreshDiscussionMessages(
    RefreshDiscussionMessagesEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (state.activeDiscussionId != event.discussionId) {
      add(
        LoadDiscussionMessagesEvent(
          discussionId: event.discussionId,
          page: 1,
          limit: event.limit,
          type: event.type,
        ),
      );
      return;
    }

    if (state.isRefreshing || state.status == DiscussionMessageStatus.loading) {
      return;
    }

    emit(state.copyWith(isRefreshing: true));

    final read = _startRead(event.discussionId);
    final result = await _fetchPage(
      read,
      page: 1,
      limit: event.limit,
      type: event.type,
    );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      final page = read.applyConfirmedChanges(result.data);

      emit(
        state.copyWith(
          status: DiscussionMessageStatus.success,
          page: page.copyWith(data: _sortByBackendChronology(page.data)),
          errorMessage: '',
          isRefreshing: false,
        ),
      );
      return;
    }

    // El refresh es silencioso: si falla se conserva lo que ya se mostraba.
    emit(state.copyWith(isRefreshing: false));
  }

  Future<void> _onLoadMoreDiscussionMessages(
    LoadMoreDiscussionMessagesEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (state.activeDiscussionId != event.discussionId ||
        state.status == DiscussionMessageStatus.loading ||
        state.isLoadingMore ||
        !state.page.hasNext) {
      return;
    }

    final nextPage = state.page.page + 1;

    emit(state.copyWith(isLoadingMore: true));

    final read = _startRead(event.discussionId);
    final result = await _fetchPage(
      read,
      page: nextPage,
      limit: event.limit,
      type: event.type,
    );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      final page = read.applyConfirmedChanges(result.data);

      emit(
        state.copyWith(
          page: page.copyWith(
            data: _mergeByIdAndSort(state.page.data, page.data),
          ),
          isLoadingMore: false,
        ),
      );
      return;
    }

    if (result is FailureResult<DiscussionMessagePage>) {
      emit(
        state.copyWith(
          isLoadingMore: false,
          operationResult: DiscussionMessageOperationResult.rejected(
            event,
            result.failure.message,
          ),
        ),
      );
    }
  }

  Future<void> _onCreateDiscussionMessage(
    CreateDiscussionMessageEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    final content = event.content.trim();
    if (content.isEmpty) {
      _emitRejected(emit, event, 'El contenido del mensaje es obligatorio.');
      return;
    }

    final lengthError = DiscussionMessageRules.validateContentLength(content);
    if (lengthError != null) {
      _emitRejected(emit, event, lengthError);
      return;
    }

    await _send(
      event,
      emit,
      () => _createDiscussionMessage(
        create_uc.CreateDiscussionMessageParams(
          discussionId: event.discussionId,
          content: content,
          type: event.type,
        ),
      ),
    );
  }

  Future<void> _onCreateDiscussionAttachmentMessage(
    CreateDiscussionAttachmentMessageEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (!_isAttachmentType(event.type)) {
      _emitRejected(
        emit,
        event,
        'El tipo de adjunto debe ser IMAGE, AUDIO, VIDEO o FILE.',
      );
      return;
    }

    final fileName = event.fileName.trim();
    if (fileName.isEmpty || event.fileBytes.isEmpty) {
      _emitRejected(
        emit,
        event,
        'Debes seleccionar un archivo valido para adjuntar.',
      );
      return;
    }

    final lengthError = DiscussionMessageRules.validateContentLength(
      event.content,
    );
    if (lengthError != null) {
      _emitRejected(emit, event, lengthError);
      return;
    }

    await _send(
      event,
      emit,
      () => _uploadDiscussionMessageAttachment(
        upload_attachment_uc.UploadDiscussionMessageAttachmentParams(
          discussionId: event.discussionId,
          type: event.type,
          fileName: fileName,
          fileBytes: event.fileBytes,
          content: event.content?.trim(),
        ),
      ),
    );
  }

  /// Envia un mensaje (texto o adjunto) y publica su propio resultado, sin
  /// depender del estado de las lecturas que esten en curso.
  Future<void> _send(
    DiscussionMessageEvent event,
    Emitter<DiscussionMessageState> emit,
    Future<Result<DiscussionMessage>> Function() request,
  ) async {
    // Una segunda pulsacion no puede crear otro mensaje.
    if (_activeSend != null) {
      return;
    }

    _activeSend = event;
    emit(
      state.copyWith(
        // El editor sube adjuntos sin haber cargado antes la conversacion.
        activeDiscussionId: state.activeDiscussionId.isEmpty
            ? event.discussionId
            : null,
        isSending: true,
      ),
    );

    final result = await request();

    final isActiveSend = identical(_activeSend, event);
    if (isActiveSend) {
      _activeSend = null;
    }

    if (result is Success<DiscussionMessage>) {
      final created = result.data;
      _recordConfirmedChange(
        event.discussionId,
        (read) => read.recordCreated(created),
      );

      if (state.activeDiscussionId != event.discussionId) {
        return;
      }

      emit(
        state.copyWith(
          // Con la carga inicial pendiente el mensaje se suma al responder.
          page: state.status == DiscussionMessageStatus.loading
              ? null
              : _pageWithCreated(created),
          isSending: isActiveSend ? false : null,
          operationResult: isActiveSend
              ? DiscussionMessageOperationResult.confirmed(event)
              : null,
        ),
      );
      return;
    }

    if (result is FailureResult<DiscussionMessage> && isActiveSend) {
      emit(
        state.copyWith(
          isSending: false,
          operationResult: DiscussionMessageOperationResult.sendFailure(
            event,
            result.failure,
          ),
        ),
      );
    }
  }

  DiscussionMessagePage _pageWithCreated(DiscussionMessage created) {
    final current = state.page;
    final alreadyExists = current.data.any((item) => item.id == created.id);
    final data = _mergeByIdAndSort(current.data, [created]);

    var total = alreadyExists ? current.total : current.total + 1;
    if (total < data.length) {
      total = data.length;
    }

    return DiscussionMessagePage(
      data: data,
      page: 1,
      limit: current.limit,
      total: total,
      totalPages: (total / current.limit).ceil(),
    );
  }

  Future<void> _onUpdateDiscussionMessage(
    UpdateDiscussionMessageEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    final content = event.content.trim();
    if (content.isEmpty) {
      _emitRejected(emit, event, 'El contenido del mensaje es obligatorio.');
      return;
    }

    final lengthError = DiscussionMessageRules.validateContentLength(content);
    if (lengthError != null) {
      _emitRejected(emit, event, lengthError);
      return;
    }

    _activeUpdate = event;
    emit(state.copyWith(isUpdating: true, updatingMessageId: event.messageId));

    final result = await _updateDiscussionMessage(
      update_uc.UpdateDiscussionMessageParams(
        discussionId: event.discussionId,
        messageId: event.messageId,
        content: content,
      ),
    );

    final isActiveUpdate = identical(_activeUpdate, event);
    if (isActiveUpdate) {
      _activeUpdate = null;
    }

    if (result is Success<DiscussionMessage>) {
      final updated = result.data;
      _recordConfirmedChange(
        event.discussionId,
        (read) => read.recordUpdated(updated),
      );

      if (state.activeDiscussionId != event.discussionId) {
        return;
      }

      final isListed = state.page.data.any((item) => item.id == updated.id);
      emit(
        state.copyWith(
          page: isListed
              ? state.page.copyWith(
                  data: _mergeByIdAndSort(state.page.data, [updated]),
                )
              : null,
          isUpdating: isActiveUpdate ? false : null,
          clearUpdatingMessageId: isActiveUpdate,
          operationResult: isActiveUpdate
              ? DiscussionMessageOperationResult.confirmed(event)
              : null,
        ),
      );
      return;
    }

    if (result is FailureResult<DiscussionMessage> && isActiveUpdate) {
      emit(
        state.copyWith(
          isUpdating: false,
          clearUpdatingMessageId: true,
          operationResult: DiscussionMessageOperationResult.rejected(
            event,
            result.failure.message,
          ),
        ),
      );
    }
  }

  Future<void> _onDeleteDiscussionMessage(
    DeleteDiscussionMessageEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (state.deletingMessageId != null) {
      return;
    }

    emit(state.copyWith(deletingMessageId: event.messageId));

    final result = await _deleteDiscussionMessage(
      delete_uc.DeleteDiscussionMessageParams(
        discussionId: event.discussionId,
        messageId: event.messageId,
      ),
    );

    if (result is Success<void>) {
      _recordConfirmedChange(
        event.discussionId,
        (read) => read.recordDeleted(event.messageId),
      );
    }

    if (state.activeDiscussionId != event.discussionId) {
      return;
    }

    final isActiveDelete = state.deletingMessageId == event.messageId;

    if (result is Success<void>) {
      final remaining = state.page.data
          .where((message) => message.id != event.messageId)
          .toList(growable: false);
      final wasListed = remaining.length < state.page.data.length;

      emit(
        state.copyWith(
          page: wasListed
              ? state.page.copyWith(
                  data: remaining,
                  total: state.page.total > 0 ? state.page.total - 1 : 0,
                )
              : null,
          clearDeletingMessageId: isActiveDelete,
          operationResult: DiscussionMessageOperationResult.confirmed(event),
        ),
      );
      return;
    }

    if (result is FailureResult<void>) {
      emit(
        state.copyWith(
          clearDeletingMessageId: isActiveDelete,
          operationResult: DiscussionMessageOperationResult.rejected(
            event,
            result.failure.message,
          ),
        ),
      );
    }
  }

  DiscussionMessageListRequest _startRead(String discussionId) {
    final read = DiscussionMessageListRequest(
      discussionId: discussionId,
      generation: _loadGeneration,
    );
    _pendingReads.add(read);
    return read;
  }

  Future<Result<DiscussionMessagePage>> _fetchPage(
    DiscussionMessageListRequest read, {
    required int page,
    required int limit,
    required DiscussionMessageType? type,
  }) {
    return _getDiscussionMessages(
      get_uc.GetDiscussionMessagesParams(
        discussionId: read.discussionId,
        page: page,
        limit: limit,
        type: type,
      ),
    );
  }

  /// Da por terminada la lectura e indica si su respuesta se puede aplicar.
  ///
  /// Solo se aplica si no hubo otra carga despues y su discussion
  /// sigue siendo la activa. Al cambiar de organizacion o de cuenta, o cerrar
  /// sesion, el bloc se cierra con su ruta y `emit` deja de tener efecto.
  bool _completeRead(DiscussionMessageListRequest read) {
    _pendingReads.remove(read);
    return read.generation == _loadGeneration &&
        read.discussionId == state.activeDiscussionId;
  }

  void _recordConfirmedChange(
    String discussionId,
    void Function(DiscussionMessageListRequest read) record,
  ) {
    for (final read in _pendingReads) {
      if (read.discussionId == discussionId) {
        record(read);
      }
    }
  }

  void _emitRejected(
    Emitter<DiscussionMessageState> emit,
    DiscussionMessageEvent event,
    String message,
  ) {
    emit(
      state.copyWith(
        operationResult: DiscussionMessageOperationResult.rejected(
          event,
          message,
        ),
      ),
    );
  }

  bool _isAttachmentType(DiscussionMessageType type) {
    switch (type) {
      case DiscussionMessageType.image:
      case DiscussionMessageType.audio:
      case DiscussionMessageType.video:
      case DiscussionMessageType.file:
        return true;
      case DiscussionMessageType.text:
      case DiscussionMessageType.unknown:
        return false;
    }
  }

  List<DiscussionMessage> _mergeByIdAndSort(
    List<DiscussionMessage> current,
    List<DiscussionMessage> incoming,
  ) {
    final mapById = <String, DiscussionMessage>{
      for (final message in current) message.id: message,
    };

    for (final message in incoming) {
      mapById[message.id] = message;
    }

    return _sortByBackendChronology(mapById.values);
  }

  List<DiscussionMessage> _sortByBackendChronology(
    Iterable<DiscussionMessage> source,
  ) {
    final list = List<DiscussionMessage>.from(source);
    list.sort((a, b) {
      final aDate = a.createdAt;
      final bDate = b.createdAt;

      if (aDate != null && bDate != null) {
        final dateComparison = aDate.compareTo(bDate);
        if (dateComparison != 0) {
          return dateComparison;
        }
      } else if (aDate == null && bDate != null) {
        return -1;
      } else if (aDate != null && bDate == null) {
        return 1;
      }

      return a.id.compareTo(b.id);
    });

    return List<DiscussionMessage>.unmodifiable(list);
  }

  String _timestampNow() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    final ms = now.millisecond.toString().padLeft(3, '0');
    return '$hh:$mm:$ss.$ms';
  }
}
