import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../error/exceptions.dart';
import 'auth_token_provider.dart';
import 'network_config.dart';
import 'rest_client.dart';

/// Cliente HTTP de la API TeamFlow.
///
/// Centraliza la autenticacion de las rutas protegidas:
/// - inyecta el Access Token, que [AuthTokenProvider] renueva antes si esta
///   por vencer;
/// - ante un 401 pide una renovacion (compartida entre todas las requests que
///   la necesiten) y reintenta la request original **una sola vez**;
/// - si el token recien renovado tambien recibe 401, da la sesion por vencida.
///
/// Las rutas publicas de `/auth` (login, refresh, logout con Refresh Token)
/// nunca llevan Access Token ni disparan renovaciones: un 401 de
/// `POST /auth/refresh` lo interpreta quien lo llamo.
class HttpRestClient implements RestClient {
  HttpRestClient({
    required http.Client client,
    required NetworkConfig config,
    required AuthTokenProvider authTokenProvider,
  }) : _client = client,
       _config = config,
       _authTokenProvider = authTokenProvider,
       _baseUri = Uri.parse(config.baseUrl);

  final http.Client _client;
  final NetworkConfig _config;
  final AuthTokenProvider _authTokenProvider;
  final Uri _baseUri;
  static const Duration _requestTimeout = Duration(seconds: 15);

  /// Tope del limite de una subida. Node corta a los 5 minutos la request que
  /// no termino de recibir (`requestTimeout`): esperar mas no la salva.
  static const Duration _maxUploadTimeout = Duration(minutes: 5);

  /// Velocidad de subida mas baja que se contempla, en bytes por segundo.
  static const int _minUploadBytesPerSecond = 100 * 1024;

  static const String _sessionExpiredMessage =
      'Tu sesión expiró o no es válida. Inicia sesión nuevamente.';

  // Textos para el usuario. El detalle tecnico (URL, CORS, error del sistema)
  // queda solo en el log de depuracion.
  static const String _noConnectionMessage =
      'No hay conexión con el servidor. Revisa tu conexión';
  static const String _timeoutMessage =
      'El servidor tardó demasiado en responder. Revisa tu conexión';
  static const String _permissionDeniedMessage =
      'No tienes permiso para realizar esta acción o tu acceso cambió. '
      'Si crees que es un error, consulta con un administrador de la '
      'organización.';
  static const String _tooManyRequestsMessage =
      'Demasiados intentos. Espera unos minutos antes de volver a '
      'intentarlo.';
  static const String _unreadableResponseMessage =
      'Recibimos una respuesta inesperada del servidor.';

