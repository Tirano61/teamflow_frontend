import 'dart:async';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/storage/temporary_copies.dart';
import '../../../discussion_messages/domain/entities/discussion_message.dart';
import '../../../discussion_messages/domain/entities/pending_message_send.dart';
import '../../../discussion_messages/domain/repositories/pending_message_send_store.dart';
import '../../../discussion_messages/domain/usecases/send_discussion_message.dart';
import '../../../discussion_messages/domain/validation/discussion_message_rules.dart';
import '../../../discussions/domain/entities/discussion.dart';
import '../../../discussions/domain/entities/discussion_filters.dart';
import '../../../discussions/domain/entities/discussion_page.dart';
import '../../../discussions/domain/usecases/get_discussion.dart';
import '../../../discussions/domain/usecases/get_discussions.dart';
import '../../data/datasources/share_intent_data_source.dart';
import '../../domain/entities/shared_content.dart';
import 'share_intent_event.dart';
import 'share_intent_state.dart';

class ShareIntentBloc extends Bloc<ShareIntentEvent, ShareIntentState> {
  ShareIntentBloc({
    required ShareIntentDataSource shareIntentDataSource,
    required GetDiscussions getDiscussions,
    required GetDiscussion getDiscussion,
    required SendDiscussionMessage sendDiscussionMessage,
    required PendingMessageSendStore pendingSends,
    required TemporaryCopies temporaryCopies,
  }) : _shareIntentDataSource = shareIntentDataSource,
       _getDiscussions = getDiscussions,
       _getDiscussion = getDiscussion,
       _sendDiscussionMessage = sendDiscussionMessage,
       _pendingSends = pendingSends,
       _temporaryCopies = temporaryCopies,
       super(const ShareIntentState()) {
    on<InitializeShareIntentEvent>(_onInitialize);
    on<ShareIntentAuthStatusChangedEvent>(_onAuthStatusChanged);
    on<ShareIntentMediaReceivedEvent>(_onMediaReceived);
    on<ShareIntentLoadDiscussionsEvent>(_onLoadDiscussions);
    on<ShareIntentLoadMoreDiscussionsEvent>(_onLoadMoreDiscussions);
    on<ShareIntentSearchChangedEvent>(_onSearchChanged);
    on<ShareIntentDiscussionSelectedEvent>(_onDiscussionSelected);
    on<ShareIntentSendRequestedEvent>(_onSendRequested);
    on<ShareIntentCancelEvent>(_onCancel);
    on<ShareIntentMessageConsumedEvent>(_onMessageConsumed);
  }

  final ShareIntentDataSource _shareIntentDataSource;
  final GetDiscussions _getDiscussions;
  final GetDiscussion _getDiscussion;
  final SendDiscussionMessage _sendDiscussionMessage;
  final PendingMessageSendStore _pendingSends;
  final TemporaryCopies _temporaryCopies;

  StreamSubscription<List<SharedMediaFile>>? _mediaStreamSubscription;

  /// Archivo que se esta leyendo para enviarlo: su copia no se borra hasta
  /// terminar, aunque el contenido deje de estar pendiente.
  String? _readingPath;

  /// Tamano de pagina del selector. Mayor que el del tablero (20): el
  /// selector solo muestra titulos y asi llega a discussions antiguas con
  /// menos pedidos. El backend recorta cualquier valor a 100.
  static const int _discussionsPageSize = 50;

  /// Sin filtros: el selector recorre todas las discussions de la
  /// organizacion activa. El cursor solo sirve con estos mismos filtros.
  static const DiscussionFilters _selectorFilters = DiscussionFilters(
    limit: _discussionsPageSize,
  );

  /// Se incrementa con cada cambio de contexto de sesion. Una carga de
  /// discussions (o un envio) que termina despues de un cambio pertenece al
  /// contexto anterior (otra organizacion u otro usuario) y se descarta.
  int _contextGeneration = 0;

