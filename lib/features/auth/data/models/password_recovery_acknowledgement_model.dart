import '../../../../core/error/exceptions.dart';

/// Respuesta de `POST /auth/password-recovery/request` (202) y
/// `POST /auth/password-recovery/reset` (200):
/// `{ "ok": true, "message": "..." }`.
///
/// Las dos rutas responden solo eso: ninguna emite tokens, ids ni datos de la
/// cuenta, y este modelo no lee nada mas. El `message` del backend esta en
/// ingles y no se muestra: la UI usa sus propios textos.
class PasswordRecoveryAcknowledgementModel {
  const PasswordRecoveryAcknowledgementModel();

  /// Exige `ok: true`. Una respuesta 2xx sin esa confirmacion se trata como
  /// ilegible: quien la recibe no afirma nada sobre el resultado.
  factory PasswordRecoveryAcknowledgementModel.fromJson(Object? json) {
    if (json is Map<String, dynamic> && json['ok'] == true) {
      return const PasswordRecoveryAcknowledgementModel();
    }

    throw const DataParsingException(
      'Respuesta de recuperacion de contrasena invalida: falta ok.',
    );
  }
}
