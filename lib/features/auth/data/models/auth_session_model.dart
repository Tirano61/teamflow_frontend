import '../../../../core/error/exceptions.dart';
import '../../domain/entities/auth_session.dart';
import '../../domain/entities/auth_user.dart';
import 'session_credentials_model.dart';

/// Sesion autenticada: identidad del usuario + credenciales de la sesion.
///
/// Se construye con la respuesta de `POST /auth/session/login`:
/// `{ id, email, fullName, roles, accessToken, accessTokenExpiresAt,
///    refreshToken, refreshTokenExpiresAt, sessionId }`.
///
/// [toString] nunca incluye los tokens.
class AuthSessionModel {
  const AuthSessionModel({
    required this.id,
    required this.email,
    required this.fullName,
    required this.roles,
    required this.credentials,
  });

  /// Version del formato guardado por [toStorageJson]. El formato anterior
  /// (JWT de `POST /auth/login`) no tenia version y vivia en otro almacen.
  static const int storageVersion = 2;

  final String id;
  final String email;
  final String fullName;

  /// Roles globales del usuario (no son roles de organizacion).
  final List<String> roles;

  final SessionCredentialsModel credentials;

  String get sessionId => credentials.sessionId;

  factory AuthSessionModel.fromSessionLoginJson(
    Map<String, dynamic> json, {
    DateTime? receivedAt,
  }) {
    return AuthSessionModel(
      id: _requireString(json, 'id'),
      email: _requireString(json, 'email'),
      fullName: _requireString(json, 'fullName'),
      roles: _readRoles(json['roles']),
      credentials: SessionCredentialsModel.fromJson(
        json,
        receivedAt: receivedAt,
      ),
    );
  }

  factory AuthSessionModel.fromStorageJson(Map<String, dynamic> json) {
    final user = json['user'];
    final credentials = json['credentials'];
    if (json['version'] != storageVersion ||
        user is! Map<String, dynamic> ||
        credentials is! Map<String, dynamic>) {
      throw const DataParsingException(
        'No se pudo recuperar la sesion local almacenada.',
      );
    }

    return AuthSessionModel(
      id: _requireString(user, 'id'),
      email: _requireString(user, 'email'),
      fullName: _requireString(user, 'fullName'),
      roles: _readRoles(user['roles']),
      credentials: SessionCredentialsModel.fromStorageJson(credentials),
    );
  }

  Map<String, dynamic> toStorageJson() {
    return <String, dynamic>{
      'version': storageVersion,
      'user': <String, dynamic>{
        'id': id,
        'email': email,
        'fullName': fullName,
        'roles': roles,
      },
      'credentials': credentials.toStorageJson(),
    };
  }

  /// La misma sesion con las credenciales de un refresh. El `sessionId` no
  /// cambia al renovar; si cambiara, las credenciales no son de esta sesion.
  AuthSessionModel withCredentials(SessionCredentialsModel renewed) {
    if (renewed.sessionId != credentials.sessionId) {
      throw const DataParsingException(
        'La renovacion devolvio credenciales de otra sesion.',
      );
    }

    return AuthSessionModel(
      id: id,
      email: email,
      fullName: fullName,
      roles: roles,
      credentials: renewed,
    );
  }

  AuthSession toEntity() {
    return AuthSession(
      sessionId: credentials.sessionId,
      user: AuthUser(id: id, email: email, fullName: fullName, roles: roles),
    );
  }

  static String _requireString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }

    throw DataParsingException('Respuesta de sesion invalida: falta $key.');
  }

  static List<String> _readRoles(Object? value) {
    if (value is! List) {
      return const <String>[];
    }

    return value
        .whereType<String>()
        .map((role) => role.trim())
        .where((role) => role.isNotEmpty)
        .toList(growable: false);
  }

  @override
  String toString() =>
      'AuthSessionModel(userId: $id, sessionId: ${credentials.sessionId})';
}