  /// Recorrido paginado vigente del selector. Cambia al empezar otro
  /// (apertura del composer, reintento, cursor rechazado, cancelacion o envio
  /// exitoso): una pagina pedida para el anterior se descarta y su cursor no
  /// se vuelve a usar.
  int _traversalId = 0;

  /// Discussions cargadas cuando un cursor rechazado provoco la ultima recarga
  /// automatica; `null` si todavia se puede hacer una. Se libera cuando el
  /// recorrido pasa de esa cantidad (el cursor nuevo sirvio) o cuando empieza
  /// un recorrido por otro motivo.
  int? _cursorRecoveryLoadedCount;

  /// El cursor vigente fue rechazado y ya no quedaba recarga automatica: el
  /// error esta a la vista y `Reintentar` vuelve a empezar desde la primera
  /// pagina, porque repetir el mismo pedido no sirve.
  bool _nextCursorRejected = false;

  /// Cuenta las elecciones del usuario. La preseleccion que se resuelve
  /// despues de una eleccion no la pisa.
  int _selectionSequence = 0;

  Future<void> _onInitialize(
    InitializeShareIntentEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    if (state.initialized) {
      return;
    }

    if (!_shareIntentDataSource.isSupported) {
      emit(state.copyWith(initialized: true));
      return;
    }

    _mediaStreamSubscription = _shareIntentDataSource.getMediaStream().listen(
      (files) {
        add(ShareIntentMediaReceivedEvent(files: files, origin: 'stream'));
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('[SHARE_INTENT] stream error: $error');
      },
    );

    emit(state.copyWith(initialized: true));

    try {
      final initialFiles = await _shareIntentDataSource.getInitialMedia();
      if (initialFiles.isNotEmpty) {
        add(
          ShareIntentMediaReceivedEvent(files: initialFiles, origin: 'initial'),
        );
      }
    } catch (error) {
      debugPrint('[SHARE_INTENT] getInitialMedia error: $error');
    }
  }

  /// Aplica un contexto de sesion nuevo.
  ///
  /// - Las discussions, el cursor, la seleccion y la busqueda pertenecen al
  ///   contexto anterior (organizacion o usuario) y se descartan siempre. Las
  ///   paginas en curso se descartan al llegar (generacion distinta).
  /// - El contenido pendiente se conserva mientras la sesion siga abierta
  ///   (restauracion, seleccion o cambio de organizacion) y se procesa recien
  ///   con el Workspace listo, contra la organizacion activa en ese momento.
  /// - Al cerrarse una sesion abierta se descarta, con aviso: no debe llegar a
  ///   la sesion del siguiente usuario.
  Future<void> _onAuthStatusChanged(
    ShareIntentAuthStatusChangedEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    _contextGeneration++;
    _traversalId++;

    final isWorkspaceReady = event.isAuthenticated && event.isWorkspaceReady;
    final sessionClosed = state.isAuthenticated && !event.isAuthenticated;
    final discardPending = sessionClosed && state.pendingContent != null;

    // Un envio en curso pertenece al contexto anterior: su resultado se
    // resuelve en `_onSendRequested` sin bloquear el composer del nuevo.
    var nextState = state.withoutDiscussionTraversal().copyWith(
      isAuthenticated: event.isAuthenticated,
      isWorkspaceReady: isWorkspaceReady,
      searchQuery: '',
      clearSelectedDiscussion: true,
      sendStatus: ShareIntentSendStatus.idle,
      sendErrorMessage: '',
    );

    if (discardPending) {
      nextState = nextState.copyWith(
        clearPendingContent: true,
        sendStatus: ShareIntentSendStatus.idle,
        sendErrorMessage: '',
        infoMessage: 'Se descartó el contenido compartido al cerrar la sesión.',
        infoMessageVersion: nextState.infoMessageVersion + 1,
      );
    } else if (isWorkspaceReady && nextState.pendingContent != null) {
      nextState = nextState.copyWith(
        composerRequestVersion: nextState.composerRequestVersion + 1,
      );
    }

    emit(nextState);

    if (discardPending) {
      await _shareIntentDataSource.reset();
    }
  }

