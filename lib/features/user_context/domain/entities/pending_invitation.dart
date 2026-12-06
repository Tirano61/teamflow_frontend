/// Invitacion pendiente de respuesta por el usuario autenticado.
///
/// Se acepta o se rechaza con su [token] desde `PendingInvitationsSection`.
class PendingInvitation {
  const PendingInvitation({
    required this.invitationId,
    required this.organizationId,
    required this.organizationName,
    required this.organizationSlug,
    required this.role,
    required this.token,
    this.expiresAt,
  });

  final String invitationId;
  final String organizationId;
  final String organizationName;
  final String organizationSlug;
  final String role;
  final String token;
  final DateTime? expiresAt;
}
