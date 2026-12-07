import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/widgets/night_background.dart';
import '../auth/avatar_repository.dart';
import '../editions/edition_header.dart' show HeaderIconButton;
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import 'expense_category_icon.dart';
import 'expense_math.dart';
import 'expense_receipt.dart';
import 'expense_repository.dart';
import 'contribution_repository.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

class ExpenseBalancePage extends StatefulWidget {
  const ExpenseBalancePage({
    required this.expense,
    required this.members,
    this.initialSplits,
    super.key,
  });
  final Map<String, dynamic> expense;
  final List<Map<String, dynamic>> members;
  final List<Map<String, dynamic>>? initialSplits;

  @override
  State<ExpenseBalancePage> createState() => _ExpenseBalancePageState();
}

class _ExpenseBalancePageState extends State<ExpenseBalancePage>
    with WidgetsBindingObserver {
  late final repo = ExpenseRepository(Supabase.instance.client);
  late final contributions = ContributionRepository(Supabase.instance.client);
  List<_ExpenseBalanceRow> rows = [];
  String? error;
  String? checkoutError;
  bool checkoutBusy = false;
  bool receiptBusy = false;
  String? receiptError;
  bool loading = true;

  /// Foto de perfil de quien ha iniciado sesión, para reconocer su fila.
  String? myAvatarUrl;

  /// Lo que cada persona ya pagó con Stripe en este gasto.
  Map<String, int> paidByUser = {};

  /// Escucha los pagos de este gasto en directo: si alguien paga, su fila
  /// pasa a «Pagado» sin tener que salir y volver.
  RealtimeChannel? paymentsChannel;

  @override
  void initState() {
    super.initState();
    final initialSplits = widget.initialSplits;
    if (initialSplits != null) {
      rows = _balanceRows(initialSplits);
      loading = false;
      return;
    }
    load();
    _loadMyAvatar();
    WidgetsBinding.instance.addObserver(this);
    final expenseId = widget.expense['id'] as String;
    final db = Supabase.instance.client;
    paymentsChannel = db
        .channel('balance-payments-$expenseId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'edition_contributions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'expense_id',
            value: expenseId,
          ),
          callback: (_) => _reloadPaid(),
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            _reloadPaid();
          }
        });
  }

  /// Vuelve a leer solo los pagos (sin el esqueleto de carga).
  Future<void> _reloadPaid() async {
    try {
      final paid = await contributions.paidForExpense(
        widget.expense['id'] as String,
      );
      if (mounted) setState(() => paidByUser = paid);
    } catch (_) {
      // Se queda lo que ya se veía.
    }
  }

  /// Al volver a la app (por ejemplo, desde Stripe) se recargan los pagos.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reloadPaid();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final channel = paymentsChannel;
    if (channel != null) Supabase.instance.client.removeChannel(channel);
    super.dispose();
  }

  /// Solo se lee la foto propia (como en «Mis ediciones»). Si falla, se ve
  /// la inicial.
  Future<void> _loadMyAvatar() async {
    try {
      final url = await AvatarRepository(Supabase.instance.client)
          .loadAvatarUrl();
      if (mounted && url != null) setState(() => myAvatarUrl = url);
    } catch (_) {}
  }

  Future<void> load() async {
    try {
      final splits = await repo.splits(widget.expense['id'] as String);
      if (!mounted) return;
      var paid = <String, int>{};
      try {
        paid = await contributions.paidForExpense(
          widget.expense['id'] as String,
        );
      } catch (_) {
        // Sin esta lectura se ve el balance sin los pagos con Stripe.
      }
      if (!mounted) return;
      setState(() {
        rows = _balanceRows(splits);
        paidByUser = paid;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = friendlyError(e, 'Revisa tu conexión e inténtalo de nuevo.');
        });
      }
    }
  }

  List<_ExpenseBalanceRow> _balanceRows(List<Map<String, dynamic>> splits) {
    final names = {
      for (final member in widget.members)
        member['user_id'] as String:
            member['display_name'] as String? ?? 'Miembro',
    };
    final payerId = widget.expense['paid_by'] as String;
    final amountCents = widget.expense['amount_cents'] as int;
    final balances = splits.map((split) {
      final userId = split['user_id'] as String;
      final owedCents = split['amount_cents'] as int;
      final paidCents = userId == payerId ? amountCents : 0;
      return _ExpenseBalanceRow(
        userId: userId,
        name: names[userId] ?? 'Miembro',
        owedCents: owedCents,
        balanceCents: ExpenseMath.balance(
          paidCents: paidCents,
          assignedCents: owedCents,
        ),
      );
    }).toList();

    if (!balances.any((row) => row.userId == payerId)) {
      balances.insert(
        0,
        _ExpenseBalanceRow(
          userId: payerId,
          name: names[payerId] ?? 'Miembro',
          owedCents: 0,
          balanceCents: amountCents,
        ),
      );
    }
    return balances;
  }

  Future<void> _openCheckout() async {
    if (checkoutBusy) return;
    final editionId = widget.expense['edition_id'];
    if (editionId is! String || editionId.isEmpty) {
      setState(() => checkoutError = 'El gasto no tiene una edición válida.');
      return;
    }
    setState(() {
      checkoutBusy = true;
      checkoutError = null;
    });
    try {
      final expenseId = widget.expense['id'];
      if (expenseId is! String || expenseId.isEmpty) {
        throw StateError('El gasto no tiene un identificador válido.');
      }
      final checkoutUrl = await contributions.createCheckout(
        editionId: editionId,
        expenseId: expenseId,
      );
      final launched = await launchUrl(
        Uri.parse(checkoutUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) throw StateError('No se pudo abrir Stripe Checkout.');
    } catch (e) {
      if (mounted) setState(() => checkoutError = checkoutErrorMessage(e));
      // Si ya no hay nada pendiente (p. ej. ya se pagó), se recarga.
      if (e is FunctionException && e.status == 409 && mounted) {
        await load();
      }
    } finally {
      if (mounted) setState(() => checkoutBusy = false);
    }
  }

  /// Crea el recibo en PDF con los pagos de la persona actual y lo descarga.
  Future<void> _downloadReceipt(_ExpenseBalanceRow row) async {
    if (receiptBusy) return;
    setState(() {
      receiptBusy = true;
      receiptError = null;
    });
    try {
      final expense = widget.expense;
      final expenseId = expense['id'] as String;
      final payments = await contributions.myPaymentsForExpense(expenseId);
      if (payments.isEmpty) {
        throw StateError('Todavía no hay ningún pago tuyo en este gasto.');
      }
      final editionId = expense['edition_id'];
      String? editionTitle;
      if (editionId is String && editionId.isNotEmpty) {
        try {
          editionTitle = await contributions.editionTitle(editionId);
        } catch (_) {
          // Sin el título, el recibo sale igual.
        }
      }
      final payer = widget.members.firstWhere(
        (member) => member['user_id'] == expense['paid_by'],
        orElse: () => <String, dynamic>{},
      );
      final firstId = payments.first['id']?.toString() ?? expenseId;
      await downloadExpenseReceipt(
        ExpenseReceiptData(
          receiptNumber: firstId
              .replaceAll('-', '')
              .substring(0, 8)
              .toUpperCase(),
          editionTitle: editionTitle ?? 'Festival de Barrio',
          expenseTitle: expense['title'] as String? ?? 'Gasto',
          category: expense['category'] as String?,
          expenseDate: expense['expense_date'] as String?,
          memberName: row.name,
          payerName: payer['display_name'] as String? ?? 'Miembro',
          shareCents: row.owedCents,
          payments: [
            for (final payment in payments)
              ReceiptPayment(
                amountCents: (payment['amount_cents'] as num?)?.toInt() ?? 0,
                paidAt:
                    DateTime.tryParse(
                      (payment['paid_at'] ?? payment['updated_at'] ?? '')
                          .toString(),
                    ) ??
                    DateTime.now(),
                reference: payment['payment_intent_id'] as String?,
              ),
          ],
        ),
      );
    } catch (e, stack) {
      debugPrint('Recibo: $e');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        setState(
          () => receiptError = e is StateError
              ? e.message
              : 'No se pudo crear el recibo. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => receiptBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = widget.expense;
    final payer = widget.members.firstWhere(
      (member) => member['user_id'] == expense['paid_by'],
      orElse: () => <String, dynamic>{},
    );
    final payerName = payer['display_name'] as String? ?? 'Miembro';
    final receivables = rows.where((row) => row.balanceCents > 0).toList();
    final totalToReceive = receivables.fold<int>(
      0,
      (sum, row) => sum + row.balanceCents,
    );

    final phone = MediaQuery.sizeOf(context).width < 600;
    final Widget body;
    if (loading) {
      body = const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: SkeletonList(count: 5),
      );
    } else if (error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No se pudo cargar el balance.\n$error',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.onNight),
          ),
        ),
      );
    } else {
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
                  _expenseCard(expense),
                  SizedBox(height: phone ? 18 : 22),
                  _sectionTitle('Pagado por', Icons.payments_outlined),
                  _payerCard(
                    payerName,
                    expense['amount_cents'] as int,
                    expense['paid_by'] as String?,
                  ),
                  SizedBox(height: phone ? 18 : 22),
                  _sectionTitle('Reparto del gasto', Icons.group_outlined),
                  ...rows.indexed.map(
                    (entry) => StaggeredEntrance(
                      index: entry.$1,
                      child: _participantCard(entry.$2),
                    ),
                  ),
                  SizedBox(height: phone ? 10 : 14),
                  _sectionTitle('Resultado', Icons.flag_outlined),
                  _resultCard(receivables, totalToReceive),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Mismo fondo de noche de feria que el resto de la edición.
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
                          child: Text(
                            'Balance',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.onNight,
                              fontSize: phone ? 22 : 26,
                              letterSpacing: -0.3,
                              fontWeight: FontWeight.w900,
                            ),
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

  /// Cabecera del gasto: tarjeta verde, como las cabeceras de los diálogos.
  Widget _expenseCard(Map<String, dynamic> expense) => Container(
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
        Hero(
          tag: expenseHeroTag(expense['id']),
          child: CircleAvatar(
            radius: 22,
            backgroundColor: Colors.white,
            child: ExpenseCategoryIcon(expense['category'] as String?),
          ),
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
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                dateLabel(expense['expense_date'] as String),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          euro(expense['amount_cents'] as int),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 18, color: AppColors.mustard),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.onNight,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _payerCard(String name, int paidCents, String? userId) => Card(
    color: const Color(0xFFFFFEFA),
    elevation: 1,
    shadowColor: Colors.black.withValues(alpha: .06),
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          _avatar(
            name,
            const Color(0xFFD8F6D8),
            const Color(0xFF16834A),
            userId: userId,
          ),
          const SizedBox(width: 12),
          Expanded(child: _nameLine(name, userId)),
          Text(
            euro(paidCents),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
  );

  Widget _participantCard(_ExpenseBalanceRow row) {
    // Lo ya pagado con Stripe descuenta de lo que debe esa persona.
    final paidCents = row.balanceCents < 0 ? (paidByUser[row.userId] ?? 0) : 0;
    final balanceCents = row.balanceCents < 0
        ? (row.balanceCents + paidCents).clamp(row.balanceCents, 0)
        : row.balanceCents;
    final paidAll = row.balanceCents < 0 && balanceCents == 0;
    final positive = balanceCents > 0;
    final negative = balanceCents < 0;
    // Quien ya pagó su parte se ve en verde, como quien recibe.
    final color = positive || paidAll
        ? const Color(0xFF16834A)
        : negative
        ? const Color(0xFFC64F45)
        : const Color(0xFF526C9A);
    final avatarColor = positive || paidAll
        ? const Color(0xFFD8F6D8)
        : negative
        ? const Color(0xFFFFE1DA)
        : const Color(0xFFE5EAFF);
    final status = positive
        ? 'Debe recibir'
        : negative
        ? 'Debe pagar'
        : paidAll
        ? 'Pagado'
        : 'Al día';
    final balanceText = positive
        ? '+${euro(balanceCents)}'
        : paidAll
        ? euro(paidCents)
        : euro(balanceCents);
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;
    final canPay = negative && row.userId == currentUserId;
    final phone = MediaQuery.sizeOf(context).width < 600;

    // Quien ya ha pagado algo con Stripe puede descargar su recibo.
    final canDownloadReceipt =
        row.userId == currentUserId && row.balanceCents < 0 && paidCents > 0;
    final receiptButton = canDownloadReceipt
        ? SizedBox(
            height: phone ? 42 : 48,
            child: OutlinedButton.icon(
              onPressed: receiptBusy ? null : () => _downloadReceipt(row),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.greenDeep,
                side: const BorderSide(color: AppColors.greenDeep, width: 1.4),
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
              icon: receiptBusy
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
                receiptBusy ? 'Creando recibo...' : 'Descargar recibo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
        : null;

    final payButton = canPay
        ? SizedBox(
            height: phone ? 42 : 48,
            child: FilledButton.icon(
              onPressed: checkoutBusy ? null : _openCheckout,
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
              icon: checkoutBusy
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
                checkoutBusy
                    ? 'Abriendo Stripe...'
                    : 'Pagar ${euro(-balanceCents)} con Stripe',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
        : null;

    return Card(
      color: const Color(0xFFFFFEFA),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: .06),
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          children: [
            Row(
              children: [
                _avatar(row.name, avatarColor, color, userId: row.userId),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _nameLine(row.name, row.userId),
                      Text(
                        'Le corresponde: ${euro(row.owedCents)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF66706A),
                          fontSize: 12,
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
                      balanceText,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      status,
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            // El botón va debajo de la fila, centrado (móvil y ordenador).
            if (payButton != null) ...[
              const SizedBox(height: 12),
              Center(child: payButton),
            ],
            if (receiptButton != null) ...[
              SizedBox(height: payButton != null ? 8 : 12),
              Center(child: receiptButton),
              if (receiptError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    receiptError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
            if (canPay) ...[
              if (checkoutError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    checkoutError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _resultCard(List<_ExpenseBalanceRow> receivables, int totalToReceive) {
    final result = receivables.length == 1
        ? '${receivables.single.name} debe recibir ${euro(totalToReceive)}'
        : receivables.isEmpty
        ? 'No hay saldo pendiente'
        : 'Total que se debe recibir: ${euro(totalToReceive)}';
    // Lo que ya han pagado los demás con Stripe: lo que lleva recibido.
    final receiverIds = receivables.map((row) => row.userId).toSet();
    final received = paidByUser.entries
        .where((entry) => !receiverIds.contains(entry.key))
        .fold<int>(0, (sum, entry) => sum + entry.value)
        .clamp(0, totalToReceive);
    final missing = totalToReceive - received;
    final showProgress = totalToReceive > 0;
    final complete = showProgress && missing == 0;
    // Mismo estilo que el cuadro de saldo de la pestaña Gastos.
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4D6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.mustard.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: showProgress
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: complete ? const Color(0xFF16834A) : AppColors.mustard,
              shape: BoxShape.circle,
            ),
            child: Icon(
              complete ? Icons.check_rounded : Icons.payments_outlined,
              color: Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (showProgress) ...[
                  const SizedBox(height: 4),
                  // Cuánto lleva recibido y cuánto falta.
                  Text.rich(
                    TextSpan(
                      children: complete
                          ? [
                              const TextSpan(text: 'Ya lo ha recibido todo '),
                              TextSpan(
                                text: euro(received),
                                style: const TextStyle(
                                  color: Color(0xFF16834A),
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ]
                          : [
                              const TextSpan(text: 'Ha recibido '),
                              TextSpan(
                                text: euro(received),
                                style: const TextStyle(
                                  color: Color(0xFF16834A),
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
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: received / totalToReceive,
                      minHeight: 6,
                      backgroundColor: AppColors.mustard.withValues(
                        alpha: 0.25,
                      ),
                      color: const Color(0xFF16834A),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isMe(String? userId) =>
      userId != null && userId == Supabase.instance.client.auth.currentUser?.id;

  /// Inicial de cada persona. La de quien ha iniciado sesión lleva su foto
  /// de perfil (si tiene) y un aro verde, para que sepa cuál es su fila.
  Widget _avatar(
    String name,
    Color background,
    Color foreground, {
    String? userId,
  }) {
    final me = _isMe(userId);
    final photo = me ? myAvatarUrl : null;
    final avatar = CircleAvatar(
      radius: 18,
      backgroundColor: background,
      foregroundColor: foreground,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      onForegroundImageError: photo == null ? null : (_, _) {},
      child: Text(
        name.trim().isEmpty ? 'M' : name.trim()[0].toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
    if (!me) return avatar;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.greenDeep,
      ),
      child: Container(
        padding: const EdgeInsets.all(1.5),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
        ),
        child: avatar,
      ),
    );
  }

  /// Nombre de la persona; en la fila propia, con la etiqueta «Tú».
  Widget _nameLine(String name, String? userId) {
    final text = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
    if (!_isMe(userId)) return text;
    return Row(
      children: [
        Flexible(child: text),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
            color: AppColors.greenDeep,
            borderRadius: BorderRadius.circular(999),
          ),
          child: const Text(
            'Tú',
            style: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpenseBalanceRow {
  const _ExpenseBalanceRow({
    required this.userId,
    required this.name,
    required this.owedCents,
    required this.balanceCents,
  });

  final String userId;
  final String name;
  final int owedCents;
  final int balanceCents;
}
