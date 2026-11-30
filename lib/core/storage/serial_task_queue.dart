import 'dart:async';

/// Ejecuta tareas asincronas de a una, en el orden en que se pidieron.
///
/// Una tarea que falla no bloquea a las siguientes: su error se propaga solo a
/// quien la pidio.
class SerialTaskQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() task) {
    final completer = Completer<T>();

    _tail = _tail.then((_) async {
      try {
        completer.complete(await task());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }
}