  Future<void> _onMediaReceived(
    ShareIntentMediaReceivedEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    if (event.files.isEmpty) {
      return;
    }

    final firstFile = event.files.first;
    final signature = _buildSignature(firstFile);
    if (signature == state.lastSignature) {
      _deleteReceivedCopies(event.files);
      return;
    }

    final mapped = await _toSharedContent(firstFile, signature);
    if (mapped == null) {
      emit(
        state.copyWith(
          lastSignature: signature,
          infoMessage:
              'El contenido compartido no es compatible con esta versión.',
          infoMessageVersion: state.infoMessageVersion + 1,
        ),
      );
      _deleteReceivedCopies(event.files);
      await _shareIntentDataSource.reset();
      return;
    }

    final multipleFilesMessage = event.files.length > 1
        ? 'Se recibieron ${event.files.length} archivos. Solo se procesará el primero.'
        : '';

    emit(
      state.copyWith(
        pendingContent: mapped,
        lastSignature: signature,
        sendStatus: ShareIntentSendStatus.idle,
        sendErrorMessage: '',
        clearLastSentDiscussionId: true,
        discussionsErrorMessage: '',
        infoMessage: multipleFilesMessage,
        infoMessageVersion: multipleFilesMessage.isEmpty
            ? state.infoMessageVersion
            : state.infoMessageVersion + 1,
      ),
    );
    _deleteReceivedCopies(event.files.skip(1));

    await _shareIntentDataSource.reset();

    if (state.isWorkspaceReady) {
      emit(
        state.copyWith(
          composerRequestVersion: state.composerRequestVersion + 1,
        ),
      );
    }
  }

  Future<void> _onLoadDiscussions(
    ShareIntentLoadDiscussionsEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    if (!state.isWorkspaceReady) {
      return;
    }

    // Recorrido nuevo: lo cargado antes (y su cursor) deja de valer. La
    // seleccion se conserva: es de esta misma organizacion.
    final generation = _contextGeneration;
    final traversal = ++_traversalId;
    _nextCursorRejected = false;
    if (!event.isCursorRecovery) {
      _cursorRecoveryLoadedCount = null;
    }
    final selectionSequence = _selectionSequence;
    emit(
      state.withoutDiscussionTraversal().copyWith(isLoadingDiscussions: true),
    );

    final result = await _getDiscussions(filters: _selectorFilters);

    if (!_isCurrentTraversal(generation, traversal)) {
      return;
    }

    if (result is FailureResult<DiscussionPage>) {
      emit(
        state.copyWith(
          isLoadingDiscussions: false,
          discussionsErrorMessage: result.failure.message,
        ),
      );
      return;
    }

    final page = (result as Success<DiscussionPage>).data;
    final discussions = _unseenDiscussions(page.items, const <String>{});
    final preferredId = event.preferredDiscussionId?.trim() ?? '';
    final preferred = _findById(discussions, preferredId);

    // La discussion preferida gana (como hasta ahora); si no, la seleccion
    // vigente se actualiza con los datos de esta pagina cuando aparece.
    final current = state.selectedDiscussion;
    final selected =
        preferred ?? _findById(discussions, current?.id ?? '') ?? current;

    emit(
      state.copyWith(
        isLoadingDiscussions: false,
        hasLoadedDiscussions: true,
        discussions: List<Discussion>.unmodifiable(discussions),
        discussionsNextCursor: page.nextCursor,
        clearDiscussionsNextCursor: page.nextCursor == null,
        discussionsHasNextPage: page.hasNextPage,
        discussionsTotal: page.summary?.total,
        clearDiscussionsTotal: page.summary == null,
        selectedDiscussion: selected,
        clearSelectedDiscussion: selected == null,
      ),
    );

    if (preferred == null &&
        preferredId.isNotEmpty &&
        state.selectedDiscussionId != preferredId) {
      await _resolvePreferredDiscussion(
        emit,
        preferredId: preferredId,
        generation: generation,
        traversal: traversal,
        selectionSequence: selectionSequence,
      );
    }
  }

