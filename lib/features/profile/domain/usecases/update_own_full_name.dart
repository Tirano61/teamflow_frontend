import '../../../../core/error/result.dart';
import '../entities/user_profile.dart';
import '../repositories/profile_repository.dart';
import '../validation/profile_rules.dart';

class UpdateOwnFullName {
  const UpdateOwnFullName(this._repository);

  final ProfileRepository _repository;

  /// Envia el nombre sin espacios exteriores, igual que lo guarda el backend.
  Future<Result<UserProfile>> call(String fullName) {
    return _repository.updateFullName(ProfileRules.normalizeFullName(fullName));
  }
}
