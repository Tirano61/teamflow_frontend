# Sesiones de autenticacion en Flutter

Como el cliente Flutter crea cuentas y usa las sesiones del backend (Access Token de 15 minutos + Refresh Token rotativo). El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, secciones "Auth" (`POST /auth/register`), "Sesiones (Access Token + Refresh Token)", "Sesiones y FCM" y "Rate limiting de autenticacion".

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `CredentialStorage` | `lib/core/storage/credential_storage*.dart` | Unico punto que persiste credenciales. Implementacion por plataforma (ver "Almacenamiento"). Exclusion entre pestanas (`synchronized`) y aviso de cambios hechos por otra pestana (`externalChanges`). |
| `AuthLocalDataSource` | `lib/features/auth/data/datasources/auth_local_data_source.dart` | Lee y guarda la sesion (una sola clave, JSON versionado) y las revocaciones pendientes. Detecta y borra la sesion del formato anterior. |
| `AuthRemoteDataSource` | `lib/features/auth/data/datasources/auth_remote_data_source.dart` | `POST /auth/register`, `POST /auth/session/login`, `POST /auth/refresh`, `POST /auth/logout` (solo con `refreshToken`). |
| `AuthSessionManager` | `lib/features/auth/data/session/auth_session_manager.dart` | Duena de la sesion en memoria. Es el `AuthTokenProvider` del cliente HTTP: renovacion proactiva, reactiva y compartida. |
| `SessionRevocationQueue` | `lib/features/auth/data/session/session_revocation_queue.dart` | Revoca en segundo plano sesiones ya cerradas localmente; persiste las que fallan y las reintenta. |
| `HttpRestClient` | `lib/core/network/http_rest_client.dart` | Inyecta el Access Token, ante un 401 pide una renovacion y reintenta **una vez**. |
| `AuthBloc` | `lib/features/auth/presentation/bloc/auth_bloc.dart` | Arranque, login, logout y reaccion a las senales de sesion. No ve tokens: `AuthSession` solo tiene `sessionId` y el usuario. |
| `RegistrationBloc` | `lib/features/auth/presentation/bloc/registration_bloc.dart` | Registro de cuentas (`RegisterUseCase`). Factory, vive con la ruta `/register`. No autentica ni toca `AuthBloc`. |
| `RegistrationRules` | `lib/features/auth/domain/validation/registration_rules.dart` | Validaciones del formulario, copiadas de `CreateUserDto` del backend. |
| `PasswordRecoveryBloc` | `lib/features/auth/presentation/bloc/password_recovery_bloc.dart` | Recuperacion de contrasena por email (`/auth/password-recovery/*`). Factory, vive con la ruta `/password-recovery`. No crea sesiones ni toca `AuthBloc`. Ver `docs/password-recovery.md`. |
| `ChangeOwnPassword` | `lib/features/profile/domain/usecases/change_own_password.dart` | Cambio de la contrasena propia (`POST /me/password`). Al confirmarse cierra la sesion local con `AuthRepository.endSessionRevokedByPasswordChange`. Ver `docs/profile.md`. |

## Registro

Pantalla `RegisterPage` (ruta `/register`), abierta desde "Crear cuenta" en el login. Con una sesion activa la ruta resuelve igual que `/login` (destino posterior al login) y no ofrece registrarse.

1. Formulario: nombre completo, correo, contrasena y confirmacion, con mostrar/ocultar contrasena. Los errores por campo aparecen despues del primer intento de envio.
2. Reglas (iguales a `CreateUserDto`; el backend decide):
   - `fullName`: obligatorio. Se envia recortado.
   - `email`: obligatorio y con formato `algo@dominio.tld`. El backend valida con `@IsEmail()`, mas estricto, y normaliza (minusculas, sin espacios exteriores).
   - `password`: 6 a 50 caracteres contados como `isLength` de validator.js, y el mismo patron `@Matches`: mayuscula, minuscula y un numero o un simbolo. No se recorta.
   - Confirmacion: igual a la contrasena (solo cliente).
