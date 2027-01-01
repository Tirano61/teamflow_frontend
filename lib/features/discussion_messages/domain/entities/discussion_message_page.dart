import 'discussion_message.dart';

/// Pagina de mensajes, tal como la numera el backend: la 1 es la mas antigua y
/// los mensajes nuevos quedan en la ultima.
///
/// Tambien representa lo que se muestra de una conversacion: [data] va desde la
/// pagina [page] hasta el mensaje mas reciente.
class DiscussionMessagePage {
  const DiscussionMessagePage({
    required this.data,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  final List<DiscussionMessage> data;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  /// Hay paginas mas nuevas que [page].
  bool get hasNext => page < totalPages;

  /// Hay mensajes mas antiguos que los de [data].
  bool get hasPrevious => page > 1;

  /// Orden del backend: fecha de creacion y, si coincide, id.
  static int compareByChronology(DiscussionMessage a, DiscussionMessage b) {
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

  static const DiscussionMessagePage empty = DiscussionMessagePage(
    data: [],
    page: 1,
    limit: 50,
    total: 0,
    totalPages: 0,
  );

  DiscussionMessagePage copyWith({
    List<DiscussionMessage>? data,
    int? page,
    int? limit,
    int? total,
    int? totalPages,
  }) {
    return DiscussionMessagePage(
      data: data ?? this.data,
      page: page ?? this.page,
      limit: limit ?? this.limit,
      total: total ?? this.total,
      totalPages: totalPages ?? this.totalPages,
    );
  }
}
