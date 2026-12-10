import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../agenda/agenda_tab.dart' show agendaCategoryLabels;
import '../expenses/expense_category_icon.dart';
import '../expenses/expense_receipt.dart';
import 'admin_repository.dart';

/// Ficha de una edición para la superadministración: quién participa y con
/// qué rol, editar sus datos, cambiar roles, quitar miembros, archivarla y
/// borrarla (solo si las reglas lo permiten).
///
/// Devuelve true al cerrarse si se cambió algo (para recargar el panel).
Future<bool> showAdminEditionDetail(
  BuildContext context,
  AdminRepository repo,
  String editionId,
) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _EditionDetailDialog(repo: repo, editionId: editionId),
  );
  return changed == true;
}

/// Ficha de una cuenta: en qué ediciones está, su historial, desactivarla y
/// borrarla (solo si no tiene historial).
Future<bool> showAdminUserDetail(
  BuildContext context,
  AdminRepository repo,
  String userId,
) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _UserDetailDialog(repo: repo, userId: userId),
  );
  return changed == true;
}

// ---------------------------------------------------------------- edición

class _EditionDetailDialog extends StatefulWidget {
  const _EditionDetailDialog({required this.repo, required this.editionId});

  final AdminRepository repo;
  final String editionId;

  @override
  State<_EditionDetailDialog> createState() => _EditionDetailDialogState();
}

