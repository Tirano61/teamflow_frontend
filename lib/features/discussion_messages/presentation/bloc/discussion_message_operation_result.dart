import '../../../../core/error/failure.dart';
import 'discussion_message_event.dart';

enum DiscussionMessageOperationOutcome {
  /// El backend confirmo la operacion.
  confirmed,

  /// La operacion fallo.
  rejected,

  /// Envio sin confirmacion: el backend pudo haber guardado el mensaje.
  uncertain,
}

/// Resultado de una operacion concreta sobre los mensajes.
///
/// Cada operacion informa el suyo, asi el error de una (por ejemplo cargar
/// mas mensajes) no se confunde con el resultado de otra que estaba en curso
/// (por ejemplo un envio). [request] es el mismo evento que la inicio: quien
/// lo despacho lo reconoce con `identical`.
class DiscussionMessageOperationResult {
  const DiscussionMessageOperationResult.confirmed(this.request)
    : outcome = DiscussionMessageOperationOutcome.confirmed,
      message = '';

  const DiscussionMessageOperationResult.rejected(this.request, this.message)
    : outcome = DiscussionMessageOperationOutcome.rejected;

  const DiscussionMessageOperationResult.uncertain(this.request, this.message)
    : outcome = DiscussionMessageOperationOutcome.uncertain;

  /// Resultado de un envio (texto o adjunto) que termino con [failure].
  factory DiscussionMessageOperationResult.sendFailure(
    DiscussionMessageEvent request,
    Failure failure,
  ) {
    return _isDefinitiveRejection(failure)
        ? DiscussionMessageOperationResult.rejected(request, failure.message)
        : DiscussionMessageOperationResult.uncertain(request, failure.message);
  }

  final DiscussionMessageEvent request;
  final DiscussionMessageOperationOutcome outcome;

  /// Detalle del fallo; vacio si la operacion se confirmo.
  final String message;

  bool get isConfirmed =>
      outcome == DiscussionMessageOperationOutcome.confirmed;

  bool get isUncertain =>
      outcome == DiscussionMessageOperationOutcome.uncertain;

  /// Solo es definitivo el rechazo que el backend respondio con un 4xx o el
  /// que ocurrio antes de enviar la request. Un corte, un timeout, un 5xx o
  /// una respuesta ilegible pueden llegar despues de guardar el mensaje.
  static bool _isDefinitiveRejection(Failure failure) {
    if (failure is ServerFailure) {
      return failure.statusCode < 500;
    }

    return failure is ValidationFailure ||
        failure is SessionRequiredFailure ||
        failure is UnauthorizedFailure ||
        failure is PermissionDeniedFailure ||
        failure is OrganizationRequiredFailure;
  }
}