  /// La discussion preferida no esta en la primera pagina: se pide por id
  /// (`GET .../discussions/:id`, contra la organizacion activa) para
  /// preseleccionarla igual. Si ya no es accesible (eliminada, de otra
  /// organizacion, sin Membership) no se preselecciona nada.
  Future<void> _resolvePreferredDiscussion(
    Emitter<ShareIntentState> emit, {
    required String preferredId,
    required int generation,
    required int traversal,
    required int selectionSequence,
  }) async {
    final result = await _getDiscussion(preferredId);

    // Respuesta tardia: otro contexto, otro recorrido (composer cancelado,
    // enviado o reabierto) o el usuario ya eligio un destino.
    if (!_isCurrentTraversal(generation, traversal) ||
        selectionSequence != _selectionSequence ||
        state.sendStatus == ShareIntentSendStatus.sending) {
      return;
    }

    if (result is Success<Discussion> && result.data.id == preferredId) {
      emit(state.copyWith(selectedDiscussion: result.data));
    }
  }

  Future<void> _onLoadMoreDiscussions(
    ShareIntentLoadMoreDiscussionsEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    // Una sola pagina siguiente a la vez, y solo con cursor vigente.
    if (!state.canLoadMoreDiscussions) {
      return;
    }

    if (_nextCursorRejected) {
      _restartAfterRejectedCursor(emit);
      return;
    }

    final generation = _contextGeneration;
    final traversal = _traversalId;
    final cursor = state.discussionsNextCursor!;
    emit(
      state.copyWith(
        isLoadingMoreDiscussions: true,
        moreDiscussionsErrorMessage: '',
      ),
    );

    final result = await _getDiscussions(
      filters: _selectorFilters,
      cursor: cursor,
    );

    if (!_isCurrentTraversal(generation, traversal)) {
      return;
    }

    if (result is FailureResult<DiscussionPage>) {
      final failure = result.failure;
      if (failure is ServerFailure && failure.statusCode == 400) {
        // Los filtros son los de la primera pagina, que respondio 200: un
        // 400 aca es el cursor rechazado (`Invalid cursor` / `Cursor does not
        // match the current filters`). Igual que el tablero: se descarta el
        // recorrido y se vuelve a pedir la primera pagina, una sola vez. Si
        // el cursor nuevo tambien se rechaza, queda el error con `Reintentar`
        // (texto propio: el del backend es tecnico y en ingles).
        if (_cursorRecoveryLoadedCount == null) {
          _cursorRecoveryLoadedCount = state.discussions.length;
          _restartAfterRejectedCursor(emit);
          return;
        }

        _nextCursorRejected = true;
        emit(
          state.copyWith(
            isLoadingMoreDiscussions: false,
            moreDiscussionsErrorMessage:
                'No se pudieron cargar más temas.',
          ),
        );
        return;
      }

      emit(
        state.copyWith(
          isLoadingMoreDiscussions: false,
          moreDiscussionsErrorMessage: failure.message,
        ),
      );
      return;
    }

    final page = (result as Success<DiscussionPage>).data;
    final loadedIds = state.discussions
        .map((discussion) => discussion.id)
        .whereType<String>()
        .toSet();
    final appended = _unseenDiscussions(page.items, loadedIds);

    emit(
      state.copyWith(
        isLoadingMoreDiscussions: false,
        moreDiscussionsErrorMessage: '',
        discussions: List<Discussion>.unmodifiable([
          ...state.discussions,
          ...appended,
        ]),
        discussionsNextCursor: page.nextCursor,
        clearDiscussionsNextCursor: page.nextCursor == null,
        discussionsHasNextPage: page.hasNextPage,
      ),
    );

    final recoveryLoadedCount = _cursorRecoveryLoadedCount;
    if (recoveryLoadedCount != null &&
        state.discussions.length > recoveryLoadedCount) {
      _cursorRecoveryLoadedCount = null;
    }
  }

