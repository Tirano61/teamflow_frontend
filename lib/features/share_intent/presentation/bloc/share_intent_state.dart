import '../../../discussion_messages/domain/validation/discussion_message_rules.dart';
import '../../../discussions/domain/entities/discussion.dart';
import '../../domain/entities/shared_content.dart';

enum ShareIntentSendStatus { idle, sending, success, error }

class ShareIntentState {
  const ShareIntentState({
    this.initialized = false,
    this.isAuthenticated = false,
    this.isWorkspaceReady = false,
    this.pendingContent,
    this.lastSignature,
    this.composerRequestVersion = 0,
    this.discussions = const [],
    this.isLoadingDiscussions = false,
    this.hasLoadedDiscussions = false,
    this.discussionsErrorMessage = '',
    this.discussionsNextCursor,
    this.discussionsHasNextPage = false,
    this.isLoadingMoreDiscussions = false,
    this.moreDiscussionsErrorMessage = '',
    this.discussionsTotal,
    this.searchQuery = '',
    this.selectedDiscussion,
    this.sendStatus = ShareIntentSendStatus.idle,
    this.sendErrorMessage = '',
    this.lastSentDiscussionId,
    this.sendSuccessVersion = 0,
    this.infoMessage = '',
    this.infoMessageVersion = 0,
  });

  final bool initialized;
  final bool isAuthenticated;

  /// Sesion con organizacion activa y Workspace navegable. El contenido
  /// compartido solo se procesa (composer, discussions, envio) con este flag.
  final bool isWorkspaceReady;
  final SharedContent? pendingContent;
  final String? lastSignature;
  final int composerRequestVersion;

  /// Discussions del recorrido paginado vigente del selector, en el orden del
  /// backend (`createdAt` DESC) y sin repetidos. Pertenecen a la organizacion
  /// activa: se descartan con cada cambio de contexto de sesion.
  final List<Discussion> discussions;

  /// Primera pagina en curso.
  final bool isLoadingDiscussions;

  /// La primera pagina del recorrido vigente ya llego (aunque este vacia).
  final bool hasLoadedDiscussions;

  /// Fallo la primera pagina: no hay listado que mostrar.
  final String discussionsErrorMessage;

  /// `pageInfo.nextCursor` de la ultima pagina cargada: opaco, ligado a la
  /// organizacion, al usuario y a los filtros con que se obtuvo.
  final String? discussionsNextCursor;

  /// `pageInfo.hasNextPage` de la ultima pagina cargada.
  final bool discussionsHasNextPage;

  /// Pagina siguiente en curso.
  final bool isLoadingMoreDiscussions;

  /// Fallo la pagina siguiente; lo cargado se conserva y se puede reintentar.
  final String moreDiscussionsErrorMessage;

  /// `summary.total` de la primera pagina: cuantas discussions tenia la
  /// organizacion al empezar el recorrido.
  final int? discussionsTotal;

  /// Filtro local por titulo. Solo actua sobre [discussions] (las paginas ya
  /// cargadas): el backend no ofrece busqueda por texto.
  final String searchQuery;

  /// Destino elegido. Se guarda la discussion (no solo el id) para mostrarla
  /// aunque no este entre las paginas cargadas (por ejemplo, despues de que
  /// el recorrido se reinicie por un cursor rechazado).
  final Discussion? selectedDiscussion;
  final ShareIntentSendStatus sendStatus;
  final String sendErrorMessage;
  final String? lastSentDiscussionId;
  final int sendSuccessVersion;
  final String infoMessage;
  final int infoMessageVersion;

  String? get selectedDiscussionId => selectedDiscussion?.id;

  bool get isSearchActive => searchQuery.trim().isNotEmpty;

  /// Se puede pedir la pagina siguiente del recorrido vigente.
  bool get canLoadMoreDiscussions =>
      isWorkspaceReady &&
      hasLoadedDiscussions &&
      !isLoadingDiscussions &&
      !isLoadingMoreDiscussions &&
      discussionsHasNextPage &&
      (discussionsNextCursor?.isNotEmpty ?? false);

  List<Discussion> get filteredDiscussions {
    final query = searchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return discussions;
    }

