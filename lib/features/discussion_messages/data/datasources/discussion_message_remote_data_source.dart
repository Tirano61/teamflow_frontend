import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../../../../core/organization/organization_context.dart';
import 'package:flutter/foundation.dart';
import '../../domain/entities/discussion_message.dart';
import '../models/discussion_message_model.dart';

abstract class DiscussionMessageRemoteDataSource {
  Future<DiscussionMessagePageModel> getMessagesByDiscussion({
    required String discussionId,
    int page = 1,
    int limit = 50,
    DiscussionMessageType? type,
  });

  Future<DiscussionMessageModel> createMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String content,
    required String idempotencyKey,
  });

  Future<DiscussionMessageModel> createAttachmentMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String fileName,
    required List<int> fileBytes,
    required String idempotencyKey,
    String? content,
  });

  Future<DiscussionMessageModel> updateMessage({
    required String discussionId,
    required String messageId,
    required String content,
  });

  Future<void> deleteMessage({
    required String discussionId,
    required String messageId,
  });
}

class DiscussionMessageRemoteDataSourceImpl
    implements DiscussionMessageRemoteDataSource {
  DiscussionMessageRemoteDataSourceImpl({
    required RestClient restClient,
    required OrganizationContext organizationContext,
  }) : _restClient = restClient,
       _organizationContext = organizationContext;

  final RestClient _restClient;
  final OrganizationContext _organizationContext;

  /// Organizacion activa. Lanza [OrganizationNotSelectedException] si no hay.
  String get _organizationId => _organizationContext.organizationId;

  @override
  Future<DiscussionMessagePageModel> getMessagesByDiscussion({
    required String discussionId,
    int page = 1,
    int limit = 50,
    DiscussionMessageType? type,
  }) async {
    debugPrint(
      '[DISCUSSION] HTTP refresh started - ${_timestampNow()} - '
      'discussionId=$discussionId',
    );

    final response = await _restClient.get<Object?>(
      ApiEndpoints.discussionMessagesByDiscussionId(
        _organizationId,
        Uri.encodeComponent(discussionId),
      ),
      queryParameters: _buildQueryParameters(
        page: page,
        limit: limit,
        type: type,
      ),
    );

    final model = DiscussionMessagePageModel.fromPayload(
      response.data,
      discussionIdFallback: discussionId,
    );

    debugPrint(
      '[DISCUSSION] HTTP refresh completed - ${_timestampNow()} - '
      'discussionId=$discussionId messages=${model.data.length}',
    );

    return model;
  }

  @override
  Future<DiscussionMessageModel> createMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String content,
    required String idempotencyKey,
  }) async {
    final payload = DiscussionMessageModel.forCreate(
      type: type,
      content: content,
    );

    final RestResponse<Object?> response;
    try {
      response = await _restClient.post<Object?>(
        ApiEndpoints.discussionMessagesByDiscussionId(
          _organizationId,
          Uri.encodeComponent(discussionId),
        ),
        body: payload.toCreateJson(),
        headers: {_idempotencyKeyHeader: idempotencyKey},
      );
    } on HttpStatusException catch (error) {
      throw _idempotencyExceptionFrom(error) ?? error;
    }

    return DiscussionMessageModel.fromPayload(
      response.data,
      discussionIdFallback: discussionId,
    );
  }

  @override
  Future<DiscussionMessageModel> createAttachmentMessage({
    required String discussionId,
    required DiscussionMessageType type,
    required String fileName,
    required List<int> fileBytes,
    required String idempotencyKey,
    String? content,
  }) async {
    final normalizedFileName = fileName.trim();
    if (normalizedFileName.isEmpty) {
      throw const ValidationException(
        'El nombre del archivo es obligatorio para subir adjuntos.',
      );
    }

    if (fileBytes.isEmpty) {
      throw const ValidationException(
        'El archivo seleccionado no contiene datos.',
      );
    }

    final payload = DiscussionMessageModel.forAttachmentUpload(
      type: type,
      content: content,
    );

    final endpoint = ApiEndpoints.discussionMessageFilesByDiscussionId(
      _organizationId,
      Uri.encodeComponent(discussionId),
    );

    RestResponse<Object?> response;
    try {
      response = await _restClient.postMultipart<Object?>(
        endpoint,
        fields: payload.toAttachmentFormFields(),
        fileField: 'file',
        fileBytes: fileBytes,
        fileName: normalizedFileName,
        headers: {_idempotencyKeyHeader: idempotencyKey},
      );
    } on HttpStatusException catch (error) {
      throw _idempotencyExceptionFrom(error) ??
          _fileTooLargeExceptionFrom(error) ??
          error;
    }

    return DiscussionMessageModel.fromPayload(
      response.data,
      discussionIdFallback: discussionId,
    );
  }

  @override
  Future<DiscussionMessageModel> updateMessage({
    required String discussionId,
    required String messageId,
    required String content,
  }) async {
    if (messageId.trim().isEmpty) {
      throw const ValidationException(
        'Falta el identificador del mensaje que se quiere editar.',
      );
    }

    final payload = DiscussionMessageModel.forUpdate(content: content);

    final response = await _restClient.patch<Object?>(
      ApiEndpoints.discussionMessageByIds(
        _organizationId,
        Uri.encodeComponent(discussionId),
        Uri.encodeComponent(messageId),
      ),
      body: payload.toUpdateJson(),
    );

    return DiscussionMessageModel.fromPayload(
      response.data,
      discussionIdFallback: discussionId,
    );
  }

  @override
  Future<void> deleteMessage({
    required String discussionId,
    required String messageId,
  }) async {
    if (messageId.trim().isEmpty) {
      throw const ValidationException(
        'Falta el identificador del mensaje que se quiere eliminar.',
      );
    }

    await _restClient.delete<Object?>(
      ApiEndpoints.discussionMessageByIds(
        _organizationId,
        Uri.encodeComponent(discussionId),
        Uri.encodeComponent(messageId),
      ),
    );
  }

  static const String _idempotencyKeyHeader = 'Idempotency-Key';

  /// Rechazos propios de la idempotencia. El backend nombra el header en los
  /// tres mensajes; cualquier otro 400, 409 o 410 no se reinterpreta.
  DataException? _idempotencyExceptionFrom(HttpStatusException error) {
    if (!error.message.contains(_idempotencyKeyHeader)) {
      return null;
    }

    return switch (error.statusCode) {
      400 => InvalidIdempotencyKeyException(error.message),
      409 => IdempotencyConflictException(error.message),
      410 => SentMessageDeletedException(error.message),
      _ => null,
    };
  }

  /// 413 de una subida, con el texto en espanol. Conserva el estado: sigue
  /// siendo un rechazo definitivo. No nombra el maximo porque el del backend es
  /// configurable y la respuesta no lo informa.
  HttpStatusException? _fileTooLargeExceptionFrom(HttpStatusException error) {
    if (error.statusCode != 413) {
      return null;
    }

    return HttpStatusException(
      statusCode: error.statusCode,
      message:
          'El servidor no aceptó el archivo porque supera el tamaño máximo '
          'permitido.',
      body: error.body,
    );
  }

  QueryParams _buildQueryParameters({
    required int page,
    required int limit,
    DiscussionMessageType? type,
  }) {
    final params = <String, dynamic>{'page': page, 'limit': limit};

    if (type != null && type != DiscussionMessageType.unknown) {
      params['type'] = type.apiValue;
    }

    return params;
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
