import '../repositories/auth_repository.dart';

/// Primer paso del logout: deja persistida la revocacion de la sesion actual
/// antes de los pasos que pueden demorar.
class RecordLogoutIntent {
  const RecordLogoutIntent(this._repository);

  final AuthRepository _repository;

  Future<void> call() {
    return _repository.recordLogoutIntent();
  }
}
