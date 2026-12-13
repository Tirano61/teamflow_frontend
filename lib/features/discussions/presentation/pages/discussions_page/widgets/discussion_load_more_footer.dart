import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_spacing.dart';
import '../../../bloc/discussion_state.dart';

/// Pie de un listado paginado: indicador mientras llega la pagina siguiente,
/// reintento si fallo, o accion para pedirla si todavia no se pidio.
class DiscussionLoadMoreFooter extends StatelessWidget {
  /// Pie del tablero, a partir de su [DiscussionState].
  DiscussionLoadMoreFooter({
    required DiscussionState state,
    required this.onLoadMore,
    this.progressLabel,
    super.key,
  }) : isLoading = state.isLoadingNextPage,
       hasError = state.nextPageErrorMessage.isNotEmpty,
       hasNextPage = state.hasNextPage,
       errorMessage = null;

  /// Pie de otro listado paginado de discussions (por ejemplo, el selector al
  /// compartir contenido), con su propio estado de paginacion.
  const DiscussionLoadMoreFooter.values({
    required this.isLoading,
    required this.hasError,
    required this.hasNextPage,
    required this.onLoadMore,
    this.errorMessage,
    this.progressLabel,
    super.key,
  });

  /// Pagina siguiente en curso.
  final bool isLoading;

  /// La ultima pagina siguiente fallo.
  final bool hasError;
  final bool hasNextPage;
  final VoidCallback onLoadMore;

  /// Detalle del error; sin el se muestra un texto generico.
  final String? errorMessage;

  /// Cuantas hay cargadas respecto del total (columnas del kanban).
  final String? progressLabel;

  /// El listado tiene algo que mostrar al final.
  static bool isVisible(DiscussionState state) {
    return state.hasNextPage ||
        state.isLoadingNextPage ||
        state.nextPageErrorMessage.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (isLoading) {
      content = const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (hasError) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            errorMessage ?? 'No se pudieron cargar más discussions.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          TextButton.icon(
            onPressed: onLoadMore,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Reintentar'),
          ),
        ],
      );
    } else if (hasNextPage) {
      final label = progressLabel;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null)
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          TextButton(onPressed: onLoadMore, child: const Text('Cargar más')),
        ],
      );
    } else {
      content = const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Center(child: content),
    );
  }
}
