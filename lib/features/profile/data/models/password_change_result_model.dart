import '../../../../core/error/exceptions.dart';
import '../../domain/entities/password_change_result.dart';

/// Respuesta 200 de `POST /me/password`:
/// `{ "ok": true, "message": "...", "revokedSessions": 2 }`.
///
/// El `message` del backend (en ingles) no se muestra: la UI usa su propio
/// texto.
class PasswordChangeResultModel {
  const PasswordChangeResultModel({required this.revokedSessions});

  final int revokedSessions;

  factory PasswordChangeResultModel.fromJson(Map<String, dynamic> json) {
    final revokedSessions = json['revokedSessions'];
    if (json['ok'] != true || revokedSessions is! int) {
      throw const DataParsingException(
        'Formato inesperado en la respuesta del cambio de contraseña.',
      );
    }

    return PasswordChangeResultModel(revokedSessions: revokedSessions);
  }

  PasswordChangeResult toEntity() {
    return PasswordChangeResult(revokedSessions: revokedSessions);
  }
}
