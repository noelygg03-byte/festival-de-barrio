# Festival de Barrio

Aplicación Flutter para coordinar ediciones de un festival vecinal con Supabase: agenda compartida, miembros e invitaciones, gastos y repartos, balance y documentos privados. Incluye pagos con Stripe, recibos en PDF y un panel de superadministración.

Web publicada: https://festivaldebarrio.es

## Requisitos

- Flutter estable y Dart incluidos con Flutter.
- Proyecto Supabase con Auth, PostgreSQL, Storage y Realtime.
- La clave pública `anon`/`publishable` de Supabase. Nunca uses `service_role` dentro de Flutter.

## Puesta en marcha

1. Aplica las migraciones en orden con Supabase CLI (`supabase link --project-ref TU_PROJECT_REF` y después `supabase db push`) o copia todos los archivos numerados de `supabase/migrations/` al SQL Editor en orden.
2. En Supabase Auth, habilita correo y contraseña. Configura la confirmación de correo según el flujo que quieras demostrar; si está activa, la persona debe confirmar su cuenta antes de iniciar sesión.
3. Copia `.env.flutter.example` como `.env.flutter` en la raíz y rellena solo la URL y la clave pública (`anon`/`publishable`) de Supabase. No pongas claves secretas de Stripe ni `service_role` en este archivo: Flutter compila los valores `--dart-define` dentro de la aplicación. `.env.flutter` no se sube a Git. Instala dependencias y ejecuta Flutter cargando ese archivo:

   ```sh
   flutter pub get
   flutter run -d chrome --web-port=56627 --dart-define-from-file=.env.flutter
   ```

   Sin estas dos variables, la app muestra la pantalla de configuración. También puedes pasar las variables directamente con `--dart-define` si no quieres usar un archivo.

4. Crea las cuentas desde la app. El trigger de Auth crea automáticamente cada perfil. Para la demo, crea cuentas separadas de propietario, editor, lector y usuario ajeno.
5. Desde la cuenta propietaria, crea la edición principal, invita al equipo y carga gastos/documentos. Crea otra edición privada para demostrar la separación por miembro.

## Organización del código

- `lib/app/`: tema, arranque y control de sesión.
- `lib/features/auth/`: registro, inicio, recuperación y cierre de sesión.
- `lib/features/editions/`: listado, creación y espacio de trabajo por edición.
- `lib/features/agenda/`: agenda y actualización Realtime.
- `lib/features/expenses/`: registro/reparto de gastos y balance.
- `lib/features/documents/`: carga y acceso a archivos privados.
- `lib/features/team/`: miembros, invitaciones, aceptación y roles.
- `lib/shared/`: formato español y componentes comunes.
- `supabase/migrations/`: esquema, operaciones transaccionales y seguridad/Storage/Realtime.
- `lib/features/admin/`: panel de superadministración (cuentas, ediciones, recibos, deudas, gráficas y actividad).
- `supabase/functions/`: Edge Functions, siempre del lado servidor:
  - `stripe-checkout-session` y `stripe-webhook`: pagos con Stripe.
  - `admin-invite-user`: invitar una cuenta nueva por correo desde el panel de superadministración.
  - `send-invitation-email`: enviar por correo el código de invitación a una edición.
- `supabase/email_templates/`: plantillas de correo (confirmación, recuperación e invitación) con el diseño de la app.

## Pagos con Stripe

El flujo inicial permite a cada miembro aportar al fondo central el importe pendiente de su saldo negativo. Stripe Checkout recoge el pago; la persona organizadora gestiona fuera de Stripe los reembolsos a quienes adelantaron gastos. Estos pagos no alteran las filas originales de gastos ni de repartos. El importe se calcula en el servidor y no se acepta desde Flutter.

La integración no emite facturas Stripe ni calcula impuestos automáticamente: el flujo actual es un reparto/reembolso de gastos, no una venta de entradas o servicios confirmada. Antes de emitir facturas a miembros o aplicar Stripe Tax, confirma con asesoría fiscal si existe una entrega o servicio sujeto a IVA. Stripe Tax registra en Stripe los lugares donde ya estás obligado y registrado; no determina esa obligación ni te registra ante la autoridad fiscal. Solo después de confirmar el tratamiento, el código fiscal del producto, el comportamiento fiscal del precio y que la inscripción figure como activa en Stripe, evalúa habilitar `automatic_tax`.

