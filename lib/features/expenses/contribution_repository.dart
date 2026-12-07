import 'package:supabase_flutter/supabase_flutter.dart';

class ContributionRepository {
  ContributionRepository(this.db);
  final SupabaseClient db;

  Future<List<Map<String, dynamic>>> forEdition(String editionId) async =>
      List<Map<String, dynamic>>.from(
        await db
            .from('edition_contributions')
            .select('user_id,amount_cents,status')
            .eq('edition_id', editionId),
      );

  /// Lo que la persona actual ya ha pagado con Stripe en cada gasto de la
  /// edición (id del gasto → céntimos). Solo lectura.
  Future<Map<String, int>> myPaidByExpense(String editionId) async {
    final me = db.auth.currentUser?.id;
    if (me == null) return {};
    final rows = await db
        .from('edition_contributions')
        .select('expense_id,amount_cents')
        .eq('edition_id', editionId)
        .eq('user_id', me)
        .eq('status', 'paid');
    final paid = <String, int>{};
    for (final row in List<Map<String, dynamic>>.from(rows)) {
      final expenseId = row['expense_id'];
      if (expenseId is! String) continue;
      paid[expenseId] =
          (paid[expenseId] ?? 0) +
          ((row['amount_cents'] as num?)?.toInt() ?? 0);
    }
    return paid;
  }

  /// Lo que los demás ya han pagado con Stripe en cada gasto de la edición
  /// (id del gasto → céntimos), sin contar a la persona actual. Sirve para
  /// que quien adelantó un gasto vea lo que lleva recibido. Solo lectura.
  Future<Map<String, int>> othersPaidByExpense(String editionId) async {
    final me = db.auth.currentUser?.id;
    if (me == null) return {};
    final rows = await db
        .from('edition_contributions')
        .select('expense_id,user_id,amount_cents')
        .eq('edition_id', editionId)
        .eq('status', 'paid');
    final paid = <String, int>{};
    for (final row in List<Map<String, dynamic>>.from(rows)) {
      final expenseId = row['expense_id'];
      if (expenseId is! String || row['user_id'] == me) continue;
      paid[expenseId] =
          (paid[expenseId] ?? 0) +
          ((row['amount_cents'] as num?)?.toInt() ?? 0);
    }
    return paid;
  }

  /// Lo que cada persona ya ha pagado con Stripe en un gasto (id de la
  /// persona → céntimos). Solo lectura.
  Future<Map<String, int>> paidForExpense(String expenseId) async {
    final rows = await db
        .from('edition_contributions')
        .select('user_id,amount_cents')
        .eq('expense_id', expenseId)
        .eq('status', 'paid');
    final paid = <String, int>{};
    for (final row in List<Map<String, dynamic>>.from(rows)) {
      final userId = row['user_id'];
      if (userId is! String) continue;
      paid[userId] =
          (paid[userId] ?? 0) + ((row['amount_cents'] as num?)?.toInt() ?? 0);
    }
    return paid;
  }

  /// Los pagos con Stripe de la persona actual en un gasto, del más antiguo
  /// al más reciente, para el recibo. Solo lectura.
  Future<List<Map<String, dynamic>>> myPaymentsForExpense(
    String expenseId,
  ) async {
    final me = db.auth.currentUser?.id;
    if (me == null) return [];
    return List<Map<String, dynamic>>.from(
      await db
          .from('edition_contributions')
          .select('id,amount_cents,paid_at,updated_at,payment_intent_id')
          .eq('expense_id', expenseId)
          .eq('user_id', me)
          .eq('status', 'paid')
          .order('paid_at', ascending: true),
    );
  }

  /// Todos los pagos con Stripe de la persona actual en la edición, del más
  /// reciente al más antiguo, para «Mis pagos». Solo lectura.
  Future<List<Map<String, dynamic>>> myPaymentsInEdition(
    String editionId,
  ) async {
    final me = db.auth.currentUser?.id;
    if (me == null) return [];
    return List<Map<String, dynamic>>.from(
      await db
          .from('edition_contributions')
          .select(
            'id,expense_id,amount_cents,paid_at,updated_at,payment_intent_id',
          )
          .eq('edition_id', editionId)
          .eq('user_id', me)
          .eq('status', 'paid')
          .order('paid_at', ascending: false),
    );
  }

  /// Título de la edición, para la cabecera del recibo. Solo lectura.
  Future<String?> editionTitle(String editionId) async {
    final row = await db
        .from('festival_editions')
        .select('title')
        .eq('id', editionId)
        .maybeSingle();
    final title = row?['title'];
    return title is String ? title : null;
  }

  Future<String> createCheckout({
    required String editionId,
    required String expenseId,
  }) async {
    final response = await db.functions.invoke(
      'stripe-checkout-session',
      body: {'edition_id': editionId, 'expense_id': expenseId},
    );
    final data = response.data;
    if (data is! Map || data['url'] is! String) {
      throw StateError('La respuesta del servicio de pago no es válida.');
    }
    final uri = Uri.tryParse(data['url'] as String);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw StateError('El enlace de pago no es válido.');
    }
    return uri.toString();
  }
}

/// Mensaje legible de un error al abrir el pago: el que manda el servicio
/// de pago, sin el texto técnico de la excepción.
String checkoutErrorMessage(Object error) {
  if (error is FunctionException) {
    final details = error.details;
    if (details is Map && details['error'] is String) {
      return details['error'] as String;
    }
    return 'No se pudo iniciar el pago. Inténtalo de nuevo.';
  }
  if (error is StateError) return error.message;
  return 'No se pudo iniciar el pago. Inténtalo de nuevo.';
}
