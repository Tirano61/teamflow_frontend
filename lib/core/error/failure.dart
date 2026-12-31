abstract class Failure {
  const Failure(this.message);

  final String message;
}

class UnknownFailure extends Failure {
  const UnknownFailure([super.message = 'Ha ocurrido un error inesperado.']);
}

class NetworkFailure extends Failure {
  const NetworkFailure([
    super.message = 'No se pudo establecer conexión con el servidor.',
  ]);
}

class ServerFailure extends Failure {
  const ServerFailure({
    required this.statusCode,
    required String message,
    this.retryAfter,
  }) : super(message);

  final int statusCode;

  /// Espera indicada por el backend en un 429 (`Retry-After`), si se conoce.
  final Duration? retryAfter;
}

class ParsingFailure extends Failure {
  const ParsingFailure([
    super.message = 'No se pudo interpretar la respuesta del servidor.',
  ]);
}

class ValidationFailure extends Failure {
  const ValidationFailure([
    super.message = 'Los datos enviados no son válidos.',
  ]);
}

/// El email ya pertenece a una cuenta (`POST /auth/register`).
class EmailAlreadyRegisteredFailure extends ValidationFailure {
  const EmailAlreadyRegisteredFailure([
    super.message = 'Ese correo ya está registrado. Inicia sesión con él.',
  ]);
}

/// El codigo de recuperacion no sirvio (`POST /auth/password-recovery/reset`).
/// No informa la causa: el backend tampoco la distingue.
class InvalidRecoveryCodeFailure extends ValidationFailure {
  const InvalidRecoveryCodeFailure([
    super.message = 'El código es incorrecto o venció.',
  ]);
}

/// La app genero una clave de idempotencia invalida. Reintentar no sirve.
class InvalidIdempotencyKeyFailure extends ValidationFailure {
  const InvalidIdempotencyKeyFailure([
    super.message = 'No se pudo enviar por un error interno de la aplicación.',
  ]);
}

/// La clave del envio ya identifica otra solicitud: no se puede reintentar.
class IdempotencyConflictFailure extends Failure {
  const IdempotencyConflictFailure([
    super.message =
        'El servidor ya registró este envío con otro contenido. '
        'No se volverá a enviar.',
  ]);
}

/// El envio se habia guardado y despues se elimino: no se reenvia.
class SentMessageDeletedFailure extends Failure {
  const SentMessageDeletedFailure([
    super.message =
        'El mensaje se había enviado y después se eliminó. '
        'No se volverá a enviar.',
  ]);
}

class SessionRequiredFailure extends Failure {
  const SessionRequiredFailure([
    super.message = 'Sesión no iniciada. Inicia sesión para continuar.',
  ]);
}

class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure([
    super.message =
        'Tu sesión expiró o no es válida. Inicia sesión nuevamente.',
  ]);
}

/// Habia una sesion guardada del formato anterior (JWT sin expiracion), que
/// no se puede convertir en una sesion nueva sin las credenciales del
/// usuario. Ya se descarto.
class SessionUpgradeRequiredFailure extends Failure {
  const SessionUpgradeRequiredFailure([
    super.message =
        'Actualizamos la seguridad de las sesiones. '
        'Inicia sesión nuevamente.',
  ]);
}

class PermissionDeniedFailure extends Failure {
  const PermissionDeniedFailure([
    super.message =
        'No tienes permiso para realizar esta acción o tu acceso cambió.',
  ]);
}

/// No hay una organizacion activa en el contexto multiempresa.
class OrganizationRequiredFailure extends Failure {
  const OrganizationRequiredFailure([
    super.message =
        'No hay una organización activa seleccionada. '
        'Selecciona una organización para continuar.',
  ]);
}