class _EditionDetailDialogState extends State<_EditionDetailDialog> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;
  bool changed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.repo.editionDetail(widget.editionId);
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) {
        setState(() => error = adminErrorMessage(e, 'No se pudo cargar la ficha.'));
      }
    }
  }

  Future<void> run(Future<void> Function() action, String done) async {
    setState(() => busy = true);
    try {
      await action();
      changed = true;
      if (!mounted) return;
      _snack(context, done);
      await load();
    } catch (e) {
      if (mounted) _snack(context, adminErrorMessage(e, 'No se pudo completar la acción.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editData() async {
    final d = data!;
    final form = GlobalKey<FormState>();
    final title = TextEditingController(text: d['title'] as String? ?? '');
    final venue = TextEditingController(text: d['venue'] as String? ?? '');
    final description = TextEditingController(
      text: d['description'] as String? ?? '',
    );
    var start = DateTime.parse(d['start_date'] as String);
    var end = DateTime.parse(d['end_date'] as String);
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) {
          Future<void> pick(bool isStart) async {
            final picked = await showDatePicker(
              context: dialogContext,
              initialDate: isStart ? start : end,
              firstDate: DateTime(2020),
              lastDate: DateTime(2035),
            );
            if (picked == null) return;
            update(() {
              if (isStart) {
                start = picked;
                if (end.isBefore(start)) end = start;
              } else {
                end = picked;
              }
            });
          }

          final format = DateFormat('d MMM yyyy', 'es_ES');
          return FestivalDialog(
            icon: Icons.edit_calendar_rounded,
            title: const Text('Editar edición'),
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Título'),
                    validator: _required,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: venue,
                    decoration: const InputDecoration(labelText: 'Recinto'),
                    validator: _required,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: description,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => pick(true),
                          icon: const Icon(Icons.event_rounded, size: 18),
                          label: Text('Desde ${format.format(start)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => pick(false),
                          icon: const Icon(Icons.event_available_rounded, size: 18),
                          label: Text('Hasta ${format.format(end)}'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  if (form.currentState!.validate()) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
    if (save != true) return;
    await run(
      () => widget.repo.updateEdition(
        editionId: widget.editionId,
        title: title.text.trim(),
        venue: venue.text.trim(),
        start: start,
        end: end,
        description: description.text.trim(),
      ),
      'Edición actualizada.',
    );
  }

  Future<void> openItems(_Items kind) => showDialog<void>(
    context: context,
    builder: (_) => _EditionItemsDialog(
      repo: widget.repo,
      editionId: widget.editionId,
      editionTitle: data!['title'] as String? ?? 'Edición',
      kind: kind,
    ),
  );

  Future<void> changeRole(Map<String, dynamic> member, String role) => run(
    () => widget.repo.changeMemberRole(
      widget.editionId,
      member['user_id'] as String,
      role,
    ),
    'Rol cambiado a ${role == 'editor' ? 'editor' : 'lector'}.',
  );

  Future<void> removeMember(Map<String, dynamic> member) async {
    final ok = await _confirm(
      context,
      icon: Icons.person_remove_rounded,
      title: 'Quitar de la edición',
      message:
          '${_name(member)} dejará de ver «${data!['title']}». Podrá volver '
          'si alguien le invita otra vez.',
      action: 'Quitar',
    );
    if (!ok) return;
    await run(
      () => widget.repo.removeMember(
        widget.editionId,
        member['user_id'] as String,
      ),
      '${_name(member)} ya no está en la edición.',
    );
  }

  Future<void> toggleArchive() async {
    final archived = data!['archived_at'] != null;
    await run(
      () => widget.repo.setEditionArchived(
        widget.editionId,
        archived: !archived,
      ),
      archived ? 'Edición reactivada.' : 'Edición archivada.',
    );
  }

  Future<void> deleteEdition() async {
    final ok = await _confirm(
      context,
      icon: Icons.delete_forever_rounded,
      title: 'Eliminar edición',
      message:
          'Se borrará «${data!['title']}» con su agenda, sus gastos y su '
          'equipo. Esta acción no se puede deshacer.',
      action: 'Eliminar',
    );
    if (!ok) return;
    setState(() => busy = true);
    try {
      await widget.repo.deleteEdition(widget.editionId);
      if (!mounted) return;
      _snack(context, 'Edición eliminada.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        _snack(context, adminErrorMessage(e, 'No se pudo eliminar la edición.'));
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final archived = d?['archived_at'] != null;
    final blockers = [for (final b in (d?['delete_blockers'] as List? ?? const [])) '$b'];
    return FestivalDialog(
      icon: Icons.celebration_rounded,
      title: Text(d?['title'] as String? ?? 'Ficha de la edición'),
      content: SizedBox(
        width: 620,
        child: d == null
            ? _loadingOrError(error)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      archived
                          ? _tag('Archivada', const Color(0xFF8A5A00),
                              const Color(0xFFFFF1D6))
                          : _tag('Activa', AppColors.green, AppColors.mint),
                      Text(
                        '${d['venue'] ?? ''} · ${dateLabel(d['start_date'] as String)}'
                        ' – ${dateLabel(d['end_date'] as String)}',
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle),
                      ),
                    ],
                  ),
                  if ((d['description'] as String?)?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    Text(d['description'] as String),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _stat(Icons.event_note_rounded, '${d['activities_count']} actividades',
                          onTap: () => openItems(_Items.activities)),
                      _stat(Icons.folder_rounded, '${d['documents_count']} documentos',
                          onTap: () => openItems(_Items.documents)),
                      _stat(Icons.receipt_long_rounded,
                          '${d['expenses_count']} gastos · ${euro(_cents(d['expenses_total_cents']))}',
                          onTap: () => openItems(_Items.expenses)),
                      _stat(Icons.credit_card_rounded,
                          '${d['paid_count']} pagos Stripe · ${euro(_cents(d['paid_cents']))}',
                          onTap: () => openItems(_Items.payments)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _sectionTitle('Quién participa (${(d['members'] as List).length})'),
                  for (final raw in d['members'] as List)
                    _memberRow(Map<String, dynamic>.from(raw as Map), archived),
                  const SizedBox(height: 14),
                  _rulesBox(
                    blockers.isEmpty
                        ? 'Se puede eliminar: está archivada y no tiene documentos ni pagos de Stripe.'
                        : 'No se puede eliminar: ${blockers.join(' · ')}.',
                    ok: blockers.isEmpty,
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, changed),
          child: const Text('Cerrar'),
        ),
        if (d != null && !archived)
          OutlinedButton.icon(
            onPressed: busy ? null : editData,
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: const Text('Editar datos'),
          ),
        if (d != null)
          OutlinedButton.icon(
            onPressed: busy ? null : toggleArchive,
            icon: Icon(
              archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              size: 18,
            ),
            label: Text(archived ? 'Reactivar' : 'Archivar'),
          ),
        if (d != null && archived)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: busy || blockers.isNotEmpty ? null : deleteEdition,
            icon: const Icon(Icons.delete_forever_rounded, size: 18),
            label: const Text('Eliminar'),
          ),
      ],
    );
  }

  Widget _memberRow(Map<String, dynamic> member, bool archived) {
    final role = member['role'] as String? ?? 'reader';
    final isOwner = role == 'owner';
    final blockers = [for (final b in (member['remove_blockers'] as List? ?? const [])) '$b'];
    final share = _cents(member['share_cents']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          _initials(_name(member), muted: member['disabled'] == true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _name(member),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    _roleTag(role),
                    if (member['disabled'] == true)
                      _tag('Cuenta desactivada', AppColors.danger,
                          const Color(0xFFFBE3E1)),
                  ],
                ),
                Text(
                  '${member['email'] ?? ''}'
                  '${share > 0 ? ' · Le corresponde ${euro(share)}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.inkSubtitle),
                ),
              ],
            ),
          ),
          if (!isOwner)
            PopupMenuButton<String>(
              tooltip: 'Opciones del miembro',
              enabled: !busy,
              onSelected: (value) {
                if (value == 'remove') {
                  removeMember(member);
                } else {
                  changeRole(member, value);
                }
              },
              itemBuilder: (_) => [
                if (!archived && role != 'editor')
                  const PopupMenuItem(
                    value: 'editor',
                    child: Text('Cambiar a editor'),
                  ),
                if (!archived && role != 'reader')
                  const PopupMenuItem(
                    value: 'reader',
                    child: Text('Cambiar a lector'),
                  ),
                PopupMenuItem(
                  value: 'remove',
                  enabled: blockers.isEmpty,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.person_remove_rounded,
                      color: blockers.isEmpty ? AppColors.danger : null,
                    ),
                    title: const Text('Quitar de la edición'),
                    subtitle: blockers.isEmpty
                        ? null
                        : Text('No se puede: ${blockers.join(', ')}'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- cuenta

class _UserDetailDialog extends StatefulWidget {
  const _UserDetailDialog({required this.repo, required this.userId});

  final AdminRepository repo;
  final String userId;

  @override
  State<_UserDetailDialog> createState() => _UserDetailDialogState();
}

class _UserDetailDialogState extends State<_UserDetailDialog> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;
  bool changed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.repo.userDetail(widget.userId);
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) {
        setState(() => error = adminErrorMessage(e, 'No se pudo cargar la ficha.'));
      }
    }
  }

  Future<void> toggleDisabled() async {
    final disabled = data!['disabled'] == true;
    if (!disabled) {
      final ok = await _confirm(
        context,
        icon: Icons.block_rounded,
        title: 'Desactivar cuenta',
        message:
            '${_name(data!)} no podrá iniciar sesión y se cerrarán sus '
            'sesiones. Sus ediciones, gastos y pagos se conservan.',
        action: 'Desactivar',
      );
      if (!ok) return;
    }
    setState(() => busy = true);
    try {
      await widget.repo.setUserDisabled(widget.userId, disabled: !disabled);
      changed = true;
      if (!mounted) return;
      _snack(context, disabled ? 'Cuenta reactivada.' : 'Cuenta desactivada.');
      await load();
    } catch (e) {
      if (mounted) _snack(context, adminErrorMessage(e, 'No se pudo cambiar la cuenta.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteUser() async {
    final ok = await _confirm(
      context,
      icon: Icons.delete_forever_rounded,
      title: 'Eliminar cuenta',
      message:
          'Se borrará la cuenta de ${_name(data!)} (${data!['email']}). '
          'Esta acción no se puede deshacer.',
      action: 'Eliminar',
    );
    if (!ok) return;
    setState(() => busy = true);
    try {
      await widget.repo.deleteUser(widget.userId);
      if (!mounted) return;
      _snack(context, 'Cuenta eliminada.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        _snack(context, adminErrorMessage(e, 'No se pudo eliminar la cuenta.'));
        setState(() => busy = false);
      }
    }
  }

  Future<void> openEdition(String editionId) async {
    final edited = await showAdminEditionDetail(context, widget.repo, editionId);
    if (edited) {
      changed = true;
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final isAdmin = d?['is_superadmin'] == true;
    final disabled = d?['disabled'] == true;
    final blockers = [for (final b in (d?['delete_blockers'] as List? ?? const [])) '$b'];
    final memberships = (d?['memberships'] as List?) ?? const [];
    final format = DateFormat('d MMM yyyy, HH:mm', 'es_ES');
    String when(Object? v) {
      final date = v is String ? DateTime.tryParse(v)?.toLocal() : null;
      return date == null ? 'nunca' : format.format(date);
    }

    return FestivalDialog(
      icon: Icons.person_rounded,
      title: Text(d == null ? 'Ficha de la cuenta' : _name(d)),
      content: SizedBox(
        width: 580,
        child: d == null
            ? _loadingOrError(error)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${d['email']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      if (isAdmin)
                        _tag('Superadmin', AppColors.greenDeep, AppColors.mint),
                      if (disabled)
                        _tag('Desactivada', AppColors.danger, const Color(0xFFFBE3E1))
                      else if (d['confirmed'] != true)
                        _tag('Sin confirmar', const Color(0xFF8A5A00),
                            const Color(0xFFFFF1D6))
                      else
                        _tag('Confirmada', AppColors.green, AppColors.mint),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Registrada el ${when(d['created_at'])} · Último acceso: '
                    '${when(d['last_sign_in_at'])}',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.inkSubtitle),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _stat(Icons.receipt_long_rounded, '${d['expenses_paid']} gastos pagados'),
                      _stat(Icons.credit_card_rounded,
                          '${d['payments_count']} pagos Stripe · ${euro(_cents(d['payments_cents']))}'),
                      _stat(Icons.event_note_rounded, '${d['activities_count']} actividades creadas'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _sectionTitle('En qué ediciones participa (${memberships.length})'),
                  if (memberships.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'No participa en ninguna edición.',
                        style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle),
                      ),
                    ),
                  for (final raw in memberships)
                    _membershipRow(Map<String, dynamic>.from(raw as Map)),
                  const SizedBox(height: 14),
                  _rulesBox(
                    isAdmin
                        ? 'Las cuentas de superadministración no se pueden desactivar ni eliminar desde el panel.'
                        : blockers.isEmpty
                        ? 'Se puede eliminar: no tiene gastos, pagos ni actividades.'
                        : 'No se puede eliminar porque tiene historial (${blockers.join(' · ')}). '
                              'Desactívala: no podrá entrar y sus datos se conservan.',
                    ok: !isAdmin && blockers.isEmpty,
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, changed),
          child: const Text('Cerrar'),
        ),
        if (d != null && !isAdmin)
          OutlinedButton.icon(
            onPressed: busy ? null : toggleDisabled,
            icon: Icon(
              disabled ? Icons.lock_open_rounded : Icons.block_rounded,
              size: 18,
            ),
            label: Text(disabled ? 'Reactivar' : 'Desactivar'),
          ),
        if (d != null && !isAdmin)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: busy || blockers.isNotEmpty ? null : deleteUser,
            icon: const Icon(Icons.delete_forever_rounded, size: 18),
            label: const Text('Eliminar'),
          ),
      ],
    );
  }

  Widget _membershipRow(Map<String, dynamic> m) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: busy ? null : () => openEdition(m['edition_id'] as String),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Icon(
              m['archived'] == true
                  ? Icons.inventory_2_outlined
                  : Icons.celebration_rounded,
              color: m['archived'] == true ? AppColors.mustard : AppColors.green,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${m['title']}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ),
            _roleTag(m['role'] as String? ?? 'reader'),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: AppColors.inkSubtitle),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------- helpers

String? _required(String? v) =>
    v == null || v.trim().isEmpty ? 'Este campo es obligatorio.' : null;

int _cents(Object? value) => (value as num?)?.toInt() ?? 0;

String _name(Map<String, dynamic> row) {
  final name = (row['name'] as String?)?.trim();
  if (name != null && name.isNotEmpty) return name;
  final email = row['email'] as String? ?? '';
  return email.isEmpty ? 'Sin nombre' : email.split('@').first;
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

Future<bool> _confirm(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => FestivalDialog(
      icon: icon,
      danger: true,
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

Widget _loadingOrError(String? error) => Padding(
  padding: const EdgeInsets.all(24),
  child: Center(
    child: error == null
        ? const CircularProgressIndicator()
        : Text(error, style: const TextStyle(color: AppColors.danger)),
  ),
);

Widget _sectionTitle(String text) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Text(
    text,
    style: const TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w900,
      color: AppColors.ink,
    ),
  ),
);

Widget _tag(String text, Color color, Color background) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  decoration: BoxDecoration(
    color: background,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text(
    text,
    style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12),
  ),
);

Widget _roleTag(String role) => switch (role) {
  'owner' => _tag('Propietario', const Color(0xFF2F8051), const Color(0xFFE7F2DF)),
  'editor' => _tag('Editor', const Color(0xFF8A6A13), const Color(0xFFFFF1CC)),
  _ => _tag('Lector', const Color(0xFF6451A6), const Color(0xFFEDE5FA)),
};

Widget _stat(IconData icon, String text, {VoidCallback? onTap}) => Material(
  color: AppColors.field,
  borderRadius: BorderRadius.circular(12),
  child: InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: EdgeInsets.fromLTRB(10, 6, onTap == null ? 10 : 4, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.greenDeep),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
          if (onTap != null)
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.inkSubtitle,
            ),
        ],
      ),
    ),
  ),
);

