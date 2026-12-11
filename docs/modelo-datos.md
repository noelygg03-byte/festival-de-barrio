# Modelo de datos

## Esquema

```text
auth.users ──1:1── profiles (display_name, avatar_path)
     │
     └──< edition_members >── festival_editions (title, venue, start_date, end_date, description, archived_at)
            (rol owner/editor/reader)      │
                                           ├──< edition_invitations (email, role, token_hash, expires_at, used_at, revoked_at)
                                           ├──< activities (fecha, hora inicio/fin, categoría, ubicación, notas, created_by)
                                           │        └──< activity_bookings >── edition_spaces / edition_resources
                                           ├──< expenses (amount_cents, paid_by, created_by, fecha, categoría)
                                           │        ├──< expense_splits (user_id, amount_cents, selection_order)
                                           │        └──< edition_contributions (pagos con Stripe)
                                           └──< edition_documents (storage_path, mime_type, size_bytes, created_by)
```

| Tabla/vista | Responsabilidad |
| --- | --- |
| `profiles` | Nombre visible y foto opcional, enlazado a `auth.users`. Un trigger lo crea al registrarse. |
| `festival_editions` | Datos de la edición (nombre, recinto, fechas, descripción) y estado de archivo. |
| `edition_members` | Relación cuenta/edición con rol `owner`, `editor` o `reader`. |
| `edition_invitations` | Invitación de un solo uso: hash del token, correo, rol, caducidad de 7 días, uso y revocación. |
| `activities` | Agenda: fecha, hora de inicio y fin opcional, categoría, ubicación, notas y autor. |
| `edition_spaces` / `edition_resources` | Espacios (escenario, plaza, sala…) y equipamiento compartido (proyector, mesa de sonido…) de la edición. |
| `activity_bookings` | Reservas de un espacio o recurso por una actividad, con su franja horaria. |
| `expenses` | Gasto con importe en céntimos, pagador, autor, fecha y categoría. |
| `expense_splits` | Parte de cada persona en céntimos y orden de selección. |
| `edition_contributions` | Pagos con Stripe de la parte que le toca a cada miembro (ampliación propia). |
| `edition_documents` | Metadatos del archivo privado guardado en Storage. |
| `edition_balances` | Vista calculada: pagado, asignado y saldo (pagado − asignado) por miembro. |
| `private.app_admins` | Cuentas superadmin. Esquema privado, RLS sin políticas: la app no puede leerla ni escribirla. |
| `private.admin_audit_log` | Registro de las acciones de la superadministración (quién, qué y cuándo). |

## Restricciones de integridad

- Una cuenta no puede aparecer dos veces en la misma edición (clave primaria `edition_id, user_id` en `edition_members`), ni dos veces en el reparto de un gasto (clave primaria `expense_id, user_id` en `expense_splits`).
- El pagador y los participantes del reparto deben ser miembros de la edición del gasto (claves foráneas compuestas con `edition_id`).
- Importes en céntimos enteros y positivos (`check`). `save_edition_expense` rechaza el gasto si la suma del reparto no coincide con el total.
- Actividades: la hora de fin debe ser posterior a la de inicio (`activities_valid_times`), y un trigger comprueba que la fecha esté dentro de la edición.
- Ediciones: un trigger rechaza un cambio de fechas que deje actividades fuera del nuevo intervalo.
- Reservas: dos restricciones de exclusión (`activity_bookings_space_free`, `activity_bookings_resource_free`) impiden reservar el mismo espacio o recurso en franjas que se solapen. Al mover una actividad, sus reservas se actualizan en la misma operación; si alguna choca, se revierte todo y la actividad conserva su horario.
- Pagos: un pago con Stripe ya cobrado no se puede borrar ni modificar, ni siquiera en cascada; en un gasto con pagos no se puede cambiar el importe, el pagador ni dejar a nadie con menos parte de la que ya pagó (triggers `protect_paid_contribution`, `protect_paid_expense` y `check_paid_splits`).
- Documentos: un trigger solo deja registrar los datos de un documento si su archivo ya existe en Storage, así no quedan entradas que apunten a archivos inexistentes. El bucket limita el tipo (PDF, JPEG, PNG) y el tamaño (10 MB).

## Operaciones atómicas (funciones de PostgreSQL)

`create_festival_edition` (crea la edición y su propietario), `create_edition_invitation`, `accept_edition_invitation` (alta del miembro y uso de la invitación en la misma operación; si se repite, devuelve la membresía existente), `revoke_edition_invitation`, `change_edition_member_role`, `save_edition_expense` / `delete_edition_expense` (gasto y repartos juntos), `save_activity_with_bookings`, `archive_festival_edition` / `reactivate_festival_edition` y `delete_archived_festival_edition`. Todas comprueban la cuenta que las ejecuta (`auth.uid()`), su rol y que la edición no esté archivada.

Superadministración: funciones `admin_*` (`admin_dashboard`, `admin_list_users`, `admin_list_editions`, `admin_list_payments`, `admin_list_debts`, `admin_edition_detail`, `admin_user_detail`, `admin_edition_items`, `admin_update_edition`, `admin_change_member_role`, `admin_remove_member`, `admin_set_user_disabled`, `admin_set_edition_archived`, `admin_delete_edition`, `admin_delete_user`, `admin_recent_activity`). Todas empiezan con `private.require_superadmin()` y registran sus cambios en `private.admin_audit_log`.

Inicio de sesión: `email_is_registered(email)` devuelve solo verdadero o falso para distinguir «correo no registrado» de «contraseña incorrecta».

## Permisos

- **RLS activado en todas las tablas públicas.** Las políticas usan funciones auxiliares del esquema `private` (`is_edition_member`, `has_edition_role`, `can_manage_activity`, `edition_is_active`).
- Lectura: cualquier miembro de la edición. Crear: propietario y editores. Editar o borrar: el propietario, cualquier elemento; un editor, solo lo que haya creado. Lector: solo consulta.
- Datos generales, invitaciones, roles y archivo: solo el propietario.
- Edición archivada: todas las escrituras se rechazan, incluida la aceptación de invitaciones; los miembros siguen pudiendo leer.
- Superadmin: no es miembro de ninguna edición; actúa solo mediante las funciones `admin_*`, que comprueban su permiso en el servidor.
- Flutter oculta los botones que el usuario no puede usar, pero la autoridad son las políticas: una petición directa a Supabase con otro cliente recibe el mismo rechazo. Un cambio de rol se aplica en el siguiente intento de escritura.

## Storage

El bucket `festival-documents` es privado, admite hasta 10 MB y solo PDF, JPEG y PNG. Las rutas siguen `edition_id/user_id/document_id/nombre`. Las políticas de Storage leen el `edition_id` de la ruta: abrir o descargar exige ser miembro; subir exige ser propietario o editor de una edición activa; borrar sigue la tabla de roles. Los archivos se abren con URL firmadas de 5 minutos.

## Sincronización

`activities`, `activity_bookings` y `edition_contributions` están en la publicación `supabase_realtime`. La agenda se suscribe a los cambios de su edición. Al recuperar la conexión o volver a la app, vuelve a consultar la agenda completa, y guarda localmente la última copia con la hora de sincronización.
