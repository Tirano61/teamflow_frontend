# Configuracion de la organizacion: renombrado

Como el cliente Flutter permite cambiar el nombre de la organizacion activa. El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, seccion `PATCH /organizations/:organizationId`. El contexto del usuario (organizaciones, roles, actualizaciones) esta en [user-context.md](user-context.md).

## Donde y quien

- `OrganizationSettingsPage` (`Configuracion de organizacion`), seccion `General`.
- Solo el `OWNER` ve la fila `Nombre` editable (icono de lapiz). `/me/context` solo lista memberships `ACTIVE`, asi que un OWNER visible siempre tiene la membership activa. La regla es `MembershipRole.canRenameOrganization`.
- `ADMIN` ve el nombre y el slug de solo lectura. `DEVELOPER` y `MEMBER` no ven la seccion `General`.
- No se puede renombrar desde `Mi perfil` ni desde el selector.
- El slug nunca se edita.
- Es control visual: el backend responde 403 a cualquier rol que no sea OWNER.

## Formulario

`showRenameOrganizationDialog` (`lib/features/organizations/presentation/widgets/rename_organization_dialog.dart`):

- Muestra el nombre actual, el slug (que no cambia) y un campo con el nombre actual.
- Reglas de `OrganizationNameRules`, iguales a `UpdateOrganizationDto`: se recortan los espacios exteriores y el resultado debe tener entre 2 y 120 caracteres, sin restriccion de caracteres. El contador muestra el largo; el error aparece desde la primera edicion.
- `Guardar` deshabilitado si el nombre es invalido, si recortado es igual al actual o si hay un envio en curso. `Enter` guarda con las mismas condiciones.
- Durante el `PATCH` el dialogo no se puede cerrar (ni `Cancelar` ni tocar fuera) y `Guardar` muestra un indicador. `Cancelar` antes de guardar no envia nada.
- El dialogo observa `AuthState`: si el usuario deja de ser OWNER, cambia la organizacion activa o la sesion, el campo y `Guardar` se deshabilitan. Si el rol pierde permisos, el reinicio de navegacion existente (`workspaceResetVersion`) cierra el dialogo.

## Flujo

1. `OrganizationRenameBloc` (factory, vive con el dialogo) valida y llama a `RenameOrganization`.
2. `OrganizationRemoteDataSource.renameActiveOrganization` resuelve el `organizationId` contra `OrganizationContext` en el momento de la request y envia `PATCH /organizations/{organizationId}` con `{ "name": "<recortado>" }`. Ni la UI ni los eventos llevan `organizationId`.
3. Exito (200, `id`, `name`, `slug`, `role`): el dialogo emite `AuthOrganizationRenamed(sessionId, organizationId, name)` con los datos de la respuesta y se cierra con el aviso `Nombre de la organizacion actualizado.`
4. `AuthBloc` aplica el nombre a la organizacion con ese `id` dentro del contexto en memoria, solo si la sesion sigue siendo la misma y la organizacion sigue en el contexto, y pide `/me/context` (`actionResult`) para confirmarlo.

El selector, el boton de organizacion de la AppBar (`ActiveOrganizationAction`), la cabecera y la seccion `General` de Configuracion leen el nombre de `AuthState`, asi que se actualizan todos a la vez. No cambia `activeOrganizationId` ni `workspaceResetVersion`: la pila de navegacion y los blocs tenant del Workspace siguen como estaban.

## Errores

| Resultado | Que se muestra | Que se hace |
| --- | --- | --- |
| Nombre invalido (local o 400) | Error en el campo | Nada mas: no se escribio nada. |
| 403 (ya no es OWNER, membership no activa, organizacion eliminada o inexistente) | El dialogo se cierra con `No se pudo cambiar el nombre: ya no tienes permisos...` | Actualizacion de `/me/context`; si el rol perdio permisos o la organizacion desaparecio, el flujo existente reinicia la navegacion o cambia de organizacion. |
| Red, timeout, 5xx o respuesta ilegible | `No pudimos confirmar si el nombre se guardo...` en el dialogo, que queda abierto | Actualizacion de `/me/context`. **No se reintenta**: el nombre pudo haberse guardado. Si se guardo, el nombre actual pasa a ser el escrito y `Guardar` queda deshabilitado; si no, el usuario puede volver a guardar. |
| 429 | `Demasiados intentos...` | Nada mas: el backend no escribio. |
| 401 | | `HttpRestClient` renueva la sesion y reintenta una vez (comportamiento existente); si no puede, el flujo de sesion vuelve al login y el dialogo se cierra. |

Dos renombrados simultaneos (por ejemplo, desde dos dispositivos): gana el ultimo en escribir; cada cliente ve el nombre real en su siguiente actualizacion del contexto.

## Aislamiento

- El bloc vive con el dialogo: un logout, un cambio de cuenta o un cambio de organizacion reinician la pila, cierran el dialogo y su bloc, y una respuesta tardia ya no llega a ninguna pantalla.
- `AuthOrganizationRenamed` lleva el `sessionId` en el que se abrio el formulario: si no es la sesion actual, `AuthBloc` lo ignora.
- La organizacion se identifica por el `id` de la respuesta, nunca por la pantalla: una respuesta de otra organizacion no renombra la activa.

## Limitaciones conocidas

Aplican al renombrado y al rechazo de invitaciones ([user-context.md](user-context.md)).

- **Nombre anterior por un instante.** Si una recarga completa de `/me/context` (`AuthUserContextRefreshRequested`, la que sigue a crear una organizacion, aceptar una invitacion, abandonar o eliminar) esta en curso cuando se confirma un renombrado o un rechazo, esa recarga no se descarta: si salio antes del cambio puede mostrar el dato anterior hasta la actualizacion encolada, que trae el real. Las actualizaciones en segundo plano que salieron antes del cambio si se descartan.
- **Navegacion provocada por otros mecanismos.** Mientras se acepta o rechaza una invitacion, el selector no deja cambiar de organizacion. Pero si la pila se reinicia por otra via durante la request (tocar un push, perdida de permisos detectada en segundo plano, logout), la pantalla y su bloc se cierran y el resultado no se aplica en memoria: la invitacion o el nombre quedan como estaban hasta la siguiente actualizacion del contexto (volver a la app, abrir el selector, `Actualizar`). Si el usuario intenta responder otra vez una invitacion que ya no esta pendiente, recibe el 400 y el contexto se actualiza.
- **Enum `REJECTED` pendiente en Neon.** El backend con `REJECTED` (Prompt 51) ya esta integrado en `main`, pero en la base Neon `invitation_status_enum` todavia no incluye `REJECTED` (consulta de solo lectura del 2026-12-06). Hasta que se aplique ese cambio de forma controlada, el rechazo de invitaciones no debe usarse contra esa base. El cambio y su restriccion de rollback estan documentados en `teamflow_backend/docs/workspace-endpoints.md` ("Esquema en Neon: valor `REJECTED` de `invitation_status_enum`").
- **Contratos canonicos en el backend.** La documentacion de endpoints y la coleccion Postman vigentes son las de `teamflow_backend/docs/` (`workspace-endpoints.md` y `workspace.postman_collection.json`). Las copias de `docs/` de este repositorio estan desactualizadas y no se modificaron; sincronizarlas requiere una tarea especifica.
