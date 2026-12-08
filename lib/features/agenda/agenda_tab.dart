import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/design/tokens.dart';
import '../../shared/format.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../editions/edition_countdown.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/workspace_insets.dart';
import 'agenda_cache.dart';
import 'agenda_permissions.dart';
import 'agenda_repository.dart';
import 'agenda_spaces_dialog.dart';
import 'agenda_sync_status.dart';
import 'hour_grid_picker.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

const agendaCategoryLabels = {
  'official_event': 'Acto oficial',
  'music': 'Música',
  'performance': 'Actuación',
  'equestrian': 'Ecuestre',
  'stalls': 'Casetas / puestos',
  'gastronomy': 'Gastronomía',
  'attractions': 'Atracciones',
  'special_day': 'Jornada especial',
  'workshop': 'Taller',
  'sound_check': 'Prueba de sonido',
  'setup': 'Montaje',
  'teardown': 'Desmontaje',
  'meeting': 'Reunión',
  'other': 'Otra',
};

const _categoryEmojis = {
  'official_event': '🎤',
  'music': '🎵',
  'performance': '🎭',
  'equestrian': '🐴',
  'stalls': '🎪',
  'gastronomy': '🍴',
  'attractions': '🎠',
  'special_day': '🎉',
  'workshop': '🛠️',
  'sound_check': '🔊',
  'setup': '🔧',
  'teardown': '🧹',
  'meeting': '👥',
  'other': '📌',
};

const _categoryColors = {
  'official_event': Color(0xFFFFF0BE),
  'music': Color(0xFFDDEEFF),
  'performance': Color(0xFFFFE1D2),
  'equestrian': Color(0xFFEADCC8),
  'stalls': Color(0xFFFFEBCF),
  'gastronomy': Color(0xFFFFE1D2),
  'attractions': Color(0xFFFFE4EF),
  'special_day': Color(0xFFEAE1FF),
  'workshop': Color(0xFFFFF0BE),
  'sound_check': Color(0xFFDDF5E0),
  'setup': Color(0xFFE4E2FF),
  'teardown': Color(0xFFDDF2F5),
  'meeting': Color(0xFFFFE4EF),
  'other': Color(0xFFFFEBCF),
};

class AgendaTab extends StatefulWidget {
  const AgendaTab({
    required this.edition,
    required this.role,
    this.initialRows,
    this.selectedCategory,
    super.key,
  });
  final Map<String, dynamic> edition;
  final String role;
  final List<Map<String, dynamic>>? initialRows;
  final String? selectedCategory;
  @override
  State<AgendaTab> createState() => _AgendaTabState();
}

class _AgendaTabState extends State<AgendaTab> with WidgetsBindingObserver {
  late final db = Supabase.instance.client;
  late final repo = AgendaRepository(db);
  final ScrollController _dateScrollController = ScrollController();
  final Map<int, GlobalKey> _dateItemKeys = {};

  /// En el móvil todo va un poco más compacto.
  bool get _phone => MediaQuery.sizeOf(context).width < 600;
  late final String id = widget.edition['id'] as String;
  RealtimeChannel? channel;
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  String? error;

  /// Copia de la agenda en el dispositivo, para consultarla sin conexión.
  /// Solo se crea al cargar de verdad (no en los tests con initialRows).
  late final cache = AgendaCache();

  /// Cuándo se descargó la agenda por última vez (null si nunca).
  DateTime? syncedAt;

  /// No se pudo descargar: se está viendo la copia guardada.
  bool offline = false;
  bool retrying = false;

  /// Espacios y recursos que pueden reservar las actividades.
  List<Map<String, dynamic>> spaces = [];
  List<Map<String, dynamic>> resources = [];
  late DateTime selectedDate;

