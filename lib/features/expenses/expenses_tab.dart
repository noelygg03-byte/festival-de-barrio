import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/friendly_error.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/workspace_insets.dart';
import 'balance_tab.dart';
import 'contribution_repository.dart';
import 'expense_category_icon.dart';
import 'expense_donut_chart.dart';
import 'expense_math.dart';
import 'expense_repository.dart';
import 'expense_balance_page.dart';
import 'my_payments_page.dart';

class ExpensesTab extends StatefulWidget {
  const ExpensesTab({
    required this.edition,
    required this.role,
    this.initialRows,
    this.initialMembers,
    this.initialSplits,
    this.onExpensesChanged,
    super.key,
  });
  final Map<String, dynamic> edition;
  final String role;
  final List<Map<String, dynamic>>? initialRows;
  final List<Map<String, dynamic>>? initialMembers;

  /// Reparto de cada gasto (id del gasto → filas user_id/amount_cents),
  /// para la tarjeta de saldo. Solo para pruebas.
  final Map<String, List<Map<String, dynamic>>>? initialSplits;
  final VoidCallback? onExpensesChanged;
  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> with WidgetsBindingObserver {
  bool get _phone => MediaQuery.sizeOf(context).width < 600;

  late final db = Supabase.instance.client;
  late final repo = ExpenseRepository(db);
  late final String id = widget.edition['id'];
  List<Map<String, dynamic>> rows = [], members = [];
  bool loading = true;
  bool actionBusy = false;
  String? error;
  String category = 'all';
  String payerFilter = 'all';

  /// Reparto de cada gasto, para saber qué le toca pagar a quien mira.
  Map<String, List<Map<String, dynamic>>> splitsByExpense = {};

  /// Lo que quien mira ya pagó con Stripe en cada gasto: eso ya no se le
  /// vuelve a pedir.
  Map<String, int> myPaidByExpense = {};

  /// Lo que los demás ya pagaron en cada gasto (para quien lo adelantó).
  Map<String, int> othersPaidByExpense = {};

  /// Escucha los pagos con Stripe de la edición en directo (como la Agenda
  /// con las actividades): si alguien paga, el saldo se actualiza solo.
  RealtimeChannel? paymentsChannel;

  /// Gasto cuyo pago con Stripe se está abriendo (uno cada vez).
  String? checkoutExpenseId;
  String? checkoutError;
  bool get canEdit =>
      widget.role != 'reader' && widget.edition['archived_at'] == null;
  static const categories = {
    'all': 'Todas',
    'equipment_rental': 'Alquiler de equipo',
    'posters': 'Cartelería',
    'decoration': 'Decoración',
    'workshop_supplies': 'Material de taller',
    'vendor': 'Proveedor',
    'transport': 'Transporte',
    'food': 'Comida',
    'other': 'Otros',
  };

  int? _parseCents(String value) {
    final normalized = value.trim().replaceAll(',', '.');
    final match = RegExp(r'^\d+(?:\.\d{1,2})?$').firstMatch(normalized);
    if (match == null) return null;
    final parts = normalized.split('.');
    final euros = int.tryParse(parts.first);
    if (euros == null) return null;
    final cents = parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0'));
    return euros * 100 + cents;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialRows != null) {
      rows = widget.initialRows!;
      members = widget.initialMembers ?? [];
      splitsByExpense = widget.initialSplits ?? {};
      loading = false;
      return;
    }
    load();
    WidgetsBinding.instance.addObserver(this);
    paymentsChannel = db
        .channel('expense-payments-$id')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'edition_contributions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'edition_id',
            value: id,
          ),
          callback: (_) => _loadSplits(rows),
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            _loadSplits(rows);
          }
        });
  }

  /// Al volver a la app (por ejemplo, desde la página de pago de Stripe)
  /// se recargan los datos.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final channel = paymentsChannel;
    if (channel != null) db.removeChannel(channel);
    super.dispose();
  }

  /// Lee el reparto de cada gasto (mismas lecturas que la pantalla de
  /// balance). Si falla, la lista se sigue viendo, solo sin tarjeta de
  /// saldo.
  Future<void> _loadSplits(List<Map<String, dynamic>> expenses) async {
    try {
      final entries = await Future.wait(
        expenses.map((expense) async {
          final expenseId = expense['id'] as String;
          return MapEntry(expenseId, await repo.splits(expenseId));
        }),
      );
      if (mounted) setState(() => splitsByExpense = Map.fromEntries(entries));
    } catch (_) {
      if (mounted) setState(() => splitsByExpense = {});
    }
    try {
      final contributions = ContributionRepository(db);
      final paid = await contributions.myPaidByExpense(id);
      final others = await contributions.othersPaidByExpense(id);
      if (mounted) {
        setState(() {
          myPaidByExpense = paid;
          othersPaidByExpense = others;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          myPaidByExpense = {};
          othersPaidByExpense = {};
        });
      }
    }
  }

  /// Abre el pago con Stripe de un gasto: el mismo flujo que el botón de
  /// la pantalla de balance.
  Future<void> _openCheckout(Map<String, dynamic> expense) async {
    if (checkoutExpenseId != null) return;
    final expenseId = expense['id'];
    if (expenseId is! String || expenseId.isEmpty) return;
    setState(() {
      checkoutExpenseId = expenseId;
      checkoutError = null;
    });
    try {
      final checkoutUrl = await ContributionRepository(db)
          .createCheckout(editionId: id, expenseId: expenseId);
      final launched = await launchUrl(
        Uri.parse(checkoutUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) throw StateError('No se pudo abrir Stripe Checkout.');
    } catch (e) {
      if (mounted) setState(() => checkoutError = checkoutErrorMessage(e));
      // Si el servidor dice que ya no hay nada pendiente (p. ej. ya se
      // pagó), se recargan los datos para quitar el aviso.
      if (e is FunctionException && e.status == 409) {
        await _loadSplits(rows);
      }
    } finally {
      if (mounted) setState(() => checkoutExpenseId = null);
    }
  }

  /// Gastos que pagó otra persona y en los que a quien mira le toca una
  /// parte: lo que tiene pendiente de pagar.
  List<({Map<String, dynamic> expense, String payer, int receive, int share})>
  _myPendingShares() {
    final me = db.auth.currentUser?.id;
    if (me == null) return const [];
    final pending =
        <
          ({Map<String, dynamic> expense, String payer, int receive, int share})
        >[];
    for (final expense in rows) {
      final payerId = expense['paid_by'];
      if (payerId == me) continue;
      final splits = splitsByExpense[expense['id']] ?? const [];
      final mine = splits.where((s) => s['user_id'] == me);
      final fullShare = mine.isEmpty
          ? 0
          : (mine.first['amount_cents'] as int? ?? 0);
      // Lo ya pagado con Stripe no se vuelve a pedir (el servidor tampoco
      // lo cobraría dos veces).
      final share = fullShare - (myPaidByExpense[expense['id']] ?? 0);
      if (share <= 0) continue;
      final payerSplit = splits.where((s) => s['user_id'] == payerId);
      final payerShare = payerSplit.isEmpty
          ? 0
          : (payerSplit.first['amount_cents'] as int? ?? 0);
      final payer = members.where((m) => m['user_id'] == payerId);
      pending.add((
        expense: expense,
        payer: payer.isEmpty
            ? 'Quien pagó'
            : (payer.first['display_name'] as String? ?? 'Quien pagó'),
        receive: (expense['amount_cents'] as int? ?? 0) - payerShare,
        share: share,
      ));
    }
    return pending;
  }

  /// Gastos que adelantó quien mira y que los demás aún no le han pagado
  /// del todo: cuánto le deben y cuánto lleva recibido.
  List<({Map<String, dynamic> expense, int owed, int received})>
  _myReceivables() {
    final me = db.auth.currentUser?.id;
    if (me == null) return const [];
    final result = <({Map<String, dynamic> expense, int owed, int received})>[];
    for (final expense in rows) {
      if (expense['paid_by'] != me) continue;
      final splits = splitsByExpense[expense['id']] ?? const [];
      final owed = splits
          .where((s) => s['user_id'] != me)
          .fold<int>(0, (sum, s) => sum + (s['amount_cents'] as int? ?? 0));
      if (owed <= 0) continue;
      final received = (othersPaidByExpense[expense['id']] ?? 0).clamp(0, owed);
      // Cuando ya lo ha recibido todo, el aviso desaparece (el detalle
      // sigue en el balance del gasto).
      if (received >= owed) continue;
      result.add((expense: expense, owed: owed, received: received));
    }
    return result;
  }

  Future<void> load({bool force = false}) async {
    if (widget.initialRows != null && !force) return;
    try {
      final expenses = await repo.list(id);
      final team = await db
          .from('edition_members')
          .select('user_id, role')
          .eq('edition_id', id);
      final memberIds = team
          .map((member) => member['user_id'] as String)
          .toList();
      final profiles = memberIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await db
                  .from('profiles')
                  .select('id,display_name')
                  .inFilter('id', memberIds),
            );
      final names = {
        for (final profile in profiles) profile['id']: profile['display_name'],
      };
      if (mounted) {
        setState(() {
          rows = expenses;
          members = List<Map<String, dynamic>>.from(team)
              .map(
                (member) => {
                  ...member,
                  'display_name': names[member['user_id']],
                },
              )
              .toList();
          loading = false;
          error = null;
        });
        await _loadSplits(expenses);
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

  /// Abre el resumen del balance de toda la edición.
  Future<void> _openBalance() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BalanceTab(edition: widget.edition),
    ),
  );

  /// Abre «Mis pagos» con los gastos, el equipo y el reparto ya cargados.
  Future<void> _openMyPayments() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MyPaymentsPage(
        edition: widget.edition,
        expenses: rows,
        members: members,
        splitsByExpense: splitsByExpense,
      ),
    ),
  );

  Future<void> _reloadAfterExpenseChange() async {
    await load(force: true);
    if (mounted) widget.onExpensesChanged?.call();
  }

  /// Línea bajo los participantes: reparto a partes iguales o suma del
  /// reparto personalizado (en rojo hasta que coincide con el total).
  Widget _splitSummary({
    required bool noParticipants,
    required bool custom,
    required int? totalCents,
    required int customSum,
    required bool customValid,
    required bool equalOk,
    required bool highlight,
  }) {
    final error = Theme.of(context).colorScheme.error;
    late final String text;
    late final bool ok;
    if (noParticipants) {
      text = 'Selecciona al menos una persona para el reparto.';
      ok = false;
    } else if (totalCents == null) {
      text = 'Indica el importe total para ver cuánto le toca a cada persona.';
      ok = false;
    } else if (custom) {
      ok = customValid;
      text = ok
          ? 'Suma del reparto: ${euro(customSum)} de ${euro(totalCents)}. Cuadra.'
          : 'Suma del reparto: ${euro(customSum)} de ${euro(totalCents)}. '
                'Tiene que coincidir con el total y cada importe ser mayor que 0.';
    } else if (!equalOk) {
      text = 'El importe es demasiado pequeño para repartirlo entre tantas personas.';
      ok = false;
    } else {
      text = 'A partes iguales: los céntimos que sobran van, de uno en uno, '
          'a las primeras personas seleccionadas.';
      ok = true;
    }
    final color = ok
        ? AppColors.greenDeep
        : (highlight || custom ? error : AppColors.inkSoft);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline_rounded : Icons.info_outline_rounded,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> create([Map<String, dynamic>? existing]) async {
    if (actionBusy) return;
    if (members.isEmpty) return;
    final form = GlobalKey<FormState>();
    final title = TextEditingController(text: existing?['title'] ?? '');
    final amount = TextEditingController(
      text: existing == null
          ? ''
          : ((existing['amount_cents'] as int) / 100).toStringAsFixed(2),
    );
    final customAmounts = <String, TextEditingController>{
      for (final m in members) m['user_id']: TextEditingController(),
    };
    var payer = existing?['paid_by'] ?? db.auth.currentUser!.id;
    var selectedCategory = existing?['category'] ?? 'equipment_rental';
    var custom = existing != null;
    final selected = <String>{};
    final selectionOrder = <String>[];
    if (existing == null) {
      for (final member in members) {
        final uid = member['user_id'] as String;
        selected.add(uid);
        selectionOrder.add(uid);
      }
    } else {
      final oldSplits = await db
          .from('expense_splits')
          .select('user_id,amount_cents')
          .eq('expense_id', existing['id'])
          .order('selection_order');
      for (final split in oldSplits) {
        final uid = split['user_id'] as String;
        selected.add(uid);
        selectionOrder.add(uid);
        customAmounts[uid]?.text = ((split['amount_cents'] as int) / 100)
            .toStringAsFixed(2);
      }
    }
    final editionStart = DateUtils.dateOnly(
      DateTime.parse(widget.edition['start_date']),
    );
    final editionEnd = DateUtils.dateOnly(
      DateTime.parse(widget.edition['end_date']),
    );
    var day = DateUtils.dateOnly(
      DateTime.tryParse(existing?['expense_date'] ?? '') ?? editionStart,
    );
    var dateError =
        ExpenseMath.isDateWithinEdition(
          date: day,
          startDate: editionStart,
          endDate: editionEnd,
        )
        ? null
        : 'La fecha guardada está fuera del periodo de esta edición. Elige otra fecha.';
    String dateRangeMessage() =>
        'Selecciona una fecha entre ${dateFormat.format(editionStart)} y ${dateFormat.format(editionEnd)}.';
    // Vista previa del reparto (se recalcula en cada cambio del formulario).
    // Usa la misma función que al guardar: lo que se ve es lo que se guarda.
    var triedSave = false;
    List<String> splitIds() => selectionOrder.where(selected.contains).toList();
    int? totalCents() {
      final cents = _parseCents(amount.text);
      return cents != null && cents > 0 ? cents : null;
    }

    List<int>? equalPreview() {
      final total = totalCents();
      final count = splitIds().length;
      if (total == null || count == 0 || total < count) return null;
      return ExpenseMath.equalSplit(total, count);
    }

    int customSum() => splitIds().fold<int>(
      0,
      (sum, uid) => sum + (_parseCents(customAmounts[uid]!.text) ?? 0),
    );
    bool customValid() {
      final total = totalCents();
      final ids = splitIds();
      return total != null &&
          ids.isNotEmpty &&
          ids.every((uid) => (_parseCents(customAmounts[uid]!.text) ?? 0) > 0) &&
          customSum() == total;
    }

    // Si la pantalla se cerró mientras se cargaba el reparto, no hay
    // formulario que mostrar.
    if (!mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => FestivalDialog(
          icon: Icons.receipt_long_rounded,
          title: Text(existing == null ? 'Nuevo gasto' : 'Editar gasto'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  // Igual que el de la agenda: todo a lo ancho y con la
                  // misma separación.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Concepto'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Indica el concepto.'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Importe total',
                        prefixText: '€ ',
                      ),
                      onChanged: (_) => update(() {}),
                      validator: (v) {
                        final cents = _parseCents(v ?? '');
                        return cents == null || cents <= 0
                            ? 'Introduce un importe positivo.'
                            : null;
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: payer,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Pagado por',
                      ),
                      items: members
                          .map(
                            (m) => DropdownMenuItem(
                              value: m['user_id'] as String,
                              child: Text(m['display_name'] ?? 'Miembro'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => update(() => payer = v!),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: selectedCategory,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Categoría'),
                      items: categories.entries
                          .where((e) => e.key != 'all')
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => update(() => selectedCategory = v!),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: dialogContext,
                          initialDate:
                              ExpenseMath.isDateWithinEdition(
                                date: day,
                                startDate: editionStart,
                                endDate: editionEnd,
                              )
                              ? day
                              : editionStart,
                          firstDate: editionStart,
                          lastDate: editionEnd,
                        );
                        if (d != null) {
                          update(() {
                            day = DateUtils.dateOnly(d);
                            dateError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.calendar_month),
                      label: Text(dateFormat.format(day)),
                    ),
                    if (dateError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            dateError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 4),
                      visualDensity: VisualDensity.compact,
                      title: const Text(
                        'Importes personalizados',
                        style: TextStyle(fontSize: 14),
                      ),
                      value: custom,
                      onChanged: (v) => update(() {
                        custom = v;
                        // Al pasar a personalizado, se parte del reparto a
                        // partes iguales para que solo haya que ajustarlo.
                        final preview = equalPreview();
                        final ids = splitIds();
                        if (v &&
                            preview != null &&
                            ids.every(
                              (uid) => customAmounts[uid]!.text.trim().isEmpty,
                            )) {
                          for (var i = 0; i < ids.length; i++) {
                            customAmounts[ids[i]]!.text =
                                (preview[i] / 100).toStringAsFixed(2);
                          }
                        }
                      }),
                    ),
                    const SizedBox(height: 6),
                    const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Text(
                        'Participantes del reparto',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ...members.map((m) {
                      final uid = m['user_id'] as String;
                      return Row(
                        children: [
                          Expanded(
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.only(left: 4),
                              visualDensity: VisualDensity.compact,
                              value: selected.contains(uid),
                              title: Text(
                                m['display_name'] ?? 'Miembro',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5),
                              ),
                              onChanged: (v) => update(() {
                                if (v == true) {
                                  selected.add(uid);
                                  selectionOrder.add(uid);
                                } else {
                                  selected.remove(uid);
                                  selectionOrder.remove(uid);
                                }
                              }),
                            ),
                          ),
                          if (!custom &&
                              selected.contains(uid) &&
                              equalPreview() != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(
                                euro(
                                  equalPreview()![splitIds().indexOf(uid)],
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.greenDeep,
                                ),
                              ),
                            ),
                          if (custom && selected.contains(uid))
                            SizedBox(
                              width: 105,
                              child: TextField(
                                controller: customAmounts[uid],
                                onChanged: (_) => update(() {}),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  prefixText: '€ ',
                                  isDense: true,
                                  // Más bajo que el resto: va en la fila
                                  // de cada participante.
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    }),
                    const SizedBox(height: 8),
                    _splitSummary(
                      noParticipants: splitIds().isEmpty,
                      custom: custom,
                      totalCents: totalCents(),
                      customSum: customSum(),
                      customValid: customValid(),
                      equalOk: equalPreview() != null,
                      highlight: triedSave,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (!ExpenseMath.isDateWithinEdition(
                  date: day,
                  startDate: editionStart,
                  endDate: editionEnd,
                )) {
                  update(() => dateError = dateRangeMessage());
                  return;
                }
                final splitOk = splitIds().isNotEmpty &&
                    (custom ? customValid() : equalPreview() != null);
                if (!splitOk) update(() => triedSave = true);
                if (form.currentState!.validate() && splitOk) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Guardar gasto'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true) return;
    try {
      if (!ExpenseMath.isDateWithinEdition(
        date: day,
        startDate: editionStart,
        endDate: editionEnd,
      )) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(dateRangeMessage())));
        }
        return;
      }
      final cents = _parseCents(amount.text);
      if (cents == null || cents <= 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('El importe debe tener como máximo dos decimales.'),
            ),
          );
        }
        return;
      }
      final ids = selectionOrder.where(selected.contains).toList();
      final splits = custom
          ? [
              for (final uid in ids)
                {
                  'user_id': uid,
                  'amount_cents': _parseCents(customAmounts[uid]!.text) ?? 0,
                },
            ]
          : [
              for (var i = 0; i < ids.length; i++)
                {
                  'user_id': ids[i],
                  'amount_cents': ExpenseMath.equalSplit(cents, ids.length)[i],
                },
            ];
      final splitTotal = splits.fold<int>(
        0,
        (sum, split) => sum + (split['amount_cents'] as int),
      );
      if (custom &&
          (splits.any((split) => (split['amount_cents'] as int) <= 0) ||
              splitTotal != cents)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'El reparto personalizado debe sumar exactamente el importe total y usar importes positivos.',
              ),
            ),
          );
        }
        return;
      }
      setState(() => actionBusy = true);
      try {
        await repo.save(
          editionId: id,
          title: title.text.trim(),
          cents: cents,
          date: day,
          category: selectedCategory,
          paidBy: payer,
          splits: splits,
          expenseId: existing?['id'],
        );
        await _reloadAfterExpenseChange();
      } catch (e) {
        if (mounted) {
          final message =
              e is PostgrestException &&
                  e.message.toLowerCase().contains('fecha del gasto')
              ? dateRangeMessage()
              : friendlyError(
                  e,
                  'No se pudo guardar el gasto. Inténtalo de nuevo.',
                );
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      } finally {
        if (mounted) setState(() => actionBusy = false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo guardar el gasto. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = rows
        .where(
          (r) =>
              (category == 'all' || r['category'] == category) &&
              (payerFilter == 'all' || r['paid_by'] == payerFilter),
        )
        .toList();
    // El gráfico respeta el filtro de persona pero no el de categoría,
    // para que siempre se vea el reparto completo.
    final payerRows = rows
        .where((r) => payerFilter == 'all' || r['paid_by'] == payerFilter)
        .toList();
    final slices = donutSlices(
      rows: payerRows,
      rankingRows: rows,
      labels: categories,
    );
    final pending = loading || error != null
        ? const <
            ({
              Map<String, dynamic> expense,
              String payer,
              int receive,
              int share,
            })
          >[]
        : _myPendingShares();
    final receivables = loading || error != null
        ? const <({Map<String, dynamic> expense, int owed, int received})>[]
        : _myReceivables();
    final pad = MediaQuery.sizeOf(context).width > 900 ? 28.0 : 16.0;
    // En el móvil todo va algo más compacto, como en la agenda.
    final phone = _phone;
    // El fondo (noche de feria) lo pone el espacio de la edición.
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          pad,
          pad + WorkspaceInsets.topOf(context),
          pad,
          pad + WorkspaceInsets.bottomOf(context),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Gastos y balance',
                        style: TextStyle(
                          fontSize: phone ? 22 : 26,
                          letterSpacing: -0.3,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (canEdit)
                      // Mismo tamaño que «Añadir actividad»; en el móvil,
                      // nunca más ancho de lo que deja libre el título.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: phone
                              ? math.max(
                                  0,
                                  MediaQuery.sizeOf(context).width -
                                      2 * pad -
                                      96,
                                )
                              : double.infinity,
                        ),
                        child: SizedBox(
                          height: phone ? 42 : 48,
                          child: FilledButton.icon(
                            onPressed: actionBusy ? null : create,
                            style: FilledButton.styleFrom(
                              minimumSize: Size(0, phone ? 42 : 48),
                              padding: EdgeInsets.symmetric(
                                horizontal: phone ? 26 : 28,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  phone ? 21 : 24,
                                ),
                              ),
                              textStyle: TextStyle(
                                fontSize: phone ? 14 : 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            icon: Icon(
                              Icons.add_rounded,
                              size: phone ? 20 : 22,
                            ),
                            label: const Text(
                              'Añadir gasto',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: phone ? 12 : 14),
                if (!loading && error == null && payerRows.isNotEmpty) ...[
                  ExpenseDonutCard(
                    slices: slices,
                    selected: category,
                    onSelect: (value) => setState(() => category = value),
                  ),
                  SizedBox(height: phone ? 12 : 14),
                ],
                if (!loading && error == null && rows.isNotEmpty) ...[
                  _filters(),
                  const SizedBox(height: 12),
                ],
                if (loading)
                  const SkeletonList()
                else if (error != null)
                  EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'No se pudieron cargar los gastos.',
                    message: '$error',
                    problem: true,
                  )
                else if (shown.isEmpty)
                  EmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: 'Todavía no hay gastos registrados.',
                    message: rows.isNotEmpty
                        ? 'Ningún gasto coincide con estos filtros.'
                        : canEdit
                        ? 'Pulsa «Añadir gasto» para registrar el primero.'
                        : null,
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final e = shown[index];
                      final payer = members.where(
                        (m) => m['user_id'] == e['paid_by'],
                      );
                      return StaggeredEntrance(
                        index: index,
                        child: Card(
                          color: Colors.white,
                          elevation: 0,
                          margin: phone ? EdgeInsets.zero : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              phone ? 16 : 20,
                            ),
                          ),
                          child: ListTile(
                            contentPadding: phone
                                ? const EdgeInsets.fromLTRB(12, 2, 2, 2)
                                : const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 8,
                                  ),
                            visualDensity: phone ? VisualDensity.compact : null,
                            horizontalTitleGap: phone ? 10 : null,
                            minLeadingWidth: phone ? 34 : null,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ExpenseBalancePage(
                                  expense: e,
                                  members: members,
                                ),
                              ),
                            ),
                            leading: Hero(
                              tag: expenseHeroTag(e['id']),
                              child: CircleAvatar(
                                radius: phone ? 17 : 20,
                                backgroundColor:
                                    ExpenseCategoryIcon.backgroundFor(
                                      e['category'],
                                    ),
                                child: ExpenseCategoryIcon(e['category']),
                              ),
                            ),
                            title: Text(
                              e['title'],
                              maxLines: phone ? 1 : null,
                              overflow: phone ? TextOverflow.ellipsis : null,
                              style: TextStyle(
                                fontSize: phone ? 14 : null,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${dateLabel(e['expense_date'])} · Pagó ${payer.isEmpty ? 'equipo' : payer.first['display_name']}',
                              maxLines: phone ? 2 : null,
                              overflow: phone ? TextOverflow.ellipsis : null,
                              style: TextStyle(
                                color: const Color(0xFF4A4E46),
                                fontSize: phone ? 11.5 : null,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  euro(e['amount_cents']),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: phone ? 14 : 16,
                                  ),
                                ),
                                if (canEdit &&
                                    (widget.role == 'owner' ||
                                        e['created_by'] ==
                                            db.auth.currentUser!.id))
                                  PopupMenuButton<String>(
                                    iconSize: phone ? 19 : null,
                                    style: phone
                                        ? IconButton.styleFrom(
                                            minimumSize: const Size(36, 36),
                                            padding: EdgeInsets.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          )
                                        : null,
                                    onSelected: (action) async {
                                      if (action == 'edit') {
                                        await create(e);
                                        return;
                                      }
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (dialogContext) => FestivalDialog(
                                          icon: Icons.delete_outline_rounded,
                                          danger: true,
                                          title: const Text('Eliminar gasto'),
                                          content: Text(
                                            '¿Eliminar «${e['title']}» y su reparto?',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(
                                                dialogContext,
                                                false,
                                              ),
                                              child: const Text('Cancelar'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(
                                                dialogContext,
                                                true,
                                              ),
                                              child: const Text('Eliminar'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed == true) {
                                        if (actionBusy) return;
                                        setState(() => actionBusy = true);
                                        try {
                                          await repo.delete(id, e['id']);
                                          await _reloadAfterExpenseChange();
                                        } catch (error) {
                                          if (mounted) {
                                            // Contexto de la pantalla (no el
                                            // de la fila, que puede haber
                                            // desaparecido).
                                            ScaffoldMessenger.of(this.context)
                                                .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      friendlyError(
                                                        error,
                                                        'No se pudo eliminar el gasto. Inténtalo de nuevo.',
                                                      ),
                                                    ),
                                                  ),
                                                );
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() => actionBusy = false);
                                          }
                                        }
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Editar'),
                                      ),
                                      // Un gasto con pagos de Stripe no se
                                      // borra: los justificantes de pago se
                                      // conservan por ley (la base de datos
                                      // también lo impide).
                                      if ((myPaidByExpense[e['id']] ?? 0) +
                                              (othersPaidByExpense[e['id']] ??
                                                  0) >
                                          0)
                                        const PopupMenuItem(
                                          value: 'delete',
                                          enabled: false,
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            title: Text('Eliminar'),
                                            subtitle: Text(
                                              'Tiene pagos con Stripe: los '
                                              'justificantes se conservan '
                                              'por ley.',
                                            ),
                                          ),
                                        )
                                      else
                                        const PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Eliminar'),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                // Lo que le toca pagar a quien mira, con su botón de Stripe.
                // Lo que le deben a quien mira por gastos que adelantó.
                for (final item in receivables) ...[
                  SizedBox(height: phone ? 12 : 14),
                  _receivableCard(item),
                ],
                for (final item in pending) ...[
                  SizedBox(height: phone ? 12 : 14),
                  _balanceCard(item),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Chip "Todas", un desplegable con todas las categorías y, si hay más
  /// de una persona, otro desplegable para filtrar por quién pagó.
  Widget _filters() {
    final payer = members.where((m) => m['user_id'] == payerFilter);
    final payerLabel = payerFilter == 'all' || payer.isEmpty
        ? 'Todas las personas'
        : (payer.first['display_name'] as String? ?? 'Miembro');
    final categoryLabel = category == 'all'
        ? 'Categoría'
        : (categories[category] ?? 'Categoría');
    final phone = _phone;
    final actions = <Widget>[
      // Lo que ha pagado quien mira con Stripe, con sus recibos.
      if (db.auth.currentUser != null)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _chip(
            label: 'Mis pagos',
            selected: false,
            icon: Icons.receipt_long_rounded,
            dropdown: false,
            onTap: _openMyPayments,
          ),
        ),
      // Resumen del balance de toda la edición (quién debe a quién).
      _chip(
        label: 'Balance total',
        selected: false,
        icon: Icons.balance_rounded,
        dropdown: false,
        onTap: _openBalance,
      ),
    ];
    final filters = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _chip(
              label: 'Todas',
              selected: category == 'all',
              onTap: () => setState(() => category = 'all'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: PopupMenuButton<String>(
              tooltip: 'Filtrar por categoría',
              onSelected: (value) => setState(() => category = value),
              itemBuilder: (_) => [
                for (final entry in categories.entries)
                  if (entry.key != 'all')
                    CheckedPopupMenuItem(
                      value: entry.key,
                      checked: category == entry.key,
                      child: Text(entry.value),
                    ),
              ],
              child: _chip(
                label: categoryLabel,
                selected: category != 'all',
                icon: Icons.filter_list_rounded,
              ),
            ),
          ),
          if (members.length > 1)
            PopupMenuButton<String>(
              tooltip: 'Filtrar por persona pagadora',
              onSelected: (value) => setState(() => payerFilter = value),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'all',
                  child: Text('Todas las personas'),
                ),
                for (final m in members)
                  PopupMenuItem(
                    value: m['user_id'] as String,
                    child: Text(m['display_name'] as String? ?? 'Miembro'),
                  ),
              ],
              child: _chip(
                label: 'Pagó: $payerLabel',
                selected: payerFilter != 'all',
                icon: Icons.person_outline_rounded,
              ),
            ),
          if (!phone) ...[
            if (members.length > 1) const SizedBox(width: 8),
            ...actions,
          ],
        ],
      ),
    );
    if (!phone) return filters;
    // En el móvil los accesos van en su propia fila para que se vean sin
    // desplazar los filtros.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        filters,
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: actions),
        ),
      ],
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    VoidCallback? onTap,
    IconData? icon,
    bool dropdown = true,
  }) {
    final foreground = selected ? Colors.white : AppColors.ink;
    final phone = _phone;
    final content = AnimatedContainer(
      duration: AppMotion.fast,
      padding: phone
          ? const EdgeInsets.symmetric(horizontal: 13, vertical: 7)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: selected ? AppColors.green : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: selected ? AppColors.greenLight : Colors.white,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: phone ? 15 : 17, color: foreground),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: phone ? 12.5 : 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (icon != null && dropdown) ...[
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: phone ? 18 : 20,
              color: foreground,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(onTap: onTap, child: content),
    );
  }

  /// Tarjeta de lo que le deben a quien mira: cuánto le deben, cuánto lleva
  /// recibido con Stripe y cuánto falta.
  Widget _receivableCard(
    ({Map<String, dynamic> expense, int owed, int received}) item,
  ) {
    final title = (item.expense['title'] as String? ?? 'gasto').toLowerCase();
    final phone = _phone;
    final missing = item.owed - item.received;
    const green = Color(0xFF16834A);
    return Container(
      padding: EdgeInsets.all(phone ? 12 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFFE9F7EC),
        borderRadius: BorderRadius.circular(phone ? 18 : 24),
        border: Border.all(color: green.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: phone ? 34 : 42,
            height: phone ? 34 : 42,
            decoration: const BoxDecoration(
              color: green,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.savings_outlined,
              color: Colors.white,
              size: phone ? 18 : 22,
            ),
          ),
          SizedBox(width: phone ? 10 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Te deben ${euro(item.owed)} de $title',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: phone ? 13.5 : 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Has recibido '),
                      TextSpan(
                        text: euro(item.received),
                        style: const TextStyle(
                          color: green,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const TextSpan(text: ' · Faltan '),
                      TextSpan(
                        text: euro(missing),
                        style: const TextStyle(
                          color: Color(0xFFC64F45),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: phone ? 12.5 : 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: phone ? 8 : 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: item.received / item.owed,
                    minHeight: 6,
                    backgroundColor: green.withValues(alpha: 0.15),
                    color: green,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Tarjeta de saldo: quién debe recibir, cuánto te toca y el botón para
  /// pagarlo con Stripe (mismo flujo que la pantalla de balance).
  Widget _balanceCard(
    ({Map<String, dynamic> expense, String payer, int receive, int share}) item,
  ) {
    final busy = checkoutExpenseId == item.expense['id'];
    final title = (item.expense['title'] as String? ?? 'gasto').toLowerCase();
    final phone = _phone;
    final payButton = SizedBox(
      height: phone ? 42 : 48,
      child: FilledButton.icon(
        onPressed: checkoutExpenseId != null
            ? null
            : () => _openCheckout(item.expense),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.greenDeep,
          foregroundColor: Colors.white,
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
                  color: Colors.white,
                ),
              )
            : Icon(Icons.credit_card_rounded, size: phone ? 20 : 22),
        label: Text(
          busy ? 'Abriendo Stripe...' : 'Pagar ${euro(item.share)} con Stripe',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    return Container(
      padding: phone
          ? const EdgeInsets.all(12)
          : const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4D6),
        borderRadius: BorderRadius.circular(phone ? 18 : 24),
        border: Border.all(color: AppColors.mustard.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: phone ? 34 : 42,
                height: phone ? 34 : 42,
                decoration: const BoxDecoration(
                  color: AppColors.mustard,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.payments_outlined,
                  color: Colors.white,
                  size: phone ? 18 : 22,
                ),
              ),
              SizedBox(width: phone ? 10 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.payer} debe recibir ${euro(item.receive)}',
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: phone ? 13.5 : 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Lo que le toca pagar a quien ha iniciado sesión, bien
                    // visible: importe en negrita y en el rojo de «Debe pagar».
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Te toca pagar '),
                          TextSpan(
                            text: euro(item.share),
                            style: const TextStyle(
                              color: Color(0xFFC64F45),
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          TextSpan(text: ' de $title'),
                        ],
                      ),
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: phone ? 12.5 : 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              // En el ordenador el botón va en la misma fila, a la derecha:
              // el cuadro queda bajo y sin hueco vacío.
              if (!phone) ...[const SizedBox(width: 12), payButton],
            ],
          ),
          if (phone) ...[
            const SizedBox(height: 10),
            // Mismo tamaño que el resto de botones: píldora centrada del
            // ancho de su texto.
            Center(child: payButton),
          ],
          if (checkoutError != null && busy == false)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                checkoutError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
