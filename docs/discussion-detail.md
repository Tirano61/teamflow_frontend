# Detalle de discussion: mensajes y composer

Como el detalle de una discussion decide que respuestas puede aplicar y que hace el composer cuando termina un envio. Se corrigio en el Prompt 59 a partir de dos defectos reproducidos en la auditoria del Prompt 58:

- la respuesta tardia de una discussion reemplazaba los mensajes de otra abierta despues en el panel del tablero;
- un error al cargar mas mensajes impedia limpiar el composer despues de un envio confirmado.

El contrato HTTP es el del backend (`teamflow_backend/docs/workspace-endpoints.md`, seccion de mensajes). Desde el Prompt 61 los envios usan `Idempotency-Key` (seccion "Idempotencia del envio" de ese documento): ver "Envios pendientes e idempotencia".

## Ciclo de vida

- **Panel del tablero** (pantallas anchas): `DiscussionMessageBloc` pertenece a la ruta `/discussions` y **sobrevive** al cambio de discussion y al cierre del panel. `DiscussionDetailPage` se recrea por discussion (`ValueKey`), con un composer nuevo.
- **Ruta de detalle y editor**: cada ruta crea su propio bloc y lo cierra al salir.
- **Cambio de organizacion, de cuenta, logout o sesion revocada**: la navegacion se reinicia y los blocs se cierran. Una respuesta posterior al cierre no tiene efecto. Por eso el bloc no conoce la organizacion ni la sesion: el datasource resuelve el `organizationId` en cada request.

## Respuestas tardias

Los handlers del bloc corren en paralelo, asi que el orden de llegada no dice nada sobre la vigencia de una respuesta.

- Cada carga inicial abre una **generacion** nueva. Toda lectura (carga, pagina anterior, refresh) guarda la generacion y la discussion con las que empezo y se descarta, con exito o con error, si alguna ya no es la vigente. Cubre tanto A despues de B como una respuesta antigua de A despues de otra mas reciente de A.
- Las **escrituras** (enviar, editar, eliminar) no se descartan en el backend, pero solo modifican la lista si su discussion sigue activa. Una que quedo atras tampoco libera ni bloquea el composer actual.
- Las lecturas en curso anotan las escrituras que el backend confirma mientras tanto (`DiscussionMessageListRequest`) y las vuelven a aplicar sobre su respuesta: un refresh que leyo la base antes no hace desaparecer el mensaje recien enviado, no revierte una edicion ni muestra otra vez un mensaje eliminado.
- `DiscussionBloc` aplica solo el ultimo detalle pedido (`LoadDiscussionEvent`).

## Paginas cargadas

El backend pagina por posicion desde el mensaje mas antiguo: la pagina 1 trae los 50 primeros y los mensajes nuevos quedan en la ultima. La app muestra siempre desde una pagina (`DiscussionMessagePage.page`) hasta el mensaje mas reciente, sin huecos.

- **Abrir** muestra los ultimos mensajes. Se piden con `page=last`, en un solo pedido: el backend devuelve la ultima pagina y, si no esta completa, tambien la anterior, asi la pantalla no queda casi vacia. Responde en `page` el numero de la mas antigua que incluyo, y desde ahi se cargan las anteriores. Necesita un backend con `page=last`: uno anterior responde 400 y la conversacion no abre, asi que se publica antes que la app.
- **Subir** carga la pagina anterior al acercarse al principio. Si falla, no insiste sola: queda `Cargar anteriores`.
- El **refresh** relee desde la pagina mas antigua que se muestra hasta el final y reemplaza todo junto, asi refleja ediciones, eliminaciones y mensajes ajenos sin achicar la lista. Si falla una pagina, no cambia nada.
- **Eliminar** mensajes antiguos corre los siguientes hacia las paginas anteriores. Por eso cargar la anterior puede repetir alguno (se unen por `id`) pero no saltearlo, y el refresh sigue hacia atras si un mensaje que se mostraba pudo haber cambiado de pagina.
- Un mensaje que se sumo mientras el refresh leia (al cargar los anteriores) se conserva: la relectura no dice nada de el.
- Un refresh pedido durante otro se hace al terminar el primero.

### Desplazamiento

`DiscussionConversationList` usa dos listas que crecen en sentidos opuestos desde el borde inferior: arriba, los mensajes que habia al abrir y los anteriores; abajo, los que llegaron despues. Sumar mensajes en cualquiera de los extremos no mueve lo que se esta leyendo.

