# TeamFlow

TeamFlow Flutter frontend (Android, iOS y Web).

## Proyecto independiente

TeamFlow se extrajo de una aplicacion anterior que sigue funcionando en su propio servidor de DigitalOcean. Ese servidor y sus dominios pertenecen a la aplicacion anterior: TeamFlow no los usa y ninguna build de TeamFlow debe apuntar a ellos. Desde el Prompt 43 el codigo no tiene ninguna URL de esa aplicacion como valor por defecto.

El backend de TeamFlow (`teamflow_backend`) se desplegara en Render. Todavia no tiene una URL publica definitiva.

## Configuracion del backend (`API_BASE_URL`)

La URL base de la API se pasa al compilar o ejecutar con `--dart-define=API_BASE_URL=<origen>/api/v1`. La resuelve `NetworkConfig` ([lib/core/network/network_config.dart](lib/core/network/network_config.dart)).

| Build | Sin `API_BASE_URL` | Con `API_BASE_URL` |
|---|---|---|
| Debug y profile (`flutter run`) | `http://localhost:3000/api/v1` (backend local) | La URL indicada (`http` o `https`) |
| Release (`flutter build ... --release`, builds distribuibles) | No arranca: muestra "Configuracion incompleta" y no hace ninguna request | La URL indicada, solo `https` y sin apuntar a la maquina local |

Reglas para cualquier valor: URL absoluta `http` o `https` con host, sin credenciales, query ni fragmento. En release ademas se rechazan `localhost`, `127.x`, `::1`, `0.0.0.0` y los alias del host de los emuladores (`10.0.2.2`, `10.0.3.2`). Una configuracion invalida muestra la pantalla "Configuracion incompleta" con el motivo, sin inicializar Firebase, dependencias ni BLoCs: una build mal configurada no se conecta a ningun backend.

### Desarrollo local

- Web o escritorio contra el backend local: `flutter run -d chrome` (usa `http://localhost:3000/api/v1`). El origen de Flutter Web debe estar permitido en el CORS del backend (`src/config/cors.config.ts`).
- Dispositivo fisico o emulador Android: el `localhost` del dispositivo no es la PC, y Android bloquea HTTP sin cifrar. Usar un dev tunnel HTTPS del puerto 3000: `flutter run --dart-define=API_BASE_URL=https://<tunel>-3000.brs.devtunnels.ms/api/v1`.
- VS Code: [.vscode/launch.json](.vscode/launch.json) tiene "Flutter Debug (Tunnel local)" y "Flutter Debug (API por prompt)", que pide la URL al iniciar.

`USE_LOCAL_API` ya no existe: usar `API_BASE_URL`.

### Builds distribuibles

Toda build release (APK/AAB, IPA o Web) debe compilarse con la URL HTTPS del backend que corresponda:

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://<servidor>/api/v1
flutter build web --release --dart-define=API_BASE_URL=https://<servidor>/api/v1
```

Hasta que exista el servicio de Render no hay una URL de produccion: no inventar una ni usar la del servidor de DigitalOcean.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
