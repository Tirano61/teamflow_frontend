import 'dart:async';
import 'dart:math';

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
    on<LoadPreviousDiscussionMessagesEvent>(_onLoadPreviousDiscussionMessages);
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
    if (state.status == DiscussionMessageStatus.loading &&
        state.activeDiscussionId == event.discussionId) {
      return;
    }

    final changesDiscussion = state.activeDiscussionId != event.discussionId;

    _loadGeneration += 1;
    _refreshAgain = false;
    if (changesDiscussion) {
      _activeSend = null;
      _activeSendKey = null;
      _activeUpdate = null;
    }

    emit(
      state.copyWith(
        status: DiscussionMessageStatus.loading,
        activeDiscussionId: event.discussionId,
        page: DiscussionMessagePage.empty.copyWith(limit: event.limit),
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
    final (result, _) = await _fetchLatest(
      read,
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

    final shown = state.page;
    final wasLoaded = state.status == DiscussionMessageStatus.success;

    emit(state.copyWith(isRefreshing: true));

    final read = _startRead(event.discussionId);
    // Se relee todo lo que se muestra, hasta el mensaje mas reciente. Si la
    // carga inicial habia fallado, no hay paginas que releer.
    final (result, removedWhileReading) = wasLoaded
        ? await _fetchFromPage(
            read,
            firstPage: shown.page,
            shown: shown.data,
            limit: shown.limit,
            type: event.type,
          )
        : await _fetchLatest(read, limit: shown.limit, type: event.type);
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      emit(
        state.copyWith(
          status: DiscussionMessageStatus.success,
          page: _reconcileShownMessages(
            read,
            result.data,
            shownBefore: shown.data,
            removedWhileReading: removedWhileReading,
          ),
          errorMessage: '',
          isRefreshing: false,
        ),
      );
    } else {
      // El refresh es silencioso: si falla se conserva lo que ya se mostraba.
      emit(state.copyWith(isRefreshing: false));
    }

    if (_refreshAgain && !isClosed) {
      _refreshAgain = false;
      add(event);
    }
  }

  Future<void> _onLoadPreviousDiscussionMessages(
    LoadPreviousDiscussionMessagesEvent event,
    Emitter<DiscussionMessageState> emit,
  ) async {
    if (state.activeDiscussionId != event.discussionId ||
        state.status == DiscussionMessageStatus.loading ||
        state.isLoadingMore ||
        !state.page.hasPrevious) {
      return;
    }

    final previousPage = state.page.page - 1;

    emit(state.copyWith(isLoadingMore: true));

    final read = _startRead(event.discussionId);
    final result = await _fetchPage(
      read,
      page: previousPage,
      limit: state.page.limit,
      type: event.type,
    );
    if (!_completeRead(read)) {
      return;
    }

    if (result is Success<DiscussionMessagePage>) {
      // Si se eliminaron mensajes, los siguientes se corrieron hacia las
      // paginas anteriores: esta puede repetir alguno, pero no saltearlo.
      final previous = read.applyConfirmedChanges(result.data);
      final reachedPage = min(previousPage, result.data.totalPages + 1);

      emit(
        state.copyWith(
          page: state.page.copyWith(
            data: _mergeByIdAndSort(state.page.data, previous.data),
            // Un refresh simultaneo pudo llegar mas atras.
            page: min(reachedPage, state.page.page),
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

  /// Lee los mensajes mas recientes: la ultima pagina y, si no esta completa,
  /// tambien la anterior.
  ///
  /// El backend numera las paginas desde la mas antigua, asi que primero hay
  /// que pedir la 1 para saber cuantas son. Si es la unica, alcanza con ella.
  Future<(Result<DiscussionMessagePage>, bool)> _fetchLatest(
    DiscussionMessageListRequest read, {
    required int limit,
    required DiscussionMessageType? type,
  }) async {
    final result = await _fetchPage(read, page: 1, limit: limit, type: type);
    if (result is! Success<DiscussionMessagePage> ||
        !result.data.hasNext ||
        !_isCurrentRead(read)) {
      return (result, false);
    }

    final oldest = result.data;
    final lastPage = oldest.totalPages;
    final isLastFull = oldest.total >= lastPage * oldest.limit;
    final firstPage = isLastFull ? lastPage : lastPage - 1;

    // Juntas, para no sumar otra espera al abrir la conversacion.
    final numbers = [
      for (var number = max(firstPage, 2); number <= lastPage; number++) number,
    ];
    final pages = await Future.wait([
      for (final number in numbers)
        _fetchPage(read, page: number, limit: oldest.limit, type: type),
    ]);

    return _fetchFromPage(
      read,
      firstPage: firstPage,
      alreadyRead: {1: result, ...Map.fromIterables(numbers, pages)},
      limit: oldest.limit,
      type: type,
    );
  }

  /// Lee desde [firstPage] hasta el mensaje mas reciente y lo devuelve como una
  /// sola pagina, numerada como la mas antigua que se leyo. Si una falla, falla
  /// todo. [alreadyRead] son las que se acaban de leer, por numero.
  ///
  /// Si se eliminaron mensajes mas antiguos, algunos de [shown] pueden haber
  /// pasado a paginas anteriores a [firstPage]: se sigue hacia atras hasta
  /// saber si cada uno todavia existe.
  ///
  /// El segundo valor indica si se eliminaron mensajes entre una pagina y otra:
  /// los siguientes se corrieron de lugar y alguno pudo quedar sin leer.
  Future<(Result<DiscussionMessagePage>, bool)> _fetchFromPage(
    DiscussionMessageListRequest read, {
    required int firstPage,
    required int limit,
    required DiscussionMessageType? type,
    List<DiscussionMessage> shown = const [],
    Map<int, Result<DiscussionMessagePage>> alreadyRead = const {},
  }) async {
    final byId = <String, DiscussionMessage>{};
    var removedWhileReading = false;
    int? previousTotal;
    var first = firstPage;
    var number = firstPage;

    while (true) {
      final result =
          alreadyRead[number] ??
          await _fetchPage(read, page: number, limit: limit, type: type);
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

      // Si la lectura ya no es vigente su respuesta se descarta.
      if (_isCurrentRead(read)) {
        final isReadingForward = number >= firstPage;
        if (isReadingForward && page.hasNext) {
          number += 1;
          continue;
        }
        if (first > 1 && _mayHaveMovedBack(shown, byId)) {
          first = min(first - 1, max(page.totalPages, 1));
          number = first;
          continue;
        }
      }

      return (
        Success<DiscussionMessagePage>(
          page.copyWith(
            data: byId.values.toList(growable: false),
            page: first,
          ),
        ),
        removedWhileReading,
      );
    }
  }

  /// No se leyo nada, o falta alguno de [shown] anterior a todo lo leido.
  bool _mayHaveMovedBack(
    List<DiscussionMessage> shown,
    Map<String, DiscussionMessage> readById,
  ) {
    if (readById.isEmpty) {
      return true;
    }

    final oldestRead = _sortByBackendChronology(readById.values).first;
    return shown.any(
      (message) =>
          !readById.containsKey(message.id) &&
          DiscussionMessagePage.compareByChronology(message, oldestRead) < 0,
    );
  }

  /// Reemplaza lo que se mostraba al empezar la lectura por su relectura
  /// [fresh].
  ///
  /// Un mensaje de [shownBefore] que no vino se elimino. Uno que se sumo
  /// mientras se leia (al cargar los anteriores) se conserva: la relectura no
  /// dice nada de el.
  DiscussionMessagePage _reconcileShownMessages(
    DiscussionMessageListRequest read,
    DiscussionMessagePage fresh, {
    required List<DiscussionMessage> shownBefore,
    required bool removedWhileReading,
  }) {
    final shownIds = {for (final message in shownBefore) message.id};
    final kept = state.page.data
        .where(
          (message) => removedWhileReading || !shownIds.contains(message.id),
        )
        .toList(growable: false);

    final page = read.applyConfirmedChanges(fresh);
    return page.copyWith(
      data: _mergeByIdAndSort(kept, page.data),
      page: min(state.page.page, page.page),
    );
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
    list.sort(DiscussionMessagePage.compareByChronology);

    return List<DiscussionMessage>.unmodifiable(list);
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
