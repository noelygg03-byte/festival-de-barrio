import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Última agenda descargada de una edición, guardada en el dispositivo.
class CachedAgenda {
  const CachedAgenda({required this.rows, required this.syncedAt});

  final List<Map<String, dynamic>> rows;

  /// Cuándo se descargó del servidor por última vez.
  final DateTime syncedAt;
}

/// Guarda en el dispositivo la última agenda de cada edición para poder
/// consultarla sin conexión. En la web usa el almacenamiento del navegador.
///
/// La copia va por usuario y edición: si en el mismo dispositivo entra otra
/// persona, no ve la agenda guardada de la anterior.
class AgendaCache {
  AgendaCache({Future<SharedPreferences>? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _preferences;

  static const _prefix = 'agenda_cache_v1';

  String _key(String userId, String editionId) => '$_prefix:$userId:$editionId';

  /// La agenda guardada, o null si no hay (o si está dañada).
  Future<CachedAgenda?> read({
    required String userId,
    required String editionId,
  }) async {
    try {
      final raw = (await _preferences).getString(_key(userId, editionId));
      if (raw == null) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final syncedAt = DateTime.tryParse('${data['synced_at']}');
      final rows = data['rows'];
      if (syncedAt == null || rows is! List) return null;
      return CachedAgenda(
        syncedAt: syncedAt.toLocal(),
        rows: [
          for (final row in rows)
            if (row is Map) Map<String, dynamic>.from(row),
        ],
      );
    } catch (_) {
      // Una copia que no se puede leer es como no tenerla.
      return null;
    }
  }

  /// Guarda la agenda recién descargada.
  Future<void> write({
    required String userId,
    required String editionId,
    required List<Map<String, dynamic>> rows,
    required DateTime syncedAt,
  }) async {
    try {
      await (await _preferences).setString(
        _key(userId, editionId),
        jsonEncode({
          'synced_at': syncedAt.toUtc().toIso8601String(),
          'rows': rows,
        }),
      );
    } catch (_) {
      // Si el navegador no deja guardar, la agenda sigue funcionando en línea.
    }
  }
}

/// «hace un momento», «hace 5 min», «hoy a las 21:30», «ayer a las 09:05»
/// o «el 3/12/2026 a las 18:00».
String lastSyncLabel(DateTime syncedAt, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final local = syncedAt.toLocal();
  final difference = current.difference(local);
  String two(int value) => value.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';

  if (difference.inSeconds < 60) return 'hace un momento';
  if (difference.inMinutes < 60) return 'hace ${difference.inMinutes} min';
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(local.year, local.month, local.day);
  final days = today.difference(day).inDays;
  if (days == 0) return 'hoy a las $time';
  if (days == 1) return 'ayer a las $time';
  return 'el ${local.day}/${local.month}/${local.year} a las $time';
}
