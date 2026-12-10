import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/widgets/bunting.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/festival_logo.dart';
import '../../shared/widgets/night_background.dart';
import '../../shared/widgets/skeleton.dart';
import '../auth/auth_repository.dart';
import '../editions/edition_header.dart' show HeaderIconButton;
import 'admin_charts.dart';
import 'admin_details.dart';
import 'admin_repository.dart';

/// Panel de administración de la plataforma (solo superadmin).
///
/// Muestra las cuentas, las ediciones y los pagos con Stripe de toda la app.
/// Desde aquí se pueden desactivar o reactivar cuentas y archivar o
/// reactivar ediciones. Nada se borra: así no quedan gastos ni pagos sin su
/// usuario o su edición.
class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

enum _AdminTab { users, editions, payments }

class _AdminPageState extends State<AdminPage> {
  final repo = AdminRepository(Supabase.instance.client);
  final authRepo = AuthRepository(Supabase.instance.client);

  bool loading = true;
  String? error;
  Map<String, dynamic> dashboard = const {};
  List<Map<String, dynamic>> users = const [];
  List<Map<String, dynamic>> editions = const [];
  List<Map<String, dynamic>> payments = const [];
  List<Map<String, dynamic>> debts = const [];
  List<Map<String, dynamic>> activity = const [];

  _AdminTab tab = _AdminTab.users;
  final search = TextEditingController();
  String userFilter = 'all';
  String editionFilter = 'all';
  String paymentFilter = 'all';
  String userSort = 'name';
  int page = 0;
  static const pageSize = 8;

