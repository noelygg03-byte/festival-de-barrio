import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Escribe el error técnico en la consola solo en desarrollo (flutter run);
/// en la web publicada no se muestra en ningún sitio.
void logTechnicalError(Object error) {
  if (kDebugMode) debugPrint('[Error técnico] $error');
}

/// Mensaje para el usuario a partir de un error, sin texto técnico
/// (nada de «PostgrestException», códigos ni trazas).
///
/// Reconoce los casos comunes (sin conexión, sesión caducada, sin permiso,
/// reserva solapada, nombre repetido, edición archivada); para el resto
/// devuelve [fallback], que debe decir qué no se pudo hacer. Con [log] a
/// false no escribe el error en la consola (si ya lo hizo quien llama).
String friendlyError(Object error, String fallback, {bool log = true}) {
  if (log) logTechnicalError(error);
  if (error is PostgrestException) {
    final message = error.message.toLowerCase();
    final code = error.code;
    if (code == '28000' || code == 'PGRST301' || message.contains('jwt')) {
      return 'Tu sesión ha caducado. Inicia sesión de nuevo.';
    }
    if (code == '23P01') {
      return 'Ese espacio o recurso ya está reservado a esa hora. Elige otra '
          'hora u otro espacio.';
    }
    if (code == '23505') return 'Ya existe uno con ese nombre en esta edición.';
    // Trigger validate_edition_date_change: el nuevo intervalo deja
    // actividades fuera.
    if (message.contains('actividades fuera')) {
      return 'No se pueden cambiar las fechas: hay actividades fuera del nuevo '
          'intervalo. Cámbialas de día o elimínalas primero.';
    }
    // Triggers protect_paid_*: los pagos completados con Stripe son
    // justificantes y se conservan; el mensaje ya viene redactado.
    if (message.contains('se conservan por ley')) return error.message;
    if (message.contains('archivad')) {
      return 'La edición está archivada y no se puede modificar.';
    }
    if (code == '42501' ||
        message.contains('row-level security') ||
        message.contains('permission denied')) {
      return 'No tienes permiso para hacer esto en esta edición.';
    }
  }
  if (error is AuthException) {
    return 'Tu sesión ha caducado. Inicia sesión de nuevo.';
  }
  final text = '$error'.toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('failed to fetch') ||
      text.contains('failed host lookup') ||
      text.contains('timeout')) {
    return 'No hay conexión con el servidor. Revisa tu internet e inténtalo '
        'de nuevo.';
  }
  return fallback;
}
