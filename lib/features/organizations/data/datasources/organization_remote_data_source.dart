import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../../../../core/organization/organization_context.dart';
import '../../domain/entities/organization_name_rules.dart';
import '../../domain/entities/security_verification.dart';
import '../models/organization_model.dart';
import '../models/security_verification_model.dart';

abstract class OrganizationRemoteDataSource {
  Future<OrganizationModel> createOrganization({required String name});

  /// Renombra la organizacion activa. Devuelve la organizacion que respondio
  /// el backend.
  Future<OrganizationModel> renameActiveOrganization({required String name});

  /// Pide el codigo de seguridad `DELETE_ORGANIZATION` de la organizacion
  /// activa. El backend lo envia al email del usuario autenticado.
  Future<RequestedSecurityVerificationModel> requestOrganizationDeletionCode();

  /// Verifica el [code] de la verificacion [verificationId] de la
  /// organizacion activa. No elimina nada.
  Future<VerifiedSecurityVerificationModel> verifySecurityCode({
    required String verificationId,
    required String code,
  });

  /// Elimina definitivamente la organizacion activa.
  Future<void> deleteActiveOrganization();
}

/// Ciclo de vida de una organizacion.
///
/// - `POST /organizations` es global: crea la organizacion y deja al usuario
///   autenticado como `OWNER`, por lo que no depende de `OrganizationContext`.
/// - El renombrado (`PATCH`) y la eliminacion segura (codigo de seguridad,
///   verificacion y `DELETE`) son tenant: operan siempre sobre la
///   organizacion activa, resuelta contra `OrganizationContext` en cada
///   request.
class OrganizationRemoteDataSourceImpl implements OrganizationRemoteDataSource {
  OrganizationRemoteDataSourceImpl({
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

  /// Formato que exige `VerifySecurityVerificationDto` en el backend.
  static final RegExp _codePattern = RegExp(r'^\d{6}$');

  /// Limites de `CreateOrganizationDto` en el backend.
  static const int _minNameLength = 2;
  static const int _maxNameLength = 120;

  @override
  Future<OrganizationModel> createOrganization({required String name}) async {
    final normalizedName = name.trim();

    if (normalizedName.isEmpty) {
      throw const ValidationException(
        'El nombre de la organización es obligatorio.',
      );
    }

    if (normalizedName.length < _minNameLength ||
        normalizedName.length > _maxNameLength) {
      throw const ValidationException(
        'El nombre de la organización debe tener entre '
        '$_minNameLength y $_maxNameLength caracteres.',
      );
    }

    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.organizations,
        body: <String, dynamic>{'name': normalizedName},
      );

      return OrganizationModel.fromJson(_extractOrganizationMap(response.data));
    } on HttpStatusException catch (error) {
      // El backend solo valida `name` en este endpoint: un 400 siempre habla
      // del nombre enviado.
      if (error.statusCode == 400) {
        throw ValidationException(
          'El nombre de la organización no es válido: ${error.message}',
        );
      }

      rethrow;
    }
  }

  /// `PATCH /organizations/{organizationId}`.
  ///
  /// El body lleva solo `name` (el backend rechaza cualquier otra propiedad,
  /// incluido `slug`). Exito: `200` con `id`, `name`, `slug` y `role`, la
  /// misma forma que `GET /organizations/{organizationId}`; un nombre igual al
  /// actual tambien responde 200 sin escribir.
  @override
  Future<OrganizationModel> renameActiveOrganization({
    required String name,
  }) async {
    final normalizedName = OrganizationNameRules.normalize(name);
    final validationError = OrganizationNameRules.validate(normalizedName);
    if (validationError != null) {
      throw ValidationException(validationError);
    }

    try {
      final response = await _restClient.patch<Object?>(
        ApiEndpoints.organizationById(_organizationId),
        body: <String, dynamic>{'name': normalizedName},
      );

      final payload = response.data;
      if (payload is! Map<String, dynamic>) {
        throw const DataParsingException(
          'La respuesta del cambio de nombre no tiene el formato esperado.',
        );
      }

      return OrganizationModel.fromJson(payload);
    } on PermissionDeniedException {
      // El backend responde el mismo 403 si ya no se pertenece, si la
      // membership no esta activa, si el rol no es OWNER o si la organizacion
      // ya no existe (no revela cual). No se adivina.
      throw const PermissionDeniedException(
        'No se pudo cambiar el nombre: ya no tienes permisos de propietario en '
        'esta organización o la organización ya no está disponible.',
      );
    } on HttpStatusException catch (error) {
      throw _translateRenameFailure(error);
    }
  }

