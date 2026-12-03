import '../../../../core/error/failure.dart';

/// Textos para el usuario de los fallos del perfil.
///
/// El detalle tecnico del cliente HTTP (URL, CORS, `Failed to fetch`) y los
/// mensajes en ingles del backend no se muestran. Los mensajes de validacion
/// ya los tradujo el datasource.
class ProfileFailureMessages {
  const ProfileFailureMessages._();

  static const String network =
      'No hay conexión con el servidor. Revisa tu conexión e inténtalo de '
      'nuevo.';
  static const String server =
      'El servidor no está disponible en este momento. Inténtalo de nuevo en '
      'unos instantes.';
  static const String unexpectedResponse =
      'Recibimos una respuesta inesperada del servidor. Inténtalo de nuevo.';
  static const String sessionLost =
      'Tu sesión ya no es válida. Inicia sesión nuevamente.';
  static const String generic =
      'No se pudo completar la operación. Inténtalo de nuevo.';

  static String forFailure(Failure failure) {
    if (failure is ValidationFailure) {
      return failure.message;
    }

    if (failure is NetworkFailure) {
      return network;
    }

    if (failure is UnauthorizedFailure || failure is SessionRequiredFailure) {
      return sessionLost;
    }

    if (failure is ParsingFailure) {
      return unexpectedResponse;
    }

    if (failure is ServerFailure) {
      if (failure.statusCode == 429) {
        return rateLimited(failure.retryAfter);
      }

      if (failure.statusCode >= 500) {
        return server;
      }
    }

    return generic;
  }

  static String rateLimited(Duration? retryAfter) {
    const prefix = 'Demasiados intentos.';
    if (retryAfter == null || retryAfter <= Duration.zero) {
      return '$prefix Espera unos minutos antes de volver a intentarlo.';
    }

    return '$prefix Vuelve a intentarlo en ${describeWait(retryAfter)}.';
  }

  /// `45 segundos`, `1 minuto`, `13 minutos` (redondeado hacia arriba).
  static String describeWait(Duration wait) {
    if (wait.inSeconds < 60) {
      final seconds = wait.inSeconds < 1 ? 1 : wait.inSeconds;
      return seconds == 1 ? '1 segundo' : '$seconds segundos';
    }

    final minutes = (wait.inSeconds / 60).ceil();
    return minutes == 1 ? '1 minuto' : '$minutes minutos';
  }
}
