import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/friendly_error.dart';
import '../../shared/widgets/night_background.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../editions/edition_header.dart' show HeaderIconButton;
import 'contribution_repository.dart';
import 'expense_category_icon.dart';
import 'expense_receipt.dart';

/// Un gasto que la persona actual ha pagado (todo o parte) con Stripe.
class MyPaidExpense {
  const MyPaidExpense({
    required this.expense,
    required this.payments,
    required this.shareCents,
  });

  final Map<String, dynamic> expense;

  /// Pagos con Stripe de este gasto, del más antiguo al más reciente.
  final List<Map<String, dynamic>> payments;

  /// Lo que le tocaba pagar según el reparto (0 si ya no está en él).
  final int shareCents;

  int get paidCents => payments.fold<int>(
    0,
    (sum, payment) => sum + ((payment['amount_cents'] as num?)?.toInt() ?? 0),
  );

  /// Ha pagado toda su parte (o no consta reparto con el que comparar).
  bool get complete => shareCents <= 0 || paidCents >= shareCents;

  DateTime? get lastPaidAt =>
      payments.isEmpty ? null : _paymentDate(payments.last);
}

DateTime? _paymentDate(Map<String, dynamic> payment) => DateTime.tryParse(
  (payment['paid_at'] ?? payment['updated_at'] ?? '').toString(),
)?.toLocal();

/// Agrupa los pagos por gasto, en el orden de la lista de gastos (más
/// reciente arriba según el último pago). Los pagos de gastos que ya no
/// existen se ignoran.
List<MyPaidExpense> groupMyPayments({
  required List<Map<String, dynamic>> expenses,
  required List<Map<String, dynamic>> payments,
  required Map<String, List<Map<String, dynamic>>> splitsByExpense,
  required String? userId,
}) {
  final byExpense = <String, List<Map<String, dynamic>>>{};
  for (final payment in payments) {
    final expenseId = payment['expense_id'];
    if (expenseId is! String) continue;
    (byExpense[expenseId] ??= []).add(payment);
  }
  final result = <MyPaidExpense>[];
  for (final expense in expenses) {
    final list = byExpense[expense['id']];
    if (list == null || list.isEmpty) continue;
    list.sort((a, b) {
      final da = _paymentDate(a) ?? DateTime(0);
      final db = _paymentDate(b) ?? DateTime(0);
      return da.compareTo(db);
    });
    final mine = (splitsByExpense[expense['id']] ?? const []).where(
      (split) => split['user_id'] == userId,
    );
    result.add(
      MyPaidExpense(
        expense: expense,
        payments: list,
        shareCents: mine.isEmpty
            ? 0
            : ((mine.first['amount_cents'] as num?)?.toInt() ?? 0),
      ),
    );
  }
  result.sort(
    (a, b) =>
        (b.lastPaidAt ?? DateTime(0)).compareTo(a.lastPaidAt ?? DateTime(0)),
  );
  return result;
}

/// «Mis pagos»: lo que la persona actual ha pagado con Stripe en la
/// edición, con el recibo de cada gasto.
class MyPaymentsPage extends StatefulWidget {
  const MyPaymentsPage({
    required this.edition,
    required this.expenses,
    required this.members,
    required this.splitsByExpense,
    this.initialPayments,
    this.currentUserId,
    super.key,
  });

  final Map<String, dynamic> edition;
  final List<Map<String, dynamic>> expenses;
  final List<Map<String, dynamic>> members;
  final Map<String, List<Map<String, dynamic>>> splitsByExpense;

  /// Solo para pruebas: pagos ya cargados y la persona que mira.
  final List<Map<String, dynamic>>? initialPayments;
  final String? currentUserId;

  @override
  State<MyPaymentsPage> createState() => _MyPaymentsPageState();
}

class _MyPaymentsPageState extends State<MyPaymentsPage> {
  List<MyPaidExpense> items = [];
  bool loading = true;
  String? error;

  /// Gasto cuyo recibo se está creando (uno cada vez) y error del recibo.
  String? receiptExpenseId;
  String? receiptError;
  String? receiptErrorExpenseId;

