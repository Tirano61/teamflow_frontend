import '../error/exceptions.dart';

const String idempotencyKeyHeader = 'Idempotency-Key';

/// Rechazos propios de la idempotencia. El backend nombra el header en los
/// tres mensajes; cualquier otro 400, 409 o 410 no se reinterpreta.
DataException? idempotencyExceptionFrom(HttpStatusException error) {
  if (!error.message.contains(idempotencyKeyHeader)) {
    return null;
  }

  return switch (error.statusCode) {
    400 => InvalidIdempotencyKeyException(error.message),
    409 => IdempotencyConflictException(error.message),
    410 => SentMessageDeletedException(error.message),
    _ => null,
  };
}