  /// Categoría elegida con el filtro de la propia agenda.
  String? _pickedCategory;
  String get category => _pickedCategory ?? widget.selectedCategory ?? 'all';
  // Sin conexión no se puede guardar nada: se ocultan añadir y editar.
  bool get canEdit =>
      !offline &&
      AgendaPermissions.canEditActivities(
        role: widget.role,
        archived: widget.edition['archived_at'] != null,
      );
  bool canManage(Map<String, dynamic> activity) =>
      !offline &&
      AgendaPermissions.canManageActivity(
        role: widget.role,
        archived: widget.edition['archived_at'] != null,
        creatorId: activity['created_by'],
        currentUserId: db.auth.currentUser?.id,
      );
  DateTime get editionStart =>
      DateTime.parse(widget.edition['start_date'] as String);
  DateTime get editionEnd =>
      DateTime.parse(widget.edition['end_date'] as String);
  int get editionDayCount {
    final start = editionStart;
    final end = editionEnd;
    return DateTime.utc(
          end.year,
          end.month,
          end.day,
        ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
        1;
  }

  @override
  void initState() {
    super.initState();
    selectedDate = DateUtils.dateOnly(editionStart);
    WidgetsBinding.instance.addObserver(this);
    final initial = widget.initialRows;
    if (initial != null) {
      rows = initial;
      loading = false;
      return;
    }
    _restoreSaved();
    load();
    channel = db
        .channel('agenda-$id')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'activities',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'edition_id',
            value: id,
          ),
          callback: (_) => load(),
        )
        // Las reservas también se ven en directo.
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'activity_bookings',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'edition_id',
            value: id,
          ),
          callback: (_) => load(),
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            load();
          }
          // Al volver la conexión, el canal se suscribe otra vez: se
          // descarga la agenda y desaparece el aviso de «Sin conexión».
          if (status == RealtimeSubscribeStatus.subscribed && offline) {
            load();
          }
        });
  }

  /// Mientras llega la agenda del servidor, se enseña la guardada.
  Future<void> _restoreSaved() async {
    final userId = db.auth.currentUser?.id;
    if (userId == null) return;
    final saved = await cache.read(userId: userId, editionId: id);
    // Si ya llegó la del servidor (o ya se mostró la copia), no se pisa.
    if (saved == null || !mounted || syncedAt != null) return;
    setState(() {
      rows = saved.rows;
      syncedAt = saved.syncedAt;
      loading = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final current = channel;
    if (current != null) db.removeChannel(current);
    _dateScrollController.dispose();
    super.dispose();
  }

  void _shiftSelectedDate(int days) {
    final nextDate = DateUtils.dateOnly(selectedDate.add(Duration(days: days)));
    if (nextDate.isBefore(editionStart) || nextDate.isAfter(editionEnd)) return;

    setState(() => selectedDate = nextDate);
    final index = nextDate.difference(DateUtils.dateOnly(editionStart)).inDays;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _dateScrollController;
      if (!controller.hasClients) return;
      final dateContext = _dateItemKeys[index]?.currentContext;
      if (dateContext != null) {
        Scrollable.ensureVisible(
          dateContext,
          alignment: .5,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
        return;
      }

      final position = controller.position;
      final targetOffset = (index * 116.0 + 53 - position.viewportDimension / 2)
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      controller.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> load({bool manual = false}) async {
    if (widget.initialRows != null) return;
    if (manual && mounted) setState(() => retrying = true);
    try {
      final result = await repo.list(id);
      final now = DateTime.now();
      if (mounted) {
        setState(() {
          rows = result;
          loading = false;
          error = null;
          offline = false;
          retrying = false;
          syncedAt = now;
        });
      }
      _loadCatalog();
      final userId = db.auth.currentUser?.id;
      if (userId != null) {
        await cache.write(
          userId: userId,
          editionId: id,
          rows: result,
          syncedAt: now,
        );
      }
    } catch (e) {
      // Sin conexión: si hay una agenda guardada, se sigue viendo esa.
      CachedAgenda? saved;
      if (syncedAt == null) {
        final userId = db.auth.currentUser?.id;
        if (userId != null) {
          saved = await cache.read(userId: userId, editionId: id);
        }
      }
      if (mounted) {
        setState(() {
          loading = false;
          retrying = false;
          if (saved != null) {
            rows = saved.rows;
            syncedAt = saved.syncedAt;
          }
          if (syncedAt != null) {
            offline = true;
            error = null;
          } else {
            error = friendlyError(
              e,
              'Revisa tu conexión e inténtalo de nuevo.',
            );
          }
        });
      }
    }
  }

  /// Espacios y recursos de la edición, para el formulario de actividad.
  Future<void> _loadCatalog() async {
    try {
      final loadedSpaces = await repo.spaces(id);
      final loadedResources = await repo.resources(id);
      if (!mounted) return;
      setState(() {
        spaces = loadedSpaces;
        resources = loadedResources;
      });
    } catch (_) {
      // Sin catálogo, el formulario solo deja de ofrecer reservas.
    }
  }

  Future<void> _manageSpaces() async {
    await showSpacesAndResourcesDialog(
      context: context,
      repo: repo,
      editionId: id,
    );
    await _loadCatalog();
    await load();
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    final form = GlobalKey<FormState>();
    final title = TextEditingController(text: item?['title'] as String? ?? '');
    final location = TextEditingController(
      text: item?['location'] as String? ?? '',
    );
    final notes = TextEditingController(text: item?['notes'] as String? ?? '');
    var day =
        DateTime.tryParse(item?['activity_date'] as String? ?? '') ??
        editionStart;
    var start = _parseTime(item?['start_time'] as String? ?? '16:00');
    TimeOfDay? end = item?['end_time'] == null
        ? null
        : _parseTime(item!['end_time'] as String);
    var selectedCategory = item?['category'] as String? ?? 'sound_check';
    // Reservas actuales de la actividad (si ya existe).
    final currentSpace = item == null ? null : bookedSpace(item);
    String? spaceId = spaces.any((s) => s['id'] == currentSpace?.id)
        ? currentSpace?.id
        : null;
    final resourceIds = <String>{
      if (item != null)
        for (final r in bookedResources(item))
          if (resources.any((x) => x['id'] == r.id)) r.id,
    };
    var saving = false;
    String? saveError;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => FestivalDialog(
          icon: Icons.event_note_rounded,
          title: Text(item == null ? 'Nueva actividad' : 'Editar actividad'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  // Todos los campos a lo ancho y con la misma separación.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Título'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Indica un título.'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: selectedCategory,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Categoría'),
                      items: agendaCategoryLabels.entries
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
                      icon: const Icon(Icons.calendar_today),
                      label: Text(dateFormat.format(day)),
                      onPressed: () async {
                        final value = await showDatePicker(
                          context: dialogContext,
                          initialDate: day,
                          firstDate: editionStart,
                          lastDate: editionEnd,
                        );
                        if (value != null) update(() => day = value);
                      },
                    ),
                    const SizedBox(height: 10),
                    // Inicio y fin, uno al lado del otro.
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            icon: const Icon(Icons.schedule),
                            label: Text(
                              'Inicio ${_clock(start)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () async {
                              final value = await _pickTime(
                                dialogContext,
                                start,
                                title: 'Hora de inicio',
                              );
                              if (value != null) update(() => start = value);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextButton.icon(
                            icon: const Icon(Icons.schedule_outlined),
                            label: Text(
                              end == null
                                  ? 'Sin hora de fin'
                                  : 'Fin ${_clock(end!)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () async {
                              final value = await _pickTime(
                                dialogContext,
                                end ?? start,
                                title: 'Hora de fin',
                              );
                              if (value != null) update(() => end = value);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: location,
                      decoration: const InputDecoration(labelText: 'Ubicación'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notes,
                      decoration: const InputDecoration(labelText: 'Notas'),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Reservas',
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (spaces.isEmpty && resources.isEmpty)
                      const Text(
                        'Aún no hay espacios ni recursos. Créalos con el '
                        'botón «Espacios y recursos» de la Agenda.',
                        style: TextStyle(
                          color: AppColors.inkSoft,
                          fontSize: 13,
                        ),
                      ),
                    if (spaces.isNotEmpty)
                      DropdownButtonFormField<String?>(
                        initialValue: spaceId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Espacio'),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Sin espacio'),
                          ),
                          for (final space in spaces)
                            DropdownMenuItem<String?>(
                              value: space['id'] as String,
                              child: Text(space['name'] as String),
                            ),
                        ],
                        onChanged: (v) => update(() => spaceId = v),
                      ),
                    if (resources.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Recursos compartidos',
                        style: TextStyle(
                          color: AppColors.inkSoft,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final resource in resources)
                            FilterChip(
                              label: Text(resource['name'] as String),
                              selected: resourceIds.contains(resource['id']),
                              onSelected: (selected) => update(() {
                                if (selected) {
                                  resourceIds.add(resource['id'] as String);
                                } else {
                                  resourceIds.remove(resource['id']);
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    if ((spaceId != null || resourceIds.isNotEmpty) &&
                        end == null) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Para reservar, indica también la hora de fin.',
                        style: TextStyle(
                          color: Color(0xFF9A5B00),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // El aviso va fijo encima de los botones: se ve siempre al pulsar
          // Guardar, sin tener que bajar hasta el final del formulario.
          footer: saveError == null
              ? null
              : Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE9E5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5A79C)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.event_busy_rounded,
                          color: Color(0xFFC64F45),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            saveError!,
                            style: const TextStyle(
                              color: Color(0xFF7A2A22),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      if (end != null && _minutes(end!) <= _minutes(start)) {
                        update(
                          () => saveError = 'La hora de fin debe ser posterior a la de inicio.',
                        );
                        return;
                      }
                      if ((spaceId != null || resourceIds.isNotEmpty) &&
                          end == null) {
                        update(
                          () => saveError = 'Para reservar un espacio o un recurso, indica la hora de fin.',
                        );
                        return;
                      }
                      update(() {
                        saving = true;
                        saveError = null;
                      });
                      // Actividad y reservas en una sola operación: si algo
                      // choca, no se guarda nada y se explica aquí mismo,
                      // sin cerrar el formulario.
                      try {
                        await repo.save(
                          {
                            'edition_id': id,
                            'title': title.text.trim(),
                            'activity_date': day.toIso8601String().substring(
                              0,
                              10,
                            ),
                            'start_time': _time(start),
                            'end_time': end == null ? null : _time(end!),
                            'category': selectedCategory,
                            'location': location.text.trim().isEmpty
                                ? null
                                : location.text.trim(),
                            'notes': notes.text.trim().isEmpty
                                ? null
                                : notes.text.trim(),
                          },
                          id: item?['id'] as String?,
                          spaceId: spaceId,
                          resourceIds: resourceIds.toList(),
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (e) {
                        if (dialogContext.mounted) {
                          update(() {
                            saving = false;
                            saveError = agendaSaveErrorMessage(e);
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Guardando...' : 'Guardar'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await load();
  }

  /// Selector de hora en formato de 24 horas (13:00, no 1:00 PM): una
  /// cuadrícula con las horas y los minutos, sin reloj redondo.
  Future<TimeOfDay?> _pickTime(
    BuildContext context,
    TimeOfDay initial, {
    required String title,
  }) =>
      showHourGridPicker(context: context, initialTime: initial, title: title);

  /// Hora en formato de 24 horas: «13:00».
  String _clock(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  String _time(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}:00';
  TimeOfDay _parseTime(String value) => TimeOfDay(
    hour: int.tryParse(value.substring(0, 2)) ?? 16,
    minute: int.tryParse(value.substring(3, 5)) ?? 0,
  );
  int _minutes(TimeOfDay value) => value.hour * 60 + value.minute;

  @override
  Widget build(BuildContext context) {
    final filtered = category == 'all'
        ? rows
        : rows.where((a) => a['category'] == category).toList();
    final visibleActivities =
        filtered
            .where(
              (activity) => DateUtils.isSameDay(
                DateTime.parse(activity['activity_date'] as String),
                selectedDate,
              ),
            )
            .toList()
          ..sort(
            (first, second) => (first['start_time'] as String).compareTo(
              second['start_time'] as String,
            ),
          );
    // El fondo (noche de feria) lo pone el espacio de la edición.
    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth >= 900 ? 32.0 : 16.0;
            return Center(
              child: ConstrainedBox(
                // 900 de contenido más el margen lateral, igual que Gastos,
                // Archivos y Equipo.
                constraints: BoxConstraints(
                  maxWidth: 900 + 2 * horizontalPadding,
                ),
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        16 + WorkspaceInsets.topOf(context),
                        horizontalPadding,
                        28,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          // Dentro de la edición: cuenta atrás hasta la feria.
                          if (WorkspaceInsets.hasHeader(context)) ...[
                            EditionCountdownCard(edition: widget.edition),
                            SizedBox(height: _phone ? 12 : 18),
                          ],
                          if (syncedAt != null) ...[
                            AgendaSyncStatus(
                              syncedAt: syncedAt!,
                              offline: offline,
                              retrying: retrying,
                              onRetry: () => load(manual: true),
                            ),
                            SizedBox(height: _phone ? 10 : 14),
                          ],
                          if (!loading && error == null && rows.isNotEmpty) ...[
                            _buildCategoryFilter(),
                            SizedBox(height: _phone ? 10 : 14),
                          ],
                          _buildDateSelector(),
                          SizedBox(height: _phone ? 14 : 20),
                          if (loading)
                            const SkeletonList(count: 3)
                          else if (error != null)
                            EmptyState(
                              icon: Icons.cloud_off_rounded,
                              title: 'No se pudo cargar la agenda.',
                              message: '$error',
                              problem: true,
                            )
                          else if (visibleActivities.isEmpty)
                            EmptyState(
                              icon: Icons.event_available_rounded,
                              title: category == 'all'
                                  ? 'No hay actividades el ${dateFormat.format(selectedDate)}.'
                                  : 'No hay actividades de esta categoría el ${dateFormat.format(selectedDate)}.',
                              message: canEdit
                                  ? 'Añade la primera con el botón de abajo.'
                                  : 'Prueba con otro día del programa.',
                            ),
                        ]),
                      ),
                    ),
                    if (!loading &&
                        error == null &&
                        visibleActivities.isNotEmpty)
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            // La clave por actividad hace que la cascada se
                            // repita al cambiar de día.
                            (context, index) => StaggeredEntrance(
                              key: ValueKey(
                                visibleActivities[index]['id'] ?? index,
                              ),
                              index: index,
                              child: _buildTimelineItem(
                                visibleActivities[index],
                                isLast: index == visibleActivities.length - 1,
                              ),
                            ),
                            childCount: visibleActivities.length,
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          20,
                          horizontalPadding,
                          36 + WorkspaceInsets.bottomOf(context),
                        ),
                        child: canEdit
                            ? Center(
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    // Píldora del ancho de su texto: 42 de alto
                                    // en el móvil y 48 en pantallas grandes
                                    // (la misma medida que el resto de botones).
                                    SizedBox(
                                      height: _phone ? 42 : 48,
                                      child: FilledButton.icon(
                                        onPressed: () => edit(),
                                        icon: Icon(
                                          Icons.add_rounded,
                                          size: _phone ? 20 : 22,
                                        ),
                                        label: Text(
                                          'Añadir actividad',
                                          style: TextStyle(
                                            fontSize: _phone ? 14 : 15,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF388A4A,
                                          ),
                                          foregroundColor: Colors.white,
                                          padding: EdgeInsets.symmetric(
                                            horizontal: _phone ? 26 : 28,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              _phone ? 21 : 24,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Espacios y recursos que pueden reservar
                                    // las actividades.
                                    SizedBox(
                                      height: _phone ? 42 : 48,
                                      child: OutlinedButton.icon(
                                        onPressed: _manageSpaces,
                                        icon: Icon(
                                          Icons.meeting_room_outlined,
                                          size: _phone ? 20 : 22,
                                        ),
                                        label: Text(
                                          'Espacios y recursos',
                                          style: TextStyle(
                                            fontSize: _phone ? 14 : 15,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppColors.onNight,
                                          side: BorderSide(
                                            color: AppColors.onNight.withValues(
                                              alpha: 0.6,
                                            ),
                                            width: 1.4,
                                          ),
                                          padding: EdgeInsets.symmetric(
                                            horizontal: _phone ? 26 : 28,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              _phone ? 21 : 24,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  /// Filtro por categoría: «Todas» y un desplegable con las categorías que
  /// tienen actividades en esta edición.
  Widget _buildCategoryFilter() {
    final present = {for (final a in rows) a['category'] as String?}
      ..remove(null);
    final options = agendaCategoryLabels.entries
        .where((entry) => present.contains(entry.key))
        .toList();
    final label = category == 'all'
        ? 'Categoría'
        : (agendaCategoryLabels[category] ?? 'Categoría');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _categoryChip(
            label: 'Todas',
            selected: category == 'all',
            onTap: () => setState(() => _pickedCategory = 'all'),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Filtrar por categoría',
            initialValue: category,
            onSelected: (value) => setState(() => _pickedCategory = value),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'all',
                child: Text('Todas las categorías'),
              ),
              for (final entry in options)
                PopupMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            child: _categoryChip(
              label: label,
              selected: category != 'all',
              icon: Icons.filter_list_rounded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryChip({
    required String label,
    required bool selected,
    VoidCallback? onTap,
    IconData? icon,
  }) {
    final foreground = selected ? Colors.white : AppColors.ink;
    final content = AnimatedContainer(
      duration: AppMotion.fast,
      padding: _phone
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
            Icon(icon, size: _phone ? 15 : 17, color: foreground),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: _phone ? 12.5 : 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (icon != null) ...[
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: _phone ? 18 : 20,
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

  Widget _buildDateSelector() => SizedBox(
    height: _phone ? 64 : 84,
    child: Row(
      children: [
        IconButton(
          tooltip: 'Día anterior',
          onPressed: DateUtils.isSameDay(selectedDate, editionStart)
              ? null
              : () => _shiftSelectedDate(-1),
          color: AppColors.onNight,
          disabledColor: AppColors.onNightSoft.withValues(alpha: 0.3),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: ListView.separated(
            controller: _dateScrollController,
            scrollDirection: Axis.horizontal,
            itemCount: editionDayCount,
            separatorBuilder: (_, _) => SizedBox(width: _phone ? 8 : 10),
            itemBuilder: (context, index) {
              final day = DateUtils.dateOnly(
                editionStart.add(Duration(days: index)),
              );
              final selected = DateUtils.isSameDay(day, selectedDate);
              final dateKey = _dateItemKeys.putIfAbsent(index, GlobalKey.new);
              return Semantics(
                button: true,
                selected: selected,
                label: _fullDateLabel(day),
                child: Material(
                  key: dateKey,
                  color: selected ? const Color(0xFF388A4A) : Colors.white,
                  borderRadius: BorderRadius.circular(_phone ? 16 : 20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(_phone ? 16 : 20),
                    onTap: () => setState(() => selectedDate = day),
                    child: Container(
                      width: _phone ? 82 : 106,
                      height: _phone ? 64 : 84,
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: _phone ? 6 : 8,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_phone ? 16 : 20),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF388A4A)
                              : const Color(0xFFE7E0D2),
                        ),
                      ),
                      // Si el texto no cabe (letra grande del sistema), se
                      // reduce en vez de desbordar la casilla.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _weekdayLabel(day),
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF62665C),
                                fontSize: _phone ? 11 : 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: _phone ? 2 : 3),
                            Text(
                              '${day.day} ${_monthLabel(day)}',
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF30352D),
                                fontSize: _phone ? 13.5 : 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        IconButton(
          tooltip: 'Día siguiente',
          onPressed: DateUtils.isSameDay(selectedDate, editionEnd)
              ? null
              : () => _shiftSelectedDate(1),
          color: AppColors.onNight,
          disabledColor: AppColors.onNightSoft.withValues(alpha: 0.3),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    ),
  );

  /// Espacio y recursos reservados, como pastillas pequeñas.
  List<Widget> _bookingChips(Map<String, dynamic> activity) {
    final space = bookedSpace(activity);
    final booked = bookedResources(activity);
    if (space == null && booked.isEmpty) return const [];
    Widget chip(IconData icon, String label, Color color, Color background) =>
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: _phone ? 7 : 8,
            vertical: _phone ? 2 : 3,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: _phone ? 12 : 13, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: _phone ? 10.5 : 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        );
    return [
      SizedBox(height: _phone ? 5 : 7),
      Wrap(
        spacing: 5,
        runSpacing: 4,
        children: [
          if (space != null)
            chip(
              Icons.meeting_room_outlined,
              space.name,
              AppColors.greenDeep,
              const Color(0xFFE3F4E5),
            ),
          for (final resource in booked)
            chip(
              Icons.inventory_2_outlined,
              resource.name,
              const Color(0xFF7A4B0F),
              const Color(0xFFFFEFD2),
            ),
        ],
      ),
    ];
  }

  Widget _buildTimelineItem(
    Map<String, dynamic> activity, {
    required bool isLast,
  }) {
    final time = (activity['start_time'] as String).substring(0, 5);
    final categoryKey = activity['category'] as String? ?? 'other';
    final location = activity['location'] as String?;
    final endTime = activity['end_time'] as String?;
    final timeWidth = _phone ? 46.0 : 58.0;
    final dotColumnWidth = _phone ? 20.0 : 24.0;
    final dotTop = _phone ? 12.0 : 18.0;
    final dotSize = _phone ? 10.0 : 13.0;
    // La tarjeta marca el alto de la fila y la línea del timeline se dibuja
    // detrás, hasta el final de la fila. (Antes se usaba IntrinsicHeight,
    // que calcula el alto por adelantado y a veces se quedaba 1 px corto.)
    return Stack(
      children: [
        if (!isLast)
          Positioned(
            left: timeWidth + dotColumnWidth / 2 - 1,
            top: dotTop + dotSize + 3,
            bottom: 0,
            width: 2,
            child: ColoredBox(
              color: AppColors.onNightSoft.withValues(alpha: 0.35),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: timeWidth,
              child: Padding(
                padding: EdgeInsets.only(top: _phone ? 10 : 18),
                child: Text(
                  time,
                  style: TextStyle(
                    color: AppColors.mustard,
                    fontSize: _phone ? 11.5 : 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: dotColumnWidth,
              child: Column(
                children: [
                  SizedBox(height: dotTop),
                  Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: AppColors.mustard,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.mustard.withValues(alpha: 0.55),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: _phone ? 8 : 14),
                child: Card(
                  margin: EdgeInsets.zero,
                  elevation: 1,
                  shadowColor: const Color(0x1A352B18),
                  color: const Color(0xFDFEFCF6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(_phone ? 14 : 20),
                    side: const BorderSide(color: Color(0xFFECE5D8)),
                  ),
                  child: Padding(
                    padding: _phone
                        ? const EdgeInsets.fromLTRB(9, 7, 0, 7)
                        : const EdgeInsets.fromLTRB(13, 14, 8, 14),
                    child: Row(
                      children: [
                        Container(
                          width: _phone ? 34 : 48,
                          height: _phone ? 34 : 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                                _categoryColors[categoryKey] ??
                                _categoryColors['other'],
                            borderRadius: BorderRadius.circular(
                              _phone ? 11 : 16,
                            ),
                          ),
                          child: Text(
                            _categoryEmojis[categoryKey] ?? '🎉',
                            style: TextStyle(fontSize: _phone ? 16 : 23),
                          ),
                        ),
                        SizedBox(width: _phone ? 9 : 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                activity['title'] as String,
                                style: TextStyle(
                                  color: const Color(0xFF292D27),
                                  fontSize: _phone ? 13.5 : 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: _phone ? 2 : 5),
                              Text(
                                location?.isNotEmpty == true
                                    ? '📍 $location'
                                    : agendaCategoryLabels[categoryKey] ??
                                          'Actividad',
                                style: TextStyle(
                                  color: const Color(0xFF4A4E46),
                                  fontSize: _phone ? 11 : 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (endTime != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  'Hasta ${endTime.substring(0, 5)}',
                                  style: TextStyle(
                                    color: const Color(0xFF4A4E46),
                                    fontSize: _phone ? 11 : 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              ..._bookingChips(activity),
                            ],
                          ),
                        ),
                        if (canManage(activity))
                          PopupMenuButton<String>(
                            tooltip: 'Opciones de actividad',
                            // En el móvil, los tres puntos más discretos y
                            // estrechos para dejar sitio al texto.
                            // Gris oscuro, como los de Equipo y Gastos: el
                            // color heredado era demasiado claro sobre blanco.
                            icon: Icon(
                              Icons.more_vert_rounded,
                              size: _phone ? 19 : 22,
                              color: const Color(0xFF667268),
                            ),
                            style: _phone
                                ? IconButton.styleFrom(
                                    minimumSize: const Size(36, 36),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  )
                                : null,
                            onSelected: (value) async {
                              if (value == 'edit') {
                                await edit(activity);
                              } else {
                                try {
                                  await repo.delete(activity['id'] as String);
                                  await load();
                                } catch (e) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          friendlyError(
                                            e,
                                            'No se pudo eliminar la actividad. Inténtalo de nuevo.',
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Editar'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Eliminar'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _weekdayLabel(DateTime day) =>
      const ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'][day.weekday - 1];

  String _monthLabel(DateTime day) => const [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ][day.month - 1];

  String _fullDateLabel(DateTime day) =>
      '${_weekdayLabel(day)}, ${day.day} ${_monthLabel(day)}';
}
