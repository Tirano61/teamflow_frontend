import '../../../../core/error/exceptions.dart';
import '../../domain/entities/invitation_status.dart';
import '../../domain/entities/rejected_invitation.dart';

/// Respuesta `201` de `POST /organization-invitations/{token}/reject`
/// (`RejectedInvitationResponse` en el backend):
///
/// ```json
/// { "invitationId": "...", "organizationId": "...", "status": "REJECTED" }
/// ```
class RejectedInvitationModel {
  const RejectedInvitationModel({
    required this.invitationId,
    required this.organizationId,
    required this.status,
  });

  final String invitationId;
  final String organizationId;
  final InvitationStatus status;

  factory RejectedInvitationModel.fromJson(Map<String, dynamic> json) {
    final invitationId = json['invitationId']?.toString().trim() ?? '';
    final organizationId = json['organizationId']?.toString().trim() ?? '';
    final status = InvitationStatus.fromApiValue(json['status']?.toString());

    // Un 2xx sin estas propiedades no confirma el rechazo: se trata como
    // respuesta ilegible y el estado real lo resuelve `/me/context`.
    if (invitationId.isEmpty ||
        organizationId.isEmpty ||
        status != InvitationStatus.rejected) {
      throw const DataParsingException(
        'La respuesta del rechazo de la invitacion no tiene el formato '
        'esperado.',
      );
    }

    return RejectedInvitationModel(
      invitationId: invitationId,
      organizationId: organizationId,
      status: status,
    );
  }

  RejectedInvitation toEntity() {
    return RejectedInvitation(
      invitationId: invitationId,
      organizationId: organizationId,
      status: status,
    );
  }
}
