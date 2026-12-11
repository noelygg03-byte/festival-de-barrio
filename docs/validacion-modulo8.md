# Validación módulo 8

## Pruebas automatizadas

| Tipo | Archivo | Cubre | Ejecución |
| --- | --- | --- | --- |
| Permisos | `test/agenda_permissions_test.dart` | Owner, editor propietario de la actividad, editor ajeno, lector y edición archivada. | `flutter test test/agenda_permissions_test.dart` |
| Unitarias | `test/expense_math_test.dart` | Reparto igualitario, conservación de céntimos, reparto personalizado exacto, rechazo 19,99/20,00, saldo y suma cero del alquiler 150 €. | `flutter test test/expense_math_test.dart` |
| Widget/UI | `test/widget/auth_and_setup_test.dart` | Formulario Auth, validación, sesión caducada, recuperación, confirmación de contraseña. | `flutter test test/widget/auth_and_setup_test.dart` |
| Widget/UI | `test/widget/tab_states_test.dart` | Carga/error en Gastos, Balance y Documentos; estados vacíos en Agenda, Gastos y Documentos. | `flutter test test/widget/tab_states_test.dart` |
| Integración RPC | `test/integration/supabase_integration_test.dart` | Creación de edición RPC, aceptación idempotente, cambio de rol y gasto transaccional; verifica rechazo de reparto inválido y que no se creen registros parciales en `expenses` ni `expense_splits`. | Requiere Supabase de pruebas y `--dart-define` (ver README). Omitidas en la última ejecución por falta de credenciales. |
| Seguridad | `test/integration/supabase_integration_test.dart` | Escritura de lector rechazada; cuenta ajena no lista documentos; cuenta ajena no puede descargar documento de Storage. | Requiere Supabase de pruebas y `--dart-define` (ver README). Omitidas en la última ejecución por falta de credenciales. |

## Pruebas manuales E2E realizadas

| Caso | Comprobación | Resultado |
| --- | --- | --- |
| Creación de edición | Propietaria crea «Festival de Barrio 2026»; aparece en la lista y las fechas se muestran en español. | Superada |
| Invitaciones | Propietaria invita a una Editora; esta acepta y accede a la edición. | Superada |
| Agenda y Realtime | Editora crea y modifica una actividad propia; Propietaria ve el cambio sin recargar. Editora no ve Editar/Eliminar en una actividad de la Propietaria. | Superada |
| Gastos y balance | Editora registra 150 € repartidos entre tres personas; saldos +100 €, −50 € y −50 €, total 0 €. | Superada |
| Documentos y privacidad | Editora sube y abre un PDF menor de 10 MB; miembros pueden abrirlo y una cuenta externa no ve la edición ni el documento. | Superada |
| Archivado y solo lectura | Propietaria archiva; la edición pasa a Archivadas. Editora y Lectora pueden consultar, pero no modificar contenido ni invitar miembros. Los datos y documentos permanecen. | Superada |
| Doble pulsación en acciones críticas | Al pulsar Guardar dos veces rápidamente, la acción solo se ejecuta una vez. | Superada |
| Inicio de sesión | Un correo sin cuenta muestra «No existe ninguna cuenta con ese correo»; una contraseña errónea muestra «La contraseña no es correcta». | Superada |
| Vista previa del reparto | 10,00 € entre tres muestra 3,34 / 3,33 / 3,33 antes de guardar; un reparto personalizado de 19,99 € sobre 20,00 € sale en rojo y no se puede guardar. | Superada |
| Edición privada | «Mercadillo solidario de Navidad 2026» solo aparece en la lista de su propietaria; las demás cuentas no la ven. | Superada |
| Superadministración | Una cuenta normal recibe 42501 en todas las funciones `admin_*`; la superadmin ve cuentas, ediciones y pagos, y no puede borrar ediciones, cuentas ni miembros con historial o pagos. | Superada |
| Pagos conservados | Borrar un gasto con pagos, quitar a un miembro con pagos o modificar un pago cobrado se rechaza; un gasto sin pagos sí se borra. | Superada |

## Resultado local (11-12-2026)

- `flutter test`: **104 pruebas superadas** y **7 pruebas de integración omitidas** por falta de credenciales de un proyecto Supabase de pruebas.
- `flutter analyze`: **sin problemas**.
- Despliegue web (GitHub Actions «Publicar web»): **completado correctamente** en https://festivaldebarrio.es.
