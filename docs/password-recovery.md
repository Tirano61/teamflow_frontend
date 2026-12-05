# Recuperacion de contrasena por email en Flutter

Permite recuperar una cuenta cuya contrasena se olvido, con un codigo de 6 digitos enviado por email. El contrato HTTP es el del backend: `teamflow_backend/docs/workspace-endpoints.md`, secciones "Recuperacion de contrasena (/auth/password-recovery)" y "Rate limiting de autenticacion" (scopes `password-recovery-request` y `password-recovery-reset`). Implementado en el Prompt 50 (05/12/2026) sobre el backend del Prompt 49.

## Alcance

- Funciona **sin sesion y sin organizacion**: no usa `OrganizationContext`, no lleva `organizationId` ni Access Token.
- **No modifica el sistema de sesiones**: no crea sesiones, no emite ni guarda tokens, no llama a `POST /auth/logout` ni a un logout global. Al confirmar el reset el backend ya revoca todas las sesiones del usuario; el usuario inicia sesion despues desde el login, como siempre.
- No guarda nada en almacenamiento: ni el email, ni el codigo, ni las contrasenas.

## Endpoints

| Metodo | Ruta | Body | Respuesta | `ApiEndpoints` |
| --- | --- | --- | --- | --- |
| POST | `/auth/password-recovery/request` | `{ "email" }` | 202 `{ ok, message }`, siempre igual | `authPasswordRecoveryRequest` |
| POST | `/auth/password-recovery/reset` | `{ "email", "code", "newPassword" }` | 200 `{ ok, message }` | `authPasswordRecoveryReset` |

Las dos son publicas para `HttpRestClient` (prefijo `auth`, fuera de `_protectedAuthPaths`): no llevan Access Token y un 401 no dispara renovaciones. El `message` del backend (en ingles) no se muestra.

## Componentes

| Pieza | Archivo | Responsabilidad |
| --- | --- | --- |
| `PasswordRecoveryRemoteDataSource` | `lib/features/auth/data/datasources/password_recovery_remote_data_source.dart` | Las dos requests. Traduce los 400 y 429 documentados; deja pasar 5xx, red y respuestas ilegibles. |
| `PasswordRecoveryAcknowledgementModel` | `lib/features/auth/data/models/password_recovery_acknowledgement_model.dart` | Exige `ok: true`; un 2xx sin esa confirmacion se trata como respuesta ilegible. |
| `PasswordRecoveryRepository` | `lib/features/auth/domain/repositories/` y `data/repositories/` | Mapea excepciones a `Failure` con `mapExceptionToFailure`. No usa `AuthRepository` ni la sesion. |
| `RequestPasswordRecovery`, `ResetPasswordWithCode` | `lib/features/auth/domain/usecases/` | Casos de uso. |
| `PasswordRecoveryRules` | `lib/features/auth/domain/validation/password_recovery_rules.dart` | Codigo de 6 digitos (`^[0-9]{6}$`). Correo y contrasena nueva delegan en `RegistrationRules` (las mismas reglas que el registro y `POST /me/password`, `IsAccountPassword` en el backend). |
| `InvalidRecoveryCodeException` / `InvalidRecoveryCodeFailure` | `lib/core/error/` | 400 `Invalid or expired recovery code`. Subclases de `ValidationException`/`ValidationFailure`. |
| `PasswordRecoveryBloc` | `lib/features/auth/presentation/bloc/password_recovery_*.dart` | Pasos, reenvio, limites y resultados inciertos. Factory con alcance de la ruta. |
| `PasswordRecoveryPage` | `lib/features/auth/presentation/pages/password_recovery_page.dart` | Los dos pasos en una sola ruta, la vista de exito y la vuelta al login. |
| Widgets | `lib/features/auth/presentation/widgets/password_recovery_widgets.dart` | Aviso, mostrar/ocultar contrasena y boton `Reenviar codigo` con cuenta regresiva. |

## Navegacion

- Enlace `¿Olvidaste tu contrasena?` en el login, entre `Iniciar sesion` y `Crear cuenta`. Abre la ruta `/password-recovery` (`AppRoutes.passwordRecovery`) pasando el correo escrito en el login como argumento (en memoria, no en la URL).
- Con una sesion activa la ruta resuelve igual que `/login` (destino posterior al login): la contrasena propia se cambia desde `Mi perfil`.
- La ruta se cierra devolviendo `PasswordRecoveryRouteResult` (`email` + `exit`: `cancelled`, `succeeded`, `outcomeUnknown`). El login precarga el correo, borra el campo de contrasena y muestra un aviso segun como termino.
- Atras: en el paso 1 vuelve al login; en el paso 2 vuelve al paso 1 (para corregir el correo), salvo con un reset sin confirmar (vuelve al login con su aviso); en la vista de exito vuelve al login. Mientras viaja el reset no se sale (como maximo el timeout de 15 s del cliente HTTP). Durante la solicitud del codigo si se puede salir: la respuesta tardia la ignora el bloc ya cerrado.
- Tras una recarga de Flutter Web en `/password-recovery` la pila se reinicia sobre el login, como en `/register`.