  String? get _me =>
      widget.currentUserId ?? Supabase.instance.client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPayments;
    if (initial != null) {
      items = _group(initial);
      loading = false;
      return;
    }
    _load();
  }

  List<MyPaidExpense> _group(List<Map<String, dynamic>> payments) =>
      groupMyPayments(
        expenses: widget.expenses,
        payments: payments,
        splitsByExpense: widget.splitsByExpense,
        userId: _me,
      );

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final payments = await ContributionRepository(Supabase.instance.client)
          .myPaymentsInEdition(widget.edition['id'] as String);
      if (mounted) setState(() => items = _group(payments));
    } catch (e) {
      if (mounted) {
        setState(
          () => error = friendlyError(
            e,
            'No se pudieron cargar tus pagos. Inténtalo de nuevo.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _memberName(Object? userId, String fallback) {
    final member = widget.members.where((m) => m['user_id'] == userId);
    return member.isEmpty
        ? fallback
        : (member.first['display_name'] as String? ?? fallback);
  }

  /// Crea el recibo en PDF de un gasto (el mismo que había en el balance).
  Future<void> _downloadReceipt(MyPaidExpense item) async {
    if (receiptExpenseId != null) return;
    final expense = item.expense;
    setState(() {
      receiptExpenseId = expense['id'] as String?;
      receiptError = null;
      receiptErrorExpenseId = null;
    });
    try {
      final firstId =
          item.payments.first['id']?.toString() ?? expense['id'] as String;
      await downloadExpenseReceipt(
        ExpenseReceiptData(
          receiptNumber: firstId
              .replaceAll('-', '')
              .substring(0, 8)
              .toUpperCase(),
          editionTitle:
              widget.edition['title'] as String? ?? 'Festival de Barrio',
          expenseTitle: expense['title'] as String? ?? 'Gasto',
          category: expense['category'] as String?,
          expenseDate: expense['expense_date'] as String?,
          memberName: _memberName(_me, 'Miembro'),
          payerName: _memberName(expense['paid_by'], 'Miembro'),
          shareCents: item.shareCents > 0 ? item.shareCents : item.paidCents,
          payments: [
            for (final payment in item.payments)
              ReceiptPayment(
                amountCents: (payment['amount_cents'] as num?)?.toInt() ?? 0,
                paidAt: _paymentDate(payment) ?? DateTime.now(),
                reference: payment['payment_intent_id'] as String?,
              ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          receiptError = friendlyError(
            e,
            'No se pudo crear el recibo. Inténtalo de nuevo.',
          );
          receiptErrorExpenseId = expense['id'] as String?;
        });
      }
    } finally {
      if (mounted) setState(() => receiptExpenseId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    final Widget body;
    if (loading) {
      body = const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: SkeletonList(count: 4),
      );
    } else if (error != null) {
      body = _message(
        Icons.cloud_off_rounded,
        'No se pudieron cargar tus pagos.',
        error!,
        retry: true,
      );
    } else if (items.isEmpty) {
      body = _message(
        Icons.receipt_long_outlined,
        'Todavía no has pagado ningún gasto de esta edición.',
        'Cuando pagues tu parte de un gasto con Stripe, aparecerá aquí con '
            'su recibo.',
      );
    } else {
      final total = items.fold<int>(0, (sum, item) => sum + item.paidCents);
      body = LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth >= 700 ? 24 : 16,
            8,
            constraints.maxWidth >= 700 ? 24 : 16,
            28,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _summaryCard(total, items.length),
                  SizedBox(height: phone ? 18 : 22),
                  ...items.indexed.map(
                    (entry) => StaggeredEntrance(
                      index: entry.$1,
                      child: _paymentCard(entry.$2, phone),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Mismo fondo de noche de feria y cabecera que el balance del gasto.
    return Scaffold(
      backgroundColor: AppColors.nightMid,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const NightBackground(),
          SafeArea(
            child: OnNight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      phone ? 12 : 20,
                      phone ? 10 : 14,
                      phone ? 12 : 20,
                      phone ? 8 : 12,
                    ),
                    child: Row(
                      children: [
                        HeaderIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Volver',
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        SizedBox(width: phone ? 12 : 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Mis pagos',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.onNight,
                                  fontSize: phone ? 22 : 26,
                                  letterSpacing: -0.3,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                widget.edition['title'] as String? ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.onNightSoft,
                                  fontSize: phone ? 12.5 : 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(
    IconData icon,
    String title,
    String message, {
    bool retry = false,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: AppColors.mustard),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.onNight,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.onNightSoft,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
            if (retry) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reintentar'),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  /// Resumen: cuánto ha pagado en total y en cuántos gastos.
  Widget _summaryCard(int totalCents, int count) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.greenDeep, AppColors.green],
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.22),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Row(
      children: [
        const CircleAvatar(
          radius: 22,
          backgroundColor: Colors.white,
          child: Icon(Icons.receipt_long_rounded, color: AppColors.greenDeep),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Has pagado ${euro(totalCents)} en $count '
            '${count == 1 ? 'gasto' : 'gastos'}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _paymentCard(MyPaidExpense item, bool phone) {
    final expense = item.expense;
    final busy = receiptExpenseId == expense['id'];
    final lastPaid = item.lastPaidAt;
    const green = Color(0xFF16834A);
    const orange = Color(0xFFB4611F);
    final status = item.complete
        ? 'Pagado'
        : 'Pagado ${euro(item.paidCents)} de ${euro(item.shareCents)}';
    return Card(
      color: const Color(0xFFFFFEFA),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: .06),
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: phone ? 19 : 22,
                  backgroundColor: const Color(0xFFF3F7F0),
                  child: ExpenseCategoryIcon(expense['category'] as String?),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        expense['title'] as String? ?? 'Gasto',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.ink,
                          fontSize: phone ? 14.5 : 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lastPaid == null
                            ? 'Pagado con Stripe'
                            : 'Pagado el ${dateFormat.format(lastPaid)} con '
                                  'Stripe',
                        style: TextStyle(
                          color: const Color(0xFF4A4E46),
                          fontSize: phone ? 12 : 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: item.complete
                              ? const Color(0xFFD8F6D8)
                              : const Color(0xFFFFEBD6),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            color: item.complete ? green : orange,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      euro(item.paidCents),
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: phone ? 15 : 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: SizedBox(
                height: phone ? 42 : 48,
                child: OutlinedButton.icon(
                  onPressed: receiptExpenseId != null
                      ? null
                      : () => _downloadReceipt(item),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.greenDeep,
                    side: const BorderSide(
                      color: AppColors.greenDeep,
                      width: 1.4,
                    ),
                    minimumSize: Size(0, phone ? 42 : 48),
                    padding: EdgeInsets.symmetric(horizontal: phone ? 26 : 28),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(phone ? 21 : 24),
                    ),
                    textStyle: TextStyle(
                      fontSize: phone ? 14 : 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.greenDeep,
                          ),
                        )
                      : Icon(Icons.download_rounded, size: phone ? 20 : 22),
                  label: Text(
                    busy ? 'Creando recibo...' : 'Descargar recibo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            if (receiptError != null && receiptErrorExpenseId == expense['id'])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  receiptError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
