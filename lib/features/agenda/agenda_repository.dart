import 'package:supabase_flutter/supabase_flutter.dart';

class AgendaRepository {
  AgendaRepository(this.db);
  final SupabaseClient db;

  /// Actividades de la edición con sus reservas (espacio y recursos, con
  /// nombre, para poder mostrarlas también sin conexión).
  Future<List<Map<String, dynamic>>> list(String editionId) async =>
      List<Map<String, dynamic>>.from(
        await db
            .from('activities')
            .select(
              '*, activity_bookings(space_id, resource_id, '
              'edition_spaces(name), edition_resources(name))',
            )
            .eq('edition_id', editionId)
            .order('activity_date')
            .order('start_time'),
      );

  /// Crea o cambia una actividad junto con sus reservas en una sola
  /// operación. Si una reserva choca con otra actividad, no se guarda nada y
  /// la actividad conserva su horario y sus reservas anteriores.
  Future<String> save(
    Map<String, dynamic> item, {
    String? id,
    String? spaceId,
    List<String> resourceIds = const [],
  }) async {
    final result = await db.rpc(
      'save_activity_with_bookings',
      params: {
        'p_activity_id': id,
        'p_edition_id': item['edition_id'],
        'p_title': item['title'],
        'p_activity_date': item['activity_date'],
        'p_start_time': item['start_time'],
        'p_end_time': item['end_time'],
        'p_category': item['category'],
        'p_location': item['location'],
        'p_notes': item['notes'],
        'p_space_id': spaceId,
        'p_resource_ids': resourceIds,
      },
    );
    return result as String;
  }

  Future<void> delete(String id) => db.from('activities').delete().eq('id', id);

  /// Espacios de la edición (salas, carpas…), por nombre.
  Future<List<Map<String, dynamic>>> spaces(String editionId) async =>
      List<Map<String, dynamic>>.from(
        await db
            .from('edition_spaces')
            .select('id, name')
            .eq('edition_id', editionId)
            .order('name'),
      );

  /// Recursos compartidos de la edición (proyector, mesa de sonido…).
  Future<List<Map<String, dynamic>>> resources(String editionId) async =>
      List<Map<String, dynamic>>.from(
        await db
            .from('edition_resources')
            .select('id, name')
            .eq('edition_id', editionId)
            .order('name'),
      );

  Future<void> addSpace(String editionId, String name) => db
      .from('edition_spaces')
      .insert({'edition_id': editionId, 'name': name.trim()});

  Future<void> addResource(String editionId, String name) => db
      .from('edition_resources')
      .insert({'edition_id': editionId, 'name': name.trim()});

  Future<void> deleteSpace(String id) =>
      db.from('edition_spaces').delete().eq('id', id);

  Future<void> deleteResource(String id) =>
      db.from('edition_resources').delete().eq('id', id);
}

/// Espacio reservado por una actividad (null si no tiene).
({String id, String name})? bookedSpace(Map<String, dynamic> activity) {
  for (final booking in _bookings(activity)) {
    final id = booking['space_id'];
    if (id is String) {
      final space = booking['edition_spaces'];
      final name = space is Map ? space['name'] : null;
      return (id: id, name: name is String ? name : 'Espacio');
    }
  }
  return null;
}

/// Recursos reservados por una actividad, por nombre.
List<({String id, String name})> bookedResources(
  Map<String, dynamic> activity,
) {
  final result = <({String id, String name})>[];
  for (final booking in _bookings(activity)) {
    final id = booking['resource_id'];
    if (id is String) {
      final resource = booking['edition_resources'];
      final name = resource is Map ? resource['name'] : null;
      result.add((id: id, name: name is String ? name : 'Recurso'));
    }
  }
  result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return result;
}

List<Map> _bookings(Map<String, dynamic> activity) {
  final bookings = activity['activity_bookings'];
  if (bookings is! List) return const [];
  return [
    for (final booking in bookings)
      if (booking is Map) booking,
  ];
}

/// Mensaje legible de un error al guardar: el de la base de datos (por
/// ejemplo «El recurso «Proyector» ya está reservado…»), sin texto técnico.
String agendaSaveErrorMessage(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'P0001') return error.message;
    if (error.code == '23505') {
      return 'Ya existe uno con ese nombre en esta edición.';
    }
    if (error.code == '42501') {
      return 'No tienes permiso para hacer este cambio.';
    }
  }
  return 'No se pudo guardar. Revisa la conexión e inténtalo de nuevo.';
}