Widget _rulesBox(String text, {required bool ok}) => Container(
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: ok ? AppColors.mint.withValues(alpha: 0.6) : const Color(0xFFF6F3EA),
    borderRadius: BorderRadius.circular(14),
  ),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        ok ? Icons.check_circle_outline_rounded : Icons.shield_outlined,
        size: 20,
        color: ok ? AppColors.greenDeep : AppColors.inkSubtitle,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(fontSize: 13, color: AppColors.ink, height: 1.35),
        ),
      ),
    ],
  ),
);

Widget _initials(String name, {bool muted = false}) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final text = parts.take(2).map((p) => p[0].toUpperCase()).join();
  return CircleAvatar(
    radius: 18,
    backgroundColor: muted ? const Color(0xFFEDF0EA) : AppColors.mint,
    child: Text(
      text.isEmpty ? '?' : text,
      style: TextStyle(
        fontWeight: FontWeight.w900,
        fontSize: 13,
        color: muted ? AppColors.inkSubtitle : AppColors.greenDeep,
      ),
    ),
  );
}

// ------------------------------------------------- listados (solo lectura)

enum _Items { activities, documents, expenses, payments }

const _expenseCategoryLabels = {
  'equipment_rental': 'Alquiler de equipo',
  'posters': 'Cartelería',
  'decoration': 'Decoración',
  'workshop_supplies': 'Material de taller',
  'vendor': 'Proveedor',
  'transport': 'Transporte',
  'food': 'Comida',
  'other': 'Otros',
};

