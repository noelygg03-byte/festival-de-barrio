import 'package:festival_de_barrio/features/agenda/hour_grid_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TimeOfDay? result;
  late bool closed;

  Future<void> open(WidgetTester tester, TimeOfDay initial) async {
    result = null;
    closed = false;
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showHourGridPicker(
                  context: context,
                  initialTime: initial,
                );
                closed = true;
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('Se elige 13:40 tocando la hora y los minutos, sin AM/PM', (
    tester,
  ) async {
    await open(tester, const TimeOfDay(hour: 9, minute: 0));
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('AM'), findsNothing);
    expect(find.text('PM'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Hora 13'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Minuto 40'));
    await tester.pump();
    expect(find.text('13:40'), findsOneWidget);

    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, const TimeOfDay(hour: 13, minute: 40));
  });

  testWidgets('Cancelar no cambia la hora', (tester) async {
    await open(tester, const TimeOfDay(hour: 9, minute: 0));
    await tester.tap(find.bySemanticsLabel('Hora 18'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('Conserva un minuto que no es múltiplo de 5', (tester) async {
    await open(tester, const TimeOfDay(hour: 8, minute: 42));
    expect(find.text('08:42'), findsOneWidget);
    expect(find.bySemanticsLabel('Minuto 42'), findsOneWidget);
  });
}
