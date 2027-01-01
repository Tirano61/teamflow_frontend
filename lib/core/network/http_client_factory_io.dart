import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Tiempo que una conexion sin uso queda disponible para otra request.
///
/// Tiene que ser menor que el del servidor: Node anuncia 5 s
/// (`Keep-Alive: timeout=5`) y `HttpClient` las guarda 15 s por defecto. Si el
/// servidor cierra primero, una request puede salir por una conexion ya cerrada
/// y fallar aunque el servidor este disponible.
const Duration _idleConnectionTimeout = Duration(seconds: 3);

http.Client createApiHttpClient() {
  return IOClient(HttpClient()..idleTimeout = _idleConnectionTimeout);
}
