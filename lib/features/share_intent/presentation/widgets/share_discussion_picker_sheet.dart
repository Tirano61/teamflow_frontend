import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../discussions/domain/entities/discussion.dart';
import '../../../discussions/presentation/pages/discussion_detail_page/discussion_detail_helpers.dart';
import '../../../discussions/presentation/pages/discussions_page/widgets/discussion_infinite_scroll.dart';
import '../../../discussions/presentation/pages/discussions_page/widgets/discussion_load_more_footer.dart';
import '../bloc/share_intent_bloc.dart';
import '../bloc/share_intent_event.dart';
import '../bloc/share_intent_state.dart';

/// Abre el selector de la discussion de destino. La eleccion se aplica en
/// [ShareIntentBloc]; el selector solo se cierra.
Future<void> showShareDiscussionPicker(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const ShareDiscussionPickerSheet(),
  );
}

/// Lista paginada de las discussions de la organizacion activa: carga la
/// pagina siguiente al acercarse al final, con reintento si falla. El filtro
/// por titulo es local y solo actua sobre las paginas ya cargadas.
class ShareDiscussionPickerSheet extends StatefulWidget {
  const ShareDiscussionPickerSheet({super.key});

  @override
  State<ShareDiscussionPickerSheet> createState() =>
      _ShareDiscussionPickerSheetState();
}

class _ShareDiscussionPickerSheetState
    extends State<ShareDiscussionPickerSheet> {
  late final ShareIntentBloc _bloc;
  late final TextEditingController _filterController;
  final ScrollController _scrollController = ScrollController();

  /// El recorrido volvio a la primera pagina con el selector abierto (cursor
  /// rechazado). El aviso global de [ShareIntentBloc] es un SnackBar que queda
  /// debajo del selector, asi que se repite aca.
  bool _restartedFromFirstPage = false;

  @override
  void initState() {
    super.initState();
    _bloc = context.read<ShareIntentBloc>();
    final state = _bloc.state;
    _filterController = TextEditingController(text: state.searchQuery);

    // Sin recorrido ni carga en curso (el composer no lo pidio o se
    // descarto): se empieza uno.
    if (!state.hasLoadedDiscussions &&
        !state.isLoadingDiscussions &&
        state.discussionsErrorMessage.isEmpty) {
      _bloc.add(const ShareIntentLoadDiscussionsEvent());
    }
  }

  @override
  void dispose() {
    _filterController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: BlocConsumer<ShareIntentBloc, ShareIntentState>(
          listenWhen: (previous, current) =>
              previous.hasLoadedDiscussions &&
              !current.hasLoadedDiscussions &&
              current.isLoadingDiscussions,
          listener: (context, state) {
            setState(() => _restartedFromFirstPage = true);
          },
          builder: (context, state) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Elegir discusion',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _filterController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      isDense: true,
                      hintText: 'Filtrar las cargadas por titulo',
                      prefixIcon: const Icon(Icons.filter_list),
                      suffixIcon: state.isSearchActive
                          ? IconButton(
                              tooltip: 'Quitar filtro',
                              icon: const Icon(Icons.clear),
                              onPressed: _clearFilter,
                            )
                          : null,
                    ),
                    onChanged: _onFilterChanged,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _LoadedSummary(state: state),
                  if (_restartedFromFirstPage)
                    Text(
                      'La lista de discusiones se actualizo desde el inicio.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Expanded(child: _buildBody(context, state)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ShareIntentState state) {
    if (!state.hasLoadedDiscussions) {
      if (state.discussionsErrorMessage.isNotEmpty) {
        return _CenteredMessage(
          icon: Icons.error_outline,
          message: state.discussionsErrorMessage,
          action: TextButton.icon(
            onPressed: () {
              _bloc.add(const ShareIntentLoadDiscussionsEvent());
            },
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Reintentar'),
          ),
        );
      }

      return const Center(child: CircularProgressIndicator());
    }

    if (state.discussions.isEmpty) {
      return const _CenteredMessage(
        icon: Icons.forum_outlined,
        message: 'Esta organizacion todavia no tiene discusiones.',
      );
    }

    final filtered = state.filteredDiscussions;
    final showNoMatches = filtered.isEmpty;
    final showFooter =
        state.discussionsHasNextPage ||
        state.isLoadingMoreDiscussions ||
        state.moreDiscussionsErrorMessage.isNotEmpty;
    final leadingCount = showNoMatches ? 1 : filtered.length;
    final selectedId = state.selectedDiscussionId;

    return DiscussionInfiniteScroll(
      // Con el filtro activo no se piden paginas solas: una lista corta de
      // coincidencias terminaria descargando todas las discussions.
      enabled:
          state.canLoadMoreDiscussions &&
          state.moreDiscussionsErrorMessage.isEmpty &&
          !state.isSearchActive,
      loadedCount: state.discussions.length,
      onLoadMore: _loadMoreOnScroll,
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        itemCount: leadingCount + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= leadingCount) {
            return DiscussionLoadMoreFooter.values(
              isLoading: state.isLoadingMoreDiscussions,
              hasError: state.moreDiscussionsErrorMessage.isNotEmpty,
              hasNextPage: state.discussionsHasNextPage,
              errorMessage: state.moreDiscussionsErrorMessage.isEmpty
                  ? null
                  : state.moreDiscussionsErrorMessage,
              onLoadMore: _loadMore,
            );
          }

          if (showNoMatches) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'Ninguna discusion cargada coincide con '
                '"${state.searchQuery.trim()}".',
                textAlign: TextAlign.center,
              ),
            );
          }

          final discussion = filtered[index];
          return _DiscussionOption(
            discussion: discussion,
            isSelected: discussion.id == selectedId,
            onTap: () => _select(discussion),
          );
        },
      ),
    );
  }

  /// Pagina siguiente pedida por el usuario (pie: `Cargar mas` o
  /// `Reintentar`).
  void _loadMore() {
    _bloc.add(const ShareIntentLoadMoreDiscussionsEvent());
  }

  /// Pedido automatico del scroll. Se decide con el estado actual del bloc,
  /// no con el del ultimo build: un fling que sigue en movimiento cuando falla
  /// una pagina no la vuelve a pedir solo. El error queda visible y solo
  /// `Reintentar` repite el pedido.
  void _loadMoreOnScroll() {
    final state = _bloc.state;
    if (state.moreDiscussionsErrorMessage.isNotEmpty || state.isSearchActive) {
      return;
    }
    _loadMore();
  }

  void _onFilterChanged(String value) {
    _bloc.add(ShareIntentSearchChangedEvent(value));
    // Las coincidencias se muestran desde el principio.
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _clearFilter() {
    _filterController.clear();
    _onFilterChanged('');
  }

  void _select(Discussion discussion) {
    _bloc.add(ShareIntentDiscussionSelectedEvent(discussion.id));
    Navigator.pop(context);
  }
}