- Un mensaje nuevo baja la lista solo si ya se estaba cerca del final. Enviar uno propio la baja siempre.
- Una conversacion corta queda apoyada sobre el composer.
- La lista usa `reverse: true`, asi que el final de la conversacion es `minScrollExtent`. No reemplazarlo por `anchor: 1`: con un `anchor` distinto de 0 Flutter calcula mal a donde desplazarse para mostrar el campo enfocado.
- Al editar un mensaje, la lista se desplaza para dejar el cursor y los botones por encima del teclado. Si queda poco alto, como en una tablet horizontal, el composer se oculta hasta que se cierra el teclado o la edicion; su borrador se conserva.

### Mensajes agrupados

Los mensajes seguidos de una misma persona comparten una burbuja, con el avatar, el nombre y la fecha una sola vez. El grupo se corta cuando escribe otra persona, cuando pasan 10 minutos o mas entre un mensaje y el siguiente, o al cambiar el dia en la hora del dispositivo (`isConsecutiveMessage`).

- El grupo se calcula al dibujar, mirando el mensaje anterior y el siguiente: se rearma solo al recibir, eliminar o cargar anteriores.
- Cada mensaje sigue siendo un elemento propio de la lista y dibuja su tramo de la burbuja. Un grupo puede quedar repartido entre las dos listas del desplazamiento, asi que no conviene juntarlo en un solo widget.
- El alto de un mensaje no depende de si es el ultimo del grupo: que llegue otro no mueve lo que se esta leyendo.

## Un resultado por operacion

`status` y `errorMessage` describen unicamente la **carga inicial**. Cada operacion publica su propio `DiscussionMessageOperationResult`, con el evento que la inicio y uno de estos resultados:

| Resultado | Cuando | Composer |
| --- | --- | --- |
| `confirmed` | El backend respondio 201. | Se quita el texto enviado. |
| `rejected` | Rechazo 4xx sin ningun intento incierto antes, o fallo antes de enviar. | Se conserva el texto y se muestra el error. |
| `uncertain` (solo envios) | Timeout, corte, 5xx o respuesta ilegible: el mensaje pudo guardarse. | El texto pasa a la franja de pendientes, que lo informa, y se vuelve a leer la conversacion. |
| `unrepeatable` (solo envios) | 409 o 410 de idempotencia. | El texto pasa a la franja, sin `Reintentar`. |

La pagina reconoce el resultado de su envio comparando el evento, de modo que el error de otra operacion no lo cancela. El refresh es silencioso: si falla, se conserva lo que ya se mostraba.

Si falla la carga inicial, la conversacion muestra el error con `Reintentar`, no el texto de lista vacia. Un envio confirmado en ese estado vuelve a leer la conversacion, para no dejar a la vista solo el mensaje nuevo.

## Envios pendientes e idempotencia

### Identidad de un envio

Cada envio es un `PendingMessageSend`: clave UUID v4, usuario, organizacion, discussion, tipo, texto y, en adjuntos, nombre y bytes exactos (los de la imagen ya optimizada). Lo crea `SendDiscussionMessage.prepareText` / `prepareAttachment` una sola vez; `SendDiscussionMessage(clave)` hace un intento con esos datos guardados. Es el unico camino para enviar, tambien desde el editor y desde compartir contenido.

- La clave viaja en `Idempotency-Key` en `POST .../messages`, `POST .../messages/files` y `POST .../discussions` (ver "Crear una discussion"). La repeticion interna del cliente HTTP tras renovar el Access Token usa la misma.
- Un reintento manda siempre la operacion original. Nunca lee el composer.
- Un texto nuevo, aunque sea igual, es otra operacion con otra clave.
- Todo 201 confirma el envio. `Idempotency-Replayed` no se lee: es informativo y en Web no es accesible (el backend no lo expone por CORS). El mensaje se incorpora por `id`, asi que un reintento no lo duplica en pantalla.

### Franja de pendientes

`DiscussionPendingSends`, sobre el composer, muestra los envios sin confirmar de la discussion:

| Estado | Cuando | Acciones |
| --- | --- | --- |
| `sending` | Reintento en curso, o envio cuyo composer se cerro. | Ninguna. |
| `uncertain` | Algun intento pudo guardarse. | `Reintentar`, `Descartar` (con confirmacion). |
| `rejected` | Rechazo definitivo de un envio cuyo composer ya no estaba. | `Reintentar`, `Descartar`. |
| `conflict` | 409: la clave ya identifica otra solicitud. | `Descartar`. |
| `deleted` | 410: se habia guardado y su autor lo elimino. | `Descartar`. |