## Paso 1: pedir el codigo

1. Campo de correo con la validacion local de `RegistrationRules.validateEmail`. Se envia recortado; el backend normaliza (minusculas).
2. `Enviar codigo` deshabilitado mientras viaja la request (`Enviando...`). Un envio por vez.
3. 202: pasa al paso 2 con el mensaje "Si existe una cuenta con ese correo, recibiras un codigo para recuperar tu contrasena. Puede tardar unos minutos: revisa tambien la carpeta de spam." El 202 **no** confirma que la cuenta exista ni que el correo haya salido.
4. `Ya tengo un codigo`: pasa al paso 2 sin otra solicitud (por ejemplo, al volver al flujo despues de pedirlo).
5. Si la app ya pidio un codigo para el mismo correo hace menos de 60 segundos, `Enviar codigo` pasa al paso 2 sin enviar nada ("Hace poco pediste un codigo para este correo...").

## Paso 2: codigo y contrasena nueva

- Muestra el correo y `Cambiar correo` (vuelve al paso 1, borra el codigo y las contrasenas).
- Codigo: teclado numerico, solo digitos (al pegar `123 456` quedan los digitos), maximo 6, `AutofillHints.oneTimeCode`. Se envia como string: conserva los ceros a la izquierda.
- Contrasena nueva y confirmacion con mostrar/ocultar, mismas reglas y textos que el registro. Los errores por campo aparecen despues del primer intento de envio.
- Texto fijo: el codigo tiene 6 digitos, vence a los 10 minutos de enviado y sirve una sola vez.
- `Cambiar contrasena` deshabilitado mientras viaja la request, despues de un reset sin confirmar y tras el exito.

## Reenvio

- `Reenviar codigo` se habilita 60 segundos despues de la ultima solicitud aceptada, con cuenta regresiva (`Reenviar codigo en 0:42`). Es una **ayuda de la interfaz** con el reloj local: el backend aplica sus propios cupos (60 s entre codigos, 5 por hora y 10 por dia por cuenta) y descarta en silencio, respondiendo el mismo 202, las solicitudes que los superan.
- Nunca se envia nada automaticamente: cada solicitud es un toque del usuario.
- Mensaje de reenvio: "Si existe una cuenta con ese correo, recibiras un codigo nuevo. Usa el del correo mas reciente: cuando llega, reemplaza a los anteriores." Un codigo nuevo vacia el campo del codigo (las contrasenas se conservan).
- Desde la tercera solicitud aceptada se agrega: "Ya pediste varios codigos. Por seguridad hay un limite de solicitudes y las que lo superan no envian correo..."
- Cambiar a otro correo reinicia la espera, el contador y el bloqueo de un reset sin confirmar.

## Rate limiting (429)

- Mensaje: "Demasiados intentos." y la espera si se conoce (`Vuelve a intentarlo en 2 minutos`, redondeada hacia arriba), o "Espera unos minutos antes de volver a intentarlo." si no.
- Solicitud: si `Retry-After` es legible, el reenvio queda deshabilitado hasta entonces (la cuenta regresiva lo muestra). Reset: si es legible, `Cambiar contrasena` responde con la espera restante sin enviar nada.
- **Flutter Web no puede leer `Retry-After`**: el backend no lo incluye en `Access-Control-Expose-Headers` (`Content-Type, Authorization, Accept`). En Web se muestra la espera generica y no se inventa un tiempo. Android e iOS lo leen. No se cambio el CORS del backend.

## Resultado del reset

