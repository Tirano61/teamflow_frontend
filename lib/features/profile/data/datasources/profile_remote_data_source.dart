import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../models/password_change_result_model.dart';
import '../models/user_profile_model.dart';

/// Recursos globales del usuario autenticado bajo `/me` (perfil y contrasena).
///
/// Son autenticados y no llevan `organizationId`: este datasource no depende
/// de `OrganizationContext`. El cliente HTTP inyecta el Access Token (prefijo
/// protegido `me`) y resuelve los 401 con el flujo de sesion de siempre.
abstract class ProfileRemoteDataSource {
  /// `GET /me/profile`.
  Future<UserProfileModel> getProfile();

  /// `PATCH /me/profile` con `{ "fullName": ... }`.
  ///
  /// - 400 de validacion -> [ValidationException] con un mensaje propio.
  Future<UserProfileModel> updateFullName(String fullName);

  /// `POST /me/password` con `{ currentPassword, newPassword }`.
  ///
  /// Errores traducidos (los mensajes del backend no se muestran):
  /// - 400 `Current password is not valid`, 400 `New password must be
  ///   different from the current password` y 400 de validacion ->
  ///   [ValidationException]. No cambio nada y la sesion sigue valida.
  /// - 409 y 429 -> [HttpStatusException] con su `statusCode` (y
  ///   `Retry-After` en el 429, si se pudo leer).
  /// - 5xx, sin conexion, timeout o respuesta ilegible: se propagan tal cual.
  ///   El resultado es incierto.
  Future<PasswordChangeResultModel> changePassword({
    required String currentPassword,
    required String newPassword,
  });
}

class ProfileRemoteDataSourceImpl implements ProfileRemoteDataSource {
  ProfileRemoteDataSourceImpl({required RestClient restClient})
    : _restClient = restClient;

  final RestClient _restClient;

  /// Mensajes exactos de los 400 de `POST /me/password`
  /// (`teamflow_backend/docs/workspace-endpoints.md`). El 400 de validacion
  /// trae un array de mensajes, asi que no se confunden.
  static const String _currentPasswordInvalidMessage =
      'Current password is not valid';
  static const String _samePasswordMessage =
      'New password must be different from the current password';

  @override
  Future<UserProfileModel> getProfile() async {
    final response = await _restClient.get<Object?>(ApiEndpoints.meProfile);
    return UserProfileModel.fromJson(_requireObject(response.data));
  }

  @override
  Future<UserProfileModel> updateFullName(String fullName) async {
    try {
      final response = await _restClient.patch<Object?>(
        ApiEndpoints.meProfile,
        // Unico campo editable: el backend rechaza cualquier otra propiedad.
        body: <String, dynamic>{'fullName': fullName},
      );

      return UserProfileModel.fromJson(_requireObject(response.data));
    } on HttpStatusException catch (error) {
      if (error.statusCode == 400) {
        throw const ValidationException(
          'El nombre no es válido. Debe tener entre 1 y 100 caracteres, sin '
          'saltos de línea ni tabulaciones.',
        );
      }

      rethrow;
    }
  }

  @override
  Future<PasswordChangeResultModel> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.mePassword,
        // Solo las dos propiedades del DTO: el backend rechaza las extra.
        body: <String, dynamic>{
          'currentPassword': currentPassword,
          'newPassword': newPassword,
        },
      );

      return PasswordChangeResultModel.fromJson(_requireObject(response.data));
    } on HttpStatusException catch (error) {
      throw _translatePasswordFailure(error);
    }
  }

  DataException _translatePasswordFailure(HttpStatusException error) {
    switch (error.statusCode) {
      case 400:
        final message = error.message.trim();
        if (message == _currentPasswordInvalidMessage) {
          return const ValidationException(
            'La contraseña actual no es correcta.',
          );
        }

        if (message == _samePasswordMessage) {
          return const ValidationException(
            'La contraseña nueva debe ser distinta de la actual.',
          );
        }

        return const ValidationException(
          'La contraseña nueva no cumple los requisitos: entre 6 y 50 '
          'caracteres, con una mayúscula, una minúscula y un número o '
          'símbolo.',
        );
      case 409:
        return const HttpStatusException(
          statusCode: 409,
          message:
              'Tu contraseña cambió desde otra solicitud. Inicia sesión '
              'nuevamente.',
        );
      case 429:
        return HttpStatusException(
          statusCode: 429,
          message: 'Demasiados intentos de cambiar la contraseña.',
          retryAfter: error.retryAfter,
        );
      default:
        return error;
    }
  }

  Map<String, dynamic> _requireObject(Object? payload) {
    if (payload is! Map<String, dynamic>) {
      throw const DataParsingException(
        'Formato inesperado en la respuesta del perfil.',
      );
    }

    return payload;
  }
}
