import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../../../../core/organization/organization_context.dart';
import '../../domain/entities/organization_invitation_role.dart';
import '../models/organization_invitation_model.dart';
import '../models/rejected_invitation_model.dart';

abstract class OrganizationInvitationRemoteDataSource {
  Future<void> acceptInvitation({required String token});

  Future<RejectedInvitationModel> rejectInvitation({required String token});

  Future<void> createInvitation({
    required String userId,
    required OrganizationInvitationRole role,
  });

  Future<List<OrganizationInvitationModel>> getInvitations();

  Future<void> cancelInvitation({required String invitationId});
}

/// Invitaciones de organizacion.
///
/// Convive con dos familias de endpoints:
/// - `POST /organization-invitations/{token}/accept` y `.../reject`: globales,
///   la organizacion la determina la propia invitacion.
/// - `POST /organizations/{organizationId}/invitations`: tenant, el
///   `organizationId` se resuelve contra `OrganizationContext` en cada
///   request.
///
/// Los endpoints tenant son tres: crear, listar
/// (`GET /organizations/{organizationId}/invitations`) y cancelar
/// (`POST .../invitations/{invitationId}/cancel`).
///
/// Solo se parsea la respuesta del listado: en aceptar, el estado real lo
/// confirma el refresh posterior de `/me/context`; en crear, la membresia no
/// existe hasta que el invitado acepta; en cancelar, el backend no devuelve la
/// invitacion actualizada.
class OrganizationInvitationRemoteDataSourceImpl
    implements OrganizationInvitationRemoteDataSource {
  OrganizationInvitationRemoteDataSourceImpl({
    required RestClient restClient,
    required OrganizationContext organizationContext,
  }) : _restClient = restClient,
       _organizationContext = organizationContext;

  final RestClient _restClient;
  final OrganizationContext _organizationContext;

  /// Organizacion activa. Se resuelve en cada request, nunca se cachea en el
  /// constructor: el datasource es singleton y la organizacion activa cambia.
  ///
  /// Lanza [OrganizationNotSelectedException] si no hay ninguna seleccionada.
  String get _organizationId => _organizationContext.organizationId;

  @override
  Future<void> acceptInvitation({required String token}) async {
    final normalizedToken = token.trim();
    if (normalizedToken.isEmpty) {
      throw const ValidationException(
        'La invitación no incluye un token válido. Vuelve a cargar tu '
        'contexto o pide una invitación nueva.',
      );
    }

    try {
      await _restClient.post<Object?>(
        ApiEndpoints.organizationInvitationAccept(normalizedToken),
      );
    } on PermissionDeniedException {
      // El unico 403 de este endpoint es el email que no coincide: el mensaje
      // generico de permisos del cliente HTTP no aplica aca.
      throw const PermissionDeniedException(
        'La invitación fue enviada a otro correo. Inicia sesión con la cuenta '
        'invitada para aceptarla.',
      );
    } on HttpStatusException catch (error) {
      throw _translateAcceptFailure(error);
    }
  }

  /// `POST /organization-invitations/{token}/reject`.
  ///
  /// Sin body. Exito: `201` con `invitationId`, `organizationId` y `status`
  /// (`REJECTED`). El token viaja solo en el path de esta request: no se
  /// registra en logs ni se incluye en los mensajes de error.
  @override
  Future<RejectedInvitationModel> rejectInvitation({
    required String token,
  }) async {
    final normalizedToken = token.trim();
    if (normalizedToken.isEmpty) {
      throw const ValidationException(
        'La invitación no incluye un token válido. Actualiza tus invitaciones '
        'e inténtalo de nuevo.',
      );
    }

    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.organizationInvitationReject(normalizedToken),
      );

      final payload = response.data;
      if (payload is! Map<String, dynamic>) {
        throw const DataParsingException(
          'La respuesta del rechazo de la invitacion no tiene el formato '
          'esperado.',
        );
      }

      return RejectedInvitationModel.fromJson(payload);
    } on PermissionDeniedException {
      // El 403 de este endpoint es siempre el destinatario: la invitacion es
      // de otro usuario (por ejemplo, despues de un cambio de cuenta).
      throw const PermissionDeniedException(
        'Esta invitación no está dirigida a tu cuenta.',
      );
    } on HttpStatusException catch (error) {
      throw _translateRejectFailure(error);
    }
  }

  /// `POST /organizations/{organizationId}/invitations`.
  ///
  /// El destinatario es un usuario ya registrado, identificado por su
  /// `userId`: nunca se envia un email escrito a mano.
  @override
  Future<void> createInvitation({
    required String userId,
    required OrganizationInvitationRole role,
  }) async {
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) {
      throw const ValidationException(
        'Selecciona un usuario de la búsqueda para enviar la invitación.',
      );
    }

    try {
      await _restClient.post<Object?>(
        ApiEndpoints.organizationInvitationsByOrganization(_organizationId),
        body: <String, dynamic>{
          'userId': normalizedUserId,
          'role': role.apiValue,
        },
      );
    } on PermissionDeniedException {
      // El 403 de este endpoint siempre es el rol del invitante: el mensaje
      // generico de permisos del cliente HTTP habla de otro caso.
      throw const PermissionDeniedException(
        'No tienes permisos para invitar miembros. Solo el propietario o un '
        'administrador de la organización pueden hacerlo.',
      );
    } on HttpStatusException catch (error) {
      throw _translateCreateFailure(error);
    }
  }

  /// `GET /organizations/{organizationId}/invitations`.
  ///
  /// Devuelve todas las invitaciones enviadas por la organizacion activa, en
  /// cualquier estado y con las mas recientes primero: el orden lo define el
  /// backend y no se reordena aca.
  @override
  Future<List<OrganizationInvitationModel>> getInvitations() async {
    try {
      final response = await _restClient.get<Object?>(
        ApiEndpoints.organizationInvitationsByOrganization(_organizationId),
      );

      return _extractList(response.data)
          .map((item) => OrganizationInvitationModel.fromJson(_extractMap(item)))
          .toList(growable: false);
    } on PermissionDeniedException {
      // El 403 de este endpoint siempre es el rol: el mensaje generico de
      // permisos del cliente HTTP habla de otro caso.
      throw const PermissionDeniedException(
        'No tienes permisos para ver las invitaciones. Solo el propietario o un '
        'administrador de la organización pueden consultarlas.',
      );
    }
  }

  /// `POST /organizations/{organizationId}/invitations/{invitationId}/cancel`.
  ///
  /// Sin body. El 409 se propaga como [HttpStatusException] a proposito: el
  /// bloc lo distingue del resto de los errores para refrescar el listado, que
  /// quedo viejo si la invitacion cambio de estado por otro lado.
  @override
  Future<void> cancelInvitation({required String invitationId}) async {
    final normalizedId = invitationId.trim();
    if (normalizedId.isEmpty) {
      throw const ValidationException(
        'La invitación no tiene un id válido. Vuelve a cargar el listado.',
      );
    }

    try {
      await _restClient.post<Object?>(
        ApiEndpoints.organizationInvitationCancel(_organizationId, normalizedId),
      );
    } on PermissionDeniedException {
      throw const PermissionDeniedException(
        'No tienes permisos para cancelar invitaciones. Solo el propietario o un '
        'administrador de la organización pueden hacerlo.',
      );
    } on HttpStatusException catch (error) {
      throw _translateCancelFailure(error);
    }
  }

  /// Traduce los estados que devuelve `cancelInvitation` en el backend.
  ///
  /// El 409 conserva su `statusCode`: es el unico error que el bloc necesita
  /// reconocer. Cualquier estado no contemplado se propaga tal cual para no
  /// inventar reglas.
  DataException _translateCancelFailure(HttpStatusException error) {
    if (error.statusCode == 404) {
      return const ValidationException(
        'La invitación ya no existe en esta organización.',
      );
    }

    if (error.statusCode == 409) {
      return const HttpStatusException(
        statusCode: 409,
        message:
            'La invitación ya no está pendiente: fue aceptada, cancelada o '
            'vencio.',
      );
    }

    return error;
  }

  List<dynamic> _extractList(Object? payload) {
    if (payload is List) {
      return payload;
    }

    if (payload is Map<String, dynamic>) {
      for (final key in const ['data', 'items', 'invitations']) {
        final value = payload[key];
        if (value is List) {
          return value;
        }
      }
    }

    throw const DataParsingException(
      'Formato inesperado al obtener las invitaciones de la organizacion.',
    );
  }

  Map<String, dynamic> _extractMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    throw const DataParsingException(
      'Formato inesperado de una invitacion de la organizacion.',
    );
  }

  /// Traduce los errores conocidos de `acceptInvitation` en el backend.
  ///
  /// Cualquier otro estado se propaga tal cual para no inventar reglas.
  DataException _translateAcceptFailure(HttpStatusException error) {
    if (error.statusCode == 404) {
      return const ValidationException(
        'La invitación ya no existe. Pide una invitación nueva.',
      );
    }

    if (error.statusCode != 400) {
      return error;
    }

    final message = error.message.toLowerCase();

    if (message.contains('expired')) {
      return const ValidationException(
        'La invitación expiró. Pide una invitación nueva al administrador.',
      );
    }

    if (message.contains('not pending')) {
      return const ValidationException(
        'La invitación ya fue aceptada o cancelada.',
      );
    }

    if (message.contains('already belongs')) {
      return const ValidationException('Ya perteneces a esta organización.');
    }

    return error;
  }

  /// Traduce los errores de `rejectInvitation` en el backend.
  ///
  /// Reglas y mensajes documentados (los mismos de la aceptacion):
  /// - 404 `Invitation not found`;
  /// - 400 `Invitation is not pending` (aceptada, rechazada, cancelada o
  ///   vencida; tambien un rechazo repetido) o `Invitation has expired`.
  ///
  /// En todos los casos la invitacion ya no es accionable: quien llama
  /// actualiza `/me/context`. 429 y 5xx no dicen si el rechazo ocurrio; se
  /// propagan con un texto propio y conservan su `statusCode`.
  DataException _translateRejectFailure(HttpStatusException error) {
    if (error.statusCode == 404) {
      return const ValidationException(
        'La invitación ya no existe. Puede que la hayan cancelado.',
      );
    }

    if (error.statusCode == 400) {
      final message = error.message.toLowerCase();

      if (message.contains('expired')) {
        return const ValidationException('La invitación ya venció.');
      }

      if (message.contains('not pending')) {
        return const ValidationException(
          'La invitación ya no está pendiente: fue aceptada, rechazada o '
          'cancelada, quizás desde otro dispositivo.',
        );
      }

      return const ValidationException(
        'No se pudo rechazar la invitación: la solicitud no es válida.',
      );
    }

    if (error.statusCode == 429) {
      return HttpStatusException(
        statusCode: 429,
        message:
            'Demasiados intentos. Espera unos instantes y vuelve a '
            'intentarlo.',
        retryAfter: error.retryAfter,
      );
    }

    if (error.statusCode >= 500) {
      return HttpStatusException(
        statusCode: error.statusCode,
        message:
            'El servidor no pudo confirmar el rechazo. Revisa tus '
            'invitaciones antes de volver a intentarlo.',
      );
    }

    return error;
  }

  /// Traduce los estados que devuelve `createInvitation` en el backend.
  ///
  /// El 403 no llega aca: el cliente HTTP lo convierte antes en
  /// [PermissionDeniedException]. Cualquier estado no contemplado se propaga
  /// tal cual para no inventar reglas.
  DataException _translateCreateFailure(HttpStatusException error) {
    final message = error.message.toLowerCase();

    if (error.statusCode == 404) {
      return const ValidationException(
        'El usuario invitado ya no existe. Busca el usuario otra vez.',
      );
    }

    if (error.statusCode == 409) {
      if (message.contains('pending') || message.contains('invitation')) {
        return const ValidationException(
          'Ese usuario ya tiene una invitación pendiente en esta '
          'organizacion.',
        );
      }

      return const ValidationException(
        'Ese usuario ya pertenece a esta organización o ya tiene una '
        'invitación pendiente.',
      );
    }

    if (error.statusCode != 400) {
      return error;
    }

    if (message.contains('yourself') || message.contains('self')) {
      return const ValidationException('No puedes invitarte a ti mismo.');
    }

    return ValidationException(
      'Los datos de la invitación no son válidos: ${error.message}',
    );
  }
}
