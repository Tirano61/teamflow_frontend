import 'package:flutter/foundation.dart';

import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/network/rest_client.dart';
import '../models/auth_session_model.dart';
import '../models/session_credentials_model.dart';

/// Endpoints de sesion del backend (Prompt 38). Los tres son publicos para el
/// cliente HTTP: el login usa email y contrasena, y el refresh y el logout
/// usan el Refresh Token del body (no el Access Token).
abstract class AuthRemoteDataSource {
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
