import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/organization.dart';
import '../../domain/entities/organization_name_rules.dart';
import '../../domain/usecases/rename_organization.dart';
import 'organization_rename_event.dart';
import 'organization_rename_state.dart';

/// Renombrado de la organizacion activa (`PATCH /organizations/{id}`).
///
/// Solo reporta el resultado de la request: no conoce ningun
/// `organizationId` (lo resuelve el datasource contra `OrganizationContext`),
/// no navega y no guarda el nombre. La UI entrega el resultado a `AuthBloc`
/// (`AuthOrganizationRenamed`), que es la fuente de verdad de las
/// organizaciones del usuario.
///
/// Nunca reintenta: un timeout no significa que el nombre no se guardo.
///
/// Factory con alcance del formulario: se cierra con el y, si la pila se
/// reinicia (cambio de organizacion, perdida de permisos, logout), una
/// respuesta tardia ya no llega a ninguna pantalla.
class OrganizationRenameBloc
    extends Bloc<OrganizationRenameEvent, OrganizationRenameState> {
  OrganizationRenameBloc({required RenameOrganization renameOrganization})
    : _renameOrganization = renameOrganization,
      super(const OrganizationRenameState()) {
    on<OrganizationRenameSubmitted>(_onSubmitted);
  }

  final RenameOrganization _renameOrganization;

  Future<void> _onSubmitted(
    OrganizationRenameSubmitted event,
    Emitter<OrganizationRenameState> emit,
  ) async {
    // Un solo envio a la vez, y ninguno despues de un exito: el formulario se
    // cierra con el resultado.
    if (state.isSaving || state.status == OrganizationRenameStatus.success) {
      return;
    }

    final name = OrganizationNameRules.normalize(event.name);
    final validationError = OrganizationNameRules.validate(name);
    if (validationError != null) {
      emit(
        state.copyWith(
          status: OrganizationRenameStatus.failure,
          failureKind: OrganizationRenameFailureKind.validation,
          errorMessage: validationError,
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        status: OrganizationRenameStatus.saving,
        failureKind: OrganizationRenameFailureKind.none,
        errorMessage: '',
      ),
    );

    final result = await _renameOrganization(name: name);

    if (result is Success<Organization>) {
      emit(
        state.copyWith(
          status: OrganizationRenameStatus.success,
          renamedOrganization: result.data,
          failureKind: OrganizationRenameFailureKind.none,
          errorMessage: '',
        ),
      );
      return;
    }

    if (result is FailureResult<Organization>) {
      final failure = result.failure;
      final kind = _classify(failure);
      emit(
        state.copyWith(
          status: OrganizationRenameStatus.failure,
          failureKind: kind,
          errorMessage: _messageFor(kind, failure),
        ),
      );
    }
  }

  static OrganizationRenameFailureKind _classify(Failure failure) {
    if (failure is ValidationFailure) {
      return OrganizationRenameFailureKind.validation;
    }

    if (failure is PermissionDeniedFailure ||
        failure is OrganizationRequiredFailure) {
      return OrganizationRenameFailureKind.permissionDenied;
    }

    if (failure is UnauthorizedFailure || failure is SessionRequiredFailure) {
      return OrganizationRenameFailureKind.sessionLost;
    }

    if (failure is NetworkFailure || failure is ParsingFailure) {
      return OrganizationRenameFailureKind.uncertain;
    }

    if (failure is ServerFailure && failure.statusCode >= 500) {
      return OrganizationRenameFailureKind.uncertain;
    }

    // 429 y cualquier otro estado conocido: el backend respondio sin escribir.
    if (failure is ServerFailure) {
      return OrganizationRenameFailureKind.other;
    }

    return OrganizationRenameFailureKind.uncertain;
  }

  /// Texto para el usuario. El detalle tecnico del cliente HTTP (URL, CORS)
  /// no se muestra.
  static String _messageFor(
    OrganizationRenameFailureKind kind,
    Failure failure,
  ) {
    switch (kind) {
      case OrganizationRenameFailureKind.uncertain:
        return 'No pudimos confirmar si el nombre se guardo. Estamos '
            'actualizando tus organizaciones: revisa el nombre actual antes '
            'de volver a intentarlo.';
      case OrganizationRenameFailureKind.sessionLost:
        return '';
      case OrganizationRenameFailureKind.permissionDenied:
        if (failure is OrganizationRequiredFailure) {
          return 'No hay una organizacion activa. Vuelve a elegir una '
              'organizacion.';
        }
        return failure.message;
      case OrganizationRenameFailureKind.none:
      case OrganizationRenameFailureKind.validation:
      case OrganizationRenameFailureKind.other:
        return failure.message;
    }
  }
}
