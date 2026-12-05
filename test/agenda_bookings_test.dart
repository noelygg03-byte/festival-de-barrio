import 'package:festival_de_barrio/features/agenda/agenda_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final activity = <String, dynamic>{
    'id': 'a1',
    'activity_bookings': [
      {
        'space_id': 's1',
        'resource_id': null,
        'edition_spaces': {'name': 'Sala A'},
        'edition_resources': null,
      },
      {
        'space_id': null,
        'resource_id': 'r2',
        'edition_spaces': null,
        'edition_resources': {'name': 'Proyector'},
      },
      {
        'space_id': null,
        'resource_id': 'r1',
        'edition_spaces': null,
        'edition_resources': {'name': 'Mesa de sonido'},
      },
    ],
  };

  test('Lee el espacio reservado de una actividad', () {
    final space = bookedSpace(activity);
    expect(space?.id, 's1');
    expect(space?.name, 'Sala A');
  });

  test('Lee los recursos reservados, ordenados por nombre', () {
    expect(bookedResources(activity).map((r) => r.name), [
      'Mesa de sonido',
      'Proyector',
    ]);
  });

  test('Una actividad sin reservas no tiene espacio ni recursos', () {
    expect(bookedSpace({'id': 'a2'}), isNull);
    expect(bookedResources({'id': 'a2', 'activity_bookings': []}), isEmpty);
  });

  test('El choque de reservas se explica con el mensaje de la base de datos', () {
    const message =
        'El recurso «Proyector» ya está reservado de 10:00 a 12:00 por «Taller de carteles».';
    expect(
      agendaSaveErrorMessage(
        const PostgrestException(message: message, code: 'P0001'),
      ),
      message,
    );
    expect(
      agendaSaveErrorMessage(
        const PostgrestException(message: 'duplicate key', code: '23505'),
      ),
      'Ya existe uno con ese nombre en esta edición.',
    );
    expect(
      agendaSaveErrorMessage(Exception('sin red')),
      contains('No se pudo guardar'),
    );
  });
}
