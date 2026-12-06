# Contexto del usuario y organizaciones en Flutter

Como el cliente Flutter obtiene, mantiene al dia y aplica el contexto del usuario autenticado: organizaciones, roles, invitaciones pendientes y organizacion activa. El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, seccion `GET /me/context`. Las sesiones (tokens, renovacion, logout) estan en [auth-sessions.md](auth-sessions.md).

## Fuente de verdad

`GET /me/context` (global, sin `organizationId`) devuelve:

- `organizations`: solo memberships `ACTIVE`, con su `role`. Una membership suspendida, abandonada o de una organizacion eliminada no aparece.
- `pendingInvitations`: solo invitaciones `PENDING` y no vencidas dirigidas al usuario. Las canceladas, aceptadas, rechazadas (`REJECTED`) o vencidas no aparecen.
- Los nombres (`organizations[].name`, `pendingInvitations[].organizationName`) son los actuales: un renombrado ([organization-settings.md](organization-settings.md)) aparece en la siguiente carga.

El frontend no deduce nada de estas reglas: refleja lo que devuelve el backend. Los roles se usan solo para decidir que acciones se pintan; el backend responde 403 igual si el rol no alcanza.

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `AuthBloc` | `lib/features/auth/presentation/bloc/auth_bloc.dart` | Unico lugar que carga `/me/context` y aplica la organizacion activa. Tambien aplica en memoria los cambios ya confirmados por el backend (renombrado, rechazo de invitacion). |
| `ActiveOrganizationResolver` | `lib/core/organization/active_organization_resolver.dart` | Regla de 0 / 1 / varias organizaciones; sincroniza `OrganizationContext` (runtime) y la preferencia persistida. `keepIfStillValid` conserva la organizacion activa si sigue en el contexto nuevo. |
| `UserContextChange` | `lib/features/user_context/domain/entities/user_context_change.dart` | Compara la organizacion activa antes y despues de un contexto: perdida de acceso, cambio de rol, perdida de permisos. |
| `MyApp` | `lib/app.dart` | Dispara la actualizacion al volver a primer plano; reinicia la navegacion y muestra los avisos. |
| Widgets de estado | `lib/features/user_context/presentation/widgets/user_context_sync_status.dart` | Barra de progreso, boton `Actualizar` y aviso de error con `Reintentar`. |

## Dos formas de cargar el contexto

| | Recarga (`AuthUserContextRefreshRequested`) | Actualizacion (`AuthUserContextSyncRequested`) |
| --- | --- | --- |
| Cuando | Arranque, login, y despues de una accion del propio usuario que cambia su pertenencia: crear organizacion, aceptar invitacion, abandonar, eliminar. Reintento desde la pantalla de error. | Volver a primer plano, abrir el selector o el onboarding sin organizacion, boton `Actualizar`, `Reintentar` del aviso, despues de renombrar la organizacion o rechazar una invitacion, y cuando aceptar o rechazar una invitacion falla o queda sin confirmar. |
| Organizacion activa mientras espera | Ninguna (`OrganizationContext` vacio): despues de abandonar o eliminar no se puede seguir usando la anterior. | La misma: el Workspace sigue funcionando. |
| Si falla | Pantalla de error de contexto con `Reintentar`. | Se conserva el contexto anterior; `userContextSyncErrorMessage` muestra un aviso recuperable en el selector y en el onboarding. |
| Estado | `isUserContextLoading` | `isUserContextSyncing` |

Un 401 lo resuelve siempre el flujo de sesion (renovacion compartida y un reintento en `HttpRestClient`; si la renovacion falla, cierre de sesion). Un error de red o 5xx nunca cierra la sesion.

## Cuando se actualiza

| Disparador | Limite |
| --- | --- |
| La app vuelve a primer plano (Android/iOS `paused`/`hidden` -> `resumed`; Web: la pestana vuelve a ser visible) | Como minimo 30 s desde la ultima carga de cualquier tipo (se cuenta su inicio y su fin, asi una carga lenta no se repite al terminar). `inactive` solo (cortina de notificaciones, perder el foco de la ventana) no cuenta. |
| Se abre `OrganizationSelectionPage` (cualquier modo) o `NoOrganizationPage` | 5 s: el selector posterior al login aparece justo despues de cargar el contexto y no lo vuelve a pedir. |
| `Actualizar`, `Reintentar` (`manual`) | Sin limite. |
| Resultado de una accion del usuario (`actionResult`): renombrado confirmado, rechazo confirmado, fallo o resultado incierto al aceptar o rechazar una invitacion, 403 o resultado incierto al renombrar | Sin limite. |

