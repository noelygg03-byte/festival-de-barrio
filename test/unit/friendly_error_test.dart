import 'package:festival_de_barrio/shared/friendly_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const fallback = 'No se pudo guardar. Inténtalo de nuevo.';

  test('reconoce los errores habituales de la base de datos', () {
    expect(
      friendlyError(
        const PostgrestException(message: 'x', code: '42501'),
        fallback,
      ),
      contains('No tienes permiso'),
    );
    expect(
      friendlyError(
        const PostgrestException(message: 'x', code: '23P01'),
        fallback,
      ),
      contains('ya está reservado'),
    );
    expect(
      friendlyError(
        const PostgrestException(message: 'x', code: '23505'),
        fallback,
      ),
      contains('Ya existe'),
    );
    expect(
      friendlyError(
        const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        fallback,
      ),
      contains('sesión ha caducado'),
    );
  });

  test('fechas que dejan actividades fuera', () {
    expect(
      friendlyError(
        const PostgrestException(
          message: 'El nuevo intervalo dejaria actividades fuera de la edicion',
          code: '22023',
        ),
        'respaldo',
      ),
      contains('No se pueden cambiar las fechas'),
    );
  });

  test('sin conexión', () {
    expect(
      friendlyError(Exception('ClientException: Failed to fetch'), fallback),
      contains('No hay conexión'),
    );
  });

  test('lo desconocido usa el mensaje de respaldo, sin texto técnico', () {
    final message = friendlyError(
      const PostgrestException(message: 'boom', code: 'XX000'),
      fallback,
    );
    expect(message, fallback);
    expect(message, isNot(contains('PostgrestException')));
  });
}
