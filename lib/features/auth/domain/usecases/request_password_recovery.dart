import '../../../../core/error/result.dart';
import '../repositories/password_recovery_repository.dart';

/// Pide un codigo de recuperacion para [email]
/// (`POST /auth/password-recovery/request`). No inicia sesion.
class RequestPasswordRecovery {
  const RequestPasswordRecovery(this._repository);

  final PasswordRecoveryRepository _repository;

  Future<Result<void>> call({required String email}) {
    return _repository.requestCode(email: email);
  }
}