  /// Traduce los estados del renombrado.
  ///
  /// - 400: nombre invalido (u `organizationId` no UUID). No se escribio nada.
  /// - 429: limite de solicitudes; no se escribio nada.
  /// - 5xx: el backend no confirma el resultado; se conserva el `statusCode`
  ///   para que el bloc lo trate como resultado incierto.
  DataException _translateRenameFailure(HttpStatusException error) {
    if (error.statusCode == 400) {
      return const ValidationException(
        'El nombre no es válido. Debe tener entre '
        '${OrganizationNameRules.minLength} y '
        '${OrganizationNameRules.maxLength} caracteres.',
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
            'El servidor no pudo confirmar el cambio de nombre. Inténtalo de '
            'nuevo en unos instantes.',
      );
    }

    return error;
  }

  /// `POST /organizations/{organizationId}/security-verifications`.
  ///
  /// El body lleva solo `purpose`: el backend toma el usuario (y su email) del
  /// JWT y la organizacion del path, y rechaza cualquier otra propiedad.
  @override
  Future<RequestedSecurityVerificationModel>
  requestOrganizationDeletionCode() async {
    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.organizationSecurityVerifications(_organizationId),
        body: <String, dynamic>{
          'purpose': SecurityVerificationPurpose.deleteOrganization.apiValue,
        },
      );

