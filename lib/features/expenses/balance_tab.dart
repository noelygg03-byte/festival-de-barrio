import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/design/tokens.dart';
import '../../shared/disabled_members.dart';
import '../../shared/format.dart';
import '../../shared/widgets/night_background.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../editions/edition_header.dart' show HeaderIconButton;
import 'expense_repository.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

/// Resumen del balance de toda la edición: gasto total y, para cada
/// miembro, lo que ha pagado, lo que le corresponde y su saldo
/// (pagado − asignado), descontando los pagos con Stripe ya cobrados.
/// La suma de los saldos es cero.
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
      final disabled = await loadDisabledMembers(db, id);
      // Los pagos con Stripe ya cobrados saldan parte de la deuda: quien paga
      // sube su saldo y quien adelantó el gasto lo baja en lo que ha recibido.
      // Solo se descuentan al mostrarlos; la vista de la base no cambia.
      final payerByExpense = {
        for (final expense in expenses)
          expense['id'] as String: expense['paid_by'] as String?,
      };
      final contributions = List<Map<String, dynamic>>.from(
        await db
            .from('edition_contributions')
            .select('expense_id,user_id,amount_cents')
            .eq('edition_id', id)
            .eq('status', 'paid'),
      );
      final sent = <String, int>{}, received = <String, int>{};
      for (final c in contributions) {
        final payer = payerByExpense[c['expense_id']];
        final userId = c['user_id'] as String?;
        if (payer == null || userId == null) continue;
        final cents = (c['amount_cents'] as num?)?.toInt() ?? 0;
        sent[userId] = (sent[userId] ?? 0) + cents;
        received[payer] = (received[payer] ?? 0) + cents;
      }
      final adjusted = r.map((row) {
        final userId = row['user_id'] as String;
        final stripeSent = sent[userId] ?? 0;
        final stripeReceived = received[userId] ?? 0;
        return {
          ...row,
          'display_name': names[userId],
          'disabled': disabled.contains(userId),
          'stripe_sent_cents': stripeSent,
          'stripe_received_cents': stripeReceived,
          'balance_cents':
              (row['balance_cents'] as int) + stripeSent - stripeReceived,
        };
      }).toList();
      if (mounted) {
        setState(() {
          rows = adjusted;
          total = expenses.fold<int>(
            0,
            (p, e) => p + (e['amount_cents'] as int),
          );
          balanceTotal = adjusted.fold<int>(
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
    final phone = MediaQuery.sizeOf(context).width < 600;
    final Widget body;
    if (loading) {
      body = const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: SkeletonList(count: 3),
      );
    } else if (error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 44,
                color: AppColors.mustard,
              ),
              const SizedBox(height: 12),
              Text(
                'No se pudo cargar el balance.\n$error',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.onNight,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) => RefreshIndicator(
          onRefresh: load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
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
                    _totalCard(phone),
                    if (balanceTotal != 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'Revisa el balance: la suma de saldos debería ser '
                          '0,00 €.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    SizedBox(height: phone ? 18 : 22),
                    ...rows.indexed.map(
                      (entry) => StaggeredEntrance(
                        index: entry.$1,
                        child: _memberCard(entry.$2, phone),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Mismo fondo de noche de feria y cabecera que «Mis pagos».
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
                                'Balance de la edición',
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
                        if (!loading && error == null)
                          HeaderIconButton(
                            icon: Icons.refresh_rounded,
                            tooltip: 'Actualizar balance',
                            onPressed: load,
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

  Widget _totalCard(bool phone) => Container(
    padding: EdgeInsets.all(phone ? 16 : 20),
    decoration: BoxDecoration(
      color: AppColors.greenDeep,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0x33FFFFFF)),
    ),
    child: Row(
      children: [
        Container(
          width: phone ? 44 : 50,
          height: phone ? 44 : 50,
          decoration: BoxDecoration(
            color: const Color(0x26FFFFFF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.payments_rounded,
            color: Colors.white,
            size: phone ? 24 : 27,
          ),
        ),
        SizedBox(width: phone ? 12 : 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Gasto total registrado',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: phone ? 14 : 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Suma de los saldos: ${euro(balanceTotal)}',
                style: TextStyle(
                  color: const Color(0xD9FFFFFF),
                  fontSize: phone ? 12 : 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Text(
          euro(total),
          style: TextStyle(
            color: Colors.white,
            fontSize: phone ? 20 : 24,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );

  Widget _memberCard(Map<String, dynamic> r, bool phone) {
    final balance = r['balance_cents'] as int;
    final stripeSent = (r['stripe_sent_cents'] as int?) ?? 0;
    final stripeReceived = (r['stripe_received_cents'] as int?) ?? 0;
    final name = (r['display_name'] as String?) ?? 'Miembro';
    final color = balance > 0
        ? const Color(0xFF176B5B)
        : balance < 0
        ? const Color(0xFFB3261E)
        : const Color(0xFF4A4E46);
    final label = balance > 0
        ? 'Debe recibir'
        : balance < 0
        ? 'Debe aportar'
        : 'Al día';
    return Container(
      margin: EdgeInsets.only(bottom: phone ? 10 : 12),
      padding: EdgeInsets.all(phone ? 14 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFEFA),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: phone ? 20 : 23,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: phone ? 16 : 18,
              ),
            ),
          ),
          SizedBox(width: phone ? 12 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: phone ? 15 : 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (r['disabled'] == true) ...[
                  const SizedBox(height: 4),
                  DisabledAccountTag(small: phone),
                ],
                const SizedBox(height: 3),
                Text(
                  'Ha pagado: ${euro(r['paid_cents'] as int)}',
                  style: _detailStyle(phone),
                ),
                Text(
                  'Le corresponde: ${euro(r['owed_cents'] as int)}',
                  style: _detailStyle(phone),
                ),
                if (stripeSent > 0)
                  Text(
                    'Pagado con Stripe: ${euro(stripeSent)}',
                    style: _detailStyle(phone),
                  ),
                if (stripeReceived > 0)
                  Text(
                    'Recibido por Stripe: ${euro(stripeReceived)}',
                    style: _detailStyle(phone),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${balance > 0 ? '+' : ''}${euro(balance)}',
                style: TextStyle(
                  color: color,
                  fontSize: phone ? 16 : 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: phone ? 12 : 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  TextStyle _detailStyle(bool phone) => TextStyle(
    color: const Color(0xFF4A4E46),
    fontSize: phone ? 12 : 13,
    fontWeight: FontWeight.w600,
  );
}