3. `POST /auth/register` con `{ email, password, fullName }` (el backend rechaza propiedades extra). Ruta publica: no lleva Access Token.
4. Respuesta 201: el usuario creado (`id`, `email`, `fullName`, `isActive`, `roles`, fechas). **No trae Access Token ni Refresh Token** y Flutter no guarda nada: ni sesion, ni contrasena, ni el usuario.
5. Confirmacion "Cuenta creada" y vuelta al login con el email precargado (resultado de la ruta). El usuario inicia sesion con `POST /auth/session/login` como cualquier otro; desde ahi sigue el onboarding existente (`AuthGatePage`: sin organizacion -> crear organizacion o aceptar invitacion; una -> Workspace; varias -> seleccion).

Envios duplicados: `RegistrationBloc` ignora envios mientras hay uno en curso o despues de crear la cuenta; el boton y los campos se deshabilitan durante la request y no se puede salir de la pantalla hasta que termine (dura como maximo el timeout de 15 s del cliente HTTP). Nunca reintenta solo.

Errores:

| Caso | Respuesta | UI |
| --- | --- | --- |
| Correo ya registrado | 400 `Email is already registered` (mensaje exacto del contrato) | Aviso con "Ir a iniciar sesion" (precarga el correo). |
| Datos invalidos | 400 con `message` array | "El servidor rechazo los datos..." con las reglas. No se muestran los mensajes en ingles. |
| Rate limiting (`signup`: 10/min y 30/h por IP) | 429 | "Demasiados intentos de registro desde esta red...". |
| Error del servidor, sin conexion, timeout, respuesta ilegible | Cualquier 5xx (500 incluido: el usuario pudo guardarse antes del error), `NetworkException` o `DataParsingException` | **Resultado incierto**: "No pudimos confirmar si tu cuenta se creo...". Ofrece "Ir a iniciar sesion" para comprobarlo; si no puede entrar, el usuario reenvia a mano y, si la cuenta ya existia, el backend responde que el correo esta registrado (no se crea otra). |

Logs: el registro no escribe logs. El evento `RegistrationSubmitted` lleva la contrasena solo en memoria y su `toString` no muestra campos; `RegisteredUserModel.toString` solo muestra el id.

## Recuperacion de contrasena

Enlace `¿Olvidaste tu contrasena?` en el login. Flujo publico, sin sesion ni organizacion: pide un codigo por email y cambia la contrasena con el. No crea sesion, no guarda tokens y no llama a `POST /auth/logout` (el backend revoca todas las sesiones al confirmar). Detalle completo en `docs/password-recovery.md`.

## Login

1. `POST /auth/session/login` con `email`, `password` y `device.platform` (`ANDROID`, `IOS`, `WEB`; `UNKNOWN` en escritorio). No se envia `device.label` ni identificadores de hardware. La contrasena no se guarda.
2. La respuesta (`id`, `email`, `fullName`, `roles`, `accessToken`, `accessTokenExpiresAt`, `refreshToken`, `refreshTokenExpiresAt`, `sessionId`) se guarda completa en `CredentialStorage` antes de usarla.
3. `/me/context`, seleccion de organizacion y navegacion siguen igual que antes (`AuthBloc`, `ActiveOrganizationResolver`, `PostAuthDestinationResolver`). Como se mantiene al dia ese contexto mientras la app esta abierta: [user-context.md](user-context.md).
4. Se reintentan en segundo plano las revocaciones pendientes de sesiones anteriores.

La sesion es del usuario, no de una organizacion: cambiar de organizacion no crea sesion ni renueva tokens.

## Almacenamiento

| Plataforma | Mecanismo | Notas |
| --- | --- | --- |
| Android | `flutter_secure_storage` 10 (AES-GCM, clave envuelta por RSA-OAEP del Android Keystore) | Si los datos no se pueden descifrar (por ejemplo, un backup restaurado en otro equipo) se borran y hay que iniciar sesion. |
| iOS | Keychain, `first_unlock_this_device` | No se sincroniza a otros dispositivos. El Keychain sobrevive a la desinstalacion: una marca en `SharedPreferences` (`auth_credentials_initialized`) detecta una instalacion nueva y descarta credenciales viejas. |
| Web | `window.localStorage` | **No es almacenamiento seguro.** Ver "Limitaciones Web". |

