# Detalle de discussion: mensajes y composer

Como el detalle de una discussion decide que respuestas puede aplicar y que hace el composer cuando termina un envio. Se corrigio en el Prompt 59 a partir de dos defectos reproducidos en la auditoria del Prompt 58:

- la respuesta tardia de una discussion reemplazaba los mensajes de otra abierta despues en el panel del tablero;
- un error al cargar mas mensajes impedia limpiar el composer despues de un envio confirmado.

El contrato HTTP es el del backend (`teamflow_backend/docs/workspace-endpoints.md`, seccion de mensajes) y no cambio.

## Ciclo de vida

- **Panel del tablero** (pantallas anchas): `DiscussionMessageBloc` pertenece a la ruta `/discussions` y **sobrevive** al cambio de discussion y al cierre del panel. `DiscussionDetailPage` se recrea por discussion (`ValueKey`), con un composer nuevo.
- **Ruta de detalle y editor**: cada ruta crea su propio bloc y lo cierra al salir.
- **Cambio de organizacion, de cuenta, logout o sesion revocada**: la navegacion se reinicia y los blocs se cierran. Una respuesta posterior al cierre no tiene efecto. Por eso el bloc no conoce la organizacion ni la sesion: el datasource resuelve el `organizationId` en cada request.

## Respuestas tardias

Los handlers del bloc corren en paralelo, asi que el orden de llegada no dice nada sobre la vigencia de una respuesta.

- Cada carga inicial abre una **generacion** nueva. Toda lectura (carga, pagina siguiente, refresh) guarda la generacion y la discussion con las que empezo y se descarta, con exito o con error, si alguna ya no es la vigente. Cubre tanto A despues de B como una respuesta antigua de A despues de otra mas reciente de A.
- Las **escrituras** (enviar, editar, eliminar) no se descartan en el backend, pero solo modifican la lista si su discussion sigue activa. Una que quedo atras tampoco libera ni bloquea el composer actual.
- Las lecturas en curso anotan las escrituras que el backend confirma mientras tanto (`DiscussionMessageListRequest`) y las vuelven a aplicar sobre su respuesta: un refresh que leyo la base antes no hace desaparecer el mensaje recien enviado, no revierte una edicion ni muestra otra vez un mensaje eliminado.
- `DiscussionBloc` aplica solo el ultimo detalle pedido (`LoadDiscussionEvent`).

## Un resultado por operacion

`status` y `errorMessage` describen unicamente la **carga inicial**. Cada operacion publica su propio `DiscussionMessageOperationResult`, con el evento que la inicio y uno de estos resultados:

| Resultado | Cuando | Composer |
| --- | --- | --- |
| `confirmed` | El backend respondio 201. | Se quita el texto enviado. |
| `rejected` | Rechazo 4xx, o fallo antes de enviar. | Se conserva el texto y se muestra el error. |
| `uncertain` (solo envios) | Timeout, corte, 5xx o respuesta ilegible: el mensaje pudo guardarse. | Se conserva el texto, se avisa que no se pudo confirmar y se vuelve a leer la conversacion. |

La pagina reconoce el resultado de su envio comparando el evento, de modo que el error de otra operacion no lo cancela. El refresh es silencioso: si falla, se conserva lo que ya se mostraba.

## Composer

- Al confirmarse el envio se quita solo el texto que se envio. Lo que se escribio **a continuacion** mientras tanto se conserva; si el texto se modifico de otra forma, no se toca.
- Una segunda pulsacion de `Enviar` no crea otro mensaje mientras haya un envio en curso.
- Un envio nunca se reintenta solo.
- **Adjuntos**: usan el mismo camino; el texto del composer viaja como epigrafe y sigue las mismas reglas. A diferencia del texto, el archivo se sube al elegirlo y no queda seleccionado: si falla hay que elegirlo de nuevo. En el editor los archivos elegidos si se conservan para `Reintentar adjuntos`.

## Limitaciones conocidas

- **Sin idempotencia**: el backend no puede reconocer un envio repetido. Tras un resultado incierto, si la persona reenvia un mensaje que si se guardo, queda duplicado. Requiere un cambio de contrato.
- Sin conexion tambien se informa como incierto: el cliente HTTP no distingue si la request llego a salir.
- El refresh lee la primera pagina (los 50 mensajes mas antiguos). En conversaciones mas largas descarta las paginas ya cargadas, y para comprobar un envio incierto puede hacer falta `Cargar mas`.
- Si se abandona la discussion (se abre otra, se cierra el panel o se vuelve atras) con un envio en curso que falla, el texto se pierde con ese composer. El fallo no se informa si se abre otra discussion o se sale del detalle.
- El editor de discussions todavia muestra como error definitivo un adjunto con resultado incierto: `Reintentar adjuntos` puede duplicarlo.
- Los textos de error que no son de envios inciertos siguen siendo los del cliente HTTP o del backend.

Tambien siguen abiertos otros hallazgos de la auditoria del Prompt 58, fuera del alcance de esta correccion:

- Todo 403 se informa como falta de rol developer y no actualiza el acceso a la organizacion.
- Hay mensajes tecnicos o en ingles en pantalla (conexion, timeout, 5xx, 429, respuestas que no son JSON).
- Si falla la carga de mensajes o de catalogos queda el texto de lista vacia, sin reintento.
- El tablero puede recargarse en bucle al hacer scroll si el backend rechaza con 400 todos los cursores.
