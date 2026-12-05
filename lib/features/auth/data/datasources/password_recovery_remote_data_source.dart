import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../models/password_recovery_acknowledgement_model.dart';

/// Recuperacion de contrasena por email (`/auth/password-recovery/*`).
///
/// Rutas publicas: `HttpRestClient` no les agrega Access Token ni dispara
/// renovaciones, y no dependen de la organizacion activa. El email, el codigo
/// y la contrasena nueva solo viajan en el body (nunca en la URL) y no se
/// registran en logs.
///
/// Errores traducidos (los mensajes en ingles del backend no se muestran):
/// - 400 `Invalid or expired recovery code` -> [InvalidRecoveryCodeException].
/// - 400 restantes -> [ValidationException] con el texto para el usuario.
/// - 429 -> [HttpStatusException] 429 con el `Retry-After` que se haya podido
///   leer (en Flutter Web el backend no lo expone por CORS).
/// - 5xx, sin conexion, timeout o respuesta ilegible pasan sin traducir: quien
///   llama decide (en el reset son un resultado incierto).
abstract class PasswordRecoveryRemoteDataSource {
  /// `POST /auth/password-recovery/request`. El 202 es siempre el mismo,
  /// exista o no la cuenta: no confirma que el email exista ni que el correo
  /// haya salido.
  Future<void> requestCode({required String email});

  /// `POST /auth/password-recovery/reset`. El 200 confirma el cambio; no
  /// emite credenciales.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  });
}

class PasswordRecoveryRemoteDataSourceImpl
    implements PasswordRecoveryRemoteDataSource {
  PasswordRecoveryRemoteDataSourceImpl({required RestClient restClient})
    : _restClient = restClient;

  final RestClient _restClient;

  /// Mensajes exactos de los 400 de `POST /auth/password-recovery/reset`
  /// (`teamflow_backend/docs/workspace-endpoints.md`). El 400 de validacion
  /// trae un array de mensajes, asi que no se confunden.
  static const String _invalidCodeMessage = 'Invalid or expired recovery code';
  static const String _samePasswordMessage =
      'New password must be different from the current password';

  @override
  Future<void> requestCode({required String email}) async {
    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.authPasswordRecoveryRequest,
        // Solo la propiedad del DTO: el backend rechaza las extra.
        body: <String, dynamic>{'email': email.trim()},
      );

      PasswordRecoveryAcknowledgementModel.fromJson(response.data);
    } on HttpStatusException catch (error) {
      throw _translateRequestFailure(error);
    }
  }

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.authPasswordRecoveryReset,
        // Solo las tres propiedades del DTO. El codigo viaja como string para
        // conservar los ceros a la izquierda; la contrasena no se recorta.
        body: <String, dynamic>{
          'email': email.trim(),
          'code': code,
          'newPassword': newPassword,
        },
      );

      PasswordRecoveryAcknowledgementModel.fromJson(response.data);
    } on HttpStatusException catch (error) {
      throw _translateResetFailure(error);
    }
  }

  DataException _translateRequestFailure(HttpStatusException error) {
    switch (error.statusCode) {
      case 400:
        // Depende solo del body (formato o largo del email), no de la cuenta.
        return const ValidationException(
          'El servidor no aceptó ese correo. Revisa que esté bien escrito.',
        );
      case 429:
        return _rateLimited(error);
      default:
        return error;
    }
  }

  DataException _translateResetFailure(HttpStatusException error) {
    switch (error.statusCode) {
      case 400:
        final message = error.message.trim();
        if (message == _invalidCodeMessage) {
          return const InvalidRecoveryCodeException(
            'El código es incorrecto o venció.',
          );
        }

        if (message == _samePasswordMessage) {
          // Solo llega con el codigo correcto, que sigue sirviendo.
          return const ValidationException(
            'La contraseña nueva debe ser distinta de la actual. Elige otra: '
            'el código sigue sirviendo.',
          );
        }

        // Validacion del body: no se uso el codigo ni se conto un intento.
        return const ValidationException(
          'El servidor rechazó los datos. Revisa que el código tenga 6 '
          'dígitos y que la contraseña tenga entre 6 y 50 caracteres, con '
          'una mayúscula, una minúscula y un número o símbolo.',
        );
      case 429:
        return _rateLimited(error);
      default:
        return error;
    }
  }

  HttpStatusException _rateLimited(HttpStatusException error) {
    return HttpStatusException(
      statusCode: 429,
      message: 'Demasiados intentos.',
      retryAfter: error.retryAfter,
    );
  }
}
