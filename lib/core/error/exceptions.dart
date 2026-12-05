class DataException implements Exception {
  const DataException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NetworkException extends DataException {
  const NetworkException(super.message);
}

class HttpStatusException extends DataException {
  const HttpStatusException({
    required this.statusCode,
    required String message,
    this.body,
    this.retryAfter,
  }) : super(message);

  final int statusCode;
  final String? body;

  /// Header `Retry-After` (segundos) de un 429, si el cliente pudo leerlo. En
  /// Web solo es visible si el backend lo expone por CORS.
  final Duration? retryAfter;
}

class DataParsingException extends DataException {
  const DataParsingException(super.message);
}

class ValidationException extends DataException {
  const ValidationException(super.message);
}

/// `POST /auth/register` rechazo el email porque ya pertenece a una cuenta.
class EmailAlreadyRegisteredException extends ValidationException {
  const EmailAlreadyRegisteredException(super.message);
}

/// `POST /auth/password-recovery/reset` rechazo el codigo: unico rechazo del
/// backend para email inexistente, cuenta inactiva, codigo incorrecto,
/// vencido, usado, reemplazado, bloqueado o fallido (no distingue causas).
class InvalidRecoveryCodeException extends ValidationException {
  const InvalidRecoveryCodeException(super.message);
}

class SessionNotStartedException extends DataException {
  const SessionNotStartedException(super.message);
}

class UnauthorizedSessionException extends DataException {
  const UnauthorizedSessionException(super.message);
}

class PermissionDeniedException extends DataException {
  const PermissionDeniedException(super.message);
}
