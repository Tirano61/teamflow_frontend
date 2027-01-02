import 'package:http/http.dart' as http;

/// En Web las conexiones las administra el navegador.
http.Client createApiHttpClient() => http.Client();