| Caso | Respuesta | UI |
| --- | --- | --- |
| Exito | 200 | Vista "Contrasena actualizada" (las sesiones de todos los dispositivos se cerraron). Borra el codigo y las contrasenas. `Ir a iniciar sesion` (o atras) vuelve al login con el correo y "Contrasena actualizada. Inicia sesion con la nueva." |
| Codigo incorrecto, vencido, usado, reemplazado, bloqueado o fallido; email inexistente | 400 `Invalid or expired recovery code` (unico rechazo, no distingue causas) | "El codigo es incorrecto o vencio. Revisalo o pide otro y usa el del correo mas reciente." mas una indicacion de probar el login si el usuario esta seguro de que el codigo era correcto (ver "Reintento del navegador"). No muestra intentos restantes. El formulario sigue editable. |
| Contrasena igual a la actual | 400 `New password must be different from the current password` (solo con el codigo correcto) | "La contrasena nueva debe ser distinta de la actual. Elige otra: el codigo sigue sirviendo." |
| Validacion | 400 con `message` array | "El servidor rechazo los datos..." con las reglas. El codigo no se uso. |
| Rate limiting | 429 | Ver arriba. |
| Sin conexion, timeout, cualquier 5xx, respuesta ilegible | `NetworkException`, `HttpStatusException` >= 500, `DataParsingException` | **Resultado incierto** (abajo). |
| Otro 4xx no documentado | 4xx | "No se pudo cambiar la contrasena. Intentalo de nuevo mas tarde." |

## Resultado incierto del reset

Un timeout, un 5xx, un corte de conexion o una respuesta ilegible pueden llegar **despues** de que el backend cambio la contrasena. Por eso:

- El aviso no afirma que la contrasena cambio ni que no: "No pudimos confirmar si tu contrasena cambio: la solicitud pudo no aplicarse, aplicarse o seguir procesandose. Para no enviarla dos veces, el formulario queda bloqueado. Prueba iniciar sesion con la contrasena nueva; si no funciona, con la anterior. Si ninguna funciona, pide otro codigo: el que usaste puede ya no servir."
- **No se reintenta** y el formulario queda bloqueado (`hasUnconfirmedReset`). El bloqueo sigue aunque otra accion cambie el estado (por ejemplo, un reenvio que falla) y aunque el usuario vuelva al paso 1 y elija `Ya tengo un codigo` con el mismo correo. Se levanta solo cuando el backend acepta pedir un codigo nuevo (202) o el usuario pasa a otro correo.
- Salidas: `Ir a iniciar sesion` (el login precarga el correo y repite la indicacion de probar la nueva y despues la anterior) o `Reenviar codigo` (respeta la espera).
- No se inicia sesion automaticamente para comprobarlo. La documentacion del backend propone probar `POST /auth/session/login` con la contrasena nueva desde la app; este prompt pidio no crear sesiones ni reintentar solos, asi que la comprobacion la hace el usuario desde el login.
- No se promete que el codigo siga sirviendo: pudo consumirlo el reset que no se confirmo.

La solicitud del codigo sin respuesta confirmada no es grave: "No pudimos confirmar que recibimos tu solicitud. Puedes volver a intentarlo: si la anterior llego, no se enviara otro codigo antes de un minuto. Si ya recibiste un codigo, puedes usarlo." El reintento es manual.

### Reintento del navegador

Verificado en Chrome (Prompt 50): si la conexion se corta **despues** de que el backend aplico el reset y antes de que llegue la respuesta, el navegador puede reenviar el mismo POST por su cuenta (sin que la app lo pida). El segundo intento recibe 400 `Invalid or expired recovery code`, porque el primero consumio el codigo, y la app lo ve como un codigo invalido aunque la contrasena cambio. La app no puede distinguirlo; por eso el aviso del codigo invalido sugiere probar el login con la contrasena nueva si el usuario esta seguro de que el codigo era correcto. Si el corte ocurre antes de que la request llegue al backend, el reintento del navegador puede completar el reset normalmente (resultado 200).

## Seguridad y datos sensibles

- El estado del bloc nunca guarda el codigo ni las contrasenas; viajan en el evento `PasswordRecoveryResetSubmitted` solo durante la request (su `toString` por defecto no muestra campos).
- Viven en los controladores de la pantalla: se borran al volver al paso 1, al terminar con exito, cuando llega un codigo nuevo (solo el codigo), tras **10 minutos sin cambios** en el paso 2 (con aviso) y al cerrar la ruta (bloc y controladores se descartan).
- Nada viaja en la URL ni en argumentos de navegacion salvo el correo (argumento en memoria y resultado de `Navigator.pop`).
- No hay logs en este flujo. Verificado en las pruebas: ningun codigo, contrasena ni correo de prueba aparecio en la consola del navegador, el log de Flutter, el `localStorage`/`sessionStorage` ni la URL.
- La UI no revela si la cuenta existe: el 202 y el 400 del codigo son genericos, y el 429 es el mismo para cualquier correo.

## Pruebas manuales (Prompt 50, 05/12/2026)