1. Aplica la migración nueva con `supabase db push` o ejecuta todos los SQL de `supabase/migrations/` en orden.
2. Usa una clave restringida de prueba de Stripe con permisos mínimos para crear/leer Checkout Sessions y crear PaymentIntents. No uses una clave live durante el desarrollo.
3. Copia `supabase/functions/.env.example` como `supabase/functions/.env` y rellena los valores localmente. Este archivo está ignorado por Git. Las claves Stripe, `service_role` y el secreto del webhook solo se usan en las Edge Functions; nunca los pases a `flutter run --dart-define-from-file`.
4. Inicia Supabase localmente y sirve las funciones en una terminal:

   ```sh
   supabase start
   supabase functions serve --env-file supabase/functions/.env
   ```

   En otra terminal, autentica Stripe CLI y reenvía eventos de prueba:

   ```sh
   stripe login
   stripe listen --forward-to http://localhost:54321/functions/v1/stripe-webhook
   ```

   Copia el secreto `whsec_...` que imprime `stripe listen` en `STRIPE_WEBHOOK_SECRET` de `supabase/functions/.env`. Suscribe el endpoint a `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed` y `checkout.session.expired`.
5. Para desplegar, configura en Supabase únicamente `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_SUCCESS_URL` y `STRIPE_CANCEL_URL` como secretos remotos; Supabase proporciona sus propias variables `SUPABASE_*` al runtime. Reemplaza estos marcadores localmente por una clave de prueba restringida, el secreto de firma del endpoint de Stripe y las URL de la app; no los incluyas en el repositorio. No subas el archivo local con `SUPABASE_SERVICE_ROLE_KEY`.

   ```sh
   supabase secrets set STRIPE_SECRET_KEY="replace-with-restricted-test-key" STRIPE_WEBHOOK_SECRET="replace-with-webhook-signing-secret" STRIPE_SUCCESS_URL="https://festival.example/?session_id={CHECKOUT_SESSION_ID}" STRIPE_CANCEL_URL="https://festival.example/"
   ```

   Despliega `stripe-checkout-session` normalmente y `stripe-webhook` con `--no-verify-jwt`:

   ```sh
   supabase functions deploy stripe-checkout-session
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```

   Stripe firma los webhooks y la función valida esa firma antes de actualizar pagos.
6. Cambia `STRIPE_SUCCESS_URL` y `STRIPE_CANCEL_URL` por las URL HTTPS de la app desplegada. La URL de éxito debe incluir literalmente `?session_id={CHECKOUT_SESSION_ID}`. En móvil, Checkout se abre en el navegador; al volver a la app, actualiza el balance para consultar el resultado confirmado por webhook.

El `.env` que ya tengas en la raíz no debe volver a usarse como archivo `--dart-define-from-file` si contiene secretos. Copia únicamente `SUPABASE_URL` y `SUPABASE_ANON_KEY` al archivo `.env.flutter`.

## Escenario de demostración

1. El propietario crea una edición y genera invitaciones para una editora y un lector.
2. Las cuentas invitadas aceptan el código desde «Mis ediciones»; la aceptación exige que la sesión use el correo invitado.
3. La editora modifica una prueba de sonido. La agenda abierta en otra sesión recibe el cambio mediante Realtime.
4. La editora añade un gasto de 150,00 € repartido entre tres personas. El balance esperado es +100,00 €, −50,00 € y −50,00 €.
5. Se carga un presupuesto PDF y se intenta abrir con una cuenta externa. Storage debe rechazar el acceso.
6. El propietario archiva la edición y comprueba que queda en solo lectura. Desde «Archivadas», solo el propietario puede eliminarla permanentemente si no tiene documentos ni aportaciones registradas.

## Modelo de datos

```text
profiles ──< edition_members >── festival_editions
                                   ├──< edition_invitations
                                   ├──< activities ──< activity_bookings >── edition_spaces / edition_resources
                                   ├──< expenses ──< expense_splits
                                   │        └──< edition_contributions (Stripe)
                                   └──< edition_documents ── Storage «festival-documents» (privado)
```

El esquema completo, las restricciones de integridad, las funciones atómicas y las políticas están en [docs/modelo-datos.md](docs/modelo-datos.md).

## Decisiones sobre permisos y sincronización