Si ya hay una carga en curso, la actualizacion se descarta, salvo `actionResult`: esa carga pudo salir antes de la accion y no reflejarla, asi que se encola **una sola** actualizacion para cuando termine (varias acciones seguidas piden una sola). No hay polling.

## Que se actualiza

- **Organizacion activa sigue en el contexto**: no se toca (ni el runtime ni la preferencia). Si cambio el rol:
  - el estado nuevo repinta las acciones (todas las pantallas leen el rol de `AuthState.activeOrganization`);
  - aviso `Tu rol en "X" ahora es <rol>.`;
  - si el rol perdio alguna capacidad (administrar miembros o catalogos, gestionar Discussions, eliminar la organizacion), `workspaceResetVersion` cambia y `MyApp` reinicia la pila sobre `home`: las rutas abiertas pudieron cargar datos o acciones del rol anterior (por ejemplo, la administracion de miembros). Si el rol solo sumo permisos, no se reinicia nada.
- **Organizacion activa desaparecio** (suspension, abandono, eliminacion de la membership u organizacion eliminada): se aplica la regla de seleccion de siempre:
  - queda 1 organizacion: se selecciona;
  - varias: el selector (la preferencia invalida se borra);
  - ninguna: onboarding sin organizacion.

  El listener central de `MyApp` reinicia la pila (cambio de `activeOrganizationId`), con lo que se cierran los blocs tenant de la organizacion anterior. Aviso `Ya no tienes acceso a "X".` (y `Ahora trabajas en "Y".` si se selecciono otra).
- **Sin organizacion activa** (selector, onboarding, error de contexto): se aplica la regla de seleccion con el contexto nuevo. Por ejemplo, una invitacion aceptada desde otro dispositivo lleva al Workspace si es la unica organizacion.
- **Invitaciones pendientes**: la lista y el contador se reemplazan por los del contexto nuevo.
- **Nombre de una organizacion**: se reemplaza en todas las pantallas (todas lo leen de `AuthState`). Un cambio de nombre no reinicia la navegacion ni el Workspace.

## Invitaciones pendientes

- Se listan, se aceptan y se rechazan en `OrganizationSelectionPage`, en los dos modos (despues del login y desde el Workspace), y en `NoOrganizationPage`. Desde el Workspace aceptar no cambia la organizacion activa.
- El boton de organizacion activa de la AppBar (`ActiveOrganizationAction`) lleva un contador con las invitaciones pendientes; abre el selector.
- Aceptar: `POST /organization-invitations/:token/accept` y despues la recarga del contexto. Si el backend rechaza la invitacion (cancelada, vencida, ya aceptada: 400/403/404/409) se muestra su mensaje y se pide una actualizacion (`actionResult`), que quita la invitacion de la lista.
- Rechazar: boton `Rechazar` (contorno, color de error) junto a `Aceptar` en la misma tarjeta (`PendingInvitationsSection`), con un dialogo de confirmacion. `POST /organization-invitations/:token/reject` (sin body, 201 con `invitationId`, `organizationId` y `status: REJECTED`).
  - 201: aviso `Invitacion rechazada.`; `AuthPendingInvitationRejected` quita la invitacion de las pendientes en memoria (lista y contador) y pide una actualizacion para confirmarlo. No agrega memberships ni cambia la organizacion activa.
  - 400 (`not pending`: aceptada, rechazada o cancelada, tambien desde otro dispositivo; `has expired`), 404 y 403 (la invitacion es de otro usuario): mensaje propio y actualizacion, que muestra el estado real (por ejemplo, la organizacion ya aceptada en otro dispositivo).
  - Red, timeout o respuesta ilegible: `No pudimos confirmar si la invitacion se rechazo...`. No se reintenta (el rechazo pudo haberse aplicado y repetirlo responderia 400): la actualizacion muestra el estado real. 429 y 5xx: mensaje propio y actualizacion.
