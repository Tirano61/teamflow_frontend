import '../repositories/auth_repository.dart';

/// Reintenta revocar en el backend las sesiones que se cerraron sin conexion.
class RetryPendingSessionRevocations {
  const RetryPendingSessionRevocations(this._repository);

  final AuthRepository _repository;

  Future<void> call() {
    return _repository.retryPendingSessionRevocations();
  }
}
