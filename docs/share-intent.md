# Compartir contenido en TeamFlow: selector de discusiones

Cuando otra app comparte un archivo con TeamFlow, el composer `Compartir en TeamFlow` permite elegir la discussion de destino de la organizacion activa y enviarlo como mensaje. Desde el Prompt 57 el selector recorre **todas** las discussions con la paginacion por cursor del backend; antes pedia una sola pagina con `limit=100` y no ofrecia las mas antiguas.

El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, seccion "GET /organizations/:organizationId/workspace/discussions" (paginacion, cursor y consistencia), verificado contra el backend aislado de `main` (`a47c8cb`). No se cambio el backend.

## Alcance

- **Android**: `receive_sharing_intent` entrega el archivo compartido (`ACTION_SEND`).
- **iOS**: el codigo Dart es el mismo, pero el proyecto no tiene Share Extension ni App Group configurados, asi que hoy no llega contenido compartido.
- **Web y escritorio**: `ShareIntentNoOpDataSource`; el composer no se abre solo. Si se navega a `/share-intent/compose` sin contenido pendiente muestra "No hay contenido compartido pendiente".
- Se procesa solo el primer archivo (con aviso si llegaron varios). Tipos admitidos: `IMAGE`, `AUDIO`, `VIDEO` y `FILE`.
- Todo opera contra la organizacion activa: los datasources resuelven el `organizationId` desde `OrganizationContext` en cada request. Ni el bloc ni los widgets lo reciben.

## Flujo

1. El archivo recibido queda como contenido pendiente en `ShareIntentBloc`.
2. Con el Workspace listo (sesion, `/me/context` y organizacion activa validada), `app.dart` abre la ruta `/share-intent/compose`. Si la sesion no esta lista (login, seleccion de organizacion, usuario sin organizaciones) el contenido espera.
3. El composer pide la **primera pagina** del selector y muestra una vista previa del archivo y el campo `Discusion`.
4. El campo abre el **selector** (bottom sheet `Elegir discusion`): lista paginada, filtro local por titulo, pie de carga y reintento.
5. Al elegir una discussion el selector se cierra y el campo la muestra (`Destino: ...`).
6. `Enviar` sube el archivo con `POST .../discussions/:id/messages/files`. Al terminar bien, el composer se cierra y se abre la discussion de destino con el mensaje nuevo: esa es la confirmacion.
7. `Cancelar` descarta el contenido pendiente, el recorrido, la seleccion y el filtro. El boton "atras" del sistema cierra el composer **sin** descartar nada (comportamiento existente).

## Contrato usado

| Endpoint | Uso | Notas |
| --- | --- | --- |
| `GET /organizations/:organizationId/workspace/discussions?limit=50[&cursor=...]` | Paginas del selector. | Sin filtros. `items`, `pageInfo.nextCursor`, `pageInfo.hasNextPage` y `summary.total` (solo en la primera pagina). Orden `createdAt` DESC, `id` ASC. |
| `GET /organizations/:organizationId/workspace/discussions/:id` | Preseleccion de la discussion abierta cuando llego el contenido, si no esta en la primera pagina. | 404 o 403: no se preselecciona nada. |
| `POST /organizations/:organizationId/workspace/discussions/:id/messages/files` | Envio, con `Idempotency-Key` desde el Prompt 61. | Membership `ACTIVE`, cualquier role. |

Todos salen de `ApiEndpoints` a traves de los casos de uso existentes (`GetDiscussions`, `GetDiscussion`, `SendDiscussionMessage`).

## Paginacion y cursor

- **Tamano de pagina: 50.** El tablero usa 20; el selector solo muestra titulo, status y fecha, asi que una pagina mas grande llega antes a las discussions antiguas con menos pedidos. El backend recorta cualquier valor a 100.
- **Primera pagina** al abrir el composer (y en cada reintento). Se muestra apenas llega.
- **Paginas siguientes** con `pageInfo.nextCursor`, una a la vez:
  - automaticamente al acercarse al final de la lista (`DiscussionInfiniteScroll`, el mismo componente del tablero: precarga a un alto de pantalla del final, y pide la siguiente si la lista no llega a llenar el selector);
  - o con `Cargar mas` en el pie (`DiscussionLoadMoreFooter.values`).
