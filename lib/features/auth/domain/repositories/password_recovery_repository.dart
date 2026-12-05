import '../../../../core/error/result.dart';

/// Recuperacion de una cuenta cuya contrasena se olvido.
///
/// No toca la sesion local ni el almacenamiento de credenciales: funciona sin
/// sesion, no emite tokens y no llama a `POST /auth/logout`. El backend ya
/// revoca todas las sesiones del usuario al confirmar el reset.
abstract class PasswordRecoveryRepository {
  /// Pide un codigo por email. `Success` solo dice que el backend acepto la
  /// solicitud (202 generico), no que la cuenta exista ni que el correo salga.
  Future<Result<void>> requestCode({required String email});

  /// Cambia la contrasena con el codigo recibido. `Success` es el 200 del
  /// backend.
  Future<Result<void>> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  });
}