class _LoadedSummary extends StatelessWidget {
  const _LoadedSummary({required this.state});

  final ShareIntentState state;

  @override
  Widget build(BuildContext context) {
    if (!state.hasLoadedDiscussions || state.discussions.isEmpty) {
      return const SizedBox.shrink();
    }

    final loaded = state.discussions.length;
    final total = state.discussionsTotal;
    final String text;
    if (state.isSearchActive) {
      text = state.discussionsHasNextPage
          ? 'El filtro solo busca entre las $loaded discusiones cargadas. '
                'Carga mas para ampliarlo.'
          : 'El filtro busca entre las $loaded discusiones de la organizacion.';
    } else if (state.discussionsHasNextPage) {
      text = total != null && total > loaded
          ? '$loaded de $total discusiones cargadas'
          : '$loaded discusiones cargadas';
    } else {
      text = loaded == 1 ? '1 discusion' : '$loaded discusiones';
    }

    return Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _DiscussionOption extends StatelessWidget {
  const _DiscussionOption({
    required this.discussion,
    required this.isSelected,
    required this.onTap,
  });

  final Discussion discussion;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: isSelected,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      leading: Icon(
        isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(
        normalizedDiscussionTitle(discussion.title),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${discussionStatusLabel(discussion.status)} · '
        '${formatShortDateTime(discussion.createdAt)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: onTap,
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36),
            const SizedBox(height: AppSpacing.sm),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.sm),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
