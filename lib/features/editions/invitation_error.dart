import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/friendly_error.dart';

/// Mensaje para el usuario cuando falla aceptar un código de invitación.
///
/// Traduce los errores de `accept_edition_invitation` (vienen en
/// PostgrestException.message) a frases claras, sin detalles técnicos.
String invitationErrorMessage(Object error) {
  logTechnicalError(error);
  if (error is PostgrestException) {
    final message = error.message.toLowerCase();
    if (message.contains('ya fue utilizada')) {
      return 'Este código de invitación ya se ha usado. Pide a quien te '
          'invitó que te envíe uno nuevo.';
    }
    if (message.contains('revocada')) {
      return 'Esta invitación se ha anulado. Pide a quien te invitó que te '
          'envíe una nueva.';
    }
    if (message.contains('caducado')) {
      return 'Este código de invitación ha caducado. Pide a quien te invitó '
          'que te envíe uno nuevo.';
    }
    if (message.contains('otra cuenta')) {
      return 'Esta invitación es para otro correo. Inicia sesión con la '
          'cuenta a la que llegó la invitación.';
    }
    if (message.contains('archivada')) {
      return 'Esta edición está archivada y ya no admite nuevos miembros.';
    }
    if (message.contains('no encontrada') || message.contains('no es valido')) {
      return 'El código de invitación no es correcto. Revisa que lo has '
          'copiado entero.';
    }
    if (message.contains('sesion activa')) {
      return 'Tu sesión ha caducado. Inicia sesión de nuevo.';
    }
  }
  return friendlyError(
    error,
    'No se pudo aceptar la invitación. Inténtalo de nuevo.',
    log: false,
  );
}