  /// Descarta el recorrido del cursor rechazado y pide la primera pagina.
  void _restartAfterRejectedCursor(Emitter<ShareIntentState> emit) {
    emit(
      state.copyWith(
        isLoadingMoreDiscussions: false,
        infoMessage: 'La lista de temas se actualizó desde el inicio.',
        infoMessageVersion: state.infoMessageVersion + 1,
      ),
    );
    add(const ShareIntentLoadDiscussionsEvent(isCursorRecovery: true));
  }

  bool _isCurrentTraversal(int generation, int traversal) {
    return !isClosed &&
        generation == _contextGeneration &&
        traversal == _traversalId;
  }

  /// Discussions de [incoming] que se pueden elegir (con id) y que todavia no
  /// estan en [loadedIds], sin repetir y en el orden recibido.
  List<Discussion> _unseenDiscussions(
    List<Discussion> incoming,
    Set<String> loadedIds,
  ) {
    final seen = <String>{...loadedIds};
    final result = <Discussion>[];
    for (final discussion in incoming) {
      final id = discussion.id?.trim() ?? '';
      if (id.isNotEmpty && seen.add(id)) {
        result.add(discussion);
      }
    }
    return result;
  }

  Discussion? _findById(List<Discussion> discussions, String id) {
    if (id.isEmpty) {
      return null;
    }
    for (final discussion in discussions) {
      if (discussion.id == id) {
        return discussion;
      }
    }
    return null;
  }

  void _onSearchChanged(
    ShareIntentSearchChangedEvent event,
    Emitter<ShareIntentState> emit,
  ) {
    emit(state.copyWith(searchQuery: event.query));
  }

  void _onDiscussionSelected(
    ShareIntentDiscussionSelectedEvent event,
    Emitter<ShareIntentState> emit,
  ) {
    // Durante el envio el destino ya esta decidido.
    if (state.sendStatus == ShareIntentSendStatus.sending) {
      return;
    }

    final discussionId = event.discussionId?.trim() ?? '';
    if (discussionId.isEmpty) {
      _selectionSequence++;
      emit(state.copyWith(clearSelectedDiscussion: true));
      return;
    }

    // Solo discussions del recorrido vigente: una eleccion hecha sobre una
    // lista anterior (otra organizacion, o una lista ya reemplazada) no se
    // aplica.
    final discussion = _findById(state.discussions, discussionId);
    if (discussion == null) {
      return;
    }

    _selectionSequence++;
    emit(state.copyWith(selectedDiscussion: discussion));
  }

