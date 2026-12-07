import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/friendly_error.dart';

/// Mensaje cuando falla un enlace del correo (cambiar la contraseña o
/// confirmar la cuenta) al volver a la app.
///
/// Solo traduce el error para el usuario; el flujo de Supabase no cambia.
String authLinkErrorMessage(Object? error) {
  if (error != null) logTechnicalError(error);
  if (error is AuthException) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();
    // El enlace se abrió en otro navegador, ventana de incógnito o
    // dispositivo distinto del que lo pidió: ahí no está la clave que
    // guardó la app al pedirlo.
    if (message.contains('code verifier')) {
      return 'Abre el enlace del correo en el mismo navegador en el que lo '
          'pediste, o solicita uno nuevo desde aquí.';
    }
    if (code.contains('otp_expired') ||
        message.contains('expired') ||
        message.contains('invalid')) {
      return 'Este enlace del correo ya se ha usado o ha caducado. Solicita '
          'uno nuevo y ábrelo una sola vez.';
    }
  }
  return 'No se pudo restaurar la sesión. Inicia sesión de nuevo.';
}
