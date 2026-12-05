import 'package:festival_de_barrio/features/agenda/agenda_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  final rows = [
    {
      'id': 'a1',
      'title': 'Pregón Oficial',
      'activity_date': '2027-04-23',
      'start_time': '20:00:00',
    },
  ];

  test(
    'Guarda y recupera la última agenda con su hora de sincronización',
    () async {
      final cache = AgendaCache();
      final syncedAt = DateTime(2026, 12, 5, 21, 30);
      await cache.write(
        userId: 'u1',
        editionId: 'e1',
        rows: rows,
        syncedAt: syncedAt,
      );

      final saved = await AgendaCache().read(userId: 'u1', editionId: 'e1');
      expect(saved, isNotNull);
      expect(saved!.rows.single['title'], 'Pregón Oficial');
      expect(saved.syncedAt, syncedAt);
    },
  );

  test('Cada usuario y edición tiene su propia copia', () async {
    final cache = AgendaCache();
    await cache.write(
      userId: 'u1',
      editionId: 'e1',
      rows: rows,
      syncedAt: DateTime(2026, 12, 5),
    );
    expect(await cache.read(userId: 'u2', editionId: 'e1'), isNull);
    expect(await cache.read(userId: 'u1', editionId: 'e2'), isNull);
  });

  test('Una copia dañada se ignora', () async {
    SharedPreferences.setMockInitialValues({
      'agenda_cache_v1:u1:e1': 'esto no es json',
    });
    expect(await AgendaCache().read(userId: 'u1', editionId: 'e1'), isNull);
  });

  test('El texto de la última sincronización es legible', () {
    final now = DateTime(2026, 12, 5, 21, 30);
    expect(
      lastSyncLabel(now.subtract(const Duration(seconds: 20)), now: now),
      'hace un momento',
    );
    expect(
      lastSyncLabel(now.subtract(const Duration(minutes: 5)), now: now),
      'hace 5 min',
    );
    expect(
      lastSyncLabel(DateTime(2026, 12, 5, 9, 5), now: now),
      'hoy a las 09:05',
    );
    expect(
      lastSyncLabel(DateTime(2026, 12, 4, 18, 0), now: now),
      'ayer a las 18:00',
    );
    expect(
      lastSyncLabel(DateTime(2026, 12, 1, 8, 0), now: now),
      'el 1/12/2026 a las 08:00',
    );
  });
}
