import 'package:festival_de_barrio/features/agenda/agenda_sync_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

void main() {
  testWidgets('En línea indica cuándo se sincronizó la agenda', (tester) async {
    await tester.pumpWidget(
      _wrap(
        AgendaSyncStatus(
          syncedAt: DateTime.now().subtract(const Duration(minutes: 3)),
          offline: false,
          retrying: false,
          onRetry: () {},
        ),
      ),
    );
    expect(find.text('Agenda sincronizada hace 3 min'), findsOneWidget);
    expect(find.text('Sin conexión'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Sin conexión avisa de la copia guardada y deja reintentar', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _wrap(
        AgendaSyncStatus(
          syncedAt: DateTime.now().subtract(const Duration(minutes: 10)),
          offline: true,
          retrying: false,
          onRetry: () => retries++,
        ),
      ),
    );
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(find.textContaining('agenda guardada hace 10 min'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(retries, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('El aviso no desborda en un móvil estrecho', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrap(
        AgendaSyncStatus(
          syncedAt: DateTime(2026, 12, 1, 8),
          offline: true,
          retrying: true,
          onRetry: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