Claves: `teamflow.auth.session` (sesion, version 2) y `teamflow.auth.pendingRevocations`. `SharedPreferences` no guarda ningun token; solo la marca de instalacion y la organizacion activa (`active_organization_id`), como antes. `flutter_secure_storage` 11 no se puede usar todavia: su dependencia `win32 ^6` choca con `file_picker ^10`.

## Migracion desde el JWT anterior

La sesion anterior vivia en `SharedPreferences` (`auth_session_json`: JWT sin expiracion de `POST /auth/login`). Al arrancar:

- Si esa clave existe se borra. No se intenta convertir en una sesion nueva (no hay Refresh Token ni contrasena).
- La app muestra el login con el aviso "Actualizamos la seguridad de las sesiones. Inicia sesion nuevamente.".
- Se conserva la organizacion activa preferida: se vuelve a validar contra `/me/context` despues del login.
- El token FCM registrado con ese JWT (`user_devices.session_id = NULL`) se revoca en Firebase, como en un logout que no pudo desregistrarlo. Al iniciar sesion se registra un token nuevo, asociado a la sesion.

## Renovacion

**Proactiva**: antes de cada request protegida, si al Access Token le quedan menos de 60 segundos se renueva primero.

- El vencimiento se mide con la vida del token (`exp - iat`, ambos del backend) contada desde la hora local de recepcion, no comparando la hora del backend con la del dispositivo.
- Dentro de una misma ejecucion se usa un reloj monotono (`Stopwatch`), al que no le afectan cambios de hora.
- No hay temporizadores: la renovacion ocurre solo cuando hace falta un token.

**Reactiva**: una request protegida que recibe 401:

1. Si el token rechazado ya no es el actual y es de la misma sesion (otra request ya renovo), se reintenta con el actual sin renovar.
2. Si es el actual, se renueva y se reintenta **una sola vez**.
3. Si el token recien renovado tambien recibe 401, la sesion se da por vencida.
4. Si el token rechazado era de otra sesion (logout o cambio de cuenta mientras la request viajaba), la request falla sin renovar ni tocar la sesion actual.

Un 403 nunca dispara renovacion. Las rutas publicas de `/auth` no llevan Access Token y un 401 de `POST /auth/refresh` lo interpreta el gestor, nunca el reintento automatico. `auth` no es un prefijo protegido; solo `auth/sessions`, `auth/logout-all` y `auth/validate`. Flutter usa `auth/sessions` en `Mis sesiones` ([active-sessions.md](active-sessions.md)); no usa `auth/logout-all` ni `auth/validate`.

**Single-flight**: hay una sola renovacion en curso por Refresh Token; todas las requests que la necesitan esperan esa misma operacion.

**Generaciones**: cada login, logout o cierre por otra pestana invalida las renovaciones en curso. Una respuesta de `/auth/refresh` que llega despues no se guarda ni se usa. Asi un logout no queda "deshecho" por una renovacion tardia, ni las credenciales de una cuenta pisan las de otra.

Cada renovacion valida se persiste antes de usarse (el Refresh Token anterior ya no sirve).

## Errores de renovacion

| Caso | Respuesta del backend | Comportamiento |
| --- | --- | --- |
| Refresh Token invalido, vencido, revocado, ya usado o usuario inactivo | 401 `Refresh token is not valid` (el backend no distingue) | Se borra la sesion local, `AuthBloc` pasa a `unauthenticated` una vez y se muestra el login. Se encola `POST /auth/logout` con ese token (ver abajo). |
| Token mal formado | 400 | Igual que 401. |
| Sin conexion o timeout | `NetworkException` | No se borra la sesion. Si el Access Token todavia no vencio se sigue usando; si vencio, la request falla con error de red. Pausa de 2 s antes de reintentar. |
| 5xx | `HttpStatusException` | No es revocacion: error recuperable. Pausa de 10 s. |
| 429 | `HttpStatusException` | Pausa de 30 s. |

**Respuesta perdida / token ya usado**: si el backend roto el token pero la respuesta no llego, el token guardado es el anterior y el refresh responde 401. No hay forma de recuperar el nuevo, asi que se pide login. Ademas se revoca esa sesion con el token anterior (el backend lo reconoce por `previous_refresh_token_hash`): si no, quedaria activa sin dueno y su dispositivo FCM seguiria recibiendo push. Esta revocacion solo se hace cuando la exclusion entre instancias esta garantizada (Android/iOS, o Web con Web Locks), porque sin ella el token pudo haberlo rotado otra pestana que sigue usando la sesion.

