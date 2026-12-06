import '../../domain/entities/organization.dart';

/// Estado del renombrado de la organizacion activa.
enum OrganizationRenameStatus { idle, saving, success, failure }

/// Por que fallo el ultimo intento. Decide que hace la UI despues.
enum OrganizationRenameFailureKind {
  none,

  /// Nombre invalido (validacion local o 400). No se escribio nada.
  validation,

  /// 403 o sin organizacion activa: el usuario ya no es OWNER, su membership
  /// no esta activa o la organizacion ya no esta disponible. No se escribio
  /// nada; hay que actualizar el contexto.
  permissionDenied,

  /// Red, timeout, 5xx o respuesta ilegible: el nombre pudo haberse guardado.
  /// No se reintenta solo; hay que actualizar el contexto para ver el real.
  uncertain,

  /// La sesion dejo de ser valida: lo resuelve el flujo de sesion.
  sessionLost,

  /// Otro error conocido que no cambio nada (por ejemplo, 429).
  other,
}

class OrganizationRenameState {
  const OrganizationRenameState({
    this.status = OrganizationRenameStatus.idle,
    this.renamedOrganization,
    this.failureKind = OrganizationRenameFailureKind.none,
    this.errorMessage = '',
  });

  final OrganizationRenameStatus status;

  /// Organizacion que confirmo el backend en el ultimo exito.
  final Organization? renamedOrganization;

  final OrganizationRenameFailureKind failureKind;
  final String errorMessage;

  /// Hay un `PATCH` en curso: bloquea el doble submit y el cierre del
  /// formulario.
  bool get isSaving => status == OrganizationRenameStatus.saving;

  OrganizationRenameState copyWith({
    OrganizationRenameStatus? status,
    Organization? renamedOrganization,
    OrganizationRenameFailureKind? failureKind,
    String? errorMessage,
  }) {
    return OrganizationRenameState(
      status: status ?? this.status,
      renamedOrganization: renamedOrganization ?? this.renamedOrganization,
      failureKind: failureKind ?? this.failureKind,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}
