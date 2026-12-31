import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/idempotency.dart';
import '../../../../core/network/rest_client.dart';
import '../../../../core/organization/organization_context.dart';
import '../../domain/entities/discussion.dart';
import '../../domain/entities/discussion_filters.dart';
import '../models/discussion_changes_model.dart';
import '../models/discussion_model.dart';

abstract class DiscussionRemoteDataSource {
  /// `GET .../discussions`: sin [cursor], la primera pagina (con `summary`);
  /// con el `nextCursor` anterior, la siguiente del mismo recorrido.
  Future<DiscussionPageModel> getDiscussions({
    DiscussionFilters filters = const DiscussionFilters(),
    String? cursor,
  });

  Future<DiscussionModel> getDiscussionById(String id);

  Future<DiscussionReadStateModel> markDiscussionAsRead(String discussionId);

  Future<DiscussionModel> createDiscussion(
    DiscussionModel discussion, {
    required String idempotencyKey,
  });

  /// PATCH parcial: solo viajan los campos presentes en [changes]. El
  /// contexto (`moduleIds`/`componentIds`/`tagIds`) solo con rol de gestion
  /// (OWNER/ADMIN/DEVELOPER).
  Future<DiscussionModel> updateDiscussion({
    required String discussionId,
    required DiscussionChangesModel changes,
  });

  Future<DiscussionModel> updateDiscussionStatus({
    required String discussionId,
    required DiscussionRecordStatus status,
  });

  Future<AssignableDeveloperListModel> getAssignableDevelopers();

  Future<DiscussionModel> addDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  });

  Future<DiscussionModel> replaceDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  });

  Future<DiscussionModel> removeDiscussionAssignment({
    required String discussionId,
    required String developerUserId,
  });
}

class DiscussionRemoteDataSourceImpl implements DiscussionRemoteDataSource {
  DiscussionRemoteDataSourceImpl({
    required RestClient restClient,
    required OrganizationContext organizationContext,
  }) : _restClient = restClient,
       _organizationContext = organizationContext;

  final RestClient _restClient;
  final OrganizationContext _organizationContext;

  /// Organizacion activa. Lanza [OrganizationNotSelectedException] si no hay.
  String get _organizationId => _organizationContext.organizationId;

  @override
  Future<DiscussionPageModel> getDiscussions({
    DiscussionFilters filters = const DiscussionFilters(),
    String? cursor,
  }) async {
    final response = await _restClient.get<Object?>(
      ApiEndpoints.discussions(_organizationId),
      queryParameters: _buildQueryParameters(filters, cursor: cursor),
    );

    return DiscussionPageModel.fromPayload(response.data);
  }

