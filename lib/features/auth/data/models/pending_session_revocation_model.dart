import 'dart:convert';

/// Sesion cerrada localmente cuyo `POST /auth/logout` todavia no se confirmo
/// (sin conexion, 5xx, 429).
///
/// Guarda el Refresh Token porque es la unica credencial que permite revocar
/// la sesion aunque su Access Token haya vencido. Se persiste solo en
/// [CredentialStorage] (nunca en `SharedPreferences`) y nunca se usa para
/// pedir credenciales nuevas.
///
/// [toString] nunca incluye el token.
class PendingSessionRevocationModel {
  const PendingSessionRevocationModel({
    required this.refreshToken,
    required this.sessionId,
    required this.queuedAt,
  });

  final String refreshToken;
  final String sessionId;
  final DateTime queuedAt;

  static PendingSessionRevocationModel? tryFromStorageJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      return null;
    }

    final refreshToken = json['refreshToken'];
    final sessionId = json['sessionId'];
    final queuedAt = json['queuedAt'];
    if (refreshToken is! String ||
        refreshToken.isEmpty ||
        sessionId is! String ||
        queuedAt is! int) {
      return null;
    }

    return PendingSessionRevocationModel(
      refreshToken: refreshToken,
      sessionId: sessionId,
      queuedAt: DateTime.fromMillisecondsSinceEpoch(queuedAt),
    );
  }

  Map<String, dynamic> toStorageJson() {
    return <String, dynamic>{
      'refreshToken': refreshToken,
      'sessionId': sessionId,
      'queuedAt': queuedAt.millisecondsSinceEpoch,
    };
  }

  static List<PendingSessionRevocationModel> listFromStorage(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const <PendingSessionRevocationModel>[];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <PendingSessionRevocationModel>[];
      }

      return decoded
          .map(tryFromStorageJson)
          .whereType<PendingSessionRevocationModel>()
          .toList(growable: false);
    } on FormatException {
      return const <PendingSessionRevocationModel>[];
    }
  }

  static String listToStorage(List<PendingSessionRevocationModel> items) {
    return jsonEncode(
      items.map((item) => item.toStorageJson()).toList(growable: false),
    );
  }

  @override
  String toString() =>
      'PendingSessionRevocationModel(sessionId: $sessionId, queuedAt: $queuedAt)';
}