/// Recibo en PDF de un pago de Stripe, igual que el que ve el miembro en
/// «Mis pagos». [all] son todos los pagos, para juntar los de la misma
/// persona y el mismo gasto en un solo recibo.
Future<void> downloadAdminReceipt(
  Map<String, dynamic> payment,
  List<Map<String, dynamic>> all,
) async {
  final related = all
      .where(
        (p) =>
            p['status'] == 'paid' &&
            p['expense_id'] == payment['expense_id'] &&
            p['user_id'] == payment['user_id'],
      )
      .toList();
  if (related.isEmpty) related.add(payment);
  final share = _cents(payment['share_cents']);
  final paidTotal = related.fold<int>(0, (sum, p) => sum + _cents(p['amount_cents']));
  await downloadExpenseReceipt(
    ExpenseReceiptData(
      receiptNumber: (related.first['id'] as String)
          .replaceAll('-', '')
          .substring(0, 8)
          .toUpperCase(),
      editionTitle: payment['edition_title'] as String? ?? 'Festival de Barrio',
      expenseTitle: payment['expense_title'] as String? ?? 'Gasto',
      category: payment['expense_category'] as String?,
      expenseDate: payment['expense_date'] as String?,
      memberName: payment['user_name'] as String? ?? 'Miembro',
      payerName: payment['payer_name'] as String? ?? 'Miembro',
      shareCents: share > 0 ? share : paidTotal,
      payments: [
        for (final p in related)
          ReceiptPayment(
            amountCents: _cents(p['amount_cents']),
            paidAt:
                DateTime.tryParse(p['paid_at'] as String? ?? '')?.toLocal() ??
                DateTime.now(),
            reference: p['payment_intent_id'] as String?,
          ),
      ],
    ),
  );
}