- Una sola respuesta a la vez: mientras se acepta o rechaza una invitacion, `Aceptar` y `Rechazar` quedan deshabilitados en todas las tarjetas (el loading solo en el boton pulsado), y en el selector tampoco se puede cambiar de organizacion (el cambio cerraria la pantalla y se perderia la actualizacion posterior).
- Antes de enviar el rechazo confirmado se comprueba que la sesion sea la misma y que la invitacion siga pendiente en el contexto.
- `REJECTED` es un estado propio (`InvitationStatus.rejected`, `Rechazada`) en el listado administrativo de invitaciones enviadas; como `ACCEPTED`, `EXPIRED` y `CANCELLED`, no ofrece `Cancelar`. Un valor desconocido sigue mostrandose como `Desconocida`. Limitaciones conocidas del rechazo y del renombrado: [organization-settings.md](organization-settings.md#limitaciones-conocidas).

## Concurrencia

- **Una carga por vez**: la actualizacion no se superpone con otra carga; la recarga siempre pide datos nuevos (una accion del usuario acaba de cambiar su pertenencia).
- **Ultima carga gana**: cada carga lleva un numero; solo se aplica la respuesta de la ultima iniciada. Una respuesta vieja nunca pisa a una mas nueva.
- **Cambios confirmados aplicados en memoria** (renombrado, rechazo): una actualizacion en segundo plano que empezo antes de aplicarlos se descarta, para no volver a mostrar el dato viejo; la actualizacion encolada trae el dato real. Una recarga completa en curso no se descarta: si empezo antes, puede mostrar el dato anterior por un instante hasta la actualizacion siguiente.
- **Sesion de la accion**: `AuthOrganizationRenamed` y `AuthPendingInvitationRejected` llevan el `sessionId` en el que se envio la request; si ya no es la sesion actual se ignoran. Ademas, los blocs de esas acciones viven con su pantalla o dialogo y se cierran con el logout o el cambio de cuenta.
- **Sesion**: cada cierre de sesion (logout, sesion vencida, sesion cerrada en otra pestana) cambia la generacion de sesion. Una respuesta iniciada antes no se aplica ni toca la organizacion activa ni la preferencia guardada; no puede restaurar el contexto despues del logout ni aplicarse a otra cuenta. Ademas, la actualizacion descarta un contexto cuyo `user.id` no es el de la sesion actual.
- **Organizacion activa**: seleccionar organizacion, aplicar un contexto y limpiar la organizacion al cerrar sesion pasan por una cola en `AuthBloc`, asi `OrganizationContext`, la preferencia persistida y `AuthState` no quedan apuntando a organizaciones distintas. Elegir una organizacion mientras se actualiza el contexto es seguro: la respuesta respeta la eleccion si sigue siendo valida.
- **Renovacion del Access Token**: la resuelve `HttpRestClient` con una renovacion compartida y un unico reintento; no genera cargas adicionales de `/me/context`.

## Aislamiento de peticiones entre cuentas (capa HTTP)

Aplica a toda request autenticada (GET y escrituras), no solo a `/me/context`. `HttpRestClient` es el unico que usa tokens y los obtiene de `AuthSessionManager`:

- La request se envia con el Access Token de la sesion vigente al iniciarla.
- Ante un 401, `renewRejectedAccessToken` compara el `sid` del token rechazado con la sesion actual. Si es de otra sesion (logout, cambio de cuenta, sesion cerrada en otra pestana) o no hay sesion, responde `Superseded`: la request falla con sesion expirada **sin reintento ni renovacion**, sin emitir senales de sesion y sin tocar las credenciales nuevas.
- Una renovacion iniciada en otra generacion de sesion se descarta (no se guarda ni se usa).
- `expireSession` solo cierra la sesion si el token rechazado sigue siendo el actual: una respuesta tardia de otra sesion no cierra la nueva.
- En Web, una pestana solo adopta credenciales rotadas por otra si son de la misma sesion (`sessionId`).

Cada respuesta tardia de la cuenta anterior le llega a su llamador como error. Los flujos globales la descartan (`AuthBloc` por generacion de sesion), y los blocs tenant ya se cerraron con la pila.

## Web: varias pestanas

Cada pestana tiene su propio `AuthBloc` y su propio limite de 30 s. La sesion es compartida ([auth-sessions.md](auth-sessions.md)); la preferencia de organizacion persistida tambien, pero la actualizacion en segundo plano no la relee si la organizacion activa de la pestana sigue siendo valida: elegir otra organizacion en una pestana no cambia la de las demas.

En Chrome, dos `GET /me/context` simultaneos de la misma pestana se serializan por la cache HTTP del navegador (la segunda espera a la primera), asi que en Web las respuestas llegan en orden. En Android/iOS pueden llegar desordenadas: lo cubre la regla de "ultima carga gana".

## Errores

| Situacion | Comportamiento |
| --- | --- |
| Red, timeout o 5xx en la actualizacion | Contexto anterior visible; aviso `No pudimos actualizar tus organizaciones` con `Reintentar` en el selector y el onboarding, con un texto breve segun el tipo (sin conexion, servidor no disponible, demasiados intentos, otro). El detalle tecnico va solo al log de depuracion (`[CONTEXT] sync failed: ...`, sin credenciales). En el Workspace no se interrumpe nada. |
| Red, timeout o 5xx en la recarga | Pantalla de error de contexto con `Reintentar` (comportamiento existente). |
| 401 | Renovacion y reintento; si la sesion no se puede renovar, login con aviso. |
| Organizacion activa perdida | Aviso y reinicio de la navegacion; ninguna ruta de esa organizacion queda abierta. |
