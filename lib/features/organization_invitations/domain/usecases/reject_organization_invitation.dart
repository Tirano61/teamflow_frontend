import '../../../../core/error/result.dart';
import '../entities/rejected_invitation.dart';
import '../repositories/organization_invitation_repository.dart';

class RejectOrganizationInvitation {
  const RejectOrganizationInvitation(this._repository);

  final OrganizationInvitationRepository _repository;

  /// Rechaza la invitacion pendiente identificada por [token].
  ///
  /// Quien llama debe actualizar `/me/context` despues, tanto si sale bien
  /// como si falla: la lista de invitaciones pendientes nunca se da por
  /// buena sin el backend.
  Future<Result<RejectedInvitation>> call({required String token}) {
    return _repository.rejectInvitation(token: token);
  }
}
