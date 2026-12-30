import 'package:flutter/foundation.dart';

import '../organization/organization_context.dart';
import 'exceptions.dart';
import 'failure.dart';

Failure mapExceptionToFailure(Object error) {
  if (error is Failure) {
    return error;
  }

  // Debe evaluarse antes que ValidationException/DataException: es una
  // subclase de DataException con un significado propio para la app.
  if (error is OrganizationNotSelectedException) {
    return OrganizationRequiredFailure(error.message);
  }

  // Subclase de ValidationException: la UI de registro la distingue.
  if (error is EmailAlreadyRegisteredException) {
    return EmailAlreadyRegisteredFailure(error.message);
  }

  // Subclase de ValidationException: la recuperacion de contrasena la
  // distingue para ofrecer otro codigo.
  if (error is InvalidRecoveryCodeException) {
    return InvalidRecoveryCodeFailure(error.message);
  }

  // Subclase de ValidationException. En estos tres casos el texto del backend
  // es tecnico y esta en ingles: se usa el de la Failure.
  if (error is InvalidIdempotencyKeyException) {
    return const InvalidIdempotencyKeyFailure();
  }

  if (error is IdempotencyConflictException) {
    return const IdempotencyConflictFailure();
  }

  if (error is SentMessageDeletedException) {
    return const SentMessageDeletedFailure();
  }

  if (error is ValidationException) {
    return ValidationFailure(error.message);
  }

  if (error is SessionNotStartedException) {
    return SessionRequiredFailure(error.message);
  }

  if (error is UnauthorizedSessionException) {
    return UnauthorizedFailure(error.message);
  }

  if (error is PermissionDeniedException) {
    return PermissionDeniedFailure(error.message);
  }

  if (error is NetworkException) {
    return NetworkFailure(error.message);
  }

  if (error is HttpStatusException) {
    if (error.statusCode == 401) {
      return UnauthorizedFailure(error.message);
    }

    if (error.statusCode == 403) {
      return PermissionDeniedFailure(error.message);
    }

    return ServerFailure(
      statusCode: error.statusCode,
      message: error.message,
      retryAfter: error.retryAfter,
    );
  }

  if (error is DataParsingException) {
    // El detalle (campo faltante, tipo inesperado) es para quien desarrolla.
    _debugLog(error);
    return const ParsingFailure();
  }

  _debugLog(error);
  return const UnknownFailure();
}

void _debugLog(Object error) {
  if (kDebugMode) {
    debugPrint('[ERROR] ${error.runtimeType}: $error');
  }
}