  /// Fila con una acción en curso (para desactivar su menú).
  String? busyId;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        repo.dashboard(),
        repo.users(),
        repo.editions(),
        repo.payments(),
        repo.activity(limit: 6),
        repo.debts(),
      ]);
      if (!mounted) return;
      setState(() {
        dashboard = results[0] as Map<String, dynamic>;
        users = results[1] as List<Map<String, dynamic>>;
        editions = results[2] as List<Map<String, dynamic>>;
        payments = results[3] as List<Map<String, dynamic>>;
        activity = results[4] as List<Map<String, dynamic>>;
        debts = results[5] as List<Map<String, dynamic>>;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = adminErrorMessage(
          e,
          'No se pudo cargar el panel. Revisa tu conexión e inténtalo de nuevo.',
        );
      });
    }
  }

  Future<void> signOut() async {
    try {
      await authRepo.signOut();
    } catch (e) {
      _snack(authErrorMessage(e));
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Invita a una persona nueva: recibe un correo y elige su contraseña.
  Future<void> inviteUser() async {
    final form = GlobalKey<FormState>();
    final name = TextEditingController();
    final email = TextEditingController();
    String? sendError;
    var sending = false;
    final sentTo = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => FestivalDialog(
          icon: Icons.person_add_alt_1_rounded,
          title: const Text('Invitar a una cuenta nueva'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Le llegará un correo de Festival de Barrio. Al abrirlo '
                  'elegirá su contraseña y ya podrá entrar.',
                  style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle, height: 1.35),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nombre y apellidos',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Escribe el nombre.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
                  validator: (v) =>
                      v == null ||
                          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(v.trim())
                      ? 'Escribe un correo válido.'
                      : null,
                ),
              ],
            ),
          ),
          footer: sendError == null
              ? null
              : Text(
                  sendError!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
          actions: [
            TextButton(
              onPressed: sending
                  ? null
                  : () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: sending
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      update(() {
                        sending = true;
                        sendError = null;
                      });
                      try {
                        await repo.inviteUser(
                          name: name.text.trim(),
                          email: email.text.trim(),
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, email.text.trim());
                        }
                      } catch (e) {
                        update(() {
                          sending = false;
                          sendError = adminErrorMessage(
                            e,
                            'No se pudo enviar la invitación. Inténtalo de nuevo.',
                          );
                        });
                      }
                    },
              icon: sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: const Text('Enviar invitación'),
            ),
          ],
        ),
      ),
    );
    if (sentTo == null) return;
    _snack('Invitación enviada a $sentTo.');
    await load();
  }

  /// Recibo en PDF de lo que una persona ha pagado de un gasto (el mismo
  /// recibo que ve ella en «Mis pagos»).
  Future<void> downloadReceipt(Map<String, dynamic> payment) async {
    setState(() => busyId = payment['id'] as String);
    try {
      await downloadAdminReceipt(payment, payments);
    } catch (e) {
      _snack(adminErrorMessage(e, 'No se pudo crear el recibo. Inténtalo de nuevo.'));
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  /// Toda la actividad (hasta 100 movimientos) en una ventana.
  Future<void> showAllActivity() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.bolt_rounded,
        title: const Text('Actividad de la plataforma'),
        content: SizedBox(
          width: 520,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: repo.activity(limit: 100),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  adminErrorMessage(
                    snapshot.error!,
                    'No se pudo cargar la actividad.',
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final items = snapshot.data!;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [for (final item in items) _activityRow(item)],
              );
            },
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm({
    required IconData icon,
    required String title,
    required String message,
    required String action,
    bool danger = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: icon,
        danger: danger,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
                : null,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> openUser(Map<String, dynamic> user) async {
    final changed = await showAdminUserDetail(
      context,
      repo,
      user['id'] as String,
    );
    if (changed) await load();
  }

  Future<void> openEdition(Map<String, dynamic> edition) async {
    final changed = await showAdminEditionDetail(
      context,
      repo,
      edition['id'] as String,
    );
    if (changed) await load();
  }

  Future<void> toggleUser(Map<String, dynamic> user) async {
    final disabled = user['disabled'] == true;
    final name = _userName(user);
    final ok = await _confirm(
      icon: disabled ? Icons.lock_open_rounded : Icons.block_rounded,
      danger: !disabled,
      title: disabled ? 'Reactivar cuenta' : 'Desactivar cuenta',
      message: disabled
          ? '$name podrá volver a iniciar sesión con su correo y contraseña.'
          : '$name no podrá iniciar sesión y se cerrarán sus sesiones '
                'abiertas. Sus ediciones, gastos y pagos se conservan.',
      action: disabled ? 'Reactivar' : 'Desactivar',
    );
    if (!ok) return;
    setState(() => busyId = user['id'] as String);
    try {
      await repo.setUserDisabled(user['id'] as String, disabled: !disabled);
      _snack(disabled ? 'Cuenta reactivada.' : 'Cuenta desactivada.');
      await load();
    } catch (e) {
      _snack(adminErrorMessage(e, 'No se pudo cambiar el estado de la cuenta.'));
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  Future<void> toggleEdition(Map<String, dynamic> edition) async {
    final archived = edition['archived_at'] != null;
    final title = edition['title'] as String? ?? 'la edición';
    final ok = await _confirm(
      icon: archived ? Icons.unarchive_outlined : Icons.archive_outlined,
      title: archived ? 'Reactivar edición' : 'Archivar edición',
      message: archived
          ? '«$title» volverá a estar activa y sus miembros podrán modificarla.'
          : '«$title» quedará en modo lectura: sus miembros podrán '
                'consultarla, pero no modificarla. No se borra nada.',
      action: archived ? 'Reactivar' : 'Archivar',
    );
    if (!ok) return;
    setState(() => busyId = edition['id'] as String);
    try {
      await repo.setEditionArchived(
        edition['id'] as String,
        archived: !archived,
      );
      _snack(archived ? 'Edición reactivada.' : 'Edición archivada.');
      await load();
    } catch (e) {
      _snack(adminErrorMessage(e, 'No se pudo cambiar el estado de la edición.'));
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const NightBackground(),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 640;
              final wide = constraints.maxWidth >= 1200;
              return Column(
                children: [
                  _header(compact),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: load,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          compact ? 12 : 28,
                          compact ? 14 : 22,
                          compact ? 12 : 28,
                          28,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1520),
                            child: _content(compact, wide),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _content(bool compact, bool wide) {
    if (loading && dashboard.isEmpty) {
      return const SkeletonList(count: 5);
    }
    if (error != null && dashboard.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Column(
          children: [
            EmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'No se pudo cargar el panel',
              message: error,
              problem: true,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _welcome(compact),
        SizedBox(height: compact ? 14 : 18),
        _stats(compact),
        SizedBox(height: compact ? 16 : 22),
        // Como en el ejemplo: listados a la izquierda, gráficas en el
        // centro y actividad a la derecha. En pantallas más estrechas, una
        // debajo de otra.
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 10, child: _mainCard(compact)),
              const SizedBox(width: 16),
              Expanded(flex: 11, child: _chartsColumn()),
              const SizedBox(width: 16),
              Expanded(flex: 7, child: _activityCard()),
            ],
          )
        else ...[
          _mainCard(compact),
          const SizedBox(height: 16),
          _chartsColumn(),
          const SizedBox(height: 16),
          _activityCard(),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- header

  Widget _header(bool compact) {
    final topPad = MediaQuery.paddingOf(context).top;
    const radius = BorderRadius.vertical(bottom: Radius.circular(28));
    return Container(
      height: (compact ? 76 : 88) + topPad,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.greenDeep, AppColors.green, AppColors.greenLight],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.greenDeep.withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Positioned(
              top: topPad - 4,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: AnimatedBunting(
                  flagCount: compact ? 11 : 21,
                  height: 20,
                  sag: 0.35,
                  opacity: 0.85,
                  swayCycles: 2,
                ),
              ),
            ),
            Positioned.fill(
              top: topPad + (compact ? 14 : 18),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1520),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 12 : 28,
                    ),
                    child: Row(
                      children: [
                        FestivalLogo(size: compact ? 38 : 46),
                        SizedBox(width: compact ? 10 : 14),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Festival de Barrio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: compact ? 19 : 24,
                                  height: 1.1,
                                  letterSpacing: -0.3,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  'Superadministración',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: compact ? 12 : 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        HeaderIconButton(
                          icon: Icons.refresh_rounded,
                          tooltip: 'Actualizar',
                          onPressed: loading ? null : load,
                        ),
                        SizedBox(width: compact ? 6 : 10),
                        HeaderIconButton(
                          icon: Icons.logout_rounded,
                          tooltip: 'Cerrar sesión',
                          onPressed: signOut,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _welcome(bool compact) {
    final user = Supabase.instance.client.auth.currentUser;
    final me = users.where((u) => u['id'] == user?.id).firstOrNull;
    final name = me == null ? 'Administración' : _userName(me);
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 22),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Panel de administración',
                  style: TextStyle(
                    fontSize: compact ? 21 : 27,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Hola, $name. Gestiona las cuentas, las ediciones y los '
                  'pagos con Stripe de Festival de Barrio.',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppColors.inkSubtitle,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 16),
            _badge('Superadmin', AppColors.greenDeep, AppColors.mint,
                icon: Icons.admin_panel_settings_rounded),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- stats

  int _int(String key) => (dashboard[key] as num?)?.toInt() ?? 0;

  Widget _stats(bool compact) {
    final cards = [
      _StatCard(
        icon: Icons.groups_rounded,
        color: AppColors.green,
        tint: AppColors.mint,
        label: 'Usuarios registrados',
        value: '${_int('users_total')}',
        detail:
            '${_int('users_confirmed')} activas · ${_int('users_disabled')} desactivadas',
      ),
      _StatCard(
        icon: Icons.celebration_rounded,
        color: const Color(0xFF2A7FB8),
        tint: const Color(0xFFDDEEF9),
        label: 'Ediciones activas',
        value: '${_int('editions_active')}',
        detail: 'Disponibles para sus miembros',
      ),
      _StatCard(
        icon: Icons.inventory_2_outlined,
        color: AppColors.mustard,
        tint: const Color(0xFFFFF1D6),
        label: 'Ediciones archivadas',
        value: '${_int('editions_archived')}',
        detail: 'En modo lectura',
      ),
      _StatCard(
        icon: Icons.credit_card_rounded,
        color: AppColors.terracotta,
        tint: const Color(0xFFFCE5DC),
        label: 'Pagos con Stripe',
        value: '${_int('payments_count')}',
        detail: '${euro(_int('payments_total_cents'))} cobrados',
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 480
            ? 2
            : 1;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  // -------------------------------------------------------------- main card

  Widget _mainCard(bool compact) {
    return _Panel(
      padding: EdgeInsets.all(compact ? 14 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _tabButton(_AdminTab.users, Icons.person_outline_rounded,
                  'Cuentas', users.length),
              _tabButton(_AdminTab.editions, Icons.celebration_outlined,
                  'Ediciones', editions.length),
              _tabButton(_AdminTab.payments, Icons.credit_card_rounded,
                  'Recibos de Stripe', payments.length),
            ],
          ),
          const SizedBox(height: 14),
          _toolbar(compact),
          const SizedBox(height: 12),
          ..._tabBody(compact),
        ],
      ),
    );
  }

  Widget _tabButton(_AdminTab value, IconData icon, String label, int count) {
    final selected = tab == value;
    return Material(
      color: selected ? AppColors.green : AppColors.field,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => setState(() {
          tab = value;
          page = 0;
          search.clear();
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 18,
                  color: selected ? Colors.white : AppColors.greenDeep),
              const SizedBox(width: 6),
              Text(
                '$label ($count)',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : AppColors.greenDeep,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(bool compact) {
    final searchField = SizedBox(
      width: compact ? double.infinity : 260,
      child: TextField(
        controller: search,
        onChanged: (_) => setState(() => page = 0),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded),
          hintText: switch (tab) {
            _AdminTab.users => 'Buscar por nombre o correo',
            _AdminTab.editions => 'Buscar edición o recinto',
            _AdminTab.payments => 'Buscar persona, edición o gasto',
          },
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );

    final filter = switch (tab) {
      _AdminTab.users => _dropdown(
        label: 'Estado',
        value: userFilter,
        items: const {
          'all': 'Todas',
          'active': 'Activas',
          'pending': 'Sin confirmar',
          'disabled': 'Desactivadas',
        },
        onChanged: (v) => setState(() {
          userFilter = v;
          page = 0;
        }),
      ),
      _AdminTab.editions => _dropdown(
        label: 'Estado',
        value: editionFilter,
        items: const {
          'all': 'Todas',
          'active': 'Activas',
          'archived': 'Archivadas',
        },
        onChanged: (v) => setState(() {
          editionFilter = v;
          page = 0;
        }),
      ),
      _AdminTab.payments => _dropdown(
        label: 'Estado',
        value: paymentFilter,
        items: const {
          'all': 'Todos los cobros',
          'paid': 'Pagados',
          'debts': 'Pendientes de pagar',
          'pending': 'Pago sin terminar',
          'expired': 'Caducados',
        },
        onChanged: (v) => setState(() {
          paymentFilter = v;
          page = 0;
        }),
      ),
    };

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        searchField,
        filter,
        if (tab == _AdminTab.users)
          _dropdown(
            label: 'Ordenar',
            value: userSort,
            items: const {
              'name': 'Nombre',
              'recent': 'Más recientes',
              'access': 'Último acceso',
            },
            onChanged: (v) => setState(() => userSort = v),
          ),
        if (tab == _AdminTab.users)
          FilledButton.icon(
            onPressed: inviteUser,
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
            label: const Text('Nueva cuenta'),
          ),
      ],
    );
  }

  Widget _dropdown({
    required String label,
    required String value,
    required Map<String, String> items,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.field,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.fieldBorder),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          borderRadius: BorderRadius.circular(16),
          icon: const Icon(Icons.expand_more_rounded),
          items: [
            for (final entry in items.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(
                  '$label: ${entry.value}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    fontSize: 14,
                  ),
                ),
              ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  List<Widget> _tabBody(bool compact) {
    final query = search.text.trim().toLowerCase();
    bool matches(List<Object?> fields) =>
        query.isEmpty ||
        fields.any((f) => (f?.toString().toLowerCase() ?? '').contains(query));

    late final List<Map<String, dynamic>> rows;
    late final Widget Function(Map<String, dynamic>) builder;
    late final String emptyText;

    switch (tab) {
      case _AdminTab.users:
        rows = users.where((u) {
          final status = _userStatus(u);
          final okFilter = userFilter == 'all' || userFilter == status;
          return okFilter && matches([u['display_name'], u['email']]);
        }).toList()
          ..sort(_userComparator);
        builder = (u) => _userRow(u, compact);
        emptyText = 'No hay cuentas con ese filtro.';
      case _AdminTab.editions:
        rows = editions.where((e) {
          final archived = e['archived_at'] != null;
          final okFilter = editionFilter == 'all' ||
              (editionFilter == 'archived') == archived;
          return okFilter &&
              matches([e['title'], e['venue'], e['owner_name']]);
        }).toList();
        builder = (e) => _editionRow(e, compact);
        emptyText = 'No hay ediciones con ese filtro.';
      case _AdminTab.payments when paymentFilter == 'debts':
        rows = debts
            .where(
              (d) => matches([
                d['user_name'],
                d['user_email'],
                d['edition_title'],
                d['expense_title'],
                d['payer_name'],
              ]),
            )
            .toList();
        builder = (d) => _debtRow(d, compact);
        emptyText = 'No hay deudas pendientes.';
      case _AdminTab.payments:
        rows = payments.where((p) {
          final okFilter =
              paymentFilter == 'all' || paymentFilter == p['status'];
          return okFilter &&
              matches([
                p['user_name'],
                p['user_email'],
                p['edition_title'],
                p['expense_title'],
              ]);
        }).toList();
        builder = (p) => _paymentRow(p, compact);
        emptyText = 'No hay pagos con ese filtro.';
    }

    final pages = math.max(1, (rows.length / pageSize).ceil());
    final current = math.min(math.max(0, page), pages - 1);
    final visible = rows.skip(current * pageSize).take(pageSize).toList();

    return [
      if (tab == _AdminTab.payments)
        paymentFilter == 'debts' ? _debtsSummary(rows) : _paymentsSummary(rows),
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Center(
            child: Text(
              emptyText,
              style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle),
            ),
          ),
        )
      else
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: Color(0xFFEDF0EA)),
          builder(visible[i]),
        ],
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Text(
              rows.isEmpty
                  ? 'Sin resultados'
                  : 'Mostrando ${current * pageSize + 1}–'
                        '${current * pageSize + visible.length} de ${rows.length}',
              style: const TextStyle(
                color: AppColors.inkSubtitle,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Página anterior',
            onPressed: current > 0 ? () => setState(() => page = current - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            '${current + 1} / $pages',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          IconButton(
            tooltip: 'Página siguiente',
            onPressed: current < pages - 1
                ? () => setState(() => page = current + 1)
                : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    ];
  }

  // ------------------------------------------------------------------ users

  String _userName(Map<String, dynamic> user) {
    final name = (user['display_name'] as String?)?.trim();
    if (name != null && name.isNotEmpty) return name;
    final email = user['email'] as String? ?? '';
    return email.isEmpty ? 'Sin nombre' : email.split('@').first;
  }

  String _userStatus(Map<String, dynamic> user) {
    if (user['disabled'] == true) return 'disabled';
    if (user['confirmed'] != true) return 'pending';
    return 'active';
  }

  int _userComparator(Map<String, dynamic> a, Map<String, dynamic> b) {
    switch (userSort) {
      case 'recent':
        return (b['created_at'] as String? ?? '')
            .compareTo(a['created_at'] as String? ?? '');
      case 'access':
        return (b['last_sign_in_at'] as String? ?? '')
            .compareTo(a['last_sign_in_at'] as String? ?? '');
      default:
        return _userName(a).toLowerCase().compareTo(_userName(b).toLowerCase());
    }
  }

  Widget _userRow(Map<String, dynamic> user, bool compact) {
    final name = _userName(user);
    final status = _userStatus(user);
    final isAdmin = user['is_superadmin'] == true;
    final editionsCount = (user['editions_count'] as num?)?.toInt() ?? 0;
    final owned = (user['owned_count'] as num?)?.toInt() ?? 0;
    final lastAccess = _dateTime(user['last_sign_in_at']);
    final badges = [
      if (isAdmin)
        _badge('Superadmin', AppColors.greenDeep, AppColors.mint,
            icon: Icons.admin_panel_settings_rounded),
      switch (status) {
        'disabled' => _badge('Desactivada', AppColors.danger,
            const Color(0xFFFBE3E1), icon: Icons.block_rounded),
        'pending' => _badge('Sin confirmar', const Color(0xFF8A5A00),
            const Color(0xFFFFF1D6)),
        _ => _badge('Confirmada', AppColors.green, AppColors.mint),
      },
    ];
    final details =
        '$editionsCount ${editionsCount == 1 ? 'edición' : 'ediciones'}'
        '${owned > 0 ? ' · propietaria/o de $owned' : ''}'
        ' · Último acceso: ${lastAccess ?? 'nunca'}';

    return _Row(
      leading: _Initials(name: name, muted: status == 'disabled'),
      title: name,
      subtitle: user['email'] as String? ?? '',
      details: details,
      badges: badges,
      compact: compact,
      onTap: () => openUser(user),
      trailing: isAdmin
          ? const SizedBox(width: 40)
          : _menu(
              busy: busyId == user['id'],
              items: [
                const PopupMenuItem(
                  value: 'detail',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.badge_outlined),
                    title: Text('Ver ficha (ediciones, borrar…)'),
                  ),
                ),
                if (status == 'disabled')
                  const PopupMenuItem(
                    value: 'toggle',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.lock_open_rounded),
                      title: Text('Reactivar cuenta'),
                    ),
                  )
                else
                  const PopupMenuItem(
                    value: 'toggle',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.block_rounded, color: AppColors.danger),
                      title: Text(
                        'Desactivar cuenta',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ),
              ],
              onSelected: (v) =>
                  v == 'detail' ? openUser(user) : toggleUser(user),
            ),
    );
  }

  // --------------------------------------------------------------- editions

  Widget _editionRow(Map<String, dynamic> edition, bool compact) {
    final archived = edition['archived_at'] != null;
    final title = edition['title'] as String? ?? 'Edición';
    final start = edition['start_date'] as String?;
    final end = edition['end_date'] as String?;
    final dates = start == null || end == null
        ? ''
        : '${dateLabel(start)} – ${dateLabel(end)}';
    final members = (edition['members_count'] as num?)?.toInt() ?? 0;
    final activities = (edition['activities_count'] as num?)?.toInt() ?? 0;
    final spent = (edition['expenses_total_cents'] as num?)?.toInt() ?? 0;
    final paid = (edition['paid_cents'] as num?)?.toInt() ?? 0;

    return _Row(
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: archived ? const Color(0xFFFFF1D6) : AppColors.mint,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          archived ? Icons.inventory_2_outlined : Icons.celebration_rounded,
          color: archived ? AppColors.mustard : AppColors.green,
        ),
      ),
      title: title,
      subtitle: [
        if ((edition['venue'] as String?)?.isNotEmpty == true) edition['venue'],
        if (dates.isNotEmpty) dates,
      ].join(' · '),
      details:
          'Propietaria/o: ${edition['owner_name'] ?? '—'} · $members miembros · '
          '$activities actividades · Gastos ${euro(spent)} · '
          'Cobrado con Stripe ${euro(paid)}',
      badges: [
        archived
            ? _badge('Archivada', const Color(0xFF8A5A00),
                const Color(0xFFFFF1D6), icon: Icons.inventory_2_outlined)
            : _badge('Activa', AppColors.green, AppColors.mint),
      ],
      compact: compact,
      onTap: () => openEdition(edition),
      trailing: _menu(
        busy: busyId == edition['id'],
        items: [
          const PopupMenuItem(
            value: 'detail',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.groups_rounded),
              title: Text('Ver ficha (miembros, editar, borrar…)'),
            ),
          ),
          PopupMenuItem(
            value: 'toggle',
            child: ListTile(
              dense: true,
              leading: Icon(
                archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              ),
              title: Text(archived ? 'Reactivar edición' : 'Archivar edición'),
            ),
          ),
        ],
        onSelected: (v) =>
            v == 'detail' ? openEdition(edition) : toggleEdition(edition),
      ),
    );
  }

  // --------------------------------------------------------------- payments

  Widget _paymentsSummary(List<Map<String, dynamic>> rows) {
    final paid = rows.where((p) => p['status'] == 'paid');
    final total = paid.fold<int>(
      0,
      (sum, p) => sum + ((p['amount_cents'] as num?)?.toInt() ?? 0),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.mint.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_rounded, color: AppColors.greenDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${paid.length} ${paid.length == 1 ? 'pago confirmado' : 'pagos confirmados'} '
              'por Stripe en esta lista',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.greenDeep,
              ),
            ),
          ),
          Text(
            euro(total),
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 17,
              color: AppColors.greenDeep,
            ),
          ),
        ],
      ),
    );
  }

  Widget _debtsSummary(List<Map<String, dynamic>> rows) {
    final total = rows.fold<int>(
      0,
      (sum, d) => sum + ((d['due_cents'] as num?)?.toInt() ?? 0),
    );
    final people = rows.map((d) => d['user_id']).toSet().length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1D6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_bottom_rounded, color: Color(0xFF8A5A00)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${rows.length} ${rows.length == 1 ? 'parte pendiente' : 'partes pendientes'} '
              'de $people ${people == 1 ? 'persona' : 'personas'}. Aún no se '
              'han pagado con Stripe.',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF8A5A00),
              ),
            ),
          ),
          Text(
            euro(total),
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 17,
              color: Color(0xFF8A5A00),
            ),
          ),
        ],
      ),
    );
  }

  Widget _debtRow(Map<String, dynamic> debt, bool compact) {
    final name = (debt['user_name'] as String?)?.trim();
    final display = name == null || name.isEmpty ? 'Sin nombre' : name;
    final due = (debt['due_cents'] as num?)?.toInt() ?? 0;
    final share = (debt['share_cents'] as num?)?.toInt() ?? 0;
    final paid = (debt['paid_cents'] as num?)?.toInt() ?? 0;
    return _Row(
      leading: _Initials(name: display, muted: debt['user_disabled'] == true),
      title: display,
      subtitle: [
        debt['edition_title'],
        debt['expense_title'],
      ].whereType<String>().join(' · '),
      details:
          'Debe a ${debt['payer_name'] ?? 'quien adelantó el gasto'} · '
          'Le corresponde ${euro(share)}'
          '${paid > 0 ? ' · Ya ha pagado ${euro(paid)}' : ''}',
      badges: [
        _badge('Pendiente de pagar', const Color(0xFF8A5A00),
            const Color(0xFFFFF1D6), icon: Icons.hourglass_bottom_rounded),
        if (debt['user_disabled'] == true)
          _badge('Cuenta desactivada', AppColors.danger,
              const Color(0xFFFBE3E1), icon: Icons.block_rounded),
        if (debt['edition_archived'] == true)
          _badge('Edición archivada', AppColors.inkSubtitle,
              const Color(0xFFEDF0EA)),
      ],
      compact: compact,
      trailing: Text(
        euro(due),
        style: const TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: 16,
          color: Color(0xFF8A5A00),
        ),
      ),
    );
  }

  Widget _paymentRow(Map<String, dynamic> payment, bool compact) {
    final status = payment['status'] as String? ?? '';
    final amount = (payment['amount_cents'] as num?)?.toInt() ?? 0;
    final when = _dateTime(payment['paid_at'] ?? payment['created_at']);
    final reference = payment['payment_intent_id'] as String?;
    final name = (payment['user_name'] as String?)?.trim();
    return _Row(
      leading: _Initials(name: name == null || name.isEmpty ? '?' : name),
      title: name == null || name.isEmpty ? 'Sin nombre' : name,
      subtitle: [
        payment['edition_title'],
        payment['expense_title'],
      ].whereType<String>().join(' · '),
      details: [
        if (status == 'paid') 'Pagado el $when' else 'Creado el $when',
        if (reference != null) 'Ref. Stripe $reference',
      ].join(' · '),
      badges: [
        switch (status) {
          'paid' => _badge('Pagado', AppColors.green, AppColors.mint,
              icon: Icons.check_circle_rounded),
          'pending' => _badge('Pago sin terminar', const Color(0xFF8A5A00),
              const Color(0xFFFFF1D6)),
          'expired' => _badge('Caducado', AppColors.inkSubtitle,
              const Color(0xFFEDF0EA)),
          _ => _badge(status, AppColors.inkSubtitle, const Color(0xFFEDF0EA)),
        },
      ],
      compact: compact,
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            euro(amount),
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 16,
              color: AppColors.ink,
            ),
          ),
          if (status == 'paid') ...[
            const SizedBox(height: 4),
            busyId == payment['id']
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : TextButton.icon(
                    onPressed: busyId == null
                        ? () => downloadReceipt(payment)
                        : null,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Recibo'),
                  ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------ side column

  List<String> get _monthLabels {
    final months = (dashboard['months'] as List?) ?? const [];
    final format = DateFormat('MMM', 'es_ES');
    return [
      for (final m in months)
        format
            .format(DateTime.parse('${(m as Map)['month']}-01'))
            .replaceAll('.', ''),
    ];
  }

  List<num> _monthValues(String key) {
    final months = (dashboard['months'] as List?) ?? const [];
    return [for (final m in months) ((m as Map)[key] as num?) ?? 0];
  }

  Widget _chartsColumn() {
    final paymentsCents = _monthValues('payments_cents');
    final donut = _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelTitle('Estado de cuentas'),
          const SizedBox(height: 14),
          AdminDonut(
            centerLabel: 'cuentas',
            segments: [
              DonutSegment('Activas', _int('users_confirmed'), AppColors.green),
              DonutSegment(
                'Sin confirmar',
                _int('users_pending'),
                AppColors.mustard,
              ),
              DonutSegment(
                'Desactivadas',
                _int('users_disabled'),
                AppColors.terracotta,
              ),
            ],
          ),
        ],
      ),
    );
    final bars = _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelTitle('Ediciones por mes'),
          const SizedBox(height: 12),
          AdminBarChart(
            labels: _monthLabels,
            values: _monthValues('editions'),
            height: 150,
          ),
        ],
      ),
    );
    final line = _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PanelTitle('Cobrado con Stripe por mes'),
          const SizedBox(height: 4),
          Text(
            euro(_int('payments_total_cents')),
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          AdminLineChart(
            labels: _monthLabels,
            values: [for (final c in paymentsCents) c / 100],
            formatValue: (v) => '${v.round()} €',
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (constraints.maxWidth >= 520)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: donut),
                const SizedBox(width: 14),
                Expanded(child: bars),
              ],
            )
          else ...[
            donut,
            const SizedBox(height: 14),
            bars,
          ],
          const SizedBox(height: 14),
          line,
        ],
      ),
    );
  }

  /// Últimos movimientos; «Ver todo» abre la lista completa.
  Widget _activityCard() {
    const visible = 6;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, color: AppColors.mustard),
              const SizedBox(width: 6),
              const Expanded(child: _PanelTitle('Actividad reciente')),
              if (activity.isNotEmpty)
                TextButton(
                  onPressed: showAllActivity,
                  child: const Text('Ver todo'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (activity.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Todavía no hay actividad.',
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle),
              ),
            )
          else
            for (final item in activity.take(visible)) _activityRow(item),
        ],
      ),
    );
  }

  Widget _activityRow(Map<String, dynamic> item) {
    final kind = item['kind'] as String? ?? '';
    final (IconData icon, Color color) = switch (kind) {
      'user_created' => (Icons.person_add_alt_1_rounded, AppColors.green),
      'user_confirmed' => (Icons.verified_user_outlined, AppColors.green),
      'edition_created' => (Icons.celebration_rounded, const Color(0xFF2A7FB8)),
      'edition_archived' => (Icons.inventory_2_outlined, AppColors.mustard),
      'payment' => (Icons.credit_card_rounded, AppColors.terracotta),
      'admin_disable_user' => (Icons.block_rounded, AppColors.danger),
      'admin_enable_user' => (Icons.lock_open_rounded, AppColors.green),
      'admin_invite_user' => (Icons.forward_to_inbox_rounded, const Color(0xFF2A7FB8)),
      'admin_delete_user' => (Icons.person_off_rounded, AppColors.danger),
      'admin_delete_edition' => (Icons.delete_forever_rounded, AppColors.danger),
      'admin_remove_member' => (Icons.person_remove_rounded, AppColors.danger),
      'admin_update_edition' => (Icons.edit_calendar_rounded, const Color(0xFF2A7FB8)),
      'admin_change_role' => (Icons.manage_accounts_rounded, const Color(0xFF2A7FB8)),
      _ => (Icons.admin_panel_settings_outlined, AppColors.greenDeep),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: item['title'] as String? ?? '',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      TextSpan(
                        text: '  ${_relative(item['happened_at'])}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                          color: AppColors.inkSubtitle,
                        ),
                      ),
                    ],
                  ),
                ),
                if ((item['detail'] as String?)?.isNotEmpty == true)
                  Text(
                    item['detail'] as String,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                      color: AppColors.inkSubtitle,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- helpers

  String? _dateTime(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return null;
    return DateFormat("d MMM yyyy, HH:mm", 'es_ES').format(date);
  }

  String _relative(Object? value) {
    if (value is! String) return '';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '';
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return 'ahora';
    if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'hace ${diff.inHours} h';
    if (diff.inDays < 7) {
      return 'hace ${diff.inDays} ${diff.inDays == 1 ? 'día' : 'días'}';
    }
    return DateFormat('d MMM yyyy', 'es_ES').format(date);
  }

  Widget _menu({
    required bool busy,
    required List<PopupMenuEntry<String>> items,
    required ValueChanged<String> onSelected,
  }) {
    if (busy) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Padding(
          padding: EdgeInsets.all(10),
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      );
    }
    return PopupMenuButton<String>(
      tooltip: 'Opciones',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: onSelected,
      itemBuilder: (_) => items,
    );
  }
}