      return RequestedSecurityVerificationModel.fromJson(
        _requireMap(response.data),
      );
    } on PermissionDeniedException {
      // El 403 de este endpoint es pertenencia, membresia no activa o role
      // distinto de OWNER: el mensaje generico del cliente HTTP habla de otro
      // caso.
      throw const PermissionDeniedException(
        'Solo el propietario de la organización, con su membresía '
        'activa, puede eliminarla.',
      );
    } on HttpStatusException catch (error) {
      throw _translateRequestCodeFailure(error);
    }
  }

  /// `POST /organizations/{organizationId}/security-verifications/{verificationId}/verify`.
  ///
  /// El body lleva solo `code`. El backend busca la verificacion por
  /// `verificationId` + usuario + organizacion: una ajena responde 404.
  @override
  Future<VerifiedSecurityVerificationModel> verifySecurityCode({
    required String verificationId,
    required String code,
  }) async {
    final normalizedId = verificationId.trim();
    if (normalizedId.isEmpty) {
      throw const ValidationException(
        'No hay un código de seguridad pendiente. Solicita uno nuevo.',
      );
    }

    // Un body invalido no consume intentos en el backend, pero se evita el
    // request: el formato lo valida la UI antes de habilitar la accion.
    final normalizedCode = code.trim();
    if (!_codePattern.hasMatch(normalizedCode)) {
      throw const ValidationException(
        'El código tiene que tener exactamente 6 dígitos.',
      );
    }

    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.organizationSecurityVerificationVerify(
          _organizationId,
          normalizedId,
        ),
        body: <String, dynamic>{'code': normalizedCode},
      );

      return VerifiedSecurityVerificationModel.fromJson(
        _requireMap(response.data),
      );
    } on PermissionDeniedException {
      throw const PermissionDeniedException(
        'Ya no tienes permisos para eliminar esta organización.',
      );
    } on HttpStatusException catch (error) {
      throw _translateVerifyCodeFailure(error);
    }
  }

  /// `DELETE /organizations/{organizationId}`.
  ///
  /// Sin body: no se envia `verificationId` ni `code`. El backend busca la
  /// autorizacion `VERIFIED` por usuario + organizacion + purpose y la
  /// consume en la misma transaccion del borrado. Exito: `204` sin body.
  @override
  Future<void> deleteActiveOrganization() async {
    try {
      await _restClient.delete<Object?>(
        ApiEndpoints.organizationById(_organizationId),
      );
    } on PermissionDeniedException {
      // El backend usa 403 para varios casos (ya no pertenece, membresia no
      // activa, ya no es OWNER, autorizacion vencida o inexistente) y solo los
      // distingue por un mensaje en ingles. No se adivina cual fue.
      throw const PermissionDeniedException(
        'No se pudo eliminar la organización. Puede que la autorización del '
        'código haya vencido o que tus permisos hayan cambiado.',
      );
    } on HttpStatusException catch (error) {
      throw _translateDeleteFailure(error);
    }
  }

  /// Traduce los estados de la solicitud del codigo.
  ///
  /// El 403 no llega aca: el cliente HTTP lo convierte antes en
  /// [PermissionDeniedException]. 429 y 503 conservan su `statusCode`.
  DataException _translateRequestCodeFailure(HttpStatusException error) {
    switch (error.statusCode) {
      case 400:
        return const ValidationException(
          'No se pudo solicitar el código: la solicitud no es válida.',
        );
      case 429:
        return const HttpStatusException(
          statusCode: 429,
          message:
              'Ya se solicitó un código hace muy poco. Espera un momento antes '
              'de pedir otro.',
        );
      case 503:
        return const HttpStatusException(
          statusCode: 503,
          message:
              'No pudimos enviar el correo con el código. Intenta de nuevo en '
              'unos minutos.',
        );
    }

    if (error.statusCode >= 500) {
      return HttpStatusException(
        statusCode: error.statusCode,
        message:
            'No se pudo solicitar el código de seguridad. Intenta de nuevo más '
            'tarde.',
      );
    }

    return error;
  }

  /// Traduce los estados de la verificacion del codigo.
  ///
  /// - 400: codigo incorrecto (intentos 1 a 4); la verificacion sigue
  ///   utilizable.
  /// - 404, 409 y 429: la verificacion ya no se puede usar (inexistente,
  ///   vencida, reemplazada, ya usada o bloqueada); hay que pedir otro codigo.
  ///
  /// Se decide solo por `statusCode`, nunca leyendo el mensaje en ingles.
  DataException _translateVerifyCodeFailure(HttpStatusException error) {
    switch (error.statusCode) {
      case 400:
        return const ValidationException(
          'El código ingresado no es correcto. Revísalo e intenta de nuevo.',
        );
      case 404:
        return const HttpStatusException(
          statusCode: 404,
          message: 'Este código ya no es válido. Solicita uno nuevo.',
        );
      case 409:
        return const HttpStatusException(
          statusCode: 409,
          message:
              'Este código venció o ya no es válido: pudo ser reemplazado por '
              'uno más reciente. Solicita uno nuevo.',
        );
      case 429:
        return const HttpStatusException(
          statusCode: 429,
          message:
              'Se alcanzó el máximo de intentos para este código. Solicita uno '
              'nuevo.',
        );
    }

    if (error.statusCode >= 500) {
      return HttpStatusException(
        statusCode: error.statusCode,
        message: 'No se pudo verificar el código. Intenta de nuevo más tarde.',
      );
    }

    return error;
  }

  /// Traduce los estados del `DELETE`.
  ///
  /// Solo el 409 (cambio concurrente detectado por el backend) garantiza que
  /// no se borro nada y que la autorizacion sigue `VERIFIED`. Cualquier otro
  /// estado se propaga tal cual: el bloc lo trata como resultado no
  /// confirmado.
  DataException _translateDeleteFailure(HttpStatusException error) {
    if (error.statusCode == 409) {
      return const HttpStatusException(
        statusCode: 409,
        message:
            'La organización se modificó mientras se eliminaba y no se eliminó '
            'nada. Puedes volver a intentarlo.',
      );
    }

    return error;
  }

  /// Las responses de Security Verifications son el objeto plano documentado,
  /// sin wrapper.
  Map<String, dynamic> _requireMap(Object? payload) {
    if (payload is Map<String, dynamic>) {
      return payload;
    }

    throw const DataParsingException(
      'Formato inesperado en la verificacion de seguridad.',
    );
  }

  Map<String, dynamic> _extractOrganizationMap(Object? payload) {
    if (payload is Map<String, dynamic>) {
      final data = payload['data'];
      if (data is Map<String, dynamic>) {
        return data;
      }

      final organization = payload['organization'];
      if (organization is Map<String, dynamic>) {
        return organization;
      }

      return payload;
    }

    throw const DataParsingException(
      'Formato inesperado al crear la organizacion.',
    );
  }
}