class _EditionItemsDialog extends StatefulWidget {
  const _EditionItemsDialog({
    required this.repo,
    required this.editionId,
    required this.editionTitle,
    required this.kind,
  });

  final AdminRepository repo;
  final String editionId;
  final String editionTitle;
  final _Items kind;

  @override
  State<_EditionItemsDialog> createState() => _EditionItemsDialogState();
}

class _EditionItemsDialogState extends State<_EditionItemsDialog> {
  List<Map<String, dynamic>>? rows;
  List<Map<String, dynamic>> allPayments = const [];
  String? error;
  String? busyId;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      List<Map<String, dynamic>> result;
      if (widget.kind == _Items.payments) {
        allPayments = await widget.repo.payments();
        result = allPayments
            .where(
              (p) => p['edition_id'] == widget.editionId && p['status'] == 'paid',
            )
            .toList();
      } else {
        final items = await widget.repo.editionItems(widget.editionId);
        final key = switch (widget.kind) {
          _Items.activities => 'activities',
          _Items.documents => 'documents',
          _ => 'expenses',
        };
        result = [
          for (final r in (items[key] as List? ?? const []))
            Map<String, dynamic>.from(r as Map),
        ];
      }
      if (mounted) setState(() => rows = result);
    } catch (e) {
      if (mounted) {
        setState(() => error = adminErrorMessage(e, 'No se pudo cargar el listado.'));
      }
    }
  }

  Future<void> receipt(Map<String, dynamic> payment) async {
    setState(() => busyId = payment['id'] as String?);
    try {
      await downloadAdminReceipt(payment, allPayments);
    } catch (e) {
      if (mounted) {
        _snack(context, adminErrorMessage(e, 'No se pudo crear el recibo.'));
      }
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  (IconData, String) get _header => switch (widget.kind) {
    _Items.activities => (Icons.event_note_rounded, 'Actividades'),
    _Items.documents => (Icons.folder_rounded, 'Documentos'),
    _Items.expenses => (Icons.receipt_long_rounded, 'Gastos'),
    _Items.payments => (Icons.credit_card_rounded, 'Pagos con Stripe'),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, title) = _header;
    final list = rows;
    return FestivalDialog(
      icon: icon,
      title: Text('$title · ${widget.editionTitle}'),
      content: SizedBox(
        width: 620,
        child: list == null
            ? _loadingOrError(error)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _rulesBox(
                    widget.kind == _Items.documents
                        ? 'Solo lectura. Por privacidad, la superadministración ve '
                              'los datos de los documentos pero no puede abrirlos.'
                        : 'Solo lectura: estos datos los gestionan los miembros '
                              'de la edición.',
                    ok: false,
                  ),
                  const SizedBox(height: 8),
                  if (list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No hay nada todavía.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSubtitle),
                      ),
                    ),
                  for (final row in list) _item(row),
                  if (widget.kind == _Items.expenses && list.isNotEmpty) ...[
                    const Divider(height: 20),
                    Text(
                      'Total: ${euro(list.fold<int>(0, (s, r) => s + _cents(r['amount_cents'])))}'
                      ' · Cobrado con Stripe: '
                      '${euro(list.fold<int>(0, (s, r) => s + _cents(r['paid_cents'])))}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Widget _item(Map<String, dynamic> r) => switch (widget.kind) {
    _Items.activities => _line(
      leading: const Icon(Icons.event_rounded, color: AppColors.greenDeep),
      title: '${r['title']}',
      subtitle: [
        dateLabel(r['date'] as String),
        if (r['start_time'] != null)
          '${_hm(r['start_time'])}'
              '${r['end_time'] != null ? '–${_hm(r['end_time'])}' : ''}',
        if ((r['location'] as String?)?.isNotEmpty == true) '${r['location']}',
        agendaCategoryLabels[r['category']] ?? '${r['category']}',
      ].join(' · '),
      extra: r['created_by_name'] == null ? null : 'Creada por ${r['created_by_name']}',
    ),
    _Items.documents => _line(
      leading: Icon(
        (r['mime_type'] as String? ?? '').contains('pdf')
            ? Icons.picture_as_pdf_rounded
            : (r['mime_type'] as String? ?? '').startsWith('image/')
            ? Icons.image_rounded
            : Icons.insert_drive_file_rounded,
        color: AppColors.greenDeep,
      ),
      title: '${r['title']}',
      subtitle: [
        _size(_cents(r['size_bytes'])),
        if (r['created_by_name'] != null) 'Subido por ${r['created_by_name']}',
        if (r['created_at'] is String)
          dateLabel((r['created_at'] as String).substring(0, 10)),
      ].join(' · '),
    ),
    _Items.expenses => _line(
      leading: ExpenseCategoryIcon(r['category'] as String?),
      title: '${r['title']}',
      subtitle: [
        dateLabel(r['date'] as String),
        _expenseCategoryLabels[r['category']] ?? 'Otros',
        'Pagó ${r['payer_name'] ?? 'alguien'}',
        'Repartido entre ${r['split_count']}',
      ].join(' · '),
      extra: _cents(r['paid_cents']) > 0
          ? 'Cobrado con Stripe: ${euro(_cents(r['paid_cents']))}'
          : null,
      trailing: Text(
        euro(_cents(r['amount_cents'])),
        style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.ink),
      ),
    ),
    _Items.payments => _line(
      leading: const Icon(Icons.credit_card_rounded, color: AppColors.greenDeep),
      title: '${r['user_name'] ?? r['user_email'] ?? 'Miembro'} · '
          '${euro(_cents(r['amount_cents']))}',
      subtitle: [
        '${r['expense_title'] ?? 'Gasto'}',
        if (r['paid_at'] is String)
          'Pagado el ${dateLabel((r['paid_at'] as String).substring(0, 10))}',
      ].join(' · '),
      trailing: TextButton.icon(
        onPressed: busyId == null ? () => receipt(r) : null,
        icon: busyId == r['id']
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.download_rounded, size: 18),
        label: const Text('Recibo'),
      ),
    ),
  };

  Widget _line({
    required Widget leading,
    required String title,
    required String subtitle,
    String? extra,
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        SizedBox(width: 32, child: Center(child: leading)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
              Text(
                subtitle,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: AppColors.inkSubtitle),
              ),
              if (extra != null)
                Text(
                  extra,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.greenDeep),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    ),
  );
}

String _hm(Object? time) {
  final t = '$time';
  return t.length >= 5 ? t.substring(0, 5) : t;
}

String _size(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}
