import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/format.dart';
import '../../shared/widgets/skeleton.dart';
import 'expense_repository.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

class BalanceTab extends StatefulWidget {
  const BalanceTab({
    required this.edition,
    this.initialRows,
    this.initialTotal,
    super.key,
  });
  final Map<String, dynamic> edition;
  final List<Map<String, dynamic>>? initialRows;
  final int? initialTotal;
  @override
  State<BalanceTab> createState() => _BalanceTabState();
}

class _BalanceTabState extends State<BalanceTab> {
  late final db = Supabase.instance.client;
  late final repo = ExpenseRepository(db);
  late final String id = widget.edition['id'];
  List<Map<String, dynamic>> rows = [];
  int total = 0;
  int balanceTotal = 0;
  bool loading = true;
  bool paymentBusy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    if (widget.initialRows != null) {
      rows = widget.initialRows!;
      total = widget.initialTotal ?? 0;
      balanceTotal = rows.fold<int>(
        0,
        (p, row) => p + ((row['balance_cents'] as int?) ?? 0),
      );
      loading = false;
      return;
    }
    load();
  }

  Future<void> load() async {
    if (widget.initialRows != null) return;
    if (!loading && mounted) setState(() => loading = true);
    try {
      final r = await repo.balances(id), expenses = await repo.list(id);
      final members = await db
          .from('edition_members')
          .select('user_id')
          .eq('edition_id', id);
      final memberIds = members
          .map((member) => member['user_id'] as String)
          .toList();
      final profiles = memberIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await Supabase.instance.client
                  .from('profiles')
                  .select('id,display_name')
                  .inFilter('id', memberIds),
            );
      final names = {
        for (final profile in profiles) profile['id']: profile['display_name'],
      };
      if (mounted) {
        setState(() {
          rows = r
              .map((row) => {...row, 'display_name': names[row['user_id']]})
              .toList();
          total = expenses.fold<int>(
            0,
            (p, e) => p + (e['amount_cents'] as int),
          );
          balanceTotal = r.fold<int>(
            0,
            (p, row) => p + (row['balance_cents'] as int),
          );
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = friendlyError(e, 'Revisa tu conexión e inténtalo de nuevo.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: SkeletonList(count: 3),
      );
    }
    if (error != null) {
      return Center(
        child: Text(
          'No se pudo cargar el balance.\n$error',
          textAlign: TextAlign.center,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width > 900 ? 28 : 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Balance del festival',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar balance',
                  onPressed: load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              color: const Color(0xFFFFF3CF),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const Icon(
                      Icons.payments_outlined,
                      color: Color(0xFF176B5B),
                      size: 30,
                    ),
                    const SizedBox(width: 14),
                    const Expanded(child: Text('Gasto total registrado')),
                    Text(
                      euro(total),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (balanceTotal != 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Revisa el balance: la suma de saldos debería ser 0,00 €.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final r = rows[i],
                    expenseBalance = r['balance_cents'] as int,
                    name = r['display_name'] ?? 'Miembro';
                final balance = expenseBalance;
                return Card(
                  color: balance > 0
                      ? const Color(0xFFE5F8E8)
                      : balance < 0
                      ? const Color(0xFFFFE8E3)
                      : Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text(
                                  'Saldo',
                                  style: TextStyle(
                                    color: Colors.black45,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  euro(balance),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: balance > 0
                                        ? const Color(0xFF176B5B)
                                        : balance < 0
                                        ? const Color(0xFFAD543B)
                                        : Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _metric(
                              'Ha pagado (gastos adelantados)',
                              r['paid_cents'] as int,
                            ),
                            _metric('Le corresponde', r['owed_cents'] as int),
                            Expanded(
                              child: Text(
                                balance > 0
                                    ? 'Debe recibir'
                                    : balance < 0
                                    ? 'Debe aportar'
                                    : 'Al día',
                                textAlign: TextAlign.right,
                                style: const TextStyle(color: Colors.black54),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, int cents) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.black45, fontSize: 12),
        ),
        Text(euro(cents), style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}
