import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/error/result.dart';
import '../../domain/entities/discussion_message.dart';
import '../../domain/entities/discussion_message_page.dart';
import '../../domain/entities/pending_message_send.dart';
import '../../domain/repositories/pending_message_send_store.dart';
import '../../domain/usecases/delete_discussion_message.dart' as delete_uc;
import '../../domain/usecases/get_discussion_messages.dart' as get_uc;
import '../../domain/usecases/send_discussion_message.dart';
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
    required SendDiscussionMessage sendDiscussionMessage,
    required PendingMessageSendStore pendingSends,
    required update_uc.UpdateDiscussionMessage updateDiscussionMessage,
    required delete_uc.DeleteDiscussionMessage deleteDiscussionMessage,
  }) : _getDiscussionMessages = getDiscussionMessages,
       _sendDiscussionMessage = sendDiscussionMessage,
       _pendingSends = pendingSends,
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
    on<RetryPendingMessageSendEvent>(_onRetryPendingMessageSend);
    on<DiscardPendingMessageSendEvent>(_onDiscardPendingMessageSend);
    on<DetachMessageSendEvent>(_onDetachMessageSend);
    on<PendingMessageSendsChangedEvent>(_onPendingMessageSendsChanged);
    on<UpdateDiscussionMessageEvent>(_onUpdateDiscussionMessage);
    on<DeleteDiscussionMessageEvent>(_onDeleteDiscussionMessage);

    _pendingSendsSubscription = _pendingSends.changes.listen((change) {
      add(
        PendingMessageSendsChangedEvent(
          discussionId:
              change.confirmedMessage?.discussionId ?? state.activeDiscussionId,
          confirmedMessage: _submittedKeys.contains(change.confirmedKey)
              ? null
              : change.confirmedMessage,
        ),
      );
    });
  }

  final get_uc.GetDiscussionMessages _getDiscussionMessages;
  final SendDiscussionMessage _sendDiscussionMessage;

  /// Envios sin resolver de la sesion, compartidos con los demas blocs.
  final PendingMessageSendStore _pendingSends;
  late final StreamSubscription<PendingMessageSendsChange>
  _pendingSendsSubscription;
  final update_uc.UpdateDiscussionMessage _updateDiscussionMessage;
  final delete_uc.DeleteDiscussionMessage _deleteDiscussionMessage;

  /// Carga vigente. Cambia con cada carga inicial: las lecturas iniciadas
  /// antes (de otra discussion o de la misma) se descartan al responder.
  int _loadGeneration = 0;

  /// Lecturas pendientes de respuesta.
  final Set<DiscussionMessageListRequest> _pendingReads = {};

  /// Se pidio otro refresh mientras habia uno en curso, que pudo haber leido
  /// antes del cambio que lo motivo.
  bool _refreshAgain = false;

  /// Se elimino un mensaje cargado y todavia no se releyeron las paginas: los
  /// siguientes se corrieron un lugar y la proxima pagina se saltearia uno.
  bool _loadedPagesShifted = false;

  /// Envio en curso de la discussion activa. Un envio que quedo atras al
  /// cambiar de discussion no puede liberar ni bloquear el composer actual.
  DiscussionMessageEvent? _activeSend;

  /// Clave de [_activeSend]. Mientras lo tenga el composer no se muestra entre
  /// los pendientes.
  String? _activeSendKey;

  /// Claves con algun intento hecho por este bloc, que ya aplica su resultado.
  final Set<String> _submittedKeys = {};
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
    _refreshAgain = false;
    _loadedPagesShifted = false;
    if (changesDiscussion) {
      _activeSend = null;
      _activeSendKey = null;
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
        pendingSends: _visiblePendingSends(event.discussionId),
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

    if (state.isRefreshing) {
      _refreshAgain = true;
      return;
    }

    if (state.status == DiscussionMessageStatus.loading) {
      return;
    }

    // El backend pagina desde el mensaje mas antiguo: se releen todas las
    // paginas cargadas, y si ya se veia la conversacion completa tambien las
    // que hayan agregado los mensajes nuevos.
    final loadedPages = state.page.page;
    final showsEverything =
        state.status == DiscussionMessageStatus.success &&
        state.page.data.length >= state.page.total;

    emit(state.copyWith(isRefreshing: true));

    final wasShifted = _loadedPagesShifted;
    _loadedPagesShifted = false;
    final read = _startRead(event.discussionId);
    final (result, removedWhileReading) = await _fetchLoadedPages(
      read,
      lastPage: loadedPages,
      untilEnd: showsEverything,
      limit: state.page.limit,
      type: event.type,
    );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      final page = _reconcileLoadedPages(
        read,
        result.data,
        removedWhileReading: removedWhileReading,
      );

      emit(
        state.copyWith(
          status: DiscussionMessageStatus.success,
          // `Cargar más` pudo avanzar mientras se releian las anteriores.
          page: state.page.page > loadedPages
              ? page.copyWith(page: state.page.page)
              : page,
          errorMessage: '',
          isRefreshing: false,
        ),
      );
    } else {
      // El refresh es silencioso: si falla se conserva lo que ya se mostraba.
      _loadedPagesShifted = _loadedPagesShifted || wasShifted;
      emit(state.copyWith(isRefreshing: false));
    }

    if (_refreshAgain && !isClosed) {
      _refreshAgain = false;
      add(event);
    }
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

    final wasShifted = _loadedPagesShifted;
    _loadedPagesShifted = false;
    final read = _startRead(event.discussionId);
    final (result, removedWhileReading) = wasShifted
        ? await _fetchLoadedPages(
            read,
            lastPage: nextPage,
            untilEnd: false,
            limit: event.limit,
            type: event.type,
          )
        : (
            await _fetchPage(
              read,
              page: nextPage,
              limit: event.limit,
              type: event.type,
            ),
            false,
          );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      final DiscussionMessagePage page;
      if (wasShifted) {
        page = _reconcileLoadedPages(
          read,
          result.data,
          removedWhileReading: removedWhileReading,
        );
      } else {
        final next = read.applyConfirmedChanges(result.data);
        page = next.copyWith(
          data: _mergeByIdAndSort(state.page.data, next.data),
        );
      }

      emit(state.copyWith(page: page, isLoadingMore: false));
      return;
    }

    if (result is FailureResult<DiscussionMessagePage>) {
      _loadedPagesShifted = _loadedPagesShifted || wasShifted;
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
      () => _sendDiscussionMessage.prepareText(
        discussionId: event.discussionId,
        content: content,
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
        'El adjunto debe ser una imagen, un audio, un video o un archivo.',
      );
      return;
    }

    final fileName = event.fileName.trim();
    if (fileName.isEmpty || event.fileBytes.isEmpty) {
      _emitRejected(
        emit,
        event,
        'Debes seleccionar un archivo válido para adjuntar.',
      );
      return;
    }

    final sizeError = DiscussionMessageRules.validateAttachmentSize(
      event.fileBytes.length,
    );
    if (sizeError != null) {
      _emitRejected(emit, event, sizeError);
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
      () => _sendDiscussionMessage.prepareAttachment(
        discussionId: event.discussionId,
        type: event.type,
        fileName: fileName,
        fileBytes: event.fileBytes,
        content: event.content,
      ),
    );
  }

  /// Crea la operacion de envio (texto o adjunto), hace su primer intento y
  /// publica su propio resultado, sin depender del estado de las lecturas que
  /// esten en curso.
  Future<void> _send(
    DiscussionMessageEvent event,
    Emitter<DiscussionMessageState> emit,
    Result<PendingMessageSend> Function() prepare,
  ) async {
    // Una segunda pulsacion no puede crear otro mensaje.
    if (_activeSend != null) {
      return;
    }

    final prepared = prepare();
    if (prepared is FailureResult<PendingMessageSend>) {
      _emitRejected(emit, event, prepared.failure.message);
      return;
    }

    final key = (prepared as Success<PendingMessageSend>).data.idempotencyKey;
    _activeSend = event;
    _activeSendKey = key;
    _submittedKeys.add(key);
    emit(
      state.copyWith(
        // El editor sube adjuntos sin haber cargado antes la conversacion.
        activeDiscussionId: state.activeDiscussionId.isEmpty
            ? event.discussionId
            : null,
        isSending: true,
      ),
    );

    final outcome = await _sendDiscussionMessage(key);

    final isActiveSend = identical(_activeSend, event);
    if (isActiveSend) {
      _activeSend = null;
      _activeSendKey = null;
    }

    if (outcome is MessageSendConfirmed) {
      _applyConfirmedMessage(
        emit,
        discussionId: event.discussionId,
        message: outcome.message,
        isSending: isActiveSend ? false : null,
        operationResult: isActiveSend
            ? DiscussionMessageOperationResult.confirmed(event)
            : null,
      );
      return;
    }

    // Sin composer que la reciba (se cambio de discussion o se cerro), la
    // operacion fallida queda entre los pendientes, tambien si fue rechazada.
    if (!isActiveSend || isClosed) {
      return;
    }

    if (outcome is MessageSendFailed) {
      // Rechazo definitivo: el contenido sigue en el composer, que al volver a
      // enviarlo crea otra operacion.
      if (outcome.send.status == PendingMessageSendStatus.rejected) {
        _pendingSends.remove(key);
      }

      emit(
        state.copyWith(
          isSending: false,
          operationResult: DiscussionMessageOperationResult.sendFailure(
            event,
            outcome,
          ),
          pendingSends: _visiblePendingSends(state.activeDiscussionId),
        ),
      );
      return;
    }

    emit(state.copyWith(isSending: false));
    _emitRejected(emit, event, _pendingSendUnavailableMessage);
  }

  /// Reintenta una operacion pendiente. No usa ni bloquea el composer: su
  /// contenido puede ser ya el de otro mensaje.
  Future<void> _onRetryPendingMessageSend(
    RetryPendingMessageSendEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    _submittedKeys.add(event.idempotencyKey);
    final outcome = await _sendDiscussionMessage(event.idempotencyKey);

    switch (outcome) {
      case MessageSendAlreadyInProgress():
        return;
      case MessageSendConfirmed(:final message):
        _applyConfirmedMessage(
          emit,
          discussionId: event.discussionId,
          message: message,
          operationResult: DiscussionMessageOperationResult.confirmed(event),
        );
      case MessageSendFailed():
        if (state.activeDiscussionId != event.discussionId) {
          return;
        }
        emit(
          state.copyWith(
            operationResult: DiscussionMessageOperationResult.sendFailure(
              event,
              outcome,
            ),
            pendingSends: _visiblePendingSends(event.discussionId),
          ),
        );
      case MessageSendUnavailable():
        _emitRejected(emit, event, _pendingSendUnavailableMessage);
    }
  }

  void _onDiscardPendingMessageSend(
    DiscardPendingMessageSendEvent event,
    Emitter<DiscussionMessageState> emit,
  ) {
    // Con un intento en curso todavia no se sabe que se estaria descartando.
    final send = _pendingSends.find(event.idempotencyKey);
    if (send != null && !send.isSending) {
      _pendingSends.remove(event.idempotencyKey);
    }
  }

  void _onDetachMessageSend(
    DetachMessageSendEvent event,
    Emitter<DiscussionMessageState> emit,
  ) {
    if (!identical(_activeSend, event.request)) {
      return;
    }

    _activeSend = null;
    _activeSendKey = null;
    emit(
      state.copyWith(
        isSending: false,
        pendingSends: _visiblePendingSends(state.activeDiscussionId),
      ),
    );
  }

  void _onPendingMessageSendsChanged(
    PendingMessageSendsChangedEvent event,
    Emitter<DiscussionMessageState> emit,
  ) {
    final confirmed = event.confirmedMessage;
    if (confirmed != null) {
      _applyConfirmedMessage(
        emit,
        discussionId: event.discussionId,
        message: confirmed,
      );
    }

    emit(
      state.copyWith(
        pendingSends: _visiblePendingSends(state.activeDiscussionId),
      ),
    );
  }

  static const String _pendingSendUnavailableMessage =
      'El envío pendiente ya no está disponible.';

  List<PendingMessageSend> _visiblePendingSends(String discussionId) {
    return _pendingSends
        .forDiscussion(discussionId)
        .where((send) => send.idempotencyKey != _activeSendKey)
        .toList(growable: false);
  }

  /// Suma a la conversacion un mensaje que confirmo el backend. Si ya estaba
  /// (un reintento devuelve el mensaje original) no lo duplica.
  void _applyConfirmedMessage(
    Emitter<DiscussionMessageState> emit, {
    required String discussionId,
    required DiscussionMessage message,
    bool? isSending,
    DiscussionMessageOperationResult? operationResult,
  }) {
    _recordConfirmedChange(discussionId, (read) => read.recordCreated(message));

    if (state.activeDiscussionId != discussionId) {
      return;
    }

    emit(
      state.copyWith(
        // Con la carga inicial pendiente el mensaje se suma al responder.
        page: state.status == DiscussionMessageStatus.loading
            ? null
            : _pageWithCreated(message),
        isSending: isSending,
        operationResult: operationResult,
        pendingSends: _visiblePendingSends(discussionId),
      ),
    );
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
      page: current.page,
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
      _loadedPagesShifted = _loadedPagesShifted || wasListed;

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

  /// Lee en orden las paginas 1 a [lastPage] (o hasta la ultima, con
  /// [untilEnd]) y las devuelve como una sola. Si una falla, falla todo.
  ///
  /// El segundo valor indica si se eliminaron mensajes entre una pagina y otra:
  /// los siguientes se corrieron de lugar y alguno pudo quedar sin leer.
  Future<(Result<DiscussionMessagePage>, bool)> _fetchLoadedPages(
    DiscussionMessageListRequest read, {
    required int lastPage,
    required bool untilEnd,
    required int limit,
    required DiscussionMessageType? type,
  }) async {
    final byId = <String, DiscussionMessage>{};
    var removedWhileReading = false;
    int? previousTotal;

    for (var number = 1; ; number++) {
      final result = await _fetchPage(
        read,
        page: number,
        limit: limit,
        type: type,
      );
      if (result is! Success<DiscussionMessagePage>) {
        return (result, removedWhileReading);
      }

      final page = result.data;
      for (final message in page.data) {
        byId[message.id] = message;
      }
      if (previousTotal != null && page.total < previousTotal) {
        removedWhileReading = true;
      }
      previousTotal = page.total;

      final isLast = !page.hasNext || (number >= lastPage && !untilEnd);
      // Si la lectura ya no es vigente su respuesta se descarta.
      if (isLast || !_isCurrentRead(read)) {
        return (
          Success<DiscussionMessagePage>(
            page.copyWith(data: byId.values.toList(growable: false)),
          ),
          removedWhileReading,
        );
      }
    }
  }

  /// Reemplaza las paginas cargadas por su relectura [fresh].
  ///
  /// Un mensaje que se mostraba y no vino se elimino, salvo que sea posterior
  /// a lo releido (por ejemplo uno recien enviado, con paginas intermedias sin
  /// cargar): de ese la relectura no dice nada y se conserva.
  DiscussionMessagePage _reconcileLoadedPages(
    DiscussionMessageListRequest read,
    DiscussionMessagePage fresh, {
    required bool removedWhileReading,
  }) {
    final freshIds = {for (final message in fresh.data) message.id};
    final sorted = _sortByBackendChronology(fresh.data);
    final kept = state.page.data.where((message) {
      if (freshIds.contains(message.id)) {
        return false;
      }
      return removedWhileReading ||
          (fresh.hasNext &&
              sorted.isNotEmpty &&
              _compareByBackendChronology(message, sorted.last) > 0);
    }).toList(growable: false);

    final page = read.applyConfirmedChanges(fresh);
    return page.copyWith(data: _mergeByIdAndSort(kept, page.data));
  }

  bool _isCurrentRead(DiscussionMessageListRequest read) {
    return read.generation == _loadGeneration &&
        read.discussionId == state.activeDiscussionId;
  }

  /// Da por terminada la lectura e indica si su respuesta se puede aplicar.
  ///
  /// Solo se aplica si no hubo otra carga despues y su discussion
  /// sigue siendo la activa. Al cambiar de organizacion o de cuenta, o cerrar
  /// sesion, el bloc se cierra con su ruta y `emit` deja de tener efecto.
  bool _completeRead(DiscussionMessageListRequest read) {
    _pendingReads.remove(read);
    return _isCurrentRead(read);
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
    list.sort(_compareByBackendChronology);

    return List<DiscussionMessage>.unmodifiable(list);
  }

  int _compareByBackendChronology(DiscussionMessage a, DiscussionMessage b) {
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
  }

  @override
  Future<void> close() async {
    await _pendingSendsSubscription.cancel();
    return super.close();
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
