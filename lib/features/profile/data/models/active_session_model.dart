import '../../../../core/error/exceptions.dart';
import '../../domain/entities/active_session.dart';

/// Elemento de `GET /auth/sessions`
/// (`teamflow_backend/docs/workspace-endpoints.md`):
/// `{ id, platform, label, createdAt, lastUsedAt, expiresAt,
/// absoluteExpiresAt, current }`, con fechas ISO-8601 en UTC y `label`
/// nullable.
class ActiveSessionModel {
  const ActiveSessionModel({
    required this.id,
    required this.platform,
    required this.label,
    required this.createdAt,
    required this.lastUsedAt,
    required this.expiresAt,
    required this.absoluteExpiresAt,
    required this.current,
  });

  final String id;
  final SessionPlatform platform;
  final String? label;
  final DateTime createdAt;
  final DateTime lastUsedAt;
  final DateTime expiresAt;
  final DateTime absoluteExpiresAt;
  final bool current;

  static const String _invalidFormatMessage =
      'Formato inesperado en el listado de sesiones.';

  factory ActiveSessionModel.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final platform = json['platform'];
    final label = json['label'];
    final current = json['current'];

    if (id is! String ||
        id.trim().isEmpty ||
        platform is! String ||
        (label != null && label is! String) ||
        current is! bool) {
      throw const DataParsingException(_invalidFormatMessage);
    }

    final trimmedLabel = (label as String?)?.trim();

    return ActiveSessionModel(
      id: id,
      platform: _parsePlatform(platform),
      label: trimmedLabel == null || trimmedLabel.isEmpty ? null : trimmedLabel,
      createdAt: _parseDate(json['createdAt']),
      lastUsedAt: _parseDate(json['lastUsedAt']),
      expiresAt: _parseDate(json['expiresAt']),
      absoluteExpiresAt: _parseDate(json['absoluteExpiresAt']),
      current: current,
    );
  }

  /// Valores de `auth_session_platform_enum`. Uno nuevo se muestra como
  /// desconocido en lugar de romper el listado.
  static SessionPlatform _parsePlatform(String value) {
    switch (value) {
      case 'ANDROID':
        return SessionPlatform.android;
      case 'IOS':
        return SessionPlatform.ios;
      case 'WEB':
        return SessionPlatform.web;
      default:
        return SessionPlatform.unknown;
    }
  }

  static DateTime _parseDate(Object? value) {
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed == null) {
      throw const DataParsingException(_invalidFormatMessage);
    }

    return parsed.toUtc();
  }

  ActiveSession toEntity() {
    return ActiveSession(
      id: id,
      platform: platform,
      label: label,
      createdAt: createdAt,
      lastUsedAt: lastUsedAt,
      expiresAt: expiresAt,
      absoluteExpiresAt: absoluteExpiresAt,
      isCurrent: current,
    );
  }
}