- **Supabase es la autoridad.** RLS está activo en todas las tablas públicas y Storage tiene políticas ligadas a la pertenencia a la edición. Flutter solo oculta los botones que el rol no permite, y una petición directa recibe el mismo rechazo.
- **Operaciones atómicas en PostgreSQL.** Crear una edición con su propietario, aceptar una invitación (alta y uso a la vez, idempotente), guardar un gasto con su reparto y guardar una actividad con sus reservas son funciones `security definer`. Validan `auth.uid()`, el rol, los datos y que la edición no esté archivada. Si algo falla, no queda ningún registro parcial.
- **Céntimos enteros.** Los importes se guardan como enteros. El reparto igualitario asigna los céntimos sobrantes de uno en uno según el orden de selección (10,00 € → 3,34 + 3,33 + 3,33). El formulario muestra esa vista previa junto a cada persona antes de guardar; en el reparto personalizado muestra la suma en directo y no deja guardar hasta que coincide con el total.
- **Los pagos completados no se borran.** Son justificantes de pago y en España hay que conservarlos (Código de Comercio art. 30, Ley General Tributaria art. 66). Unos triggers impiden borrar o modificar un pago con Stripe ya cobrado, también en cascada (al borrar un gasto, un miembro o una cuenta), y cambiar el importe, el pagador o el reparto de un gasto que ya tiene pagos. Si algo estaba mal, se corrige con una devolución o un gasto nuevo.
- **Realtime + nueva consulta.** La agenda escucha los cambios de `activities` y `activity_bookings` de su edición. Al volver a la app o recuperar la conexión, consulta la agenda completa de nuevo, y guarda localmente la última copia con la hora de sincronización.
- **Mensajes comprensibles.** Los errores técnicos (códigos de PostgreSQL, Auth o la red) se convierten en mensajes para el usuario. El detalle técnico solo se muestra en la consola en modo depuración.
- **Inicio de sesión con mensajes distintos.** Supabase responde igual a «contraseña incorrecta» y a «correo no registrado». La función `email_is_registered` (solo devuelve sí o no) permite a la app mostrar «No existe ninguna cuenta con ese correo» o «La contraseña no es correcta». También se usa al recuperar la contraseña. Contrapartida: permite comprobar si un correo tiene cuenta.

## Superadministración

Una cuenta superadmin administra toda la plataforma. Al iniciar sesión entra en el **Panel de administración** en lugar de «Mis ediciones», y no es miembro de ninguna edición.

- **Cuentas:** lista con estado, búsqueda, filtros y ficha (en qué ediciones participa y con qué rol, gastos, pagos). Invitar una cuenta nueva por correo (la persona elige su contraseña), desactivar o reactivar (bloquea el inicio de sesión y conserva los datos) y eliminar solo si no tiene historial.
- **Ediciones:** ficha con quién participa, editar los datos, cambiar roles, quitar miembros sin gastos en esa edición, archivar, reactivar y borrar solo si está archivada y sin documentos ni pagos. Listados de actividades, documentos (sin poder abrirlos, por privacidad), gastos y pagos en solo lectura.
- **Recibos de Stripe:** todos los pagos con filtros (pagados, pendientes de pagar, sin terminar, caducados) y descarga del recibo en PDF.
- **Estadísticas y actividad reciente** con el registro de lo que hace la administración.

Seguridad: la lista de superadmins está en `private.app_admins` (RLS sin políticas, sin acceso desde la app). Todas las funciones `admin_*` empiezan comprobando que quien llama es superadmin (`private.require_superadmin()`, error 42501 si no lo es) y sus acciones quedan en `private.admin_audit_log`. Para crear un superadmin en un proyecto nuevo, inserta su `user_id` en `private.app_admins` desde el SQL Editor.

## Correo

Supabase Auth envía los correos (confirmación, recuperación e invitación) por SMTP con Resend desde el dominio festivaldebarrio.es. Configúralo en **Authentication → SMTP Settings** y pega las plantillas de `supabase/email_templates/` en **Authentication → Email Templates** (se generan con `python supabase/email_templates/build.py`). La clave de Resend solo va en la configuración de Supabase y en los secretos de las Edge Functions, nunca en la app.

## Ampliaciones

- **Reserva de espacios y equipamiento** (la ampliación del Festival de Barrio): cada actividad puede reservar un espacio y varios recursos. Las restricciones de exclusión de PostgreSQL impiden que dos actividades reserven el mismo recurso a la vez. Al cambiar el horario, todas las reservas se validan en una sola operación.
- **Consulta sin conexión** de la última agenda, con la hora de la última sincronización.
- **Pagos con Stripe** de la parte de cada gasto, con recibo en PDF y la sección «Mis pagos».
- **Panel de superadministración** (ver la sección anterior).
- Pantalla de inicio (splash) y animaciones de entrada.

### Enlaces de autenticación

La app usa el origen actual en web para los enlaces de confirmación y recuperación. En Android e iOS usa `festivaldebarrio://login-callback/`. Añade el origen web de desarrollo/despliegue y `festivaldebarrio://login-callback/` a **Authentication → URL Configuration → Redirect URLs** en Supabase. La recuperación devuelve a la app, donde se puede guardar una contraseña nueva.

## Pruebas

