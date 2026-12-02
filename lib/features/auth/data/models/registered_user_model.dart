import '../../../../core/error/exceptions.dart';
import '../../domain/entities/auth_user.dart';

/// Usuario recien creado por `POST /auth/register`.
///
/// Respuesta 201 del backend:
/// `{ id, email, fullName, isActive, roles, created_at, updated_at }`.
///
/// El registro **no emite credenciales**: la respuesta no trae Access Token ni
/// Refresh Token, y este modelo no lee ni guarda ninguno. Para usar la API el
/// usuario inicia sesion despues con `POST /auth/session/login`.
class RegisteredUserModel {
  const RegisteredUserModel({
    required this.id,
    required this.email,
    required this.fullName,
    required this.roles,
  });

  final String id;

  /// Email tal como lo guardo el backend (normalizado: minusculas, sin
  /// espacios exteriores).
  final String email;
  final String fullName;

  /// Roles globales del usuario (no son roles de organizacion).
  final List<String> roles;

  factory RegisteredUserModel.fromJson(Map<String, dynamic> json) {
    return RegisteredUserModel(
      id: _requireString(json, 'id'),
      email: _requireString(json, 'email'),
      fullName: _requireString(json, 'fullName'),
      roles: _readRoles(json['roles']),
    );
  }

  AuthUser toEntity() {
    return AuthUser(id: id, email: email, fullName: fullName, roles: roles);
  }

  static String _requireString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }

    throw DataParsingException('Respuesta de registro invalida: falta $key.');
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
  String toString() => 'RegisteredUserModel(userId: $id)';
}
