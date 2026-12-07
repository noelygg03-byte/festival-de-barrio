import 'package:festival_de_barrio/features/expenses/my_payments_page.dart';
import 'package:festival_de_barrio/shared/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _me = 'user-me';

final _expenses = <Map<String, dynamic>>[
  {
    'id': 'exp-1',
    'title': 'Material de decoración',
    'amount_cents': 10000,
    'expense_date': '2027-04-23',
    'category': 'decoration',
    'paid_by': 'user-laura',
  },
  {
    'id': 'exp-2',
    'title': 'Alquiler de vajilla',
    'amount_cents': 35000,
    'expense_date': '2027-04-23',
    'category': 'food',
    'paid_by': 'user-laura',
  },
  {
    'id': 'exp-3',
    'title': 'Gasto sin pagar',
    'amount_cents': 5000,
    'expense_date': '2027-04-24',
    'category': 'other',
    'paid_by': 'user-laura',
  },
];

final _splits = <String, List<Map<String, dynamic>>>{
  'exp-1': [
    {'user_id': _me, 'amount_cents': 5000},
    {'user_id': 'user-laura', 'amount_cents': 5000},
  ],
  'exp-2': [
    {'user_id': _me, 'amount_cents': 17500},
    {'user_id': 'user-laura', 'amount_cents': 17500},
  ],
};

final _payments = <Map<String, dynamic>>[
  {
    'id': 'aaaaaaaa-0000-0000-0000-000000000001',
    'expense_id': 'exp-1',
    'amount_cents': 5000,
    'paid_at': '2026-12-05T10:00:00Z',
  },
  {
    'id': 'bbbbbbbb-0000-0000-0000-000000000002',
    'expense_id': 'exp-2',
    'amount_cents': 10000,
    'paid_at': '2026-12-06T10:00:00Z',
  },
];

Widget _page({List<Map<String, dynamic>> payments = const []}) => MaterialApp(
  home: MyPaymentsPage(
    edition: const {'id': 'ed-1', 'title': 'Feria del Caballo 2027'},
    expenses: _expenses,
    members: const [
      {'user_id': _me, 'display_name': 'Noely Galicia'},
      {'user_id': 'user-laura', 'display_name': 'Laura Garcia'},
    ],
    splitsByExpense: _splits,
    initialPayments: payments,
    currentUserId: _me,
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  setUp(() {
    TestWidgetsFlutterBinding
        .instance
        .platformDispatcher
        .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });

  test('agrupa los pagos por gasto, el más reciente primero', () {
    final items = groupMyPayments(
      expenses: _expenses,
      payments: _payments,
      splitsByExpense: _splits,
      userId: _me,
    );
    expect(items.map((i) => i.expense['id']), ['exp-2', 'exp-1']);
    expect(items.first.paidCents, 10000);
    expect(items.first.complete, isFalse);
    expect(items.last.complete, isTrue);
  });

  testWidgets('muestra el resumen, cada gasto y su recibo', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page(payments: _payments));
    await tester.pumpAndSettle();

    expect(find.text('Mis pagos'), findsOneWidget);
    expect(find.text('Has pagado ${euro(15000)} en 2 gastos'), findsOneWidget);
    expect(find.text('Material de decoración'), findsOneWidget);
    expect(find.text('Alquiler de vajilla'), findsOneWidget);
    expect(find.text('Gasto sin pagar'), findsNothing);
    expect(find.text('Pagado'), findsOneWidget);
    expect(
      find.text('Pagado ${euro(10000)} de ${euro(17500)}'),
      findsOneWidget,
    );
    expect(find.text('Descargar recibo'), findsNWidgets(2));
  });

  testWidgets('sin pagos, explica que aún no hay ninguno', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    expect(
      find.text('Todavía no has pagado ningún gasto de esta edición.'),
      findsOneWidget,
    );
    expect(find.text('Descargar recibo'), findsNothing);
  });
}