## Arranque y restauracion

1. Antes de `runApp`: se borra la sesion del formato anterior si existe y se lee la sesion guardada.
2. Si el Access Token vencio o vence en menos de 60 s, se renueva antes de `/me/context`. Si el backend la rechaza, se va al login sin mostrar pantallas autenticadas.
3. Sin conexion se conserva la sesion: `/me/context` falla y se muestra la pantalla de error de contexto con reintento.
4. `/me/context`, organizacion activa (validada) y navegacion, igual que antes. Al recargar Flutter Web la pila reconstruida desde la URL sigue esperando en `SessionRestoreGate`.

## Logout

**Con conexion**:

1. Se guarda la revocacion pendiente (Refresh Token + `sessionId`) en `CredentialStorage`. Desde este momento el logout es definitivo: si la app se cierra antes de terminar, al volver a abrirla la sesion guardada **no se restaura** (tiene una revocacion pendiente) y la revocacion se reintenta.
2. `DELETE /workspace/devices` con la sesion todavia vigente (tope de 5 s). Si falla, el token FCM se revoca en Firebase (comportamiento anterior).
3. Se cierra la sesion local de inmediato (memoria + almacenamiento) y se invalidan las renovaciones en curso. Tambien se limpia la organizacion activa y `AuthBloc` emite `unauthenticated`; las rutas tenant se descartan con el reinicio de pila.
4. En segundo plano: `POST /auth/logout` con `{ "refreshToken": ... }` y sin Access Token. El backend revoca la sesion y borra sus dispositivos FCM. Al confirmar, se borra la revocacion pendiente.

**Sin conexion**: los pasos 2 y 4 fallan sin bloquear la UI. La sesion local se cierra igual y la revocacion queda guardada (nunca en `SharedPreferences`). Se reintenta al arrancar la app, despues de cada login y en cada logout, sin bloquearlos. Las pendientes se descartan a los 30 dias (la sesion ya vencio por inactividad), con un maximo de 10.

**Cola de revocaciones** (`SessionRevocationQueue`):

- Solo se serializa la lista guardada (operacion local). Las requests al backend van por fuera, asi que encolar un logout nunca espera a la red.
- Un solo vaciado a la vez. Un pedido durante un vaciado agrega una pasada mas.
- Cada vaciado termina en la primera falla de red, 5xx o 429: no hay reintentos en bucle. 400 (token mal formado) se descarta.
- Cada sesion tiene su propia entrada. Una entrada se quita solo si sigue igual (misma sesion y mismo Refresh Token): si se volvio a encolar con un token mas nuevo, se conserva.

**Cambio de cuenta**: el usuario nuevo nunca usa credenciales del anterior. La revocacion pendiente del anterior solo sirve para revocar, y las requests rezagadas del anterior no renuevan ni cierran la sesion nueva.

## Cambio de contrasena

`POST /me/password` revoca en el backend **todas** las sesiones del usuario, incluida la actual, y borra sus dispositivos FCM. No emite credenciales. La pantalla y los errores del formulario estan en `docs/profile.md`; aca, lo que pasa con la sesion.

**200 (cambio confirmado)**: `ChangeOwnPassword` llama a `AuthSessionManager.endSessionRevokedByPasswordChange(sessionId)` con la sesion que envio la request.

1. Si esa sesion sigue siendo la actual, se cierra localmente igual que en `endSession`: memoria, almacenamiento (`clearSessionIfCurrent`) y renovaciones en curso descartadas por la generacion.
2. **No** se encola revocacion ni se llama a `POST /auth/logout`: la sesion ya esta revocada y el logout solo podria fallar o dejar una revocacion pendiente inutil. Tampoco se llama a `DELETE /workspace/devices` (el backend ya borro los dispositivos) ni se intenta renovar.
3. Se emite la senal `passwordChanged`. `AuthBloc` (`AuthPasswordChangedDetected`) sale de `authenticated` como en una sesion vencida: limpia el contexto del usuario y la organizacion activa, tambien la persistida, y vuelve al login con "Tu contrasena se cambio y se cerraron todas tus sesiones. Inicia sesion con la contrasena nueva." `NotificationBloc` descarta su estado del usuario al salir de la sesion.
4. Si mientras viajaba la request se cerro la sesion o se inicio otra (otra cuenta, otra pestana), no se toca nada: las credenciales actuales no son las revocadas.

