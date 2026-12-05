import 'package:flutter/material.dart';

import '../../shared/design/tokens.dart';
import '../../shared/widgets/festival_dialog.dart';
import 'agenda_repository.dart';

/// Ventana para crear y borrar los espacios (salas, carpas…) y los recursos
/// compartidos (proyector, mesa de sonido…) que pueden reservar las
/// actividades de la edición.
Future<void> showSpacesAndResourcesDialog({
  required BuildContext context,
  required AgendaRepository repo,
  required String editionId,
}) => showDialog<void>(
  context: context,
  builder: (_) => _SpacesAndResourcesDialog(repo: repo, editionId: editionId),
);

class _SpacesAndResourcesDialog extends StatefulWidget {
  const _SpacesAndResourcesDialog({
    required this.repo,
    required this.editionId,
  });

  final AgendaRepository repo;
  final String editionId;

  @override
  State<_SpacesAndResourcesDialog> createState() =>
      _SpacesAndResourcesDialogState();
}

class _SpacesAndResourcesDialogState extends State<_SpacesAndResourcesDialog> {
  final _spaceName = TextEditingController();
  final _resourceName = TextEditingController();
  List<Map<String, dynamic>> _spaces = [];
  List<Map<String, dynamic>> _resources = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _spaceName.dispose();
    _resourceName.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final spaces = await widget.repo.spaces(widget.editionId);
      final resources = await widget.repo.resources(widget.editionId);
      if (!mounted) return;
      setState(() {
        _spaces = spaces;
        _resources = resources;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudieron cargar los espacios y recursos.';
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = agendaSaveErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add({required bool space}) async {
    final controller = space ? _spaceName : _resourceName;
    final name = controller.text.trim();
    if (name.isEmpty) return;
    await _run(() async {
      if (space) {
        await widget.repo.addSpace(widget.editionId, name);
      } else {
        await widget.repo.addResource(widget.editionId, name);
      }
      controller.clear();
    });
  }

  Future<void> _delete(Map<String, dynamic> item, {required bool space}) async {
    final name = item['name'] as String? ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.delete_outline_rounded,
        title: Text(space ? 'Borrar espacio' : 'Borrar recurso'),
        content: Text(
          '¿Borrar «$name»? Las actividades que lo tenían reservado '
          'se quedan sin esa reserva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final id = item['id'] as String;
    await _run(
      () =>
          space ? widget.repo.deleteSpace(id) : widget.repo.deleteResource(id),
    );
  }

  Widget _section({
    required String title,
    required String hint,
    required IconData icon,
    required List<Map<String, dynamic>> items,
    required TextEditingController controller,
    required bool space,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 6),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              space ? 'Todavía no hay espacios.' : 'Todavía no hay recursos.',
              style: const TextStyle(color: AppColors.inkSoft, fontSize: 13),
            ),
          ),
        for (final item in items)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: AppColors.greenDeep, size: 20),
            title: Text(
              item['name'] as String? ?? '',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: IconButton(
              tooltip: 'Borrar',
              onPressed: _busy ? null : () => _delete(item, space: space),
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFF667268),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: hint, counterText: ''),
                onSubmitted: (_) => _add(space: space),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: space ? 'Añadir espacio' : 'Añadir recurso',
              onPressed: _busy ? null : () => _add(space: space),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.greenDeep,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FestivalDialog(
      icon: Icons.meeting_room_outlined,
      title: const Text('Espacios y recursos'),
      content: SizedBox(
        width: 440,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Las actividades pueden reservar un espacio y varios '
                    'recursos. Nadie más podrá reservarlos a la misma hora.',
                    style: TextStyle(color: AppColors.inkSoft, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  _section(
                    title: 'Espacios',
                    hint: 'Nuevo espacio (p. ej. Sala 1)',
                    icon: Icons.meeting_room_outlined,
                    items: _spaces,
                    controller: _spaceName,
                    space: true,
                  ),
                  const SizedBox(height: 18),
                  _section(
                    title: 'Recursos compartidos',
                    hint: 'Nuevo recurso (p. ej. Proyector)',
                    icon: Icons.inventory_2_outlined,
                    items: _resources,
                    controller: _resourceName,
                    space: false,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hecho'),
        ),
      ],
    );
  }
}