- Se ignora un pedido si ya hay uno en curso o si no hay cursor vigente: no hay solicitudes duplicadas.
- Las discussions se agregan en el orden del backend y **sin repetidos** (por `id`). Una discussion sin `id` no se ofrece.
- La carga termina cuando `hasNextPage` es `false`. El resumen indica `N de TOTAL discusiones cargadas` mientras haya paginas y `N discusiones` al final.
- No hay paginacion por numero de pagina.
- El cursor es opaco y pertenece al **recorrido vigente**: cada recorrido nuevo (apertura del composer, reintento de la primera pagina, cursor rechazado, cambio de contexto, cancelacion o envio exitoso) invalida el anterior, y una pagina pedida para un recorrido anterior se descarta al llegar.
- **Cursor rechazado** (400 `Invalid cursor` / `Cursor does not match the current filters` en una pagina siguiente): igual que el tablero, se descarta el recorrido y se vuelve a pedir la primera pagina, con el aviso "La lista de discusiones se actualizo desde el inicio." (SnackBar y, si el selector esta abierto, tambien dentro del selector, porque el SnackBar queda debajo de la hoja). La seleccion se conserva. Esa recarga automatica se hace **una sola vez**: si el cursor nuevo tambien se rechaza, queda "No se pudieron cargar más discusiones." en el pie, y `Reintentar` vuelve a pedir desde la primera pagina. Se habilita otra cuando el recorrido supera la cantidad de discussions que tenia al rechazarse el cursor, o al empezar un recorrido por otro motivo (abrir el composer, reintentar la primera pagina).
- Consistencia (garantias del backend): una discussion creada durante el recorrido no aparece hasta el proximo recorrido; una eliminada entre paginas no aparece en las siguientes, pero sigue en las ya cargadas hasta recargar; un cambio de status no la mueve.

## Busqueda

- El backend **no ofrece busqueda por texto** en este endpoint (ningun parametro `search`/`q`), y Flutter no inventa uno.
- El selector tiene un **filtro local por titulo** que actua solo sobre las paginas ya cargadas, y lo dice: el campo es "Filtrar las cargadas por titulo" y, con paginas pendientes, el resumen aclara "El filtro solo busca entre las N discusiones cargadas. Carga mas para ampliarlo." Con todo cargado: "El filtro busca entre las N discusiones de la organizacion".
- Con el filtro activo no se piden paginas automaticamente (una lista corta de coincidencias terminaria descargando todas las discussions); `Cargar mas` sigue disponible.
- Una busqueda global (sin cargar paginas) requiere un parametro de busqueda nuevo en el backend. Queda como pendiente del backend; no se hizo en este prompt.

## Seleccion y envio

- Un unico destino. Solo se acepta una discussion del recorrido vigente: una eleccion hecha sobre una lista anterior (otra organizacion o una lista ya reemplazada) se ignora.
- La seleccion se guarda como discussion completa (no solo el id): se sigue mostrando aunque el recorrido se reinicie y ya no este entre las paginas cargadas.
- Preseleccion: la discussion que estaba abierta al llegar el contenido se preselecciona si esta en la primera pagina o, si no, pidiendola por id. Nunca reemplaza una eleccion posterior del usuario.
- Cargar mas paginas no toca el contenido pendiente ni la seleccion.
- Un envio a la vez: mientras se envia, el destino no se puede cambiar y un segundo toque de `Enviar` no vuelve a subir el archivo. El envio **no se reintenta** automaticamente.
- Un archivo de 25 MB o mas no se puede enviar: el composer lo avisa al abrirse, con el maximo, y `Enviar` queda deshabilitado (ver "Composer" en `discussion-detail.md`). El archivo va con su tamano original, tambien si es una imagen.
- Si el backend rechaza el envio (por ejemplo 404 `Discussion not found` porque la discussion se elimino), se muestra el error y se conservan el contenido y la seleccion para elegir otra o reintentar. Volver a enviar es una operacion nueva, con otra clave.
- **Resultado incierto** (timeout, corte, 5xx): el archivo, con sus bytes y su clave UUID v4, pasa a los envios pendientes de la discussion de destino. El composer se cierra, se abre esa discussion con un aviso y desde su franja se reintenta sin duplicar o se descarta. Ver "Envios pendientes e idempotencia" en `discussion-detail.md`. No queda en el composer: elegir otro destino desde ahi podria dejar el archivo en dos discussions.
- **Copia temporal**: en Android el plugin copia el archivo recibido en `cache/` (y una miniatura si es un video). Cada `Enviar` lo lee de ahi, asi que la copia se conserva mientras el contenido este pendiente, tambien despues de un rechazo o de "atras", y se borra cuando deja de estarlo: enviado, pasado a los envios pendientes (que guardan los bytes), cancelado, reemplazado por otro archivo o descartado al cerrar la sesion. Si el plugin entrega la ruta del original, no se toca (`TemporaryCopies`, ver "Composer" en `discussion-detail.md`).
- Cada archivo compartido es una operacion con su propia clave. No se admiten lotes (`SEND_MULTIPLE`).
- Los permisos son los del backend: cualquier Membership `ACTIVE` puede listar y enviar archivos.

## Errores y recuperacion

