import 'package:festival_de_barrio/features/agenda/agenda_tab.dart';
import 'package:festival_de_barrio/features/documents/documents_tab.dart';
import 'package:festival_de_barrio/features/editions/edition_workspace.dart';
import 'package:festival_de_barrio/features/expenses/balance_tab.dart';
import 'package:festival_de_barrio/features/expenses/expense_balance_page.dart';
import 'package:festival_de_barrio/features/expenses/expenses_tab.dart';
import 'package:festival_de_barrio/shared/format.dart';
import 'package:festival_de_barrio/shared/widgets/festival_nav_bar.dart';
import 'package:festival_de_barrio/shared/widgets/festival_side_nav.dart';
import 'package:festival_de_barrio/shared/widgets/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> _ensureSupabase() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAll') return <String, Object>{};
        return null;
      });
  try {
    Supabase.instance.client;
  } catch (_) {
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-anon-key',
    );
  }
}

final _edition = <String, dynamic>{
  'id': '00000000-0000-0000-0000-000000000001',
  'title': 'Festival',
  'venue': 'Plaza',
  'start_date': '2026-06-01',
  'end_date': '2026-06-03',
  'archived_at': null,
};

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_ES');
    await _ensureSupabase();
  });

  testWidgets('ExpensesTab muestra carga y luego error si falla la red', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(ExpensesTab(edition: _edition, role: 'owner')),
    );
    expect(find.byType(SkeletonList), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(
      find.textContaining('No se pudieron cargar los gastos'),
      findsOneWidget,
    );

    // Gastos escucha los pagos en directo: se cierra y se deja pasar la
    // desconexión del canal.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 60));
  });

  testWidgets('BalanceTab muestra carga y luego error si falla la red', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(BalanceTab(edition: _edition)));
    expect(find.byType(SkeletonList), findsOneWidget);
    // El fondo de noche está siempre animado: se avanza el reloj a mano.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('No se pudo cargar el balance'), findsOneWidget);
  });

  testWidgets('DocumentsTab muestra carga y luego error si falla la red', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(DocumentsTab(edition: _edition, role: 'owner')),
    );
    expect(find.byType(SkeletonList), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(
      find.textContaining('No se pudieron cargar los archivos'),
      findsOneWidget,
    );
  });

  testWidgets('AgendaTab muestra estado vacío', (tester) async {
    await tester.pumpWidget(
      _wrap(AgendaTab(edition: _edition, role: 'owner', initialRows: const [])),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay actividades el '), findsOneWidget);
    expect(find.text('Añadir actividad'), findsOneWidget);
    expect(find.text('Lun'), findsOneWidget);
  });

  testWidgets('AgendaTab conserva y filtra las categorías reutilizables', (
    tester,
  ) async {
    expect(agendaCategoryLabels.values.toList(), [
      'Acto oficial',
      'Música',
      'Actuación',
      'Ecuestre',
      'Casetas / puestos',
      'Gastronomía',
      'Atracciones',
      'Jornada especial',
      'Taller',
      'Prueba de sonido',
      'Montaje',
      'Desmontaje',
      'Reunión',
      'Otra',
    ]);

    final activities = [
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000010',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Concierto vecinal',
        'activity_date': '2026-06-01',
        'start_time': '20:00:00',
        'end_time': null,
        'category': 'music',
        'location': 'Plaza',
        'notes': null,
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000011',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Taller de baile',
        'activity_date': '2026-06-01',
        'start_time': '18:00:00',
        'end_time': null,
        'category': 'workshop',
        'location': 'Plaza',
        'notes': null,
      },
    ];

    await tester.pumpWidget(
      _wrap(
        AgendaTab(
          edition: _edition,
          role: 'reader',
          initialRows: activities,
          selectedCategory: 'music',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Concierto vecinal'), findsOneWidget);
    expect(find.text('Taller de baile'), findsNothing);
  });

  testWidgets('Las flechas de Agenda cambian la fecha y sus actividades', (
    tester,
  ) async {
    final activities = [
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000020',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Actividad del lunes',
        'activity_date': '2026-06-01',
        'start_time': '10:00:00',
        'end_time': null,
        'category': 'other',
        'location': null,
        'notes': null,
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000021',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Actividad del martes',
        'activity_date': '2026-06-02',
        'start_time': '11:00:00',
        'end_time': null,
        'category': 'other',
        'location': null,
        'notes': null,
      },
    ];

    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'reader', initialRows: activities),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Actividad del lunes'), findsOneWidget);
    expect(find.text('Actividad del martes'), findsNothing);

    await tester.tap(find.byTooltip('Día siguiente'));
    await tester.pumpAndSettle();

    expect(find.text('Actividad del lunes'), findsNothing);
    expect(find.text('Actividad del martes'), findsOneWidget);
    expect(find.text('2 jun'), findsOneWidget);

    await tester.tap(find.byTooltip('Día anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Actividad del lunes'), findsOneWidget);
  });

  testWidgets('Agenda ordena las actividades por hora ascendente', (
    tester,
  ) async {
    final activities = [
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000022',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Actividad de las 18',
        'activity_date': '2026-06-01',
        'start_time': '18:00:00',
        'end_time': null,
        'category': 'other',
        'location': null,
        'notes': null,
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000023',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Actividad de las 13',
        'activity_date': '2026-06-01',
        'start_time': '13:00:00',
        'end_time': null,
        'category': 'other',
        'location': null,
        'notes': null,
      },
    ];

    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'reader', initialRows: activities),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Actividad de las 13')).dy,
      lessThan(tester.getTopLeft(find.text('Actividad de las 18')).dy),
    );
  });

  testWidgets('Agenda muestra el espacio y los recursos reservados', (
    tester,
  ) async {
    final activities = [
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000031',
        'edition_id': _edition['id'],
        'created_by': '00000000-0000-0000-0000-000000000003',
        'title': 'Taller de carteles',
        'activity_date': '2026-06-01',
        'start_time': '10:00:00',
        'end_time': '12:00:00',
        'category': 'workshop',
        'location': null,
        'notes': null,
        'activity_bookings': [
          {
            'space_id': 's1',
            'resource_id': null,
            'edition_spaces': {'name': 'Sala A'},
            'edition_resources': null,
          },
          {
            'space_id': null,
            'resource_id': 'r1',
            'edition_spaces': null,
            'edition_resources': {'name': 'Proyector'},
          },
        ],
      },
    ];

    for (final size in const [Size(360, 740), Size(1280, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _wrap(
          AgendaTab(edition: _edition, role: 'reader', initialRows: activities),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sala A'), findsOneWidget);
      expect(find.text('Proyector'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.view.reset();
  });

  testWidgets('Agenda ignora el desplazamiento pendiente tras desmontarse', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'reader', initialRows: const []),
      ),
    );
    await tester.pumpAndSettle();

    final nextButton = find.ancestor(
      of: find.byTooltip('Día siguiente'),
      matching: find.byType(IconButton),
    );
    tester.widget<IconButton>(nextButton).onPressed!();
    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('La última fecha del selector queda completamente visible', (
    tester,
  ) async {
    final longEdition = {
      ..._edition,
      'start_date': '2027-04-23',
      'end_date': '2027-05-02',
    };
    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: longEdition, role: 'reader', initialRows: const []),
      ),
    );
    await tester.pumpAndSettle();

    for (var day = 0; day < 9; day++) {
      await tester.tap(find.byTooltip('Día siguiente'));
      await tester.pumpAndSettle();
    }

    final horizontalList = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    final lastDate = find.text('2 may');
    final listBounds = tester.getRect(horizontalList);
    final dateBounds = tester.getRect(lastDate);
    expect(dateBounds.left, greaterThanOrEqualTo(listBounds.left));
    expect(dateBounds.right, lessThanOrEqualTo(listBounds.right));
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('Día siguiente'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('AgendaTab muestra timeline y abre el formulario al añadir', (
    tester,
  ) async {
    final activity = <String, dynamic>{
      'id': '00000000-0000-0000-0000-000000000002',
      'edition_id': _edition['id'],
      'created_by': '00000000-0000-0000-0000-000000000003',
      'title': 'Inauguración de la feria',
      'activity_date': '2026-06-01',
      'start_time': '10:00:00',
      'end_time': null,
      'category': 'performance',
      'location': 'Plaza principal',
      'notes': null,
    };

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'owner', initialRows: [activity]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inauguración de la feria'), findsOneWidget);
    expect(find.text('📍 Plaza principal'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final addButton = find.text('Añadir actividad');
    await tester.ensureVisible(addButton);
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(find.text('Nueva actividad'), findsOneWidget);
  });

  testWidgets('AgendaTab se adapta al ancho de escritorio sin overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(AgendaTab(edition: _edition, role: 'owner', initialRows: const [])),
    );
    await tester.pumpAndSettle();

    expect(find.text('Añadir actividad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor no puede modificar una actividad de otro autor', (
    tester,
  ) async {
    final activity = <String, dynamic>{
      'id': '00000000-0000-0000-0000-000000000002',
      'edition_id': _edition['id'],
      'created_by': '00000000-0000-0000-0000-000000000003',
      'title': 'Prueba de sonido',
      'activity_date': '2026-06-01',
      'start_time': '16:00:00',
      'end_time': null,
      'category': 'sound_check',
      'location': null,
      'notes': null,
    };

    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'editor', initialRows: [activity]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Añadir actividad'), findsOneWidget);
    expect(find.byTooltip('Opciones de actividad'), findsNothing);

    await tester.pumpWidget(
      _wrap(
        AgendaTab(edition: _edition, role: 'owner', initialRows: [activity]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Opciones de actividad'), findsOneWidget);
  });

  testWidgets('ExpensesTab muestra estado vacío', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ExpensesTab(
          edition: _edition,
          role: 'owner',
          initialRows: const [],
          initialMembers: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay gastos registrados.'), findsOneWidget);
  });

  testWidgets('Gastos usa iconos de categoría y el fondo común', (
    tester,
  ) async {
    final expenses = [
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000033',
        'edition_id': _edition['id'],
        'created_by': 'noely',
        'title': 'Alquiler de equipo',
        'expense_date': '2026-06-01',
        'amount_cents': 15000,
        'paid_by': 'noely',
        'category': 'equipment_rental',
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000034',
        'edition_id': _edition['id'],
        'created_by': 'noely',
        'title': 'Material de decoración',
        'expense_date': '2026-06-01',
        'amount_cents': 5000,
        'paid_by': 'noely',
        'category': 'decoration',
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000035',
        'edition_id': _edition['id'],
        'created_by': 'noely',
        'title': 'Compra de materiales',
        'expense_date': '2026-06-01',
        'amount_cents': 2500,
        'paid_by': 'noely',
        'category': 'workshop_supplies',
      },
      <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000036',
        'edition_id': _edition['id'],
        'created_by': 'noely',
        'title': 'Carteles y publicidad',
        'expense_date': '2026-06-01',
        'amount_cents': 3500,
        'paid_by': 'noely',
        'category': 'posters',
      },
    ];
    await tester.pumpWidget(
      _wrap(
        ExpensesTab(
          edition: _edition,
          role: 'reader',
          initialRows: expenses,
          initialMembers: [
            <String, dynamic>{'user_id': 'noely', 'display_name': 'Noely'},
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.shopping_cart_rounded), findsOneWidget);
    expect(find.byIcon(Icons.campaign_rounded), findsOneWidget);
    expect(
      find.byKey(const ValueKey('decoration-bunting-icon')),
      findsOneWidget,
    );
    // El fondo (noche de feria) lo pone el espacio de la edición, no la
    // pestaña: Gastos ya no pinta imagen propia.
    expect(find.byType(Image), findsNothing);
    expect(find.text('Gastos por categoría'), findsOneWidget);
  });

  testWidgets('Gastos muestra la tarjeta de saldo con el pago por Stripe', (
    tester,
  ) async {
    // Sin sesión no hay "tú": la tarjeta no debe aparecer.
    final expense = <String, dynamic>{
      'id': '00000000-0000-0000-0000-000000000040',
      'edition_id': _edition['id'],
      'created_by': 'laura',
      'title': 'Material de decoración',
      'expense_date': '2026-06-01',
      'amount_cents': 10000,
      'paid_by': 'laura',
      'category': 'decoration',
    };
    await tester.pumpWidget(
      _wrap(
        ExpensesTab(
          edition: _edition,
          role: 'reader',
          initialRows: [expense],
          initialMembers: [
            <String, dynamic>{'user_id': 'laura', 'display_name': 'Laura'},
            <String, dynamic>{'user_id': 'noely', 'display_name': 'Noely'},
          ],
          initialSplits: {
            expense['id'] as String: [
              <String, dynamic>{'user_id': 'laura', 'amount_cents': 5000},
              <String, dynamic>{'user_id': 'noely', 'amount_cents': 5000},
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('con Stripe'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'El detalle de un gasto muestra el balance de sus participantes',
    (tester) async {
      // El fondo de noche se anima sin fin; quieto, pumpAndSettle termina.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final expense = <String, dynamic>{
        'id': '00000000-0000-0000-0000-000000000030',
        'title': 'Alquiler de equipo',
        'amount_cents': 15000,
        'paid_by': 'noely',
        'expense_date': '2027-04-15',
      };
      final members = [
        <String, dynamic>{'user_id': 'noely', 'display_name': 'Noely'},
        <String, dynamic>{'user_id': 'laura', 'display_name': 'Laura'},
        <String, dynamic>{'user_id': 'marta', 'display_name': 'Marta'},
      ];
      final splits = [
        <String, dynamic>{'user_id': 'noely', 'amount_cents': 5000},
        <String, dynamic>{'user_id': 'laura', 'amount_cents': 5000},
        <String, dynamic>{'user_id': 'marta', 'amount_cents': 5000},
      ];

      await tester.pumpWidget(
        _wrap(
          ExpenseBalancePage(
            expense: expense,
            members: members,
            initialSplits: splits,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseBalancePage), findsOneWidget);
      expect(find.text('Balance'), findsOneWidget);
      expect(find.text('Alquiler de equipo'), findsOneWidget);
      expect(find.text('+${euro(10000)}'), findsOneWidget);
      expect(find.text(euro(-5000)), findsNWidgets(2));
      expect(find.text('Noely debe recibir ${euro(10000)}'), findsOneWidget);
    },
  );

  testWidgets('El balance por gasto no desborda en móvil ni escritorio', (
    tester,
  ) async {
    // El fondo de noche se anima sin fin; quieto, pumpAndSettle termina.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const expense = <String, dynamic>{
      'id': '00000000-0000-0000-0000-000000000032',
      'title': 'Alquiler de equipo de sonido e iluminación',
      'amount_cents': 15000,
      'paid_by': 'noely',
      'expense_date': '2027-04-15',
    };
    final members = [
      <String, dynamic>{
        'user_id': 'noely',
        'display_name': 'Noely García de la Asociación',
      },
      <String, dynamic>{
        'user_id': 'laura',
        'display_name': 'Laura García Martínez',
      },
      <String, dynamic>{
        'user_id': 'marta',
        'display_name': 'Marta López Fernández',
      },
    ];
    final splits = [
      <String, dynamic>{'user_id': 'noely', 'amount_cents': 5000},
      <String, dynamic>{'user_id': 'laura', 'amount_cents': 5000},
      <String, dynamic>{'user_id': 'marta', 'amount_cents': 5000},
    ];

    for (final size in [const Size(320, 720), const Size(1280, 900)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _wrap(
          ExpenseBalancePage(
            expense: expense,
            members: members,
            initialSplits: splits,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Pulsar un gasto abre una nueva pantalla', (tester) async {
    final expense = <String, dynamic>{
      'id': '00000000-0000-0000-0000-000000000031',
      'edition_id': _edition['id'],
      'created_by': 'noely',
      'title': 'Alquiler de equipo',
      'expense_date': '2026-06-01',
      'amount_cents': 15000,
      'paid_by': 'noely',
      'category': 'equipment_rental',
    };
    await tester.pumpWidget(
      _wrap(
        ExpensesTab(
          edition: _edition,
          role: 'reader',
          initialRows: [expense],
          initialMembers: [
            <String, dynamic>{'user_id': 'noely', 'display_name': 'Noely'},
          ],
        ),
      ),
    );
    await tester.pump();
    final expenseTile = find.ancestor(
      of: find.text('Alquiler de equipo'),
      matching: find.byType(ListTile),
    );
    tester.widget<ListTile>(expenseTile).onTap!();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      isTrue,
    );

    // El balance escucha los pagos en directo: se cierra la pantalla y se
    // deja pasar la desconexión del canal, como en las pruebas de la Agenda.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 60));
  });

  testWidgets('DocumentsTab muestra estado vacío', (tester) async {
    await tester.pumpWidget(
      _wrap(
        DocumentsTab(edition: _edition, role: 'owner', initialRows: const []),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aún no hay archivos'), findsOneWidget);
  });

  testWidgets('DocumentsTab filtra archivos y distingue sus tipos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sampleRows = [
      {
        'title': 'Programa oficial.pdf',
        'created_at': '2027-04-15T10:00:00Z',
        'size_bytes': 2400000,
        'mime_type': 'application/pdf',
      },
      {
        'title': 'Cartel.png',
        'created_at': '2027-04-16T10:00:00Z',
        'size_bytes': 240000,
        'mime_type': 'image/png',
      },
    ];

    await tester.pumpWidget(
      _wrap(
        DocumentsTab(edition: _edition, role: 'owner', initialRows: sampleRows),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Programa oficial.pdf'), findsOneWidget);
    expect(find.text('Cartel.png'), findsOneWidget);
    expect(find.byIcon(Icons.picture_as_pdf_rounded), findsOneWidget);
    expect(find.byIcon(Icons.image_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField), 'cartel');
    await tester.pump();

    expect(find.text('Programa oficial.pdf'), findsNothing);
    expect(find.text('Cartel.png'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pumpWidget(
      _wrap(
        DocumentsTab(edition: _edition, role: 'owner', initialRows: sampleRows),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cartel.png'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Equipo evita overflow en una ventana de poca altura', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final demoEdition = {
      ..._edition,
      'title': 'Feria del Caballo 2027',
      'venue': 'Parque González Hontoria, Jerez de la Frontera',
      'start_date': '2027-04-23',
      'end_date': '2027-05-02',
    };
    const editionImage = AssetImage('assets/images/feria_caballo_2027.jpg');

    await tester.pumpWidget(
      _wrap(
        DocumentsTab(
          edition: demoEdition,
          role: 'reader',
          initialRows: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final documentsBanner = find.image(editionImage);
    expect(documentsBanner, findsOneWidget);
    final documentsBannerSize = tester.getSize(documentsBanner);

    await tester.pumpWidget(
      MaterialApp(
        home: EditionWorkspace(edition: demoEdition, role: 'reader'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    // En el móvil el menú solo muestra iconos: se busca por su descripción.
    await tester.tap(
      find.descendant(
        of: find.byType(FestivalNavBar),
        matching: find.byTooltip('Equipo'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Dentro de la edición la foto vive en la cabecera, a todo el ancho,
    // y no se repite en la pestaña.
    final headerPhoto = find.image(editionImage);
    expect(headerPhoto, findsOneWidget);
    expect(tester.getSize(headerPhoto).width, 390);
    expect(documentsBannerSize.width, lessThanOrEqualTo(390));
    expect(
      find.text('Gestiona los miembros de esta edición y sus permisos.'),
      findsOneWidget,
    );
    expect(find.text('Programa de actividades'), findsNothing);
    expect(find.text('Registrar y controlar'), findsNothing);
    expect(find.text('Documentos y recursos'), findsNothing);
    expect(find.text('Miembros y permisos'), findsNothing);
    final navigationBar = tester.widget<FestivalNavBar>(
      find.byType(FestivalNavBar),
    );
    expect(navigationBar.selectedIndex, 4);
    expect(navigationBar.items, hasLength(5));
    expect(navigationBar.direction, Axis.horizontal);
    expect(find.text('Balance'), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pump();
    // En el ordenador la barra de abajo pasa a ser el menú lateral.
    expect(find.byType(FestivalNavBar), findsNothing);
    final sideNav = tester.widget<FestivalSideNav>(
      find.byType(FestivalSideNav),
    );
    expect(sideNav.selectedIndex, 4);
    expect(sideNav.items, hasLength(5));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 60));
  });

  testWidgets('Agenda muestra las acciones comunes de la edición', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EditionWorkspace(edition: _edition, role: 'owner'),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('Editar edición'), findsOneWidget);
    expect(find.byTooltip('Opciones de edición'), findsOneWidget);
    expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
    expect(find.byTooltip('Opciones de agenda'), findsNothing);

    await tester.tap(find.byTooltip('Opciones de edición'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Archivar edición'), findsOneWidget);
    expect(find.text('Todas las categorías'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 60));
  });
}