- El composer queda libre para otro mensaje, tambien durante un reintento.
- Despues de un intento incierto, un 401, 403, 404, 429 o cualquier otro rechazo de un reintento **no** prueba que el original no se guardo: sigue `uncertain`. Solo lo resuelven 201, 409 y 410.
- 409 y 410 se reconocen por el codigo y porque el mensaje nombra `Idempotency-Key`; otro 409 es un rechazo comun. Nunca se cambia la clave ni se reenvia. Un 400 por la clave es un defecto de la app y se informa como error interno.
- `Descartar` olvida la operacion en el dispositivo. No elimina el mensaje si el servidor llego a guardarlo.
- La conversacion no permite saber si un pendiente se guardo: el `GET` no devuelve la clave. No se adivina por el texto; lo resuelve `Reintentar`.

### Cuanto duran

`PendingMessageSendStore` es una instancia por ejecucion de la app, **solo en memoria**:

- sobreviven al cambio de discussion, al cierre del panel o de la ruta y a la reconstruccion de widgets;
- **cambio de organizacion**: se conservan, pero solo se ven y se pueden reintentar con su organizacion activa;
- **logout, sesion revocada o cambio de cuenta**: se eliminan. Una respuesta tardia no los repone;
- **reinicio de la app o recarga de la pagina**: se pierden con sus claves. Si el mensaje se habia guardado aparece en la conversacion; si no, hay que escribirlo de nuevo. Guardarlos en disco exigiria definir cifrado, limites de tamano y limpieza de contenido privado.

No hay cola en segundo plano ni reintentos automaticos. No se escriben claves ni contenido en logs.

## Crear una discussion

`CreateDiscussion` sigue las reglas de los envios: `prepare` genera la clave una sola vez y cada intento manda los mismos datos. Requiere un backend que acepte `Idempotency-Key` en `POST .../discussions`; uno anterior lo ignora y puede duplicar.

| Resultado | Cuando | Editor |
| --- | --- | --- |
| Confirmada | 201, nueva o repetida. | Sigue con los adjuntos o se cierra. |
| Rechazada | 4xx sin ningun intento incierto antes, o fallo antes de enviar. | Queda editable. El proximo intento usa otra clave. |
| Sin confirmar | Timeout, corte, 5xx, respuesta ilegible, o cualquier rechazo despues de un intento incierto. | Datos fijos (`DiscussionState.pendingCreation`), con `Reintentar` y `Descartar`. |
| 409 de idempotencia | La clave identifica otra solicitud. | Igual, sin `Reintentar`. |

- Los datos quedan fijos porque cambiarlos con la misma clave es un 409, y con otra puede crear dos discussions. Para cambiarlos hay que `Descartar`, que pide confirmacion y avisa de ese riesgo. Tambien se puede reintentar y editar la discussion despues.
- Mientras se crea no se puede salir del editor.
- Al salir, por `Cancelar` o volviendo atras, el tablero se entera: incorpora la discussion creada aunque falten adjuntos y, si quedo una creacion sin confirmar o descartada, vuelve a pedir el listado.

## Largo maximo de los textos

El backend acepta hasta **4000 caracteres** por texto (`@MaxLength(4000)`). La app aplica el mismo limite con `DiscussionMessageRules.validateContentLength` en:

| Texto | Donde se valida | Si lo supera |
| --- | --- | --- |
| Mensaje de texto | `DiscussionMessageBloc` | No se envia y el texto queda en el composer. |
| Texto que acompana a un archivo | `DiscussionMessageBloc` | No se sube el archivo y el texto queda en el composer. El archivo hay que elegirlo de nuevo. |
| Edicion de un mensaje | `DiscussionMessageBloc` | No se guarda y la edicion queda abierta con su texto. |
| Descripcion inicial al crear una discussion | `DiscussionEditorPage` | No se crea la discussion y el formulario queda como estaba. |

- El texto **no se recorta** para que entre: se informa el error y lo corrige el usuario. Solo se quitan, como siempre, los espacios exteriores, que no cuentan para el limite.
- La validacion ocurre **antes** de crear la operacion de envio: un texto rechazado no genera clave de idempotencia, no queda entre los pendientes y no hace ninguna request.
- `Reintentar` no vuelve a validar: manda la operacion original, que ya habia pasado el control.
- Los caracteres se cuentan como el backend (`isLength` de validator.js): por puntos de codigo Unicode, sin los selectores de variacion. Un emoji simple cuenta 1; uno compuesto, como una familia, cuenta cada una de sus partes.
- El backend sigue siendo quien decide.

## Composer

