typedef QueryParams = Map<String, dynamic>;

class RestResponse<T> {
  const RestResponse({required this.data, required this.statusCode});

  final T data;
  final int statusCode;
}

abstract class RestClient {
  Future<RestResponse<T>> get<T>(String path, {QueryParams? queryParameters});

  /// [headers] se suma a los del cliente, sin poder reemplazarlos.
  Future<RestResponse<T>> post<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
    Map<String, String>? headers,
  });

  Future<RestResponse<T>> postMultipart<T>(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required List<int> fileBytes,
    required String fileName,
    QueryParams? queryParameters,
    Map<String, String>? headers,
  });

  Future<RestResponse<T>> put<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  });

  Future<RestResponse<T>> patch<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  });

  Future<RestResponse<T>> delete<T>(
    String path, {
    Object? body,
    QueryParams? queryParameters,
  });
}
