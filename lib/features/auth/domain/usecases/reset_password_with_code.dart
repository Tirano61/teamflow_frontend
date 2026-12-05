import '../../../../core/error/result.dart';
import '../repositories/password_recovery_repository.dart';

/// Cambia la contrasena con el codigo recibido por email
/// (`POST /auth/password-recovery/reset`).
///
/// No crea sesion ni guarda credenciales: despues de un `Success` el usuario
/// inicia sesion con la contrasena nueva desde el login, como siempre.
class ResetPasswordWithCode {
  const ResetPasswordWithCode(this._repository);

  final PasswordRecoveryRepository _repository;

  Future<Result<void>> call({
    required String email,
    required String code,
    required String newPassword,
  }) {
    return _repository.resetPassword(
      email: email,
      code: code,
      newPassword: newPassword,
    );
  }
}
