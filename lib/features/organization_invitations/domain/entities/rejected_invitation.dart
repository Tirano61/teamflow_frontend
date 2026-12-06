import 'invitation_status.dart';

/// Resultado de `POST /organization-invitations/{token}/reject`.
///
/// El backend devuelve solo la identidad de la invitacion y su nuevo estado:
/// ni el token ni datos de la organizacion o del invitador.
class RejectedInvitation {
  const RejectedInvitation({
    required this.invitationId,
    required this.organizationId,
    required this.status,
  });

  final String invitationId;
  final String organizationId;

  /// Siempre [InvitationStatus.rejected] en una respuesta valida.
  final InvitationStatus status;
}
