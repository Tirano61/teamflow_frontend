import 'dart:convert';

import '../../../../core/error/exceptions.dart';

/// Credenciales de una sesion: respuesta de `POST /auth/refresh` y parte de la
/// de `POST /auth/session/login`.
///
/// Contrato del backend (Prompt 38):
/// `accessToken`, `accessTokenExpiresAt` (ISO-8601 UTC), `refreshToken`,
/// `refreshTokenExpiresAt` (ISO-8601 UTC, vencimiento por inactividad) y
/// `sessionId`.
///
/// [toString] nunca incluye los tokens.
class SessionCredentialsModel {
  const SessionCredentialsModel({
    required this.accessToken,
    required this.accessTokenExpiresAt,
    required this.accessTokenLocalExpiresAt,
    required this.refreshToken,
    required this.refreshTokenExpiresAt,
    required this.sessionId,
  });

  final String accessToken;

  /// `exp` del Access Token segun el reloj del backend.
  final DateTime accessTokenExpiresAt;

  /// Vencimiento del Access Token medido con el reloj de este dispositivo:
  /// hora local de recepcion + vida del token (`exp - iat`, ambos del
  /// backend). No depende de que el reloj local coincida con el del backend,
  /// solo de que no se lo cambie mientras el token esta vigente.
  final DateTime accessTokenLocalExpiresAt;

  final String refreshToken;

  /// Vencimiento por inactividad de la sesion (reloj del backend). Es
  /// informativo: si el Refresh Token sigue sirviendo lo decide el backend.
  final DateTime refreshTokenExpiresAt;

  final String sessionId;

  /// Credenciales recien recibidas del backend.
  ///
  /// [receivedAt] es la hora local de recepcion (por defecto, ahora).
  factory SessionCredentialsModel.fromJson(
    Map<String, dynamic> json, {
    DateTime? receivedAt,
  }) {
    final accessToken = _requireString(json, 'accessToken');
    final accessTokenExpiresAt = _requireDate(json, 'accessTokenExpiresAt');
    final localNow = receivedAt ?? DateTime.now();

    return SessionCredentialsModel(
      accessToken: accessToken,
      accessTokenExpiresAt: accessTokenExpiresAt,
      accessTokenLocalExpiresAt: localNow.add(
        _accessTokenLifetime(accessToken, accessTokenExpiresAt, localNow),
      ),
      refreshToken: _requireString(json, 'refreshToken'),
      refreshTokenExpiresAt: _requireDate(json, 'refreshTokenExpiresAt'),
      sessionId: _requireString(json, 'sessionId'),
    );
  }

  /// Credenciales guardadas por [toStorageJson].
  factory SessionCredentialsModel.fromStorageJson(Map<String, dynamic> json) {
    final localExpiresAt = json['accessTokenLocalExpiresAt'];
    if (localExpiresAt is! int) {
      throw const DataParsingException(
        'No se pudo recuperar la sesion local almacenada.',
      );
    }

    return SessionCredentialsModel(
      accessToken: _requireString(json, 'accessToken'),
      accessTokenExpiresAt: _requireDate(json, 'accessTokenExpiresAt'),
      accessTokenLocalExpiresAt: DateTime.fromMillisecondsSinceEpoch(
        localExpiresAt,
      ),
      refreshToken: _requireString(json, 'refreshToken'),
      refreshTokenExpiresAt: _requireDate(json, 'refreshTokenExpiresAt'),
      sessionId: _requireString(json, 'sessionId'),
    );
  }

  Map<String, dynamic> toStorageJson() {
    return <String, dynamic>{
      'accessToken': accessToken,
      'accessTokenExpiresAt': accessTokenExpiresAt.toUtc().toIso8601String(),
      'accessTokenLocalExpiresAt':
          accessTokenLocalExpiresAt.millisecondsSinceEpoch,
      'refreshToken': refreshToken,
      'refreshTokenExpiresAt': refreshTokenExpiresAt.toUtc().toIso8601String(),
      'sessionId': sessionId,
    };
  }

  /// Vida del Access Token: `exp - iat` de sus claims (sin verificar la firma:
  /// solo se usa para decidir cuando renovarlo). Si no se pueden leer, se usa
  /// `accessTokenExpiresAt` contra el reloj local.
  static Duration _accessTokenLifetime(
    String accessToken,
    DateTime accessTokenExpiresAt,
    DateTime localNow,
  ) {
    final claims = _readJwtClaims(accessToken);
    final issuedAt = claims?['iat'];
    final expiresAt = claims?['exp'];
    if (issuedAt is int && expiresAt is int && expiresAt > issuedAt) {
      return Duration(seconds: expiresAt - issuedAt);
    }

    final remaining = accessTokenExpiresAt.difference(localNow);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// Claim `sid` de un Access Token de sesion (sin verificar la firma), o
  /// `null` si no lo tiene. Sirve para saber si una request rechazada se envio
  /// con un token de la sesion actual.
  static String? sessionIdOfAccessToken(String accessToken) {
    final sessionId = _readJwtClaims(accessToken)?['sid'];
    return sessionId is String && sessionId.isNotEmpty ? sessionId : null;
  }

  static Map<String, dynamic>? _readJwtClaims(String token) {
    final parts = token.split('.');
    if (parts.length != 3) {
      return null;
    }

    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static String _requireString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }

    throw DataParsingException('Respuesta de sesion invalida: falta $key.');
  }

  static DateTime _requireDate(Map<String, dynamic> json, String key) {
    final value = json[key];
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed != null) {
      return parsed.toUtc();
    }

    throw DataParsingException('Respuesta de sesion invalida: falta $key.');
  }

  @override
  String toString() =>
      'SessionCredentialsModel(sessionId: $sessionId, '
      'accessTokenExpiresAt: $accessTokenExpiresAt)';
}