Las demas sesiones (otros dispositivos, otras pestanas con otra sesion) reciben 401 en su siguiente request, el refresh falla y vuelven al login por el flujo normal. Una pestana Web con la **misma** sesion vuelve al login por el evento `storage` ("La sesion se cerro o cambio en otra pestana").

**Resultado incierto** (timeout, sin conexion, 5xx, respuesta ilegible): la sesion no se toca y no se reintenta. `AuthSessionManager.markPasswordChangeUnconfirmed(sessionId)` marca la sesion en memoria. Mientras la sesion actual este marcada (`hasUnconfirmedPasswordChange`), el formulario no admite otro envio. Si el backend la rechaza despues (401 y refresh rechazado), la senal `sessionExpired` lleva el aviso "Tu sesion ya no es valida y no pudimos confirmar si tu contrasena cambio. Inicia sesion con la contrasena nueva; si no funciona, prueba con la anterior." en lugar del generico: un 401 no prueba que el cambio se aplico. La marca se borra al iniciar otra sesion o al cerrar esta por el cambio confirmado. `AuthLogoutRequested(infoMessage: ...)` permite cerrar sesion desde ese estado con un aviso propio en el login. En ese camino el refresh rechazado sigue el comportamiento existente (revoca el Refresh Token por la cola; el backend responde 201).

## Flutter Web y varias pestanas

`localStorage` y Web Locks son compartidos por todas las pestanas del origen.

- **Renovacion**: se hace dentro de `navigator.locks.request('teamflow-auth-refresh', ...)`. Con el lock tomado, la pestana relee `localStorage`:
  - si otra pestana ya roto el token, adopta ese par y no llama al backend;
  - si la sesion guardada desaparecio o es otra, esta pestana sale de la sesion sin tocar lo guardado.

  Dos pestanas nunca rotan el mismo Refresh Token a la vez. Si una pestana se cierra con el lock tomado, el navegador lo libera.
- **Antes de guardar una renovacion** se vuelve a leer `localStorage`. Si mientras viajaba la request otra pestana cerro la sesion o inicio otra, el resultado se descarta y esta pestana sale de la sesion. Una renovacion tardia nunca pisa la sesion de otra pestana. Entre esa lectura y la escritura queda una ventana de microsegundos: `localStorage` no tiene transacciones entre pestanas.
- **Login que reemplaza otra sesion**: el navegador guarda una sola sesion. Si al iniciar sesion habia guardada otra (de otra pestana, que la pierde), esa sesion se revoca en el backend para que no quede activa sin nadie que tenga su Refresh Token.
- **Cambios de otra pestana** (evento `storage`):
  - misma sesion con tokens nuevos: se adoptan;
  - sesion borrada (logout) u otra sesion (login de otra cuenta o de nuevo): la pestana vuelve al login con "La sesion se cerro o cambio en otra pestana". No borra lo guardado ni la organizacion preferida, que son de la otra pestana.
- **Sin Web Locks** (contexto no seguro, por ejemplo HTTP en una IP de la red local; navegadores antiguos): **no hay exclusion entre pestanas**, solo dentro de cada una.
  - Dos pestanas pueden presentar el mismo Refresh Token. El backend rota una sola vez: una recibe 200 y la otra 401.
  - La que recibe 401 relee `localStorage` cada 250 ms durante 2 s. Si la ganadora guardo su rotacion, la adopta; si no, sale al login. Sin exclusion garantizada tampoco revoca la sesion, porque la ganadora puede estar usandola.
  - Probado el 30/11/2026 (build con `navigator.locks` eliminado, dos pestanas recargadas a la vez): 200 + 401, la segunda adopto y las dos siguieron con sesion.
  - **No esta garantizado**: si la respuesta de la ganadora tarda mas de 2 s en llegar a su pestana, la otra termina en el login.
  - `http://localhost` y HTTPS son contextos seguros (con Web Locks).