| Caso | Comportamiento |
| --- | --- |
| Falla la primera pagina | Mensaje con `Reintentar` en el composer y en el selector. Reintentar empieza un recorrido nuevo. |
| Falla una pagina siguiente (500, sin conexion, timeout, 403) | Se conservan las paginas cargadas; el pie muestra el error y `Reintentar` repite la misma pagina con el mismo cursor. No se reintenta sola, tampoco si la lista seguia desplazandose cuando llego el error. |
| 400 por cursor en una pagina siguiente | Recorrido nuevo desde la primera pagina, con aviso, una sola vez. Si vuelve a fallar, error en el pie con `Reintentar` (ver "Paginacion y cursor"). |
| 403 `Membership is not active` (Membership suspendida a mitad del recorrido) | Error en el pie con `Reintentar`. Si la Membership vuelve a `ACTIVE`, el mismo cursor sigue sirviendo. El texto es el generico de `HttpRestClient` para 403 (ver "Limitaciones"). |
| 401 | Flujo de sesion existente (refresh o vuelta al login). |
| Organizacion sin discussions | "Esta organizacion todavia no tiene discusiones." |
| Discussion eliminada despues de cargarla | Sigue en la lista hasta recargar; el envio responde 404 y se muestra el error. |

Los mensajes provienen del mapeo de `Failure` existente.

## Cambio de organizacion y de sesion

`app.dart` envia `ShareIntentAuthStatusChangedEvent` cuando cambian la autenticacion, la disponibilidad del Workspace o la organizacion activa. Con cada evento el bloc:

- descarta las discussions, el cursor, la seleccion y el filtro del contexto anterior (no se mezclan organizaciones ni cuentas, y no se reutilizan cursores);
- incrementa una generacion de contexto: cualquier pagina, preseleccion o envio que termine despues pertenece al contexto anterior y se descarta (no reabre el selector ni cambia una seleccion posterior);
- **cambio de organizacion**: conserva el contenido pendiente y, con el Workspace listo, reabre el composer con un recorrido nuevo en la organizacion nueva (el cambio de organizacion ya reinicia la pila de navegacion);
- **logout o cambio de cuenta**: descarta el contenido pendiente con el aviso "Se descarto el contenido compartido al cerrar la sesion.". Una respuesta tardia con credenciales anteriores no se aplica;
- **usuario sin organizaciones**: el contenido queda pendiente y no se piden discussions.

Si un envio empezo en otro contexto y ya se habia subido, su resultado no abre la discussion en el contexto nuevo; si el mismo contenido seguia pendiente se descarta con aviso para no compartirlo dos veces. Si quedo incierto, tambien: sigue entre los pendientes de su discussion y se puede reintentar al volver a esa organizacion. Con logout o cambio de cuenta los pendientes se eliminan.

## Estado y ciclo de vida

- `ShareIntentBloc` vive lo que vive la app (una instancia creada en `app.dart`, porque recibe el contenido compartido en cualquier momento). Su recorrido del selector es independiente del `DiscussionBloc` del tablero: no comparten estado, cursor ni filtros, y el tablero no cambio de comportamiento.
- El recorrido se conserva al cerrar y reabrir el selector y con "atras"; se descarta al cancelar, al enviar con exito y con cada cambio de contexto.

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `ShareIntentBloc` | `lib/features/share_intent/presentation/bloc/share_intent_bloc.dart` | Contenido pendiente, recorrido paginado (primera pagina, siguientes, cursor rechazado), preseleccion, seleccion y envio. Generacion de contexto y recorrido vigente. |
| `ShareIntentState` / eventos | `.../bloc/share_intent_state.dart`, `share_intent_event.dart` | Estado de paginacion (`discussions`, `discussionsNextCursor`, `discussionsHasNextPage`, `discussionsTotal`, errores de primera y siguiente pagina), `selectedDiscussion`, filtro local. Eventos `ShareIntentLoadDiscussionsEvent` y `ShareIntentLoadMoreDiscussionsEvent`. |
| `ShareIntentComposePage` | `.../pages/share_intent_compose_page.dart` | Vista previa, campo de destino que abre el selector, errores de la primera pagina y del envio, `Cancelar` / `Enviar`. |
| `ShareDiscussionPickerSheet` | `.../widgets/share_discussion_picker_sheet.dart` | Bottom sheet del selector: lista, filtro local, resumen, estados vacio/carga/error, pie de paginacion y aviso de recorrido reiniciado. |
| `DiscussionInfiniteScroll`, `DiscussionLoadMoreFooter.values` | `lib/features/discussions/presentation/pages/discussions_page/widgets/` | Reutilizados del tablero (el pie recibe valores en lugar de `DiscussionState`). |
| `GetDiscussions`, `GetDiscussion`, `SendDiscussionMessage` | casos de uso existentes | Listado, preseleccion y envio (el mismo del detalle). |

## Pruebas manuales (Prompt 57, 12/12/2026)