- Al confirmarse el envio, o al pasar a pendientes, se quita solo el texto que se envio. Lo que se escribio **a continuacion** mientras tanto se conserva; si el texto se modifico de otra forma, no se toca.
- Una segunda pulsacion de `Enviar` no crea otro mensaje mientras haya un envio en curso.
- Un envio nunca se reintenta solo.
- **Adjuntos**: usan el mismo camino; el texto del composer viaja como epigrafe y sigue las mismas reglas. A diferencia del texto, el archivo se sube al elegirlo y no queda seleccionado: si falla hay que elegirlo de nuevo. Un adjunto con resultado incierto si se conserva, en la franja de pendientes.
- **Tamano de los adjuntos**: antes de subir, un archivo de 25 MB o mas se rechaza con un aviso que dice el maximo, sin tocar el texto ni los adjuntos ya elegidos (`DiscussionMessageRules.validateAttachmentSize`). Se controla lo que se envia: una imagen adjuntada desde el detalle se mide despues de reducirla. El backend limita cada archivo, no el conjunto, con `WORKSPACE_ATTACHMENT_MAX_FILE_SIZE_BYTES` (25 MB por defecto) y rechaza tambien el que mide justo el maximo. No informa ese valor: si se cambia, hay que cambiar `attachmentMaxBytes`. Un 413 del backend se muestra en espanol y es un rechazo definitivo.
- **Copias temporales**: en Android e iOS `file_picker` copia el archivo elegido al almacenamiento temporal de la app. El envio y los reintentos usan los bytes en memoria, asi que esa copia se borra apenas se lee o se rechaza (`TemporaryCopies`, `lib/core/storage/temporary_copies.dart`). Solo se borra una ruta que este exactamente donde el plugin deja sus copias (Android: `cache/file_picker/<milisegundos>/`; iOS: `tmp/`); cualquier otra se ignora, porque puede ser el original. En Android, al abrir la app se borran tambien las del selector que quedaron de antes. En Web y escritorio no hay copias.
- **Editor**: cada adjunto es una operacion con su clave. `Reintentar adjuntos` repite la misma operacion si quedo incierta y no vuelve a subir los confirmados; si se sale, el incierto queda en la franja de la discussion. Uno que no se puede repetir (409 o 410) se saltea.

## Limitaciones conocidas

- La creacion sin confirmar de una discussion vive en el editor: si se sale o se cierra la app, su clave se pierde y crearla de nuevo puede duplicarla.
- El cliente HTTP corta a los 15 segundos, salvo las subidas de archivos, que suman 1 segundo por cada 100 KB: unos 25 s con 1 MB, 1 minuto con 5 MB y 4 minutos y medio con 25 MB. El tope es de 5 minutos, porque Node corta ahi la request que no termino de recibir. Con una red mas lenta que eso, cada reintento vuelve a subir todo y puede quedar otra vez incierto: no duplica, pero puede no confirmarse nunca.
- Conexiones reutilizadas: fuera de Web, la app descarta a los 3 segundos las que no usa (`createApiHttpClient`), porque Node las cierra a los 5 o 6. Antes las guardaba 15 segundos y abrir un tema justo cuando el servidor cerraba mostraba "No hay conexion con el servidor". Si una lectura (GET) igual sale por una conexion cerrada, se repite una sola vez. Una escritura no se repite nunca: queda incierta. El valor tiene que ser siempre menor que el del servidor o proxy.
- Durante una subida lenta el composer no deja enviar otro mensaje hasta que termina o se cumple el limite. Se puede salir de la discussion: la subida sigue.
- Los archivos pendientes ocupan memoria hasta que se confirman o se descartan.
- Escribir de nuevo a mano un mensaje pendiente crea otro mensaje: es otra operacion.
- Sin conexion tambien se informa como incierto: el cliente HTTP no distingue si la request llego a salir.
- El refresh hace un request por pagina cargada.
- Abrir una conversacion de mas de 100 mensajes descarta la pagina 1 que se pidio para saber cuantas hay. Evitarlo requiere que el backend permita pedir la ultima pagina directamente.
- Si se esta leyendo mas arriba y llega un mensaje nuevo, no hay un aviso en pantalla.
- Si se abandona la discussion con un envio en curso que falla, el fallo no se avisa en ese momento: queda en la franja de pendientes al volver a abrirla.
- Si se sale del editor con adjuntos rechazados o todavia no enviados, esos archivos se pierden y hay que elegirlos de nuevo desde el detalle.
- Los textos de error que no son de envios inciertos siguen siendo los del cliente HTTP o del backend.

Tambien siguen abiertos otros hallazgos de la auditoria del Prompt 58, fuera del alcance de esta correccion:

- Todo 403 se informa como falta de rol developer y no actualiza el acceso a la organizacion.
- Hay mensajes tecnicos o en ingles en pantalla (conexion, timeout, 5xx, 429, respuestas que no son JSON).
- (Corregido) El tablero podia recargarse en bucle al hacer scroll si el backend rechazaba con 400 todos los cursores. Ahora se recarga una sola vez y despues muestra el error con `Reintentar`.