    return discussions
        .where((discussion) {
          final title = discussion.title.toLowerCase();
          return title.contains(query);
        })
        .toList(growable: false);
  }

  /// Motivo por el que el contenido pendiente no se puede enviar a ninguna
  /// discussion (demasiado grande), o `null`. Se conoce antes de elegir destino.
  String? get pendingContentError {
    final sizeBytes = pendingContent?.sizeBytes;
    return sizeBytes == null
        ? null
        : DiscussionMessageRules.validateAttachmentSize(sizeBytes);
  }

  ShareIntentState copyWith({
    bool? initialized,
    bool? isAuthenticated,
    bool? isWorkspaceReady,
    SharedContent? pendingContent,
    bool clearPendingContent = false,
    String? lastSignature,
    int? composerRequestVersion,
    List<Discussion>? discussions,
    bool? isLoadingDiscussions,
    bool? hasLoadedDiscussions,
    String? discussionsErrorMessage,
    String? discussionsNextCursor,
    bool clearDiscussionsNextCursor = false,
    bool? discussionsHasNextPage,
    bool? isLoadingMoreDiscussions,
    String? moreDiscussionsErrorMessage,
    int? discussionsTotal,
    bool clearDiscussionsTotal = false,
    String? searchQuery,
    Discussion? selectedDiscussion,
    bool clearSelectedDiscussion = false,
    ShareIntentSendStatus? sendStatus,
    String? sendErrorMessage,
    String? lastSentDiscussionId,
    bool clearLastSentDiscussionId = false,
    int? sendSuccessVersion,
    String? infoMessage,
    int? infoMessageVersion,
  }) {
    return ShareIntentState(
      initialized: initialized ?? this.initialized,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isWorkspaceReady: isWorkspaceReady ?? this.isWorkspaceReady,
      pendingContent: clearPendingContent
          ? null
          : pendingContent ?? this.pendingContent,
      lastSignature: lastSignature ?? this.lastSignature,
      composerRequestVersion:
          composerRequestVersion ?? this.composerRequestVersion,
      discussions: discussions ?? this.discussions,
      isLoadingDiscussions: isLoadingDiscussions ?? this.isLoadingDiscussions,
      hasLoadedDiscussions: hasLoadedDiscussions ?? this.hasLoadedDiscussions,
      discussionsErrorMessage:
          discussionsErrorMessage ?? this.discussionsErrorMessage,
      discussionsNextCursor: clearDiscussionsNextCursor
          ? null
          : discussionsNextCursor ?? this.discussionsNextCursor,
      discussionsHasNextPage:
          discussionsHasNextPage ?? this.discussionsHasNextPage,
      isLoadingMoreDiscussions:
          isLoadingMoreDiscussions ?? this.isLoadingMoreDiscussions,
      moreDiscussionsErrorMessage:
          moreDiscussionsErrorMessage ?? this.moreDiscussionsErrorMessage,
      discussionsTotal: clearDiscussionsTotal
          ? null
          : discussionsTotal ?? this.discussionsTotal,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedDiscussion: clearSelectedDiscussion
          ? null
          : selectedDiscussion ?? this.selectedDiscussion,
      sendStatus: sendStatus ?? this.sendStatus,
      sendErrorMessage: sendErrorMessage ?? this.sendErrorMessage,
      lastSentDiscussionId: clearLastSentDiscussionId
          ? null
          : lastSentDiscussionId ?? this.lastSentDiscussionId,
      sendSuccessVersion: sendSuccessVersion ?? this.sendSuccessVersion,
      infoMessage: infoMessage ?? this.infoMessage,
      infoMessageVersion: infoMessageVersion ?? this.infoMessageVersion,
    );
  }

  /// Sin recorrido: ni discussions, ni cursor, ni errores de carga. No toca
  /// la seleccion ni el filtro.
  ShareIntentState withoutDiscussionTraversal() {
    return copyWith(
      discussions: const <Discussion>[],
      isLoadingDiscussions: false,
      hasLoadedDiscussions: false,
      discussionsErrorMessage: '',
      clearDiscussionsNextCursor: true,
      discussionsHasNextPage: false,
      isLoadingMoreDiscussions: false,
      moreDiscussionsErrorMessage: '',
      clearDiscussionsTotal: true,
    );
  }
}