  @override
  Future<RestResponse<T>> get<T>(String path, {QueryParams? queryParameters}) {
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      isWrite: false,
      send: (uri, headers) => _getWithFreshConnection(uri, headers),
    );
  }

  @override
  Future<RestResponse<T>> post<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
    Map<String, String>? headers,
  }) {
    final encodedBody = _encodeBody(body);
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      send: (uri, clientHeaders) => _client.post(
        uri,
        headers: {...?headers, ...clientHeaders},
        body: encodedBody,
      ),
    );
  }

  @override
  Future<RestResponse<T>> postMultipart<T>(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required List<int> fileBytes,
    required String fileName,
    QueryParams? queryParameters,
    Map<String, String>? headers,
  }) {
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      timeout: _uploadTimeout(fileBytes.length),
      // Un `MultipartRequest` no se puede reenviar: cada intento arma uno
      // nuevo. El `Content-Type` (con el boundary) lo pone el propio request.
      send: (uri, clientHeaders) async {
        final request = http.MultipartRequest('POST', uri);
        request.headers.addAll(
          {...?headers, ...clientHeaders}..remove('Content-Type'),
        );
        request.fields.addAll(fields);
        request.files.add(
          http.MultipartFile.fromBytes(
            fileField,
            fileBytes,
            filename: fileName,
          ),
        );

        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      },
    );
  }

  @override
  Future<RestResponse<T>> put<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  }) {
    final encodedBody = _encodeBody(body);
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      send: (uri, headers) =>
          _client.put(uri, headers: headers, body: encodedBody),
    );
  }

  @override
  Future<RestResponse<T>> patch<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  }) {
    final encodedBody = _encodeBody(body);
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      send: (uri, headers) =>
          _client.patch(uri, headers: headers, body: encodedBody),
    );
  }

  @override
  Future<RestResponse<T>> delete<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  }) {
    final encodedBody = _encodeBody(body);
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      send: (uri, headers) =>
          _client.delete(uri, headers: headers, body: encodedBody),
    );
  }

  Future<RestResponse<T>> _execute<T>({
    required String path,
    required QueryParams? queryParameters,
    required Future<http.Response> Function(
      Uri uri,
      Map<String, String> headers,
    )
    send,
    bool isWrite = true,
    Duration timeout = _requestTimeout,
  }) async {
    final uri = _buildUri(path, queryParameters);

    if (!_requiresAuthentication(path)) {
      return _handleResponse<T>(
        await _transport(
          () => send(uri, _baseHeaders()),
          mayHaveBeenApplied: false,
          timeout: timeout,
        ),
        requiresAuth: false,
        mayHaveBeenApplied: false,
      );
    }

    final accessToken = await _resolveAccessToken();
    var response = await _transport(
      () => send(uri, _authenticatedHeaders(accessToken)),
      mayHaveBeenApplied: isWrite,
      timeout: timeout,
    );

    if (response.statusCode == 401) {
      response = await _retryAfterUnauthorized(
        rejectedAccessToken: accessToken,
        isWrite: isWrite,
        timeout: timeout,
        resend: (renewedAccessToken) =>
            send(uri, _authenticatedHeaders(renewedAccessToken)),
      );
    }

    return _handleResponse<T>(
      response,
      requiresAuth: true,
      mayHaveBeenApplied: isWrite,
    );
  }

  /// 401 de una ruta protegida: renueva (o reutiliza una renovacion ya hecha
  /// por otra request) y reintenta una sola vez.
  Future<http.Response> _retryAfterUnauthorized({
    required String rejectedAccessToken,
    required bool isWrite,
    required Duration timeout,
    required Future<http.Response> Function(String accessToken) resend,
  }) async {
    final renewal = await _authTokenProvider.renewRejectedAccessToken(
      rejectedAccessToken,
    );

    switch (renewal) {
      case AccessTokenRenewed(:final accessToken):
        final retried = await _transport(
          () => resend(accessToken),
          mayHaveBeenApplied: isWrite,
          timeout: timeout,
        );
        if (retried.statusCode == 401) {
          await _authTokenProvider.expireSession(accessToken);
          throw const UnauthorizedSessionException(_sessionExpiredMessage);
        }
        return retried;
      case AccessTokenRenewalRejected():
      case AccessTokenRenewalSuperseded():
        throw const UnauthorizedSessionException(_sessionExpiredMessage);
      case AccessTokenRenewalUnavailable(:final error):
        throw error;
    }
  }

  Future<String> _resolveAccessToken() async {
    final token = (await _authTokenProvider.getAccessToken())?.trim();
    if (token == null || token.isEmpty) {
      _authTokenProvider.notifySessionRequired();
      throw const SessionNotStartedException(
        'Sesión no iniciada. Inicia sesión para continuar.',
      );
    }

    return token;
  }

  /// Limite de una subida: el de cualquier request mas lo que tarda el archivo
  /// a [_minUploadBytesPerSecond]. Con uno chico queda casi igual.
  static Duration _uploadTimeout(int fileSizeBytes) {
    final timeout =
        _requestTimeout +
        Duration(seconds: fileSizeBytes ~/ _minUploadBytesPerSecond);
    return timeout < _maxUploadTimeout ? timeout : _maxUploadTimeout;
  }

  /// Repite una sola vez la lectura que salio por una conexion que el servidor
  /// ya habia cerrado por inactividad. Puede pasar aunque las conexiones se
  /// descarten antes (ver `createApiHttpClient`): por ejemplo, al volver a la
  /// app despues de tenerla en segundo plano.
  ///
  /// Solo para GET: una escritura pudo haberse aplicado. Un [SocketException]
  /// (servidor inaccesible, sin red) no se repite: se avisa enseguida. En Web
  /// las conexiones y estos reintentos los maneja el navegador.
  Future<http.Response> _getWithFreshConnection(
    Uri uri,
    Map<String, String> headers,
  ) async {
    try {
      return await _client.get(uri, headers: headers);
    } on http.ClientException catch (error) {
      if (kIsWeb || error is SocketException) {
        rethrow;
      }
      _debugLog('connection closed, retrying GET once: ${error.message}');
      return _client.get(uri, headers: headers);
    }
  }

  /// Envia la request y traduce los errores de transporte.
  ///
  /// [mayHaveBeenApplied]: la request es una escritura que el backend pudo
  /// haber procesado aunque no llegara la respuesta. Solo cambia el texto.
  Future<http.Response> _transport(
    Future<http.Response> Function() request, {
    required bool mayHaveBeenApplied,
    required Duration timeout,
  }) async {
    try {
      return await request().timeout(timeout);
    } on SocketException catch (error) {
      _debugLog('socket error: ${error.message}');
      throw NetworkException(
        _withNextStep(_noConnectionMessage, mayHaveBeenApplied),
      );
    } on http.ClientException catch (error) {
      _debugLog(
        'client error: ${error.message} (API_BASE_URL accesible y CORS?)',
      );
      throw NetworkException(
        _withNextStep(_noConnectionMessage, mayHaveBeenApplied),
      );
    } on TimeoutException {
      _debugLog('timeout: ${_baseUri.origin}');
      throw NetworkException(
        _withNextStep(_timeoutMessage, mayHaveBeenApplied),
      );
    }
  }

  /// Completa [problem] (sin punto final) con lo que conviene hacer. Ante una
  /// escritura de resultado incierto no se invita a repetirla sin revisar.
  static String _withNextStep(String problem, bool mayHaveBeenApplied) {
    return mayHaveBeenApplied
        ? '$problem. No pudimos confirmar si la operación se completó: '
              'compruébalo antes de volver a intentarlo.'
        : '$problem e inténtalo de nuevo.';
  }

  static String _serverErrorMessage(bool mayHaveBeenApplied) {
    return mayHaveBeenApplied
        ? 'El servidor tuvo un problema. No pudimos confirmar si la operación '
              'se completó: compruébalo antes de volver a intentarlo.'
        : 'El servidor no está disponible en este momento. Inténtalo de nuevo '
              'en unos instantes.';
  }

  RestResponse<T> _handleResponse<T>(
    http.Response response, {
    required bool requiresAuth,
    required bool mayHaveBeenApplied,
  }) {
    final statusCode = response.statusCode;

    // Un 5xx puede venir de un proxy con HTML en el body: se resuelve por el
    // estado, sin leerlo. Sigue siendo un resultado incierto, igual que antes.
    if (statusCode >= 500) {
      _debugLog('HTTP $statusCode');
      throw HttpStatusException(
        statusCode: statusCode,
        message: _serverErrorMessage(mayHaveBeenApplied),
        body: response.body,
      );
    }

    final Object? decoded;
    try {
      decoded = _decodeBody(response.body);
    } on FormatException catch (error) {
      // Un 4xx ilegible no se da por rechazo del backend: pudo responderlo un
      // intermediario. Se conserva como respuesta ilegible (incierta).
      _debugLog('unreadable response: HTTP $statusCode: ${error.message}');
      throw const DataParsingException(_unreadableResponseMessage);
    }

    if (statusCode < 200 || statusCode >= 300) {
      // El 401 de una ruta protegida ya se resolvio en `_execute`.
      if (requiresAuth && statusCode == 403) {
        // El 403 cubre rol insuficiente, membresia no activa y organizacion
        // sin acceso, sin un codigo que los distinga: no se adivina la causa.
        throw const PermissionDeniedException(_permissionDeniedMessage);
      }

      throw HttpStatusException(
        statusCode: statusCode,
        message: statusCode == 429
            ? _tooManyRequestsMessage
            : _resolveErrorMessage(decoded, statusCode),
        body: response.body,
        retryAfter: statusCode == 429
            ? _parseRetryAfter(response.headers['retry-after'])
            : null,
      );
    }

    return RestResponse<T>(data: decoded as T, statusCode: statusCode);
  }

  void _debugLog(String message) {
    if (kDebugMode) {
      debugPrint('[HTTP] $message');
    }
  }

  /// `Retry-After` en segundos, el formato que usa el backend. Una fecha HTTP
  /// o un valor ilegible se ignoran.
  Duration? _parseRetryAfter(String? value) {
    final seconds = int.tryParse(value?.trim() ?? '');
    if (seconds == null || seconds < 0) {
      return null;
    }

    return Duration(seconds: seconds);
  }

  Uri _buildUri(String path, QueryParams? queryParameters) {
    final normalizedBasePath = _baseUri.path.endsWith('/')
        ? _baseUri.path.substring(0, _baseUri.path.length - 1)
        : _baseUri.path;
    final trimmedBasePath = normalizedBasePath.startsWith('/')
        ? normalizedBasePath.substring(1)
        : normalizedBasePath;

    final trimmedPath = path.startsWith('/') ? path.substring(1) : path;

    final combinedPath = <String>[
      if (trimmedBasePath.isNotEmpty) trimmedBasePath,
      if (trimmedPath.isNotEmpty) trimmedPath,
    ].join('/');

    return _baseUri.replace(
      path: '/$combinedPath',
      queryParameters: _normalizeQueryParameters(queryParameters),
    );
  }

  Map<String, String> _baseHeaders() {
    return <String, String>{
      'Content-Type': 'application/json',
      ..._config.defaultHeaders,
    };
  }

  Map<String, String> _authenticatedHeaders(String accessToken) {
    return _baseHeaders()..['Authorization'] = 'Bearer $accessToken';
  }

  /// Rutas protegidas por JWT:
  /// - tenant: `/organizations/...`
  /// - globales: `/workspace/...`, `/me/...`, `/organization-invitations/...`,
  ///   `/users/...`
  /// - de `/auth`, solo las que exigen Access Token ([_protectedAuthPaths]).
  ///
  /// El resto de `/auth` es publico para el cliente: `POST /auth/login`,
  /// `POST /auth/session/login`, `POST /auth/refresh`, `POST /auth/logout`
  /// (Flutter lo llama solo con el Refresh Token en el body) y
  /// `POST /auth/password-recovery/*`. `auth` no es un
  /// prefijo protegido: el refresh nunca debe disparar otro refresh.
  bool _requiresAuthentication(String path) {
    final normalizedPath = path.trim().toLowerCase();
    final withoutLeadingSlash = normalizedPath.startsWith('/')
        ? normalizedPath.substring(1)
        : normalizedPath;

    bool matches(String prefix) =>
        withoutLeadingSlash == prefix ||
        withoutLeadingSlash.startsWith('$prefix/');

    return _protectedPrefixes.any(matches) || _protectedAuthPaths.any(matches);
  }

  static const List<String> _protectedPrefixes = <String>[
    'organizations',
    'organization-invitations',
    'users',
    'workspace',
    'me',
  ];

  /// Rutas de `/auth` que requieren Access Token. Flutter usa `auth/sessions`
  /// (listado y revocacion de sesiones propias, en `Mis sesiones`).
  static const List<String> _protectedAuthPaths = <String>[
    'auth/sessions',
    'auth/logout-all',
    'auth/validate',
  ];

  String? _encodeBody(Object? body) {
    if (body == null) {
      return null;
    }

    if (body is String) {
      return body;
    }

    return jsonEncode(body);
  }

  Object? _decodeBody(String body) {
    if (body.isEmpty) {
      return null;
    }

    return jsonDecode(body);
  }

  String _resolveErrorMessage(Object? decoded, int statusCode) {
    if (decoded is Map<String, dynamic>) {
      final value = decoded['message'] ?? decoded['error'] ?? decoded['detail'];
      final resolved = _resolveErrorValue(value);
      if (resolved != null) {
        return resolved;
      }
    }

    if (decoded is List) {
      final resolved = _resolveErrorValue(decoded);
      if (resolved != null) {
        return resolved;
      }
    }

    if (decoded is String && decoded.trim().isNotEmpty) {
      return decoded;
    }

    return 'No se pudo completar la solicitud (error $statusCode).';
  }

  String? _resolveErrorValue(Object? value) {
    if (value == null) {
      return null;
    }

    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    if (value is List) {
      final parts = value
          .map(_resolveErrorValue)
          .whereType<String>()
          .where((part) => part.trim().isNotEmpty)
          .toList(growable: false);

      if (parts.isEmpty) {
        return null;
      }

      return parts.join(' | ');
    }

    if (value is Map<String, dynamic>) {
      final nested = value['message'] ?? value['error'] ?? value['detail'];
      final resolvedNested = _resolveErrorValue(nested);
      if (resolvedNested != null) {
        return resolvedNested;
      }

      // Un objeto sin mensaje no se muestra crudo.
      return null;
    }

    final asString = value.toString().trim();
    return asString.isEmpty ? null : asString;
  }

  Map<String, String>? _normalizeQueryParameters(QueryParams? queryParameters) {
    if (queryParameters == null || queryParameters.isEmpty) {
      return null;
    }

    final map = <String, String>{};

    queryParameters.forEach((key, value) {
      if (value != null) {
        map[key] = value.toString();
      }
    });

    return map;
  }
}