```sh
# Unitarias y widget (no requieren Supabase real)
flutter test test/agenda_permissions_test.dart test/expense_math_test.dart test/unit test/widget

# Suite completa: también incluye integración; sin credenciales de prueba,
# sus 7 pruebas se omiten y se ejecutan las 101 pruebas locales.
flutter test

# Integración RPC/seguridad (requieren proyecto Supabase de pruebas y cuentas confirmadas)
flutter test test/integration/supabase_integration_test.dart \
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=TU_CLAVE_PUBLICA \
  --dart-define=TEST_OWNER_EMAIL=propietario@test.local \
  --dart-define=TEST_OWNER_PASSWORD=... \
  --dart-define=TEST_EDITOR_EMAIL=editora@test.local \
  --dart-define=TEST_EDITOR_PASSWORD=... \
  --dart-define=TEST_READER_EMAIL=lectora@test.local \
  --dart-define=TEST_READER_PASSWORD=... \
  --dart-define=TEST_OUTSIDER_EMAIL=externa@test.local \
  --dart-define=TEST_OUTSIDER_PASSWORD=...
```

Las pruebas de integración de reservas (`test/integration/bookings_integration_test.dart`) usan las mismas variables `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `TEST_OWNER_EMAIL` y `TEST_OWNER_PASSWORD`.

Última verificación local (11-12-2026): **104 pruebas superadas** y **7 pruebas de integración omitidas** por falta de credenciales de Supabase de pruebas. `flutter analyze` no encontró problemas.

Las líneas `[Error técnico] …` que salen al ejecutar las pruebas son normales: las pruebas de mensajes de error simulan fallos a propósito y la app los escribe en la consola en modo depuración.

| Criterio de aceptación | Prueba |
| --- | --- |
| 10,00 € entre tres → 3,34 / 3,33 / 3,33 | `test/expense_math_test.dart` |
| Gasto de 20,00 € con reparto de 19,99 € rechazado | `test/expense_math_test.dart` y la integración (sin registros parciales) |
| 150 € entre tres → +100 / −50 / −50, suma cero | `test/expense_math_test.dart` |
| Lector no puede escribir; cuenta ajena no descarga documentos | `test/integration/supabase_integration_test.dart` |
| Mensajes distintos: correo no registrado / contraseña incorrecta | `test/unit/login_error_test.dart` |
| Aceptación idempotente de invitación | `test/integration/supabase_integration_test.dart` |
| Mismo proyector a la misma hora: solo una reserva | `test/integration/bookings_integration_test.dart` |
| Permisos de agenda por rol y edición archivada | `test/agenda_permissions_test.dart` |

## Datos y recorrido de demostración

El proyecto publicado en https://festivaldebarrio.es ya tiene datos de demostración:

- **Ediciones compartidas** con roles distintos: «Zambombas y fiestas navideñas 2026», «Feria del Caballo 2027» y «MotoGP Jerez 2027». Cada una tiene una propietaria, editores y lectores, además de agenda (todas las actividades con su espacio y sus recursos reservados), gastos repartidos, pagos con Stripe y documentos.
- **Edición privada** «Mercadillo solidario de Navidad 2026»: su propietaria es el único miembro, con agenda, reservas, gastos y documentos. Las demás cuentas no la ven.
- **Edición archivada** «Prueba Archivado», para mostrar el modo de solo lectura y el borrado de ediciones archivadas.
- **Cuenta superadmin** para el panel de administración.

Las credenciales de las cuentas de demostración se entregan aparte, junto con el `.env`; no están en el proyecto.

Para un proyecto nuevo, cuentas recomendadas (crear en Supabase Auth, correos confirmados):

| Cuenta | Uso |
| --- | --- |
| `propietario@demo.local` | Crea ediciones, invita, archiva. |
| `editora@demo.local` | Acepta invitación, edita agenda, registra gasto. |
| `lectora@demo.local` | Solo lectura. |
| `externa@demo.local` | Usuario ajeno para comprobar aislamiento. |

Recorrido:

1. Propietario crea **Edición principal** (compartida) y **Edición privada** (solo propietario).
2. Desde Edición principal, propietario invita a editora (editor) y lectora (lector).
3. Editora y lectora aceptan el código en «Mis ediciones» desde su sesión.
4. En dos sesiones abiertas, editora cambia la prueba de sonido de 16:00 a 17:00; la otra sesión debe recibir el cambio por Realtime.
5. Editora registra «Alquiler de equipo», 150,00 €, pagado por editora, reparto igual entre los tres; balance esperado: +100,00 €, −50,00 €, −50,00 €.
6. Como miembro, abrir un presupuesto PDF en Documentos. Con la cuenta externa, comprobar que no ve la edición/documento.
7. Propietario archiva la edición; miembros pueden consultar pero no crear/editar/eliminar.

Pasos de validación reproducibles y checklist: [docs/validacion-modulo8.md](docs/validacion-modulo8.md).
