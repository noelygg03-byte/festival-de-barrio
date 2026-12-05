import 'package:festival_de_barrio/features/team/invitation_created_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester, Future<bool> Function() send) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: InvitationCreatedPage(
          email: 'invitada@example.com',
          role: 'editor',
          token: 'abc123',
          sendEmail: send,
        ),
      ),
    );
  }

  testWidgets('Avisa de que el código se ha enviado por correo', (
    tester,
  ) async {
    var calls = 0;
    await show(tester, () async {
      calls++;
      return true;
    });
    await tester.pump();
    expect(calls, 1);
    expect(
      find.text('Hemos enviado el código por correo a invitada@example.com.'),
      findsOneWidget,
    );
    expect(find.text('abc123'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
  });

  testWidgets('Si el correo falla lo dice y permite reintentar', (
    tester,
  ) async {
    var ok = false;
    var calls = 0;
    await show(tester, () async {
      calls++;
      return ok;
    });
    await tester.pump();
    expect(find.textContaining('No se pudo enviar el correo'), findsOneWidget);

    ok = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    expect(calls, 2);
    expect(find.textContaining('Hemos enviado el código'), findsOneWidget);
  });
}
