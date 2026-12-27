import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  static const String _sessionExpiredMessage =
      'Tu sesion expiro o no es valida. Inicia sesion nuevamente.';

  @override
  Future<RestResponse<T>> get<T>(String path, {QueryParams? queryParameters}) {
    return _execute<T>(
      path: path,
      queryParameters: queryParameters,
      send: (uri, headers) => _client.get(uri, headers: headers),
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
  }) async {
    final uri = _buildUri(path, queryParameters);

    if (!_requiresAuthentication(path)) {
      return _handleResponse<T>(
        await _transport(() => send(uri, _baseHeaders())),
        requiresAuth: false,
      );
    }

    final accessToken = await _resolveAccessToken();
    var response = await _transport(
      () => send(uri, _authenticatedHeaders(accessToken)),
    );

    if (response.statusCode == 401) {
      response = await _retryAfterUnauthorized(
        rejectedAccessToken: accessToken,
        resend: (renewedAccessToken) =>
            send(uri, _authenticatedHeaders(renewedAccessToken)),
      );
    }

    return _handleResponse<T>(response, requiresAuth: true);
  }

  /// 401 de una ruta protegida: renueva (o reutiliza una renovacion ya hecha
  /// por otra request) y reintenta una sola vez.
  Future<http.Response> _retryAfterUnauthorized({
    required String rejectedAccessToken,
    required Future<http.Response> Function(String accessToken) resend,
  }) async {
    final renewal = await _authTokenProvider.renewRejectedAccessToken(
      rejectedAccessToken,
    );

    switch (renewal) {
      case AccessTokenRenewed(:final accessToken):
        final retried = await _transport(() => resend(accessToken));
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
        'Sesion no iniciada. Inicia sesion para continuar.',
      );
    }

    return token;
  }

  /// Envia la request y traduce los errores de transporte.
  Future<http.Response> _transport(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(_requestTimeout);
    } on SocketException catch (error) {
      throw NetworkException(
        'No se pudo conectar con el servidor: ${error.message}',
      );
    } on http.ClientException catch (error) {
      throw NetworkException(
        'Error de cliente HTTP: ${error.message}. '
        'Verifica que API_BASE_URL sea accesible por HTTPS y que CORS permita este origen.',
      );
    } on TimeoutException {
      throw NetworkException(
        'Timeout al conectar con ${_baseUri.toString()}. '
        'Revisa disponibilidad del backend y CORS.',
      );
    }
  }

  RestResponse<T> _handleResponse<T>(
    http.Response response, {
    required bool requiresAuth,
  }) {
    final Object? decoded;
    try {
      decoded = _decodeBody(response.body);
    } on FormatException catch (error) {
      throw DataParsingException(
        'Respuesta con formato invalido: ${error.message}',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // El 401 de una ruta protegida ya se resolvio en `_execute`.
      if (requiresAuth && response.statusCode == 403) {
        throw const PermissionDeniedException(
          'Permisos insuficientes para esta accion. Se requiere rol developer.',
        );
      }

      throw HttpStatusException(
        statusCode: response.statusCode,
        message: _resolveErrorMessage(decoded, response.statusCode),
        body: response.body,
        retryAfter: response.statusCode == 429
            ? _parseRetryAfter(response.headers['retry-after'])
            : null,
      );
    }

    return RestResponse<T>(data: decoded as T, statusCode: response.statusCode);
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

    return 'La solicitud HTTP fallo con estado $statusCode.';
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

      final asString = value.toString().trim();
      return asString.isEmpty ? null : asString;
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
