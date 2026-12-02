import 'package:flutter/foundation.dart';

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../models/auth_session_model.dart';
import '../models/registered_user_model.dart';
import '../models/session_credentials_model.dart';

/// Endpoints publicos de `/auth`. Ninguno lleva Access Token: el registro y el
/// login usan email y contrasena, y el refresh y el logout usan el Refresh
/// Token del body.
abstract class AuthRemoteDataSource {
  /// `POST /auth/register`. Crea la cuenta y devuelve el usuario creado, sin
  /// credenciales: no inicia sesion.
  ///
  /// Errores traducidos (los mensajes del backend no se muestran):
  /// - 400 `Email is already registered` -> [EmailAlreadyRegisteredException].
  /// - 400 de validacion -> [ValidationException].
  /// - 429 y el resto de los estados -> [HttpStatusException] con su
  ///   `statusCode`, para que la UI distinga los fallos temporales.
  /// - 5xx, sin conexion o timeout: el resultado es incierto (la cuenta pudo
  ///   haberse creado). La UI no afirma que no se creo.
  Future<RegisteredUserModel> register({
    required String fullName,
    required String email,
    required String password,
  });

  /// `POST /auth/session/login`.
  Future<AuthSessionModel> loginWithSession({
    required String email,
    required String password,
  });

  /// `POST /auth/refresh`. Lanza [HttpStatusException] 401 si el Refresh
  /// Token no sirve (inexistente, ya usado, sesion revocada o vencida, usuario
  /// inactivo: el backend no distingue los casos).
  Future<SessionCredentialsModel> refresh({required String refreshToken});

  /// `POST /auth/logout` solo con el Refresh Token: revoca su sesion aunque el
  /// Access Token haya vencido. Idempotente.
  Future<void> revokeSession({required String refreshToken});
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl({required RestClient restClient})
    : _restClient = restClient;

  final RestClient _restClient;

  /// Mensaje exacto del 400 por email duplicado
  /// (`teamflow_backend/docs/workspace-endpoints.md`, `POST /auth/register`).
  /// El 400 de validacion trae un array de mensajes, asi que no se confunden.
  static const String _emailAlreadyRegisteredMessage =
      'Email is already registered';

  @override
  Future<RegisteredUserModel> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final response = await _restClient.post<Object?>(
        ApiEndpoints.authRegister,
        // Solo las tres propiedades del DTO: el backend rechaza las extra.
        body: <String, dynamic>{
          'email': email.trim(),
          'password': password,
          'fullName': fullName.trim(),
        },
      );

      return RegisteredUserModel.fromJson(_requireObject(response.data));
    } on HttpStatusException catch (error) {
      throw _translateRegisterFailure(error);
    }
  }

  @override
  Future<AuthSessionModel> loginWithSession({
    required String email,
    required String password,
  }) async {
    final response = await _restClient.post<Object?>(
      ApiEndpoints.authSessionLogin,
      body: <String, dynamic>{
        'email': email.trim(),
        'password': password,
        // Solo la plataforma: el backend no pide identificadores de hardware
        // y la etiqueta es opcional.
        'device': <String, dynamic>{'platform': _sessionPlatform},
      },
    );

    return AuthSessionModel.fromSessionLoginJson(_requireObject(response.data));
  }

  @override
  Future<SessionCredentialsModel> refresh({
    required String refreshToken,
  }) async {
    final response = await _restClient.post<Object?>(
      ApiEndpoints.authRefresh,
      body: <String, dynamic>{'refreshToken': refreshToken},
    );

    return SessionCredentialsModel.fromJson(_requireObject(response.data));
  }

  @override
  Future<void> revokeSession({required String refreshToken}) async {
    await _restClient.post<Object?>(
      ApiEndpoints.authLogout,
      body: <String, dynamic>{'refreshToken': refreshToken},
    );
  }

  /// Traduce los errores documentados de `POST /auth/register`. Los mensajes
  /// del backend estan en ingles y no se muestran tal cual.
  DataException _translateRegisterFailure(HttpStatusException error) {
    if (error.statusCode == 400) {
      if (error.message == _emailAlreadyRegisteredMessage) {
        return const EmailAlreadyRegisteredException(
          'Ese correo ya está registrado. Inicia sesión con él o usa otro '
          'correo.',
        );
      }

      return const ValidationException(
        'El servidor rechazó los datos. Revisa el correo, el nombre y que la '
        'contraseña tenga entre 6 y 50 caracteres, con mayúscula, minúscula y '
        'un número o símbolo.',
      );
    }

    if (error.statusCode == 429) {
      return const HttpStatusException(
        statusCode: 429,
        message:
            'Demasiados intentos de registro desde esta red. Espera unos '
            'minutos y vuelve a intentarlo.',
      );
    }

    // Un 5xx no garantiza que el usuario no se haya guardado: el mensaje no
    // lo afirma (la UI lo muestra como resultado incierto).
    if (error.statusCode >= 500) {
      return HttpStatusException(
        statusCode: error.statusCode,
        message:
            'El servidor no pudo confirmar el registro (error '
            '${error.statusCode}).',
      );
    }

    return HttpStatusException(
      statusCode: error.statusCode,
      message: 'No se pudo crear la cuenta (error ${error.statusCode}).',
    );
  }

  Map<String, dynamic> _requireObject(Object? data) {
    if (data is Map<String, dynamic>) {
      return data;
    }

    throw const DataParsingException(
      'Formato de sesion invalido: se esperaba un objeto JSON.',
    );
  }

  /// `device.platform` de `POST /auth/session/login` (`ANDROID`, `IOS`, `WEB`
  /// o `UNKNOWN`). Es informativo: el backend no lo verifica.
  static String get _sessionPlatform {
    if (kIsWeb) {
      return 'WEB';
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'ANDROID';
      case TargetPlatform.iOS:
        return 'IOS';
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return 'UNKNOWN';
    }
  }
}
