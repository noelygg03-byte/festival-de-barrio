import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reserva de espacios y equipamiento: criterio de aceptación contra un
/// proyecto de Supabase de pruebas.
///
/// flutter test test/integration/bookings_integration_test.dart \
///   --dart-define=SUPABASE_URL=... \
///   --dart-define=SUPABASE_ANON_KEY=... \
///   --dart-define=TEST_OWNER_EMAIL=... \
///   --dart-define=TEST_OWNER_PASSWORD=...
String _env(String key) {
  const fromDefine = {
    'SUPABASE_URL': String.fromEnvironment('SUPABASE_URL'),
    'SUPABASE_ANON_KEY': String.fromEnvironment('SUPABASE_ANON_KEY'),
    'TEST_OWNER_EMAIL': String.fromEnvironment('TEST_OWNER_EMAIL'),
    'TEST_OWNER_PASSWORD': String.fromEnvironment('TEST_OWNER_PASSWORD'),
  };
  final value = fromDefine[key] ?? '';
  if (value.isNotEmpty) return value;
  return Platform.environment[key] ?? '';
}

void main() {
  final required = [
    'SUPABASE_URL',
    'SUPABASE_ANON_KEY',
    'TEST_OWNER_EMAIL',
    'TEST_OWNER_PASSWORD',
  ];
  final missing = required.where((k) => _env(k).isEmpty).toList();
  final configured = missing.isEmpty;

  group('Reservas de espacios y recursos (requiere Supabase)', () {
    late SupabaseClient owner;
    late SupabaseClient ownerAgain;
    late String editionId;
    late String salaA;
    late String salaB;
    late String proyector;

    Future<SupabaseClient> signIn() async {
      final client = SupabaseClient(
        _env('SUPABASE_URL'),
        _env('SUPABASE_ANON_KEY'),
      );
      await client.auth.signInWithPassword(
        email: _env('TEST_OWNER_EMAIL'),
        password: _env('TEST_OWNER_PASSWORD'),
      );
      return client;
    }

    Future<String> save(
      SupabaseClient client, {
      String? id,
      required String title,
      required String start,
      required String end,
      String? space,
      List<String> resources = const [],
    }) async => await client.rpc(
      'save_activity_with_bookings',
      params: {
        'p_activity_id': id,
        'p_edition_id': editionId,
        'p_title': title,
        'p_activity_date': '2026-07-02',
        'p_start_time': start,
        'p_end_time': end,
        'p_category': 'workshop',
        'p_location': null,
        'p_notes': null,
        'p_space_id': space,
        'p_resource_ids': resources,
      },
    ) as String;

    setUpAll(() async {
      if (!configured) return;
      // Dos sesiones de la misma persona: dos peticiones de verdad a la vez.
      owner = await signIn();
      ownerAgain = await signIn();
      editionId = await owner.rpc(
        'create_festival_edition',
        params: {
          'p_title': 'Edición test reservas',
          'p_venue': 'Centro cívico',
          'p_start_date': '2026-07-01',
          'p_end_date': '2026-07-03',
          'p_description': 'Creada por el test de reservas',
        },
      ) as String;
      Future<String> insert(String table, String name) async =>
          (await owner
                  .from(table)
                  .insert({'edition_id': editionId, 'name': name})
                  .select('id')
                  .single())['id']
              as String;
      salaA = await insert('edition_spaces', 'Sala A');
      salaB = await insert('edition_spaces', 'Sala B');
      proyector = await insert('edition_resources', 'Proyector');
    });

    tearDownAll(() async {
      if (!configured) return;
      await owner.from('activities').delete().eq('edition_id', editionId);
      await owner.auth.signOut();
      await ownerAgain.auth.signOut();
    });

    test('Dos talleres en salas distintas piden el mismo proyector a la '
        'misma hora: solo uno obtiene la reserva', () async {
      final results = await Future.wait([
        save(
          owner,
          title: 'Taller de carteles',
          start: '10:00:00',
          end: '12:00:00',
          space: salaA,
          resources: [proyector],
        ).then<Object>((id) => id, onError: (Object e) => e),
        save(
          ownerAgain,
          title: 'Taller de fotografía',
          start: '11:00:00',
          end: '13:00:00',
          space: salaB,
          resources: [proyector],
        ).then<Object>((id) => id, onError: (Object e) => e),
      ]);

      final ok = results.whereType<String>().toList();
      final failed = results.whereType<PostgrestException>().toList();
      expect(ok, hasLength(1));
      expect(failed, hasLength(1));
      expect(failed.single.code, 'P0001');

      final bookings = await owner
          .from('activity_bookings')
          .select('activity_id')
          .eq('resource_id', proyector);
      expect(bookings, hasLength(1));
      expect(bookings.single['activity_id'], ok.single);
    });

    test('Si al mover un taller hay conflicto, conserva su horario y todas '
        'sus reservas anteriores', () async {
      // El proyector está ocupado por la mañana (test anterior). Este taller
      // lo reserva por la tarde, con la Sala B.
      final tarde = await save(
        owner,
        title: 'Taller de tarde',
        start: '17:00:00',
        end: '18:00:00',
        space: salaB,
        resources: [proyector],
      );

      // Moverlo a las 11:00 choca con el proyector de la mañana.
      await expectLater(
        save(
          owner,
          id: tarde,
          title: 'Taller de tarde',
          start: '11:00:00',
          end: '12:00:00',
          space: salaB,
          resources: [proyector],
        ),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', 'P0001'),
        ),
      );

      final activity = await owner
          .from('activities')
          .select('start_time, end_time')
          .eq('id', tarde)
          .single();
      expect(activity['start_time'], '17:00:00');
      expect(activity['end_time'], '18:00:00');

      final bookings = await owner
          .from('activity_bookings')
          .select('space_id, resource_id')
          .eq('activity_id', tarde);
      expect(bookings, hasLength(2));
      expect(bookings.map((b) => b['space_id']), contains(salaB));
      expect(bookings.map((b) => b['resource_id']), contains(proyector));

      // También por el camino directo (sin la función): la actualización
      // del horario falla entera.
      await expectLater(
        owner
            .from('activities')
            .update({'start_time': '11:00:00', 'end_time': '12:00:00'})
            .eq('id', tarde),
        throwsA(isA<PostgrestException>()),
      );
      final again = await owner
          .from('activities')
          .select('start_time')
          .eq('id', tarde)
          .single();
      expect(again['start_time'], '17:00:00');
    });
  }, skip: configured ? false : 'Faltan variables: ${missing.join(', ')}');
}
