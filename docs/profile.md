# Perfil propio y cambio de contrasena en Flutter

`Mi perfil` permite consultar los datos de la cuenta, cambiar el nombre completo, cambiar la contrasena y abrir `Mis sesiones` (sesiones activas propias, ver [active-sessions.md](active-sessions.md)). El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, seccion "Perfil propio (/me)" (`GET /me/profile`, `PATCH /me/profile`, `POST /me/password`) y "Rate limiting de autenticacion" (`password-change`).

## Alcance

- Es **global**: no depende de la organizacion activa ni usa `organizationId`. Funciona con cero, una o varias organizaciones, y tambien desde la pantalla de error de contexto (`/me/profile` no depende de `/me/context`).
- Solo se edita `fullName`. El correo y los roles no se pueden modificar desde la app.
- No se guarda nada en almacenamiento: ni el perfil ni las contrasenas.

## Navegacion

- Ruta `/profile` (`AppRoutes.profile`). Es protegida pero no espera una organizacion activa (`waitForWorkspace: false`).
- Acceso `Mi perfil` (icono de cuenta) en la AppBar del Workspace, del selector de organizaciones posterior al login, del onboarding sin organizacion y del error de contexto. En el Workspace tambien hay una tarjeta `Mi perfil` con el nombre y el correo de `/me/context`.
- Tarjeta `Sesiones` con el boton `Mis sesiones` (ruta `/profile/sessions`, ver [active-sessions.md](active-sessions.md)).
- Tras una recarga de Flutter Web en `/profile`, la pila se resuelve como cualquier ruta restaurada: si el destino no es el Workspace (sin organizacion, seleccion), vuelve a `home`.

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `ProfileRemoteDataSource` | `lib/features/profile/data/datasources/profile_remote_data_source.dart` | `GET`/`PATCH /me/profile` y `POST /me/password`. Traduce los 400, 409 y 429 documentados; deja pasar 5xx, red y respuestas ilegibles. |
| `UserProfileModel`, `PasswordChangeResultModel` | `lib/features/profile/data/models/` | Parseo estricto del contrato (`id`, `email`, `fullName`, `createdAt`; `ok`, `revokedSessions`). |
| `ProfileRepository` | `lib/features/profile/...` | Mapea excepciones a `Failure`. No toca la sesion. |
| `GetOwnProfile`, `UpdateOwnFullName` | `lib/features/profile/domain/usecases/` | Consulta y edicion (el nombre se envia recortado). |
| `ChangeOwnPassword` | `lib/features/profile/domain/usecases/change_own_password.dart` | Envia el cambio y decide que pasa con la sesion segun el resultado (ver abajo). Usa `AuthRepository`, no un mecanismo propio. |
| `ProfileRules` | `lib/features/profile/domain/validation/profile_rules.dart` | Validaciones: nombre (1 a 100, sin caracteres de control) y contrasena nueva (mismas reglas que el registro, `RegistrationRules`). |
| `ProfileBloc` | `lib/features/profile/presentation/bloc/profile_bloc.dart` | Carga, actualizacion manual y guardado del nombre. Factory con alcance de la ruta. |
| `PasswordChangeBloc` | `lib/features/profile/presentation/bloc/password_change_bloc.dart` | Estado del formulario de contrasena. Factory con alcance de la ruta. No guarda contrasenas en su estado. |
| `ProfilePage` y widgets | `lib/features/profile/presentation/` | Pantalla, seccion del nombre, seccion de contrasena y acceso `ProfileAction`. |

El estado del perfil (`ProfileBloc`), el del formulario (`PasswordChangeBloc`) y el de autenticacion (`AuthBloc`) estan separados. El perfil nunca cambia `AuthState`; solo pide una actualizacion de `/me/context` despues de guardar el nombre.

## Consultar el perfil

- Carga inicial al abrir la ruta. Muestra nombre, correo (no editable) y "Miembro desde" (`createdAt`, en fecha local).
- Sin perfil: indicador de carga, o error con `Reintentar` (red, timeout, 5xx, respuesta inesperada). Los mensajes tecnicos del cliente HTTP no se muestran.
- Boton `Actualizar` en la AppBar: conserva el perfil visible mientras espera y, si falla, lo informa sin borrarlo.
- Cargas y guardados no se superponen: una lectura vieja no puede pisar el nombre recien guardado.
- Un 401 lo resuelve el flujo de sesion de siempre (renovacion o login).

## Editar el nombre

- Se recortan los espacios exteriores; debe quedar entre 1 y 100 caracteres (contados como el backend), sin saltos de linea ni tabulaciones.
- El boton se habilita solo si el nombre recortado es valido y distinto del guardado: un nombre sin cambios no se envia. Mientras se guarda no se admite otro envio.
- Exito: se muestra "Nombre actualizado", el perfil se actualiza con la respuesta y se pide `AuthUserContextSyncRequested(manual)`. Esa actualizacion de `/me/context` no interrumpe el Workspace y conserva la organizacion activa; la tarjeta `Mi perfil` del Workspace muestra el nombre nuevo. La sesion no cambia (el backend no revoca sesiones y el Access Token no contiene el nombre). Si ya habia una carga de contexto en curso, la actualizacion se descarta y el nombre llega con la siguiente.
- 400: mensaje propio ("El nombre no es valido..."). Red, timeout o 5xx: "No pudimos confirmar si el nombre se guardo", con `Actualizar perfil` para comprobarlo. No se reintenta solo.