Contra un backend aislado (`dist` de `main` `a47c8cb`, puerto 3100) con PostgreSQL embebido (base `teamflow_p57_test`, puerto 55457), Cloudinary simulado, Firebase deshabilitado y un proxy de inyeccion de fallos en 3101. App en modo debug en un emulador Android temporal (`emulator-5580`). Sin Neon, sin notificaciones reales, sin cuentas reales y sin las tablets T10A/SKY. Organizaciones de prueba con 0, 1, 19, 20, 21, 50, 101, 230 y 1000 discussions; usuarios `own` (OWNER de todas), `mem` (MEMBER de dos) y `none` (sin organizaciones).

Contrato por API: con `limit=50` cada organizacion se recorre completa, sin repetidos (50 exactas: una pagina con `hasNextPage: false`; 1000: 20 paginas); cursor alterado, de otra organizacion o de otro usuario: 400 `Invalid cursor`; Membership suspendida a mitad del recorrido: 403 `Membership is not active`, y tras reactivarla el mismo cursor responde 200.

UI:
- 0 discussions: estado vacio. 1, 19, 20, 21 y 50: una sola pagina, sin pie. 101: 50+50+1. 230: 5 pedidos, 230 unicas, ultima `G-001`. 1000: 20 paginas, 1000 unicas.
- Seleccionar en la primera pagina, en la posicion 137, 161, 230 (la mas antigua) y 701 (via filtro).
- Envio a la discussion 230 con doble toque rapido: una sola subida y un solo mensaje; se abre la discussion de destino. Envio como MEMBER: 201.
- 500 y conexion cortada en una pagina siguiente: error en el pie, sin reintento automatico (tampoco con la lista en movimiento), `Reintentar` recupera.
- Cursor alterado: 400, recorrido desde la primera pagina con aviso dentro del selector y seleccion conservada.
- 403 inyectado en una pagina siguiente: error con `Reintentar`.
- Pagina demorada 8 s y selector cerrado + `Cancelar` antes de la respuesta: la respuesta se descarta y nada se reabre.
- Primera pagina demorada y cambio de organizacion: el composer se reabre en la organizacion nueva con sus discussions; la respuesta de la anterior se descarta. Cambio de organizacion con el composer y con el selector abiertos: recorrido nuevo en la organizacion nueva.
- Logout con la primera pagina en curso: contenido descartado con aviso; la respuesta tardia (401) no cambia nada.
- Usuario sin organizaciones: el contenido queda pendiente, sin composer ni pedidos. Cambio de cuenta a `mem` (varias organizaciones): seleccion de organizacion, solo sus discussions, otra sesion.
- Discussion eliminada (en la base aislada) despues de elegirla: envio 404 `Discussion not found`, contenido y seleccion conservados, sin subida.
- `Cancelar`: limpia contenido, recorrido, seleccion y filtro, sin subidas.
- Filtro local sobre 1000 cargadas: 10 coincidencias en menos de 1 ms, sin pedidos.
- Regresion del tablero: primera pagina `limit=20` y siguientes con cursor, sin cambios.
- Logs de Flutter y logcat de la app sin JWT, `Bearer`, refresh tokens ni cursores.

## Limitaciones

- Si la app se cierra con un archivo compartido todavia pendiente, su copia queda en `cache/` hasta que Android la limpie o se comparta otro con el mismo nombre: ahi no se puede distinguir de otros archivos, y por eso no se borra al abrir.
- Sin busqueda global: el filtro solo cubre lo cargado (ver "Busqueda").
- Con muchas discussions, llegar a una muy antigua requiere desplazarse y cargar varias paginas (1000 discussions: 20 pedidos de 50).
- Un 403 se muestra con el texto neutral de `HttpRestClient` ("No tienes permiso para realizar esta acción o tu acceso cambió..."), sin distinguir la causa: el backend no envia un codigo que la identifique. Los errores de red se muestran sin detalle tecnico.
- Despues de "atras", un contenido compartido nuevo reabre el composer con la seleccion y el filtro anteriores (comportamiento existente; `Cancelar` los limpia).
- iOS no recibe contenido compartido (falta la Share Extension). El selector no usa codigo de plataforma.
- No se probo en dispositivos Android ni iOS reales; Android se probo en emulador y se compilo, Web se compilo, iOS se reviso estaticamente.

## Documentacion del backend pendiente

- La documentacion canonica (`teamflow_backend/docs/workspace-endpoints.md`) no se modifico desde este repositorio. Al integrar este cambio, el backend deberia actualizar en la seccion "GET .../discussions" la "Limitacion conocida del cliente" de "Uso desde Flutter" y el punto 1 de "Pendientes conocidos (Prompt 56)", que todavia dicen que el selector solo ofrece las 100 discussions mas recientes.
- Una busqueda global en el selector necesitaria un parametro de busqueda nuevo en este endpoint (con su documentacion y Postman).
