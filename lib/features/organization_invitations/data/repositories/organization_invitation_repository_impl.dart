import '../../../../core/error/failure_mapper.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/organization_invitation.dart';
import '../../domain/entities/organization_invitation_role.dart';
import '../../domain/entities/rejected_invitation.dart';
import '../../domain/repositories/organization_invitation_repository.dart';
import '../datasources/organization_invitation_remote_data_source.dart';

class OrganizationInvitationRepositoryImpl
    implements OrganizationInvitationRepository {
  OrganizationInvitationRepositoryImpl({
    required OrganizationInvitationRemoteDataSource remoteDataSource,
  }) : _remoteDataSource = remoteDataSource;

  final OrganizationInvitationRemoteDataSource _remoteDataSource;

  @override
  Future<Result<void>> acceptInvitation({required String token}) async {
    try {
      await _remoteDataSource.acceptInvitation(token: token);
      return const Success<void>(null);
    } catch (error) {
      return FailureResult<void>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<RejectedInvitation>> rejectInvitation({
    required String token,
  }) async {
    try {
      final model = await _remoteDataSource.rejectInvitation(token: token);
      return Success<RejectedInvitation>(model.toEntity());
    } catch (error) {
      return FailureResult<RejectedInvitation>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<void>> createInvitation({
    required String userId,
    required OrganizationInvitationRole role,
  }) async {
    try {
      await _remoteDataSource.createInvitation(userId: userId, role: role);
      return const Success<void>(null);
    } catch (error) {
      return FailureResult<void>(mapExceptionToFailure(error));
    }
  }

  @override
  Future<Result<List<OrganizationInvitation>>> getInvitations() async {
    try {
      final invitations = await _remoteDataSource.getInvitations();

      return Success<List<OrganizationInvitation>>(
        invitations.map((model) => model.toEntity()).toList(growable: false),
      );
    } catch (error) {
      return FailureResult<List<OrganizationInvitation>>(
        mapExceptionToFailure(error),
      );
    }
  }

  @override
  Future<Result<void>> cancelInvitation({required String invitationId}) async {
    try {
      await _remoteDataSource.cancelInvitation(invitationId: invitationId);
      return const Success<void>(null);
    } catch (error) {
      return FailureResult<void>(mapExceptionToFailure(error));
    }
  }
}
