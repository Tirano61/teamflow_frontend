import 'package:flutter/foundation.dart';

/// Configuracion del backend de TeamFlow.
///
/// La URL base sale de `--dart-define=API_BASE_URL=<origen>/api/v1`:
/// - Debug y profile: si falta, se usa [localDevelopmentApiBaseUrl]
///   (backend local en el puerto 3000).
/// - Release (builds distribuibles): es obligatoria, debe usar HTTPS y no
///   puede apuntar a la maquina local. No hay URL de produccion por defecto:
///   una build sin configurar no se conecta a ningun backend y muestra un
///   error de configuracion (ver `main.dart`).
class NetworkConfig {
  const NetworkConfig({required this.baseUrl, this.defaultHeaders = const {}});

  final String baseUrl;
  final Map<String, String> defaultHeaders;

  static const String apiBaseUrlDefine = 'API_BASE_URL';
  static const String localDevelopmentApiBaseUrl =
      'http://localhost:3000/api/v1';

  /// Lanza [NetworkConfigException] si `API_BASE_URL` falta en una build
  /// release o no es valida.
  factory NetworkConfig.fromEnvironment() {
    return NetworkConfig(
      baseUrl: resolveApiBaseUrl(
        configuredValue: const String.fromEnvironment(apiBaseUrlDefine),
        isReleaseBuild: kReleaseMode,
      ),
      defaultHeaders: const {'Accept': 'application/json'},
    );
  }

  static String resolveApiBaseUrl({
    required String configuredValue,
    required bool isReleaseBuild,
  }) {
    final value = configuredValue.trim();

    if (value.isEmpty) {
      if (isReleaseBuild) {
        throw const NetworkConfigException(
          'Esta build no tiene configurada la URL del backend. '
          'Compilala con --dart-define=API_BASE_URL=https://<servidor>/api/v1.',
        );
      }
      return localDevelopmentApiBaseUrl;
    }

    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const NetworkConfigException(
        'API_BASE_URL no es una URL http o https absoluta '
        '(ejemplo: https://<servidor>/api/v1).',
      );
    }

    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const NetworkConfigException(
        'API_BASE_URL no puede incluir credenciales, query ni fragmento.',
      );
    }

    if (isReleaseBuild) {
      if (uri.scheme != 'https') {
        throw const NetworkConfigException(
          'En una build release API_BASE_URL debe usar HTTPS.',
        );
      }
      if (_isLocalMachineHost(uri.host)) {
        throw const NetworkConfigException(
          'En una build release API_BASE_URL no puede apuntar a la maquina '
          'local (localhost, loopback o el host del emulador).',
        );
      }
    }

    return value;
  }

  static bool _isLocalMachineHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'localhost' ||
        normalized.endsWith('.localhost') ||
        normalized.startsWith('127.') ||
        normalized == '::1' ||
        normalized == '0.0.0.0' ||
        // Alias del host en los emuladores de Android y Genymotion.
        normalized == '10.0.2.2' ||
        normalized == '10.0.3.2';
  }
}

/// `API_BASE_URL` falta en una build release o no es valida.
class NetworkConfigException implements Exception {
  const NetworkConfigException(this.message);

  final String message;

  @override
  String toString() => 'NetworkConfigException: $message';
}

// Desarrollo local: flutter run (sin defines) -> http://localhost:3000/api/v1
// Dispositivo fisico o tunel: --dart-define=API_BASE_URL=https://<tunel>/api/v1
// Build distribuible: --dart-define=API_BASE_URL=https://<servidor>/api/v1
