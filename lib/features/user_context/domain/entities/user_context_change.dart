import '../../../memberships/domain/entities/membership_role.dart';
import 'user_context.dart';
import 'user_organization.dart';

/// Que cambio para la organizacion activa entre dos `/me/context`.
///
/// Lo usa la actualizacion en segundo plano del contexto para decidir que
/// avisar y si el Workspace abierto puede seguir en pantalla. Solo describe
/// hechos: los textos y la navegacion los deciden la capa de presentacion y el
/// listener central de la app.
class UserContextChange {
  const UserContextChange._({
    this.lostOrganization,
    this.replacementOrganization,
    this.roleChangedOrganization,
    this.previousRole = '',
    this.permissionsReduced = false,
  });

  static const UserContextChange none = UserContextChange._();

  /// Organizacion activa que dejo de aparecer en el contexto (membership
  /// suspendida, abandonada o eliminada, u organizacion eliminada).
  final UserOrganization? lostOrganization;

  /// Organizacion que quedo activa en lugar de [lostOrganization] segun las
  /// reglas de seleccion (por ejemplo, la unica que le queda al usuario).
  final UserOrganization? replacementOrganization;

  /// Organizacion activa (la misma de antes) cuyo rol cambio.
  final UserOrganization? roleChangedOrganization;

  /// Rol anterior en [roleChangedOrganization].
  final String previousRole;

  /// El rol nuevo perdio al menos una capacidad que el anterior tenia: las
  /// pantallas abiertas pueden mostrar datos o acciones que ya no corresponden.
  final bool permissionsReduced;

  bool get lostActiveOrganization => lostOrganization != null;

  bool get roleChanged => roleChangedOrganization != null;

  /// Compara la organizacion activa antes y despues de aplicar un contexto.
  ///
  /// Sin organizacion activa previa no hay nada que comparar: entrar a una
  /// organizacion desde el selector o el onboarding no es una perdida.
  static UserContextChange between({
    required UserContext? previousContext,
    required String previousActiveOrganizationId,
    required UserContext currentContext,
    required String currentActiveOrganizationId,
  }) {
    final previousId = previousActiveOrganizationId.trim();
    if (previousContext == null || previousId.isEmpty) {
      return none;
    }

    final before = _find(previousContext, previousId);
    final after = _find(currentContext, previousId);

    if (after == null) {
      return UserContextChange._(
        lostOrganization:
            before ??
            UserOrganization(id: previousId, name: '', slug: '', role: ''),
        replacementOrganization: _find(
          currentContext,
          currentActiveOrganizationId.trim(),
        ),
      );
    }

    final previousRole = _normalize(before?.role ?? '');
    final currentRole = _normalize(after.role);
    if (before == null || previousRole == currentRole) {
      return none;
    }

    return UserContextChange._(
      roleChangedOrganization: after,
      previousRole: before.role,
      permissionsReduced: _losesCapability(from: previousRole, to: currentRole),
    );
  }

  static UserOrganization? _find(UserContext context, String organizationId) {
    if (organizationId.isEmpty) {
      return null;
    }

    for (final organization in context.organizations) {
      if (organization.id == organizationId) {
        return organization;
      }
    }

    return null;
  }

  static String _normalize(String role) => role.trim().toUpperCase();

  /// Capacidades visibles que dependen del rol (las mismas reglas que usan
  /// las pantallas). Si el rol anterior tenia alguna que el nuevo no tiene,
  /// el Workspace abierto pudo cargar datos o acciones de un rol mayor.
  static bool _losesCapability({required String from, required String to}) {
    final checks = <bool Function(String)>[
      MembershipRole.canManageMembers,
      MembershipRole.canManageCatalogs,
      MembershipRole.canManageDiscussions,
      MembershipRole.canDeleteOrganization,
    ];

    return checks.any((check) => check(from) && !check(to));
  }
}
