import '../../../../core/error/result.dart';
import '../entities/discussion.dart';
import '../entities/discussion_changes.dart';
import '../entities/discussion_developer.dart';
import '../entities/discussion_filters.dart';
import '../entities/discussion_page.dart';

abstract class DiscussionRepository {
  Future<Result<DiscussionPage>> getDiscussions({
    DiscussionFilters filters = const DiscussionFilters(),
    String? cursor,
  });

  Future<Result<Discussion>> getDiscussionById(String id);

  Future<Result<DiscussionReadState>> markDiscussionAsRead(String discussionId);

  /// [idempotencyKey]: UUID v4 de la operacion. Repetirla con los mismos datos
  /// devuelve la discussion ya creada.
  Future<Result<Discussion>> createDiscussion(
    Discussion discussion, {
    required String idempotencyKey,
  });

  /// PATCH parcial: solo viajan los campos presentes en [changes]. Reemplazar
  /// el contexto requiere rol de gestion en el backend.
  Future<Result<Discussion>> updateDiscussion({
    required String discussionId,
    required DiscussionChanges changes,
  });

  Future<Result<Discussion>> updateDiscussionStatus({
    required String discussionId,
    required DiscussionRecordStatus status,
  });

  Future<Result<List<AssignableDeveloper>>> getAssignableDevelopers();

  Future<Result<Discussion>> addDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  });

  Future<Result<Discussion>> replaceDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  });

  Future<Result<Discussion>> removeDiscussionAssignment({
    required String discussionId,
    required String developerUserId,
  });
}
