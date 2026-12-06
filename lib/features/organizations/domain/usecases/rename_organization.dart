import '../../../../core/error/result.dart';
import '../entities/organization.dart';
import '../repositories/organization_repository.dart';

class RenameOrganization {
  const RenameOrganization(this._repository);

  final OrganizationRepository _repository;

  /// Renombra la organizacion activa. Devuelve la organizacion tal como la
  /// confirmo el backend (mismo `id` y `slug`, `name` nuevo).
  ///
  /// Quien llama debe aplicar el resultado a traves de `AuthBloc` (unica
  /// fuente de verdad de las organizaciones del usuario), nunca guardarlo por
  /// su cuenta.
  Future<Result<Organization>> call({required String name}) {
    return _repository.renameActiveOrganization(name: name);
  }
}
