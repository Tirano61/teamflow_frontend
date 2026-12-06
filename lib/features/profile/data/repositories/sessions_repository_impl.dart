import '../../../../core/error/failure_mapper.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/active_session.dart';
import '../../domain/repositories/sessions_repository.dart';
import '../datasources/sessions_remote_data_source.dart';

class SessionsRepositoryImpl implements SessionsRepository {
  SessionsRepositoryImpl({required SessionsRemoteDataSource remoteDataSource})
    : _remoteDataSource = remoteDataSource;

  final SessionsRemoteDataSource _remoteDataSource;

  @override
  Future<Result<List<ActiveSession>>> getActiveSessions() async {
    try {
      final models = await _remoteDataSource.getActiveSessions();
      return Success<List<ActiveSession>>(
        models.map((model) => model.toEntity()).toList(growable: false),
      );
    } catch (error) {
      return FailureResult<List<ActiveSession>>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<void>> revokeSession(String sessionId) async {
    try {
      await _remoteDataSource.revokeSession(sessionId);
      return const Success<void>(null);
    } catch (error) {
      return FailureResult<void>(mapExceptionToFailure(error));
    }
  }
}
