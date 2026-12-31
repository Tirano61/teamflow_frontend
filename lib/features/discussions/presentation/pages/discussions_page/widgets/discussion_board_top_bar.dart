import 'package:flutter/material.dart';

import '../../../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/discussion_permissions.dart';
import '../discussion_view_filter.dart';

/// Barra superior del tablero con los filtros rapidos y la accion de crear.
class DiscussionBoardTopBar extends StatelessWidget {
  const DiscussionBoardTopBar({
    required this.permissions,
    required this.showCreateAction,
    required this.viewFilter,
    required this.unreadOnly,
    required this.hasAdvancedFilters,
    required this.onViewFilterSelected,
    required this.onUnreadOnlyChanged,
    required this.onOpenAdvancedFilters,
    required this.onClearAdvancedFilters,
    required this.onRefresh,
    required this.onCreateDiscussion,
    this.totalCount,
    super.key,
  });

  /// Permisos del usuario en la organizacion activa. Solo condicionan el
  /// filtro "Asignadas a mi": el resto del tablero es igual para todos.
  final DiscussionPermissions permissions;

  /// Muestra `Nuevo tema` en la barra. `false` cuando la pantalla ya ofrece el
  /// boton flotante.
  final bool showCreateAction;
  final DiscussionViewFilter viewFilter;
  final bool unreadOnly;
  final bool hasAdvancedFilters;
  final ValueChanged<DiscussionViewFilter> onViewFilterSelected;
  final ValueChanged<bool> onUnreadOnlyChanged;
  final VoidCallback onOpenAdvancedFilters;
  final VoidCallback onClearAdvancedFilters;
  final VoidCallback onRefresh;
  final VoidCallback onCreateDiscussion;

  /// `summary.total` del backend: discussions que cumplen todos los filtros,
  /// no solo las cargadas. `null` si no hay contadores vigentes.
  final int? totalCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: Theme.of(context).colorScheme.outline),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilterChip(
                      label: const Text('Todos'),
                      selected: viewFilter == DiscussionViewFilter.all,
                      onSelected: (_) =>
                          onViewFilterSelected(DiscussionViewFilter.all),
                    ),
                    FilterChip(
                      label: const Text('Mis temas'),
                      selected: viewFilter == DiscussionViewFilter.mine,
                      onSelected: (_) =>
                          onViewFilterSelected(DiscussionViewFilter.mine),
                    ),
                    // Solo los roles que el backend considera asignables
                    // (OWNER/ADMIN/DEVELOPER) tienen discussions asignadas.
                    if (permissions.canManageDiscussions)
                      FilterChip(
                        label: const Text('Asignados a mí'),
                        selected:
                            viewFilter == DiscussionViewFilter.assignedToMe,
                        onSelected: (_) => onViewFilterSelected(
                          DiscussionViewFilter.assignedToMe,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: const Text('No leídos'),
                      selected: unreadOnly,
                      onSelected: onUnreadOnlyChanged,
                    ),
                    OutlinedButton.icon(
                      onPressed: onOpenAdvancedFilters,
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Filtros'),
                    ),
                    if (hasAdvancedFilters)
                      OutlinedButton(
                        onPressed: onClearAdvancedFilters,
                        child: const Text('Limpiar filtros'),
                      ),
                    OutlinedButton.icon(
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Actualizar'),
                    ),
                    if (totalCount != null)
                      Text(
                        totalCount == 1
                            ? '1 tema'
                            : '$totalCount temas',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (showCreateAction) ...[
            const SizedBox(width: AppSpacing.sm),
            ElevatedButton.icon(
              onPressed: onCreateDiscussion,
              icon: const Icon(Icons.add),
              label: const Text('Nuevo tema'),
            ),
          ],
        ],
      ),
    );
  }
}
