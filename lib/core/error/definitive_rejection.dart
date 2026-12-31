import 'failure.dart';

/// `true` si [failure] prueba que la escritura no se aplico: el backend la
/// rechazo con un 4xx o fallo antes de salir. Un corte, un timeout, un 5xx o
/// una respuesta ilegible pueden llegar despues de que se haya guardado.
bool isDefinitiveRejection(Failure failure) {
  if (failure is ServerFailure) {
    return failure.statusCode < 500;
  }

  return failure is ValidationFailure ||
      failure is SessionRequiredFailure ||
      failure is UnauthorizedFailure ||
      failure is PermissionDeniedFailure ||
      failure is OrganizationRequiredFailure;
}