- **Pestana cerrada durante una renovacion**:
  - Si la request todavia no llego al backend, no paso nada: el navegador libera el lock y la otra pestana renueva normalmente.
  - Si el backend ya roto y la respuesta se perdio con la pestana, el token guardado es el anterior. La otra pestana recibe 401 (reutilizacion), vuelve al login y revoca esa sesion huerfana. No se puede recuperar sin una ventana de gracia en el backend, que no existe a proposito.
- Una conexion reiniciada durante el refresh puede verse como dos `POST /auth/refresh` en la red: Chrome reintenta la request a nivel de transporte cuando un socket reutilizado se cierra. La app hace un solo intento.

## Limitaciones Web

- **`localStorage` no es seguro.** Cualquier script del origen (un XSS, una dependencia comprometida) puede leer el Refresh Token y mantener la sesion hasta que se revoque (`DELETE /auth/sessions/:id`, `POST /auth/logout-all`, cambio de contrasena). No equivale a una cookie `HttpOnly`. Es una solucion transitoria de desarrollo.
- Reemplazo previsto: el backend emite el Refresh Token en una cookie `HttpOnly; Secure; SameSite` y `POST /auth/refresh` la lee. Solo cambiaria `CredentialStorage` (Web) y `AuthRemoteDataSource`; los BLoCs no. Requiere cambios de backend (CORS con credenciales, CSRF) que no estan hechos.
- Una pestana que vuelve al login porque otra inicio otra sesion no adopta esa sesion sola: hay que recargar o iniciar sesion.

## FCM

- El registro del token (`POST /workspace/devices`) usa el Access Token de la sesion: el backend asocia `user_devices.session_id` (Flutter no envia `sessionId`). Se vuelve a registrar al iniciar sesion y al arrancar con una sesion guardada; el backend lo hace idempotente.
- Despues del logout `NotificationBloc` no registra tokens (no hay sesion). Una registracion en vuelo durante el logout termina rechazada por el backend o borrada por la revocacion (ver "Sesiones y FCM" en la documentacion del backend).
- FCM sigue solo en Android (`FirebaseMessagingNoOpDataSource` en Web e iOS). El payload y la navegacion desde push no cambian.

## Discrepancias con la documentacion del backend

Detectadas al verificar el 30/11/2026. El backend no se modifico desde el frontend.

- `teamflow_backend/docs/workspace-endpoints.md`, "Esquema de `user_devices.session_id`", dice que la columna todavia no existe en Neon. Verificado en solo lectura: existe, con la FK `FK_259e90b536c46460cdee0986119` (`ON DELETE CASCADE`) y el indice `IDX_user_devices_session_id`. Esa seccion y "Sesiones y FCM" deben actualizarse.
- Para probar Flutter Web contra el backend local, el origen tiene que estar en `ALLOWED_CORS_ORIGINS` (`src/config/cors.config.ts`). `http://localhost:8080` lo esta; otros puertos, como el 8085, reciben un 500 en el preflight. No es un error de contrato, pero conviene documentarlo.

- Recuperacion de contrasena (05/12/2026): la seccion "Flujo esperado del frontend" del backend propone, ante un reset con resultado incierto, probar `POST /auth/session/login` con la contrasena nueva desde la app y reintentar el reset una vez, y ante un 200 borrar cualquier Access/Refresh Token guardado. El Prompt 50 pidio no crear sesiones automaticamente, no reintentar y no tocar el sistema de sesiones: Flutter deja esa comprobacion al usuario desde el login, y la ruta solo se abre sin sesion. Ademas, el 429 de esas rutas envia `Retry-After`, pero el CORS del backend no lo expone (`exposedHeaders: 'Content-Type, Authorization, Accept'`), asi que Flutter Web no lo puede leer. Ninguno es un error de contrato; la documentacion del backend podria mencionarlo.

## Logs

Los logs de depuracion (`[AUTH]`, solo en debug) nunca incluyen Access Tokens, Refresh Tokens ni contrasenas. `toString()` de los modelos de sesion solo muestra ids.
