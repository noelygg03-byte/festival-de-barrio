import 'package:supabase_flutter/supabase_flutter.dart';

class EditionRepository {
  EditionRepository(this.db);
  final SupabaseClient db;
  Future<List<Map<String, dynamic>>> all({required bool archived}) async {
    final query = db
        .from('festival_editions')
        .select('*, edition_members!inner(role)')
        .eq('edition_members.user_id', db.auth.currentUser!.id);
    final rows = archived
        ? await query.not('archived_at', 'is', null).order('start_date')
        : await query
              .filter('archived_at', 'is', 'null')
              // La más próxima primero (order() es descendente por defecto).
              .order('start_date', ascending: true);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<String> create({
    required String title,
    required String venue,
    required DateTime start,
    required DateTime end,
    String? description,
  }) async => await db.rpc(
    'create_festival_edition',
    params: {
      'p_title': title,
      'p_venue': venue,
      'p_start_date': start.toIso8601String().substring(0, 10),
      'p_end_date': end.toIso8601String().substring(0, 10),
      'p_description': description,
    },
  ) as String;
  Future<void> archive(String id) =>
      db.rpc('archive_festival_edition', params: {'p_edition_id': id});
  Future<void> reactivate(String id) =>
      db.rpc('reactivate_festival_edition', params: {'p_edition_id': id});
  Future<void> deleteArchived(String id) => db.rpc(
    'delete_archived_festival_edition',
    params: {'p_edition_id': id},
  );

  Future<void> update({
    required String id,
    required String title,
    required String venue,
    required DateTime start,
    required DateTime end,
    String? description,
  }) async {
    await db
        .from('festival_editions')
        .update({
          'title': title.trim(),
          'venue': venue.trim(),
          'start_date': start.toIso8601String().substring(0, 10),
          'end_date': end.toIso8601String().substring(0, 10),
          'description': description?.trim().isEmpty == true
              ? null
              : description?.trim(),
        })
        .eq('id', id);
  }
}
