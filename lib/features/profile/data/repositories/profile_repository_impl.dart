import '../../../../core/error/failure_mapper.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/password_change_result.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import '../datasources/profile_remote_data_source.dart';

class ProfileRepositoryImpl implements ProfileRepository {
  ProfileRepositoryImpl({required ProfileRemoteDataSource remoteDataSource})
    : _remoteDataSource = remoteDataSource;

  final ProfileRemoteDataSource _remoteDataSource;

  @override
  Future<Result<UserProfile>> getProfile() async {
    try {
      final model = await _remoteDataSource.getProfile();
      return Success<UserProfile>(model.toEntity());
    } catch (error) {
      return FailureResult<UserProfile>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<UserProfile>> updateFullName(String fullName) async {
    try {
      final model = await _remoteDataSource.updateFullName(fullName);
      return Success<UserProfile>(model.toEntity());
    } catch (error) {
      return FailureResult<UserProfile>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<PasswordChangeResult>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final model = await _remoteDataSource.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return Success<PasswordChangeResult>(model.toEntity());
    } catch (error) {
      return FailureResult<PasswordChangeResult>(mapExceptionToFailure(error));
    }
  }
}