  Future<void> _onSendRequested(
    ShareIntentSendRequestedEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    // Un envio a la vez: un segundo toque antes de que el boton se deshabilite
    // no vuelve a subir el archivo.
    if (state.sendStatus == ShareIntentSendStatus.sending) {
      return;
    }

    final pending = state.pendingContent;
    if (pending == null) {
      emit(
        state.copyWith(
          sendStatus: ShareIntentSendStatus.error,
          sendErrorMessage: 'No hay contenido compartido para enviar.',
        ),
      );
      return;
    }

    if (!state.isWorkspaceReady) {
      return;
    }

    // La pantalla ya muestra el motivo: no se lee el archivo ni se envia.
    if (state.pendingContentError != null) {
      return;
    }

    final discussionId = state.selectedDiscussionId?.trim();
    if (discussionId == null || discussionId.isEmpty) {
      emit(
        state.copyWith(
          sendStatus: ShareIntentSendStatus.error,
          sendErrorMessage: 'Debes seleccionar un tema.',
        ),
      );
      return;
    }

    if (!_isSupportedType(pending.type)) {
      emit(
        state.copyWith(
          sendStatus: ShareIntentSendStatus.error,
          sendErrorMessage:
              'Solo se permiten imágenes, audios, videos y archivos.',
        ),
      );
      return;
    }

    final generation = _contextGeneration;
    emit(
      state.copyWith(
        sendStatus: ShareIntentSendStatus.sending,
        sendErrorMessage: '',
      ),
    );

    try {
      final bytes = await _readContent(pending);
      // El contexto cambio mientras se leia el archivo: el destino era de la
      // organizacion (o la sesion) anterior y no se sube.
      if (generation != _contextGeneration) {
        return;
      }

      if (bytes.isEmpty) {
        emit(
          state.copyWith(
            sendStatus: ShareIntentSendStatus.error,
            sendErrorMessage: 'No se pudo leer el archivo compartido.',
          ),
        );
        return;
      }

      // El tamano pudo no conocerse al recibirlo.
      final sizeError = DiscussionMessageRules.validateAttachmentSize(
        bytes.length,
      );
      if (sizeError != null) {
        emit(
          state.copyWith(
            sendStatus: ShareIntentSendStatus.error,
            sendErrorMessage: sizeError,
          ),
        );
        return;
      }

      if (pending.type == DiscussionMessageType.audio) {
        debugPrint(
          '[SHARE_INTENT] whatsapp-audio-check mime=${pending.mimeType ?? '-'} '
          'ext=${pending.extension ?? '-'} name=${pending.displayName}',
        );
      }

      final prepared = _sendDiscussionMessage.prepareAttachment(
        discussionId: discussionId,
        type: pending.type,
        fileName: pending.uploadFileName,
        fileBytes: bytes,
      );
      if (prepared is FailureResult<PendingMessageSend>) {
        emit(
          state.copyWith(
            sendStatus: ShareIntentSendStatus.error,
            sendErrorMessage: prepared.failure.message,
          ),
        );
        return;
      }

      final key = (prepared as Success<PendingMessageSend>).data.idempotencyKey;
      final outcome = await _sendDiscussionMessage(key);

      // Rechazo definitivo: el contenido sigue en este composer y volver a
      // enviarlo, quiza a otra discussion, es otra operacion.
      final wasRejected =
          outcome is MessageSendFailed &&
          outcome.send.status == PendingMessageSendStatus.rejected;
      if (wasRejected) {
        _pendingSends.remove(key);
      }

      // Sin confirmar: el archivo ya quedo entre los envios pendientes de la
      // discussion de destino, donde se reintenta con su misma clave.
      final isHeld = outcome is MessageSendFailed && !wasRejected;

      if (generation != _contextGeneration) {
        await _applyStaleSendResult(
          emit,
          isConfirmed: outcome is MessageSendConfirmed,
          isHeld: isHeld,
          sent: pending,
        );
        return;
      }

      if (outcome is MessageSendConfirmed || isHeld) {
        _traversalId++;
        emit(
          state.withoutDiscussionTraversal().copyWith(
            sendStatus: ShareIntentSendStatus.success,
            clearPendingContent: true,
            clearSelectedDiscussion: true,
            sendErrorMessage: '',
            lastSentDiscussionId: discussionId,
            sendSuccessVersion: state.sendSuccessVersion + 1,
            searchQuery: '',
            infoMessage: isHeld ? _heldSendMessage : null,
            infoMessageVersion: isHeld ? state.infoMessageVersion + 1 : null,
          ),
        );
        await _shareIntentDataSource.reset();
        return;
      }

      emit(
        state.copyWith(
          sendStatus: ShareIntentSendStatus.error,
          sendErrorMessage: outcome is MessageSendFailed
              ? outcome.failure.message
              : 'No se pudo enviar el archivo compartido.',
        ),
      );
    } catch (_) {
      if (generation != _contextGeneration) {
        return;
      }
      emit(
        state.copyWith(
          sendStatus: ShareIntentSendStatus.error,
          sendErrorMessage: 'No se pudo leer el archivo compartido.',
        ),
      );
    }
  }