Backend del Prompt 49 (`dist/` de `main` a37f68c) en el puerto 3100 contra un PostgreSQL embebido aislado (`teamflow_p50`, puerto 55432), Brevo simulado (un `fetch` interceptado con `node -r` dentro de ese proceso: ningun email salio), FCM sin credenciales, y un proxy de inyeccion de fallos en el 3101. Flutter Web en `localhost:8080` con el `localStorage` real respaldado y restaurado. Cuentas de prueba creadas solo en la base aislada. Neon no se modifico; T10A y SKY no se usaron.

| # | Caso | Resultado |
| --- | --- | --- |
| 1 | Solicitud valida (correo con espacios y mayusculas) | 202, mensaje generico, email simulado al correo normalizado |
| 2 | Correo inexistente | 202 identico, sin email |
| 3 | Correo invalido | Error local, sin request |
| 4 | HTTP 202 | No se interpreta como envio confirmado |
| 5 | Solicitud duplicada (mismo correo < 60 s) | Sin request; pasa al paso 2 con aviso |
| 6 | Reenvio antes de 60 s | Boton deshabilitado con cuenta regresiva |
| 7 | Reenvio despues del intervalo | 202, codigo nuevo, campo de codigo vacio |
| 8 | Rate limiting | 429 real en Web: espera generica (`Retry-After` no legible por CORS). 429 con `Retry-After` expuesto: "2 minutos" y cuenta regresiva 1:28 |
| 9 | Codigo correcto | 200 |
| 10 | Codigo incorrecto | 400 generico, formulario editable |
| 11 | Codigo vencido (`expires_at` adelantado en la base aislada) | Mismo 400 (API) |
| 12 | Codigo consumido | Mismo 400 (API) |
| 13, 14 | Contrasena invalida, confirmacion distinta | Errores locales, sin request |
| - | Contrasena igual a la actual | 400 especifico, el codigo siguio sirviendo |
| 15 | Reset exitoso | Vista de exito; atras y el boton vuelven al login con el correo y el aviso |
| 16 | Login posterior | 201 con la nueva; usuario sin organizacion -> onboarding |
| 17 | Contrasena anterior | 401 |
| 18 | Sesiones anteriores | Refresh y Access Token anteriores -> 401 |
| 19 | Timeout de la solicitud (respuesta a los 20 s) | Resultado incierto de la solicitud; `Ya tengo un codigo` con el codigo que el backend si emitio |
| 20 | Timeout del reset con la contrasena ya cambiada | Resultado incierto, formulario bloqueado; clics extra sin segunda request |
| 21 | 500 con el reset aplicado | Resultado incierto; la nueva contrasena funcionaba |
| 22 | Error de conexion (corte antes de llegar al backend, dos veces) | Resultado incierto; la contrasena no cambio |
| 23 | Respuesta ilegible (200 con HTML) | Resultado incierto; el reset se habia aplicado |
| - | Corte despues de aplicar el reset | Chrome reenvio el POST solo; el segundo recibio 400 (ver "Reintento del navegador") |
| 24 | Abandono y reingreso | Estado nuevo en cada apertura; nada guardado |
| 25 | Logs | Sin codigos, contrasenas ni correos de prueba |
| 26 | Respuesta tardia (8 s) tras salir de la pantalla | Ignorada, sin errores |
| 27, 28 | Sin organizacion, sin sesion previa | Flujo completo desde el login |
| - | Cupo por cuenta | Dos 202 identicos en < 60 s, un solo email |
| - | Ruta con sesion activa | Resuelve al destino posterior al login |
| - | Pantalla de 360x640 | Todo visible con desplazamiento |

Compilaciones: `flutter build web --release` y `flutter build apk --debug` correctas. Android no se probo en dispositivo (los dispositivos disponibles tienen sesiones reales que no se debian tocar). iOS se reviso de forma estatica: el flujo no usa `dart:io`, `kIsWeb` ni plugins.

## Limitaciones conocidas

- `Retry-After` no es legible en Flutter Web por el CORS del backend (ver "Rate limiting").
- Reintento del navegador tras un corte de conexion (ver arriba).
- La cuenta regresiva usa el reloj local; si el usuario cambia la hora del dispositivo solo cambia la ayuda visual.
- Si el usuario deja la pantalla abierta, el codigo y las contrasenas siguen en memoria hasta 10 minutos sin cambios (o hasta salir).
- En iOS el teclado numerico no tiene tecla "siguiente": se pasa a la contrasena tocando el campo.
- El borrado por inactividad no se probo en vivo (requiere 10 minutos); se reviso en el codigo.
- `teamflow_frontend/docs/workspace-endpoints.md` y la coleccion Postman del frontend son copias desactualizadas: el contrato vigente esta en `teamflow_backend/docs/`.