## Cambiar la contrasena

Formulario con contrasena actual, nueva y confirmacion, cada una con mostrar/ocultar. Antes de enviar:

- los tres campos son obligatorios;
- la nueva cumple las reglas del registro (6 a 50 caracteres, mayuscula, minuscula y numero o simbolo);
- la nueva es distinta de la actual y coincide con la confirmacion.

Un solo envio a la vez. Mientras viaja la request no se puede salir de la pantalla (como maximo dura el timeout del cliente HTTP, 15 s). El texto del formulario avisa que se cerraran todas las sesiones.

### Resultado y sesion

| Respuesta | Que pasa |
| --- | --- |
| 200 | `ChangeOwnPassword` cierra la sesion local **sin** `POST /auth/logout` y sin revocacion pendiente (ver "Cambio de contrasena" en `auth-sessions.md`). `AuthBloc` limpia el contexto y la organizacion activa (tambien la persistida) y vuelve al login con "Tu contrasena se cambio y se cerraron todas tus sesiones. Inicia sesion con la contrasena nueva." No se renueva ni se emite ningun token. |
| 400 `Current password is not valid` | "La contrasena actual no es correcta." La sesion sigue. |
| 400 `New password must be different...` | "La contrasena nueva debe ser distinta de la actual." |
| 400 de validacion | "La contrasena nueva no cumple los requisitos..." |
| 401 | Flujo de sesion de siempre: renovacion y, si falla, login. |
| 409 | Mensaje y `Ir a iniciar sesion`, que hace el logout normal (la sesion sigue vigente en el backend y conviene revocarla). |
| 429 | "Demasiados intentos." Si se pudo leer `Retry-After`, indica la espera y bloquea nuevos envios hasta que pase (sin request). |
| 5xx, sin conexion, timeout, respuesta ilegible | **Resultado incierto** (ver abajo). |

### Resultado incierto

Con un timeout, sin conexion, un 5xx (un proxy puede responder 502/504 con el cambio ya aplicado) o una respuesta ilegible, la app **no sabe** si la contrasena cambio: la solicitud pudo no aplicarse, aplicarse o seguir procesandose en el backend.

1. No reintenta. Muestra "No pudimos confirmar si tu contrasena cambio: la solicitud pudo no aplicarse, aplicarse o seguir procesandose..." con dos salidas: `Comprobar sesion` y `Cerrar sesion`.
2. **El formulario queda bloqueado** mientras la sesion actual sea la que envio el cambio, tambien si se sale y se vuelve a abrir `Mi perfil` ("Hay un cambio de contrasena sin confirmar en esta sesion..."). Asi nunca sale una segunda solicitud mientras la primera pudo seguir en curso. Se desbloquea solo con una sesion nueva (cerrar sesion e iniciarla, u otro login). La marca vive en memoria en `AuthSessionManager` (nunca contrasenas) y una recarga de Flutter Web la descarta.
3. `Comprobar sesion` (`CheckSessionAfterPasswordChange`, `GET /me/profile`, el procedimiento que documenta el backend) se puede repetir:

| Resultado | Que significa | Que hace la app |
| --- | --- | --- |
| 200 | La sesion era valida **en ese momento**. No prueba que el cambio no se aplico: pudo seguir procesandose y aplicarse despues. | "Tu sesion sigue activa, pero eso no confirma si el cambio termino: pudo no aplicarse o seguir procesandose..." El formulario sigue bloqueado; ofrece `Comprobar de nuevo` y `Cerrar sesion`. |
| 401 | La sesion ya no es valida. No prueba que el cambio se aplico (pudo revocarse por otro motivo: otro cambio, un logout global, un administrador). | La limpieza local existente (refresh rechazado) borra solo las credenciales de esta sesion y vuelve al login con "Tu sesion ya no es valida y no pudimos confirmar si tu contrasena cambio. Inicia sesion con la contrasena nueva; si no funciona, prueba con la anterior." |
| Sin conexion, timeout, 5xx | No se pudo comprobar. | "No se pudo comprobar el estado de tu sesion..." Sigue incierto; la sesion no se cierra. |
| La sesion cambio mientras viajaba la comprobacion (logout u otra cuenta en otra pestana) | La respuesta no es de la sesion que envio el cambio. | Se trata como sesion perdida, nunca como "sigue activa". La sesion nueva no se toca. |

4. `Cerrar sesion` es el logout de siempre (revoca la sesion en el backend si seguia vigente; si ya estaba revocada responde 201 y no queda pendiente) y lleva al login con "Cerraste sesion sin poder confirmar el cambio de contrasena. Inicia sesion con la contrasena nueva; si no funciona, prueba con la anterior." **El login es lo que muestra cual contrasena quedo vigente**: el backend no deja una sesion activa con una contrasena reemplazada (ver "Concurrencia" de `POST /me/password`).