  Future<Uint8List> _readContent(SharedContent content) async {
    _readingPath = content.path;
    try {
      return await XFile(content.path).readAsBytes();
    } finally {
      _readingPath = null;
      // Si mientras tanto dejo de estar pendiente, su copia quedo sin borrar.
      if (!identical(state.pendingContent, content)) {
        _deleteCopies([content.path], inUse: state.pendingContent);
      }
    }
  }

  /// El contenido pendiente se lee del disco en cada envio, asi que su copia
  /// dura hasta que deja de estar pendiente por cualquier motivo: enviado,
  /// en los envios pendientes (que guardan los bytes), cancelado, reemplazado
  /// o descartado al cerrar la sesion.
  @override
  void onChange(Change<ShareIntentState> change) {
    super.onChange(change);
    final previous = change.currentState.pendingContent;
    final next = change.nextState.pendingContent;
    if (previous != null && !identical(previous, next)) {
      _deleteCopies([previous.path, previous.thumbnailPath], inUse: next);
    }
  }

  void _deleteReceivedCopies(Iterable<SharedMediaFile> files) {
    _deleteCopies([
      for (final file in files) ...[file.path.trim(), file.thumbnail?.trim()],
    ], inUse: state.pendingContent);
  }

  /// Dos archivos con el mismo nombre comparten la ruta de la copia: no se
  /// borra la que usa [inUse] ni la que se esta leyendo.
  void _deleteCopies(Iterable<String?> paths, {SharedContent? inUse}) {
    unawaited(
      _temporaryCopies.delete(
        paths
            .where(
              (path) =>
                  path != _readingPath &&
                  path != inUse?.path &&
                  path != inUse?.thumbnailPath,
            )
            .toList(),
      ),
    );
  }

  /// Resultado de un envio que empezo en otro contexto de sesion (otra
  /// organizacion u otro usuario). No abre la discussion ni marca un envio
  /// exitoso en el contexto nuevo. Si el mismo contenido sigue pendiente y ya
  /// se habia subido, o pudo haberse subido, se quita con aviso para no
  /// compartirlo dos veces.
  Future<void> _applyStaleSendResult(
    Emitter<ShareIntentState> emit, {
    required bool isConfirmed,
    required bool isHeld,
    required SharedContent sent,
  }) async {
    if (!(isConfirmed || isHeld) ||
        state.sendStatus == ShareIntentSendStatus.sending ||
        state.pendingContent?.signature != sent.signature) {
      return;
    }

    emit(
      state.copyWith(
        clearPendingContent: true,
        clearSelectedDiscussion: true,
        sendErrorMessage: '',
        infoMessage: isConfirmed
            ? 'El contenido compartido ya se había enviado antes del cambio de organización.'
            : 'No pudimos confirmar el envío del contenido compartido. Quedó pendiente en el tema de la organización anterior.',
        infoMessageVersion: state.infoMessageVersion + 1,
      ),
    );
    await _shareIntentDataSource.reset();
  }

  static const String _heldSendMessage =
      'No pudimos confirmar si el archivo se envió. Quedó pendiente en el '
      'tema: puedes reintentarlo sin duplicarlo.';

  Future<void> _onCancel(
    ShareIntentCancelEvent event,
    Emitter<ShareIntentState> emit,
  ) async {
    // El recorrido del selector termina con el composer: una pagina en curso
    // se descarta al llegar.
    _traversalId++;
    emit(
      state.withoutDiscussionTraversal().copyWith(
        clearPendingContent: true,
        clearSelectedDiscussion: true,
        sendStatus: ShareIntentSendStatus.idle,
        sendErrorMessage: '',
        searchQuery: '',
      ),
    );

    await _shareIntentDataSource.reset();
  }

  void _onMessageConsumed(
    ShareIntentMessageConsumedEvent event,
    Emitter<ShareIntentState> emit,
  ) {
    emit(state.copyWith(infoMessage: ''));
  }

  String _buildSignature(SharedMediaFile file) {
    final parts = <String>[
      file.path.trim(),
      file.mimeType?.trim() ?? '',
      file.type.value,
      file.duration?.toString() ?? '',
    ];
    return parts.join('|');
  }