  @override
  Future<DiscussionModel> getDiscussionById(String id) async {
    final response = await _restClient.get<Object?>(
      ApiEndpoints.discussionById(_organizationId, Uri.encodeComponent(id)),
    );

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<DiscussionReadStateModel> markDiscussionAsRead(
    String discussionId,
  ) async {
    final normalizedDiscussionId = discussionId.trim();
    if (normalizedDiscussionId.isEmpty) {
      throw const ValidationException('Falta el identificador del tema.');
    }

    final response = await _restClient.post<Object?>(
      ApiEndpoints.discussionReadById(
        _organizationId,
        Uri.encodeComponent(normalizedDiscussionId),
      ),
    );

    return DiscussionReadStateModel.fromPayload(
      response.data,
      fallbackDiscussionId: normalizedDiscussionId,
    );
  }

  @override
  Future<DiscussionModel> createDiscussion(
    DiscussionModel discussion, {
    required String idempotencyKey,
  }) async {
    final payload = discussion.toJson()..remove('id');

    final RestResponse<Object?> response;
    try {
      response = await _restClient.post<Object?>(
        ApiEndpoints.discussions(_organizationId),
        body: payload,
        headers: {idempotencyKeyHeader: idempotencyKey},
      );
    } on HttpStatusException catch (error) {
      throw idempotencyExceptionFrom(error) ?? error;
    }

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<DiscussionModel> updateDiscussion({
    required String discussionId,
    required DiscussionChangesModel changes,
  }) async {
    final id = discussionId.trim();
    if (id.isEmpty) {
      throw const ValidationException(
        'Falta el identificador del tema que se quiere actualizar.',
      );
    }

    if (changes.isEmpty) {
      throw const ValidationException(
        'No hay cambios para guardar en el tema.',
      );
    }

    final payload = changes.toJson();

    final response = await _restClient.patch<Object?>(
      ApiEndpoints.discussionById(_organizationId, Uri.encodeComponent(id)),
      body: payload,
    );

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<DiscussionModel> updateDiscussionStatus({
    required String discussionId,
    required DiscussionRecordStatus status,
  }) async {
    final normalizedDiscussionId = discussionId.trim();
    if (normalizedDiscussionId.isEmpty) {
      throw const ValidationException('Falta el identificador del tema.');
    }

    final response = await _restClient.patch<Object?>(
      ApiEndpoints.discussionStatusById(
        _organizationId,
        Uri.encodeComponent(normalizedDiscussionId),
      ),
      body: <String, dynamic>{'status': status.apiValue},
    );

    if (response.data == null) {
      return getDiscussionById(normalizedDiscussionId);
    }

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<AssignableDeveloperListModel> getAssignableDevelopers() async {
    final response = await _restClient.get<Object?>(
      ApiEndpoints.developers(_organizationId),
    );
    return AssignableDeveloperListModel.fromPayload(response.data);
  }

  @override
  Future<DiscussionModel> addDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  }) async {
    final normalizedDiscussionId = discussionId.trim();
    if (normalizedDiscussionId.isEmpty) {
      throw const ValidationException('Falta el identificador del tema.');
    }

    final response = await _restClient.post<Object?>(
      ApiEndpoints.discussionAssignmentsById(
        _organizationId,
        Uri.encodeComponent(normalizedDiscussionId),
      ),
      body: <String, dynamic>{
        'developerUserIds': _normalizeIds(developerUserIds),
      },
    );

    if (response.data == null) {
      return getDiscussionById(normalizedDiscussionId);
    }

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<DiscussionModel> replaceDiscussionAssignments({
    required String discussionId,
    required List<String> developerUserIds,
  }) async {
    final normalizedDiscussionId = discussionId.trim();
    if (normalizedDiscussionId.isEmpty) {
      throw const ValidationException('Falta el identificador del tema.');
    }

    final response = await _restClient.put<Object?>(
      ApiEndpoints.discussionAssignmentsById(
        _organizationId,
        Uri.encodeComponent(normalizedDiscussionId),
      ),
      body: <String, dynamic>{
        'developerUserIds': _normalizeIds(developerUserIds),
      },
    );

    if (response.data == null) {
      return getDiscussionById(normalizedDiscussionId);
    }

    return _parseSingleDiscussion(response.data);
  }

  @override
  Future<DiscussionModel> removeDiscussionAssignment({
    required String discussionId,
    required String developerUserId,
  }) async {
    final normalizedDiscussionId = discussionId.trim();
    final normalizedDeveloperUserId = developerUserId.trim();

    if (normalizedDiscussionId.isEmpty || normalizedDeveloperUserId.isEmpty) {
      throw const ValidationException(
        'Faltan los identificadores del tema y de la persona asignada.',
      );
    }

    final response = await _restClient.delete<Object?>(
      ApiEndpoints.discussionAssignmentByIds(
        _organizationId,
        Uri.encodeComponent(normalizedDiscussionId),
        Uri.encodeComponent(normalizedDeveloperUserId),
      ),
    );

    if (response.data == null) {
      return getDiscussionById(normalizedDiscussionId);
    }

    return _parseSingleDiscussion(response.data);
  }

  DiscussionModel _parseSingleDiscussion(Object? payload) {
    if (payload is Map<String, dynamic>) {
      final data = payload['data'];
      if (data is Map<String, dynamic>) {
        return DiscussionModel.fromJson(data);
      }

      final discussion = payload['discussion'];
      if (discussion is Map<String, dynamic>) {
        return DiscussionModel.fromJson(discussion);
      }

      return DiscussionModel.fromJson(payload);
    }

    throw const DataParsingException(
      'Unexpected payload format for discussion item response.',
    );
  }

  QueryParams _buildQueryParameters(
    DiscussionFilters filters, {
    String? cursor,
  }) {
    final params = <String, dynamic>{'limit': filters.limit};

    // Opaco: se reenvia tal cual lo devolvio el backend.
    if (cursor != null && cursor.isNotEmpty) {
      params['cursor'] = cursor;
    }

    if (filters.type != null && filters.type != DiscussionType.unknown) {
      params['type'] = filters.type!.apiValue;
    }

    if (filters.status != null &&
        filters.status != DiscussionRecordStatus.unknown) {
      params['status'] = filters.status!.apiValue;
    }

    final moduleIds = _normalizeIds(filters.moduleIds);
    if (moduleIds.isNotEmpty) {
      params['moduleIds'] = moduleIds.join(',');
    }

    final componentIds = _normalizeIds(filters.componentIds);
    if (componentIds.isNotEmpty) {
      params['componentIds'] = componentIds.join(',');
    }

    final tagIds = _normalizeIds(filters.tagIds);
    if (tagIds.isNotEmpty) {
      params['tagIds'] = tagIds.join(',');
    }

    final createdBy = filters.createdBy?.trim();
    if (createdBy != null && createdBy.isNotEmpty) {
      params['createdBy'] = createdBy;
    }

    if (filters.mine) {
      params['mine'] = true;
    }

    if (filters.assignedToMe) {
      params['assignedToMe'] = true;
    }

    if (filters.unread != null) {
      params['unread'] = filters.unread;
    }

    final assignedDeveloperId = filters.assignedDeveloperId?.trim();
    if (assignedDeveloperId != null && assignedDeveloperId.isNotEmpty) {
      params['assignedDeveloperId'] = assignedDeveloperId;
    }

    return params;
  }

  List<String> _normalizeIds(List<String> ids) {
    return ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }
}