Si la sesion se pierde despues por cualquier request (no solo la comprobacion), el aviso del login es el mismo de la fila 401.

### Limites de la comprobacion

- La API no ofrece una forma de saber si un `POST /me/password` sigue en curso o termino. `GET /me/profile` solo informa el estado de la sesion en el instante en que el backend lo atiende.
- Un 200 puede llegar antes de que el backend procese un cambio lento; el cambio se aplica despues y la siguiente request recibe 401 (probado: comprobacion con 200 a los 18 s, cambio aplicado a los 40 s, segunda comprobacion con 401).
- Un 401 tambien aparece si la sesion se revoco por otro motivo, por eso el aviso sugiere ambas contrasenas.
- Por eso la app no saca conclusiones: bloquea nuevos envios y ofrece cerrar sesion como salida segura.

## Otros dispositivos y pestanas

- **Otro dispositivo** (Android, otra sesion): el backend revoco su sesion. Su siguiente request recibe 401, el refresh falla y vuelve al login por el flujo normal de sesion vencida.
- **Otra pestana Web de la misma sesion**: al borrarse la sesion de `localStorage`, recibe el evento `storage` y vuelve al login con "La sesion se cerro o cambio en otra pestana". No restaura el contexto anterior.
- **Otra cuenta**: solo se borran las credenciales de la sesion que envio el cambio (`clearSessionIfCurrent`). Si mientras viajaba la request se inicio otra sesion (otra cuenta en otra pestana), la respuesta tardia no la toca.
- **Refresh pendiente**: el cierre local cambia la generacion de `AuthSessionManager`, asi que una renovacion en curso descarta su resultado. Ademas el backend rechaza cualquier refresh de una sesion revocada.

## Pruebas manuales (Prompt 48, 03/12/2026)

Contra un backend aislado (`main` con el Prompt 47, PostgreSQL embebido, sin FCM ni email) detras de un proxy de inyeccion de fallos, con Flutter Web en `localhost:8080`. Sin Neon, sin cuentas reales y sin las tablets.

Verificado: perfil con y sin organizacion; nombre valido (recortado, un solo `PATCH` ante doble clic), invalido y sin cambios; organizacion activa conservada al editar el nombre; contrasena actual incorrecta (400 real); nueva invalida y confirmacion distinta (validacion local, sin request); 429 real (cupo por usuario) y 429 con `Retry-After` legible; cambio exitoso con una segunda pestana y una segunda sesion por API (revocadas, refresh 401); sin `POST /auth/logout`, sin refresh ni otras requests despues del 200; `localStorage` sin sesion, sin revocaciones pendientes y sin organizacion persistida; login con la contrasena anterior rechazado y con la nueva aceptado; 200 tardio despues de iniciar sesion con otra cuenta en otra pestana (la sesion nueva se conserva); timeout al cargar el perfil y reintento; ninguna contrasena en logs del backend, del proxy, de `flutter run` ni de la consola.

No verificado en dispositivo: Android/iOS con un cambio real (las tablets usan cuentas reales). FCM solo existe en Android: alli el backend borra los dispositivos de las sesiones revocadas y `NotificationBloc` descarta su estado al salir de la sesion; en Web e iOS FCM es un no-op.

Ajuste del resultado incierto (mismo entorno, 03/12/2026): cambio exitoso con un solo `POST` ante doble clic y sin requests posteriores; timeout con el backend procesando despues (proxy que reenvia a los 40 s): comprobacion con 200 antes de que termine (mensaje sin conclusiones, formulario bloqueado, tambien al reabrir la pantalla), cambio aplicado despues y segunda comprobacion con 401 (login con el aviso neutro; la contrasena nueva quedo vigente); timeout con el cambio ya aplicado (401 directo); 500 con el cambio aplicado (401); sin conexion (proxy detenido): envio y comprobacion fallidos sin cerrar la sesion; `Cerrar sesion` con el aviso, login con la contrasena nueva rechazado y con la anterior aceptado, formulario desbloqueado en la sesion nueva; cambio de cuenta en otra pestana durante una comprobacion retenida 8 s: la respuesta tardia no afirma nada ni toca la sesion nueva, que sobrevive a una recarga; un solo `POST /me/password` por intento en todos los casos; ninguna contrasena en logs.

## Limitaciones

- En Web el navegador no expone `Retry-After` porque el backend no lo incluye en `exposedHeaders` de CORS: el 429 muestra una espera generica y no bloquea los envios por tiempo. En Android/iOS si se lee.
- En el camino incierto, si la comprobacion encuentra la sesion revocada, el flujo existente de "refresh rechazado" envia un `POST /auth/logout` con ese Refresh Token (el backend responde 201 y no queda pendiente). En el camino confirmado (200) no se envia.
- El bloqueo por un cambio sin confirmar es por sesion y en memoria: una recarga de Flutter Web (o reiniciar la app) lo descarta. La sesion sigue siendo la misma, asi que en ese caso un segundo envio es posible; si el primero ya se aplico, el backend responde 401 (la sesion esta revocada) y nunca quedan dos contrasenas vigentes.