  Future<SharedContent?> _toSharedContent(
    SharedMediaFile file,
    String signature,
  ) async {
    final normalizedPath = file.path.trim();
    if (normalizedPath.isEmpty) {
      return null;
    }

    final type = _resolveType(file);
    if (!_isSupportedType(type)) {
      return null;
    }

    final displayName = _resolveDisplayName(normalizedPath);
    int? sizeBytes;
    try {
      sizeBytes = await XFile(normalizedPath).length();
    } catch (_) {
      sizeBytes = null;
    }

    return SharedContent(
      signature: signature,
      path: normalizedPath,
      type: type,
      displayName: displayName,
      mimeType: file.mimeType?.trim(),
      sizeBytes: sizeBytes,
      durationMs: file.duration,
      thumbnailPath: file.thumbnail?.trim(),
      receivedAt: DateTime.now(),
    );
  }

  DiscussionMessageType _resolveType(SharedMediaFile file) {
    final mimeType = file.mimeType?.trim().toLowerCase();
    if (mimeType != null && mimeType.isNotEmpty) {
      if (mimeType.startsWith('image/')) {
        return DiscussionMessageType.image;
      }
      if (mimeType.startsWith('audio/')) {
        return DiscussionMessageType.audio;
      }
      if (mimeType.startsWith('video/')) {
        return DiscussionMessageType.video;
      }

      if (_isKnownDocumentMime(mimeType)) {
        return DiscussionMessageType.file;
      }
    }

    switch (file.type) {
      case SharedMediaType.image:
        return DiscussionMessageType.image;
      case SharedMediaType.video:
        return DiscussionMessageType.video;
      case SharedMediaType.file:
        return _resolveTypeByExtension(file.path);
      case SharedMediaType.text:
      case SharedMediaType.url:
        return DiscussionMessageType.unknown;
    }
  }

  DiscussionMessageType _resolveTypeByExtension(String path) {
    final lower = path.toLowerCase();

    const imageExtensions = <String>{
      '.png',
      '.jpg',
      '.jpeg',
      '.gif',
      '.webp',
      '.bmp',
      '.heic',
      '.heif',
      '.svg',
    };

    const audioExtensions = <String>{
      '.mp3',
      '.wav',
      '.m4a',
      '.aac',
      '.ogg',
      '.opus',
      '.flac',
      '.amr',
    };

    const videoExtensions = <String>{
      '.mp4',
      '.mov',
      '.avi',
      '.mkv',
      '.webm',
      '.m4v',
      '.3gp',
    };

    if (imageExtensions.any(lower.endsWith)) {
      return DiscussionMessageType.image;
    }

    if (audioExtensions.any(lower.endsWith)) {
      return DiscussionMessageType.audio;
    }

    if (videoExtensions.any(lower.endsWith)) {
      return DiscussionMessageType.video;
    }

    return DiscussionMessageType.file;
  }

  String _resolveDisplayName(String path) {
    final uri = Uri.tryParse(path);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last.trim();
      if (last.isNotEmpty) {
        return last;
      }
    }

    final normalized = path.replaceAll('\\', '/').trim();
    if (normalized.contains('/')) {
      final last = normalized.split('/').last.trim();
      if (last.isNotEmpty) {
        return last;
      }
    }

    return 'shared_file';
  }

  bool _isKnownDocumentMime(String mimeType) {
    const supported = <String>{
      'application/pdf',
      'text/plain',
      'application/msword',
      'application/vnd.ms-excel',
      'application/vnd.ms-powerpoint',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/zip',
      'application/x-zip-compressed',
      'application/vnd.rar',
      'application/x-rar-compressed',
      'application/octet-stream',
    };

    return supported.contains(mimeType);
  }

  bool _isSupportedType(DiscussionMessageType type) {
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

  @override
  Future<void> close() async {
    await _mediaStreamSubscription?.cancel();
    return super.close();
  }
}
