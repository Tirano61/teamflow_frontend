# Mis sesiones: sesiones activas en Flutter

`Mis sesiones` muestra las sesiones activas de la cuenta (todos los dispositivos y navegadores) y permite cerrar las de otros dispositivos. El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, secciones "GET /auth/sessions" y "DELETE /auth/sessions/:sessionId", verificado contra `src/auth/auth.controller.ts` y `src/auth/services/auth-sessions.service.ts` (Prompt 38). No se cambio el backend.

## Alcance

- Es **global**: no depende de la organizacion activa ni usa `organizationId`. Funciona con cero, una o varias organizaciones.
- Solo muestra y cierra sesiones **propias**: la identidad sale del Access Token. El backend es la autoridad (ver "Seguridad").
- La sesion de este dispositivo se cierra con el logout de siempre; esta pantalla no tiene una logica de logout propia.
- No guarda nada en almacenamiento.

## Navegacion

- `Mi perfil` -> tarjeta `Sesiones` -> boton `Mis sesiones`.
- Ruta `/profile/sessions` (`AppRoutes.profileSessions`): protegida y sin esperar organizacion activa (`waitForWorkspace: false`), igual que `/profile`.
- Tras una recarga de Flutter Web en `/profile/sessions` la sesion se restaura, pero la pila se resuelve como en `/profile`: si el destino no es el Workspace, vuelve a `home` (comportamiento existente de las rutas globales, ver [profile.md](profile.md#navegacion)).

## Contrato usado

| Endpoint | Uso en Flutter | Respuestas |
| --- | --- | --- |
| `GET /auth/sessions` | Listado al abrir la pantalla, con `Actualizar` y despues de cada revocacion. | 200: array de `{ id, platform, label, createdAt, lastUsedAt, expiresAt, absoluteExpiresAt, current }`. Solo sesiones **activas** (no revocadas ni vencidas), de la usada mas recientemente a la mas antigua. 401. |
| `DELETE /auth/sessions/:sessionId` | Cerrar una sesion de **otro** dispositivo. | 204 sin cuerpo (tambien si ya estaba revocada o vencida). 404 `Session not found` (no existe o es de otro usuario; no se distinguen). 400 si `:sessionId` no es UUID. 401. |

- Ambos estan en `ApiEndpoints` (`authSessions`, `authSessionById`). `auth/sessions` ya era una ruta `/auth` protegida en `HttpRestClient`: lleva Access Token y un 401 dispara la renovacion y un reintento, como cualquier ruta protegida.
- `platform` es lo que declaro el cliente al iniciar sesion (`ANDROID`, `IOS`, `WEB`, `UNKNOWN`); el backend no lo verifica. Flutter envia solo `platform`, sin `label`: las sesiones de la app no tienen etiqueta. Un valor desconocido se muestra como "Dispositivo desconocido".
- `lastUsedAt` es el ultimo login o refresh valido, no la ultima request.
- El backend **no limita** estos endpoints con `@AuthRateLimit` y no define 403 para ellos; Flutter igual muestra un mensaje propio si un proxy responde 429 o 403.

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `SessionsRemoteDataSource` | `lib/features/profile/data/datasources/sessions_remote_data_source.dart` | `GET /auth/sessions` y `DELETE /auth/sessions/:id`. Sin `organizationId`. |
| `ActiveSessionModel` | `lib/features/profile/data/models/active_session_model.dart` | Parseo estricto del contrato (fechas ISO-8601, `label` nullable, `current` booleano). Un formato inesperado es `DataParsingException`. |
| `SessionsRepository` | `lib/features/profile/...` | Mapea excepciones a `Failure` con el mapper comun. No toca la sesion local. |
| `GetActiveSessions` | `lib/features/profile/domain/usecases/get_active_sessions.dart` | Listado. Descarta la respuesta si la sesion local cambio mientras viajaba, o si la sesion que el backend marca `current` no es la local. |
| `RevokeOtherSession` | `lib/features/profile/domain/usecases/revoke_other_session.dart` | `DELETE` de una sesion que **no** es la local (rechaza la local antes de enviar). Descarta el resultado si la sesion local cambio. Define que es un resultado incierto. |
| `ActiveSessionsBloc` | `lib/features/profile/presentation/bloc/active_sessions_bloc.dart` | Listado, actualizacion y revocacion. Factory con alcance de la ruta. |
| `ActiveSessionsPage`, `ActiveSessionCard` | `lib/features/profile/presentation/` | Pantalla, tarjetas y dialogos de confirmacion. |

Los casos de uso comparan `AuthRepository.currentSessionId` antes y despues de cada request (el mismo patron que `ChangeOwnPassword`). No hay un estado de autenticacion paralelo: la sesion actual la identifican el backend (`current`) y `AuthSessionManager`.

## Informacion mostrada

Por sesion, solo datos que devuelve el backend:
- Icono y nombre de la plataforma (`Android`, `iOS`, `Navegador web`, `Dispositivo desconocido`) y la etiqueta, si existe.
- Estado: `Activa` (el listado solo trae activas), `Esta sesion` para la actual y `Cierre sin confirmar` para una revocacion con resultado incierto.
- `Inicio de sesion` (`createdAt`), `Ultima actividad` (`lastUsedAt`) y `Vence` (`expiresAt`, y `absoluteExpiresAt` como limite si es posterior), en hora local.

No se muestran el id de la sesion (solo se usa para el `DELETE`), tokens, hashes, IP ni identificadores de hardware (el backend tampoco los guarda).

La sesion actual aparece **primero**, con borde de color primario, la marca `Esta sesion` y el boton `Cerrar sesion aqui`. El resto conserva el orden del backend. Si no hay otras sesiones se informa "No tienes sesiones abiertas en otros dispositivos".

## Sesion actual

`DELETE /auth/sessions/:id` tambien acepta la sesion actual (equivale a un logout), pero Flutter **no** lo usa para ella:
- `Cerrar sesion aqui` pide confirmacion y dispara `AuthLogoutRequested`, el logout existente (revocacion pendiente persistida, desregistro FCM, `POST /auth/logout` con el Refresh Token, limpieza de la organizacion activa y vuelta al login). Ver "Logout" en [auth-sessions.md](auth-sessions.md#logout).
- `RevokeOtherSession` rechaza el id de la sesion local sin enviar nada, y el bloc ignora una revocacion de la sesion marcada `current`.
- No cambia la persistencia de credenciales ni genera revocaciones pendientes nuevas.

## Cerrar otra sesion

1. `Cerrar sesion` en la tarjeta -> dialogo "Cerrar sesion en otro dispositivo" con la plataforma, la etiqueta y el inicio. `Cancelar` no envia nada.
2. Confirmado, el bloc envia un unico `DELETE`. Mientras dura, la tarjeta muestra "Cerrando sesion..." y quedan deshabilitados los demas `Cerrar sesion` y `Actualizar`: **una request por vez** (carga, actualizacion o revocacion). Un segundo toque o un doble envio no generan otra request.
3. 204: la sesion sale del listado, aviso "Sesion cerrada. Ese dispositivo tendra que volver a iniciar sesion." y se vuelve a pedir el listado.
4. La sesion local, las credenciales guardadas, `OrganizationContext` y la organizacion persistida no se tocan. La app no se cierra.

## Errores y resultados inciertos

| Caso | Resultado |
| --- | --- |
| 204 | Cerrada (incluye "ya estaba revocada": el backend es idempotente, p. ej. otro dispositivo la cerro antes). |
| 404 | "Esa sesion ya no existe o ya se habia cerrado. Actualizamos el listado." y se vuelve a pedir el listado. Mismo caso para una sesion inexistente o ajena (el backend no los distingue). |
| 401 | Lo resuelve el flujo de sesion existente: renovacion y un reintento; si el refresh tambien falla, sesion vencida y vuelta al login. |
| 403 | No esta definido por el backend: "No se pudo completar la operacion. Intentalo de nuevo." (no se muestra el texto tecnico del cliente). |
| 429 | "Demasiados intentos..." (con `Retry-After` si se pudo leer). No se reintenta. |
| Timeout, sin conexion, 5xx, respuesta ilegible | **Incierto**: "No pudimos confirmar si la sesion se cerro. No la volveremos a cerrar automaticamente: actualiza el listado para ver su estado." La tarjeta queda `Cierre sin confirmar` y el aviso ofrece `Actualizar listado`. |
| Listado posterior a un incierto | Si la sesion ya no aparece: "La sesion ya no aparece entre tus sesiones activas." Si sigue: "La sesion todavia aparece activa. Si quieres cerrarla, intentalo de nuevo." (reintento manual). |
| Cambio de sesion durante la request (logout, otra cuenta, otra pestana) | El caso de uso devuelve `SessionRequiredFailure` y descarta la respuesta; `AuthBloc` ya reinicio la pila y el bloc se descarto. |

Fallos del listado: sin listado previo se muestra una vista de error con `Reintentar`; con listado previo se conserva y se avisa "No se pudo actualizar el listado. ...". Una actualizacion manual descarta el aviso de la revocacion anterior, salvo que siga sin confirmar.

Nunca se reintenta un `DELETE` automaticamente. `HttpRestClient` corta cada request a los 15 s; el backend puede aplicar el `DELETE` aunque la respuesta no llegue.

## Sesiones revocadas desde otro dispositivo

No hay polling, Socket.IO ni FCM para esto: se usa el manejo de sesiones existente.
- El backend valida la sesion en **cada** request: la revocacion rige desde la siguiente request del dispositivo revocado (el Access Token de hasta 15 minutos ya no sirve).
- Dispositivo B, despues de que A lo revoca:
  - Cualquier request protegida (por ejemplo `/me/context` al volver a primer plano, o `Actualizar` en una pantalla) recibe 401 -> `POST /auth/refresh` -> 401 -> `AuthSessionManager` borra la sesion local y emite `sessionExpired` -> `AuthBloc` vuelve al login con "Tu sesion expiro o no es valida. Inicia sesion nuevamente."
  - La renovacion proactiva tambien recibe 401 y termina igual.
  - Tras el refresh rechazado, el flujo existente envia `POST /auth/logout` con el Refresh Token viejo (idempotente en el backend; no afecta otras sesiones).
- B no se entera hasta su proxima request: si esta en segundo plano sin hacer requests, sigue mostrando la pantalla hasta volver a primer plano.
- Revocar una sesion borra en el backend sus dispositivos FCM: B deja de recibir push de inmediato.

## Seguridad y concurrencia

- Solo sesiones propias: el backend filtra por el usuario del Access Token. Una sesion ajena responde 404 igual que una inexistente y no se modifica.
- Una respuesta tardia no puede aplicarse a otra cuenta: los casos de uso comparan la sesion local antes y despues, y el bloc vive lo que dura la ruta (logout y cambio de cuenta reinician la pila).
- Un logout simultaneo no restaura nada: la revocacion no escribe credenciales ni estado de autenticacion.
- Una revocacion exitosa no borra credenciales locales de ninguna sesion: solo afecta a la sesion del otro dispositivo en el backend.
- Revocacion y refresh concurrentes de la misma sesion: el backend garantiza que la sesion queda revocada aunque el refresh haya confirmado primero.
- Logs: ni la pantalla ni el datasource escriben logs. Los `[AUTH]` existentes no incluyen tokens.

## Pruebas manuales (Prompt 53, 06/12/2026)

Contra un backend aislado (`main`, ts-node desde `src`, puerto 3100) con PostgreSQL embebido (base `teamflow_p53_test`, puerto 55453) y un proxy de inyeccion de fallos en 3101, con Flutter Web en `localhost:8080`. Sin Neon, sin FCM real, sin cuentas reales y sin las tablets T10A/SKY. El `localStorage` real del navegador se respaldo antes y se restauro identico despues.

Contrato por API (19 comprobaciones): listado propio con `current` correcto y sin tokens; otra cuenta solo ve su sesion; `DELETE` 204, repetido 204, inexistente 404, ajeno 404 (la sesion ajena sigue activa), no-UUID 400; la sesion revocada recibe 401 en requests y en `POST /auth/refresh`; la sesion actual sigue valida y renueva; dos `DELETE` simultaneos 204/204 con un refresh concurrente: la sesion queda revocada.

UI (Flutter Web):
- Listado con varias sesiones (Web actual, Android, iOS con etiqueta, desconocida), actual primero y marcada; usuario sin organizaciones (`d`) y con dos organizaciones (`e`).
- Cancelar la confirmacion: ningun `DELETE`.
- Revocar: un `DELETE` 204 y recarga del listado; sin otras sesiones: mensaje correspondiente.
- Doble accion durante la revocacion: botones deshabilitados, un solo `DELETE`.
- Timeout con escritura aplicada (respuesta a los 20 s): incierto sin reintento; `Actualizar listado` -> "ya no aparece".
- 503 sin aplicar: incierto -> al actualizar "todavia aparece activa". Sin conexion (sin CORS): incierto.
- Ya revocada desde otro dispositivo: 204 -> cerrada. Inexistente (fila borrada en la base aislada): 404 y recarga.
- 429 y 403 inyectados: mensajes propios. 500 en el listado: se conserva el anterior.
- 401 inyectado en `GET /auth/sessions`: refresh 200 y un reintento 200.
- Recarga de Flutter Web: sesion restaurada sin login.
- Dos pestanas: misma sesion marcada `Esta sesion` en ambas; `DELETE` con respuesta a los 8 s en una pestana y logout en la otra: la primera vuelve al login ("La sesion se cerro o cambio en otra pestana"), la respuesta tardia no tiene efecto, un solo `POST /auth/logout`, sin credenciales ni revocaciones pendientes en `localStorage`.
- Cambio de cuenta (`d` -> `e`): el listado solo muestra sesiones de `e`.
- Con organizacion activa (`Org Uno`), revocar otra sesion no cambia la organizacion ni reinicia el Workspace.
- Sesion de la app revocada desde otro dispositivo + volver a primer plano: `/me/context` 401 -> refresh 401 -> login con el aviso de sesion vencida; la otra sesion sigue activa.
- `Cerrar sesion aqui`: logout existente (`revoked_reason = LOGOUT`), las demas sesiones siguen.
- Logs de Flutter, backend, proxy y consola del navegador sin tokens.

## Limitaciones

- Backend: `lastUsedAt` solo cambia en login y refresh, no en cada request. `platform` y `label` son declarados por el cliente. No hay endpoint para "cerrar todas las demas sesiones" (`POST /auth/logout-all` incluye la actual), asi que no se ofrece esa accion. El listado no incluye sesiones revocadas ni vencidas (no hay historial).
- Un dispositivo revocado no se entera hasta su proxima request (sin push ni polling, por decision).
- La recarga de Flutter Web en `/profile/sessions` vuelve a `home` si el destino no es el Workspace (igual que `/profile`).
- No se probo en Android ni iOS reales (las sesiones reales de T10A y SKY no se usaron para pruebas destructivas); Android se compilo y iOS se reviso estaticamente: la pantalla no usa plugins ni codigo de plataforma.

## Documentacion del backend pendiente

- La documentacion canonica (`teamflow_backend/docs/workspace-endpoints.md` y la coleccion Postman) no se modifico desde este repositorio y no necesita cambios por esta pantalla: los contratos usados coinciden con lo documentado.
- **Debe actualizarse** la documentacion del backend sobre el estado de Neon tras el Prompt 52A (seccion "Esquema en Neon: valor `REJECTED` de `invitation_status_enum`", que todavia dice que el valor no existe en Neon). No se verifico Neon en este prompt.