Widget _badge(String text, Color color, Color background, {IconData? icon}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(18)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.12),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: child,
  );
}

class _PanelTitle extends StatelessWidget {
  const _PanelTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 16.5,
      fontWeight: FontWeight.w900,
      color: AppColors.ink,
    ),
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.tint,
    required this.label,
    required this.value,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final Color tint;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) => _Panel(
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.inkSubtitle,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: AppColors.ink,
                  height: 1.15,
                ),
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.inkSubtitle),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Initials extends StatelessWidget {
  const _Initials({required this.name, this.muted = false});

  final String name;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final initials = parts.take(2).map((p) => p[0].toUpperCase()).join();
    const palette = [
      Color(0xFFD8F6D8),
      Color(0xFFFFF1D6),
      Color(0xFFDDEEF9),
      Color(0xFFFCE5DC),
      Color(0xFFEDE2F4),
    ];
    final color = muted
        ? const Color(0xFFEDF0EA)
        : palette[name.hashCode.abs() % palette.length];
    return CircleAvatar(
      radius: 21,
      backgroundColor: color,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: TextStyle(
          fontWeight: FontWeight.w900,
          color: muted ? AppColors.inkSubtitle : AppColors.ink,
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.details,
    required this.badges,
    required this.trailing,
    required this.compact,
    this.onTap,
  });

  final VoidCallback? onTap;
  final Widget leading;
  final String title;
  final String subtitle;
  final String details;
  final List<Widget> badges;
  final Widget trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        leading,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppColors.ink,
                    ),
                  ),
                  ...badges,
                ],
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: compact ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.inkSubtitle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 3),
              Text(
                details,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.inkSubtitle),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    ),
    ),
  );
}
