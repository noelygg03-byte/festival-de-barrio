import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_repository.dart';
import '../auth/avatar_repository.dart';
import '../../shared/edition_cover.dart';
import '../../shared/format.dart';
import '../../shared/design/tokens.dart';
import '../../shared/widgets/bunting.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/night_background.dart';
import '../../shared/widgets/festival_logo.dart';
import '../../shared/widgets/skeleton.dart';
import 'edition_countdown.dart';
import 'edition_header.dart' show HeaderIconButton;
import '../../shared/widgets/staggered_entrance.dart';
import 'edition_repository.dart';
import 'invitation_error.dart';
import 'edition_workspace.dart';

class EditionsPage extends StatefulWidget {
  const EditionsPage({super.key});
  @override
  State<EditionsPage> createState() => _EditionsPageState();
}

class _EditionsPageState extends State<EditionsPage> {
  final repo = EditionRepository(Supabase.instance.client);
  final authRepo = AuthRepository(Supabase.instance.client);
  bool archived = false, loading = true, actionBusy = false;
  List<Map<String, dynamic>> items = [];
  String? error;
  String? profileName;
  final avatarRepo = AvatarRepository(Supabase.instance.client);

  /// Foto de perfil (URL firmada); null muestra el icono de persona.
  String? avatarUrl;
  @override
  void initState() {
    super.initState();
    load();
    loadProfileName();
    loadAvatar();
  }

  Future<void> loadAvatar() async {
    try {
      final url = await avatarRepo.loadAvatarUrl();
      if (mounted) setState(() => avatarUrl = url);
    } catch (_) {
      // Sin foto se ve el icono de siempre.
    }
  }

  Future<void> loadProfileName() async {
    try {
      final name = await authRepo.loadDisplayName();
      if (mounted && name != null && name.trim().isNotEmpty) {
        setState(() => profileName = name.trim());
      }
    } catch (_) {
      // The auth metadata fallback keeps the page usable if profile loading fails.
    }
  }

  Future<void> signOut() async {
    try {
      await authRepo.signOut();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(authErrorMessage(error))));
      }
    }
  }

  String _profileDisplayName(User? user) {
    final storedName = profileName?.trim();
    if (storedName != null && storedName.isNotEmpty) return storedName;
    final metadataName = user?.userMetadata?['display_name'];
    if (metadataName is String && metadataName.trim().isNotEmpty) {
      return metadataName.trim();
    }
    return 'No disponible';
  }

  String? _associatedEditionName() {
    final activeEditions = items
        .where((edition) => edition['archived_at'] == null)
        .toList();
    if (activeEditions.length == 1) {
      return activeEditions.single['title'] as String?;
    }
    if (activeEditions.length > 1) return 'Varias ediciones asociadas';
    return null;
  }

  Future<void> showProfile() async {
    final user = Supabase.instance.client.auth.currentUser;
    final email = user?.email?.trim();
    final updatedName = await showDialog<String>(
      context: context,
      builder: (_) => ProfileDialog(
        name: _profileDisplayName(user),
        email: email == null || email.isEmpty ? 'No disponible' : email,
        editionName: _associatedEditionName(),
        onSave: authRepo.updateDisplayName,
        avatarUrl: avatarUrl,
        onPickAvatar: avatarRepo.pickAndUpload,
        onRemoveAvatar: avatarRepo.remove,
        onAvatarChanged: (url) {
          if (mounted) setState(() => avatarUrl = url);
        },
      ),
    );
    if (updatedName != null && mounted) {
      setState(() => profileName = updatedName);
    }
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final loadedItems = await repo.all(archived: archived);
      if (!mounted) return;
      items = loadedItems;
    } catch (e) {
      if (!mounted) return;
      error = 'No se pudieron cargar tus ediciones. Revisa tu conexión e inténtalo de nuevo.';
    }
    if (!mounted) return;
    setState(() => loading = false);
  }

  String? requiredValue(String? value) => value == null || value.trim().isEmpty
      ? 'Este campo es obligatorio.'
      : null;
  Future<void> acceptInvitation() async {
    if (actionBusy) return;
    final token = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.mail_outline_rounded,
        title: const Text('Aceptar invitación'),
        content: TextField(
          controller: token,
          decoration: const InputDecoration(labelText: 'Código de invitación'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
    if (accepted != true || token.text.trim().isEmpty) return;
    setState(() => actionBusy = true);
    try {
      await Supabase.instance.client.rpc(
        'accept_edition_invitation',
        params: {'p_token': token.text.trim()},
      );
      if (!mounted) return;
      setState(() => archived = false);
      await load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ya formas parte de la edición.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(invitationErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> create() async {
    if (actionBusy) return;
    final form = GlobalKey<FormState>();
    final title = TextEditingController(),
        venue = TextEditingController(),
        description = TextEditingController();
    var start = DateTime.now(),
        end = DateTime.now().add(const Duration(days: 2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => FestivalDialog(
          icon: Icons.celebration_rounded,
          title: const Text('Nueva edición'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                // Todo a lo ancho y con la misma separación, como el resto
                // de formularios.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del festival',
                    ),
                    validator: requiredValue,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: venue,
                    decoration: const InputDecoration(labelText: 'Recinto'),
                    validator: requiredValue,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: description,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: dialogContext,
                              initialDate: start,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (d != null) update(() => start = d);
                          },
                          icon: const Icon(Icons.calendar_month),
                          label: Text(
                            'Desde ${dateFormat.format(start)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: dialogContext,
                              initialDate: end.isBefore(start) ? start : end,
                              firstDate: start,
                              lastDate: DateTime(2100),
                            );
                            if (d != null) update(() => end = d);
                          },
                          icon: const Icon(Icons.event),
                          label: Text(
                            'Hasta ${dateFormat.format(end)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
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
              onPressed: () {
                if (form.currentState!.validate() && !end.isBefore(start)) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Crear edición'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => actionBusy = true);
    try {
      await repo.create(
        title: title.text.trim(),
        venue: venue.text.trim(),
        start: start,
        end: end,
        description: description.text.trim(),
      );
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo crear la edición. Revisa tu conexión e inténtalo de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> deleteEdition(Map<String, dynamic> item) async {
    if (actionBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.delete_outline_rounded,
        danger: true,
        title: const Text('Eliminar edición'),
        content: Text(
          '¿Eliminar permanentemente «${item['title']}»? '
          'Se borrarán también sus actividades y gastos. '
          'Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB3261E),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => actionBusy = true);
    try {
      await repo.deleteArchived(item['id'] as String);
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No se pudo eliminar la edición. Revisa tu conexión e inténtalo de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    final name =
        profileName ??
        (user?.userMetadata?['display_name'] as String?) ??
        user?.email?.split('@').first ??
        'Equipo';
    return Scaffold(
      backgroundColor: const Color(0xFFFFFCF4),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 640;
          final panelWidth = constraints.maxWidth;
          final panelHeight = constraints.maxHeight;
          return Center(
            child: SizedBox(
              width: panelWidth,
              height: panelHeight,
              child: Container(
                color: const Color(0xFFFFFCF4),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const NightBackground(),
                    Column(
                      children: [
                        _pageHeader(compact),
                        Expanded(
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                compact ? 12 : 28,
                                compact ? 12 : 18,
                                compact ? 12 : 28,
                                12,
                              ),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 1024,
                                        ),
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _welcomeCard(name, compact),
                                                SizedBox(
                                                  height: compact ? 12 : 16,
                                                ),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 8,
                                                  children: [
                                                    _filterButton(
                                                      label: 'Activas',
                                                      selected: !archived,
                                                      onTap: () {
                                                        setState(
                                                          () =>
                                                              archived = false,
                                                        );
                                                        load();
                                                      },
                                                    ),
                                                    _filterButton(
                                                      label: 'Archivadas',
                                                      selected: archived,
                                                      onTap: () {
                                                        setState(
                                                          () => archived = true,
                                                        );
                                                        load();
                                                      },
                                                    ),
                                                  ],
                                                ),
                                                SizedBox(
                                                  height: compact ? 12 : 14,
                                                ),
                                                if (loading)
                                                  SkeletonList(
                                                    count: 2,
                                                    leading: SkeletonLeading
                                                        .thumbnail,
                                                    thumbnailSize: compact
                                                        ? const Size(64, 72)
                                                        : const Size(120, 112),
                                                    trailing: false,
                                                  )
                                                else if (error != null)
                                                  empty(
                                                    Icons.cloud_off_outlined,
                                                    'No se pudieron cargar las ediciones',
                                                    error!,
                                                    problem: true,
                                                  )
                                                else if (items.isEmpty)
                                                  empty(
                                                    Icons.celebration_outlined,
                                                    archived
                                                        ? 'Aún no hay ediciones archivadas'
                                                        : 'Empieza por crear una edición',
                                                    'Añade fechas, recinto y después invita a tu equipo.',
                                                  )
                                                else
                                                  ...items.indexed.map(
                                                    (
                                                      entry,
                                                    ) => StaggeredEntrance(
                                                      key: ValueKey(
                                                        entry.$2['id'],
                                                      ),
                                                      index: entry.$1,
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              bottom: 8,
                                                            ),
                                                        child: _editionCard(
                                                          entry.$2,
                                                          compact,
                                                          archived: archived,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(height: 4),
                                                if (!archived)
                                                  // Mismo tamaño que «Añadir
                                                  // actividad»: píldora del ancho
                                                  // de su texto.
                                                  Center(
                                                    child: SizedBox(
                                                      height: compact ? 42 : 48,
                                                      child: FilledButton.icon(
                                                        onPressed: actionBusy
                                                            ? null
                                                            : create,
                                                        icon: Icon(
                                                          Icons.add_rounded,
                                                          size: compact
                                                              ? 20
                                                              : 22,
                                                        ),
                                                        label: const Text(
                                                          'Nueva edición',
                                                        ),
                                                        style: FilledButton.styleFrom(
                                                          backgroundColor:
                                                              const Color(
                                                                0xFF078B45,
                                                              ),
                                                          foregroundColor:
                                                              Colors.white,
                                                          textStyle: TextStyle(
                                                            fontSize: compact
                                                                ? 14
                                                                : 15,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                          padding:
                                                              EdgeInsets.symmetric(
                                                                horizontal:
                                                                    compact
                                                                    ? 26
                                                                    : 28,
                                                              ),
                                                          shape: RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  compact
                                                                      ? 21
                                                                      : 24,
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(height: 12),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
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
    );
  }

  /// Cabecera de la pantalla de inicio, con el mismo lenguaje que la de
  /// cada edición: banda verde a todo lo ancho con esquinas inferiores
  /// redondeadas, banderines y botones de cristal.
  Widget _pageHeader(bool compact) {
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
                  constraints: const BoxConstraints(maxWidth: 1080),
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
                              // Flexible: con letra grande se recorta en vez
                              // de salirse de la cabecera.
                              if (!compact)
                                Flexible(
                                  child: Text(
                                    'Tus ediciones',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.8,
                                      ),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (compact)
                          HeaderIconButton(
                            icon: Icons.mail_outline_rounded,
                            tooltip: 'Aceptar invitación',
                            onPressed: acceptInvitation,
                          )
                        else
                          Tooltip(
                            message: 'Aceptar invitación',
                            child: FilledButton.icon(
                              onPressed: acceptInvitation,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppColors.greenDeep,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                              ),
                              icon: const Icon(
                                Icons.mail_outline_rounded,
                                size: 20,
                              ),
                              label: const Text(
                                'Aceptar invitación',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        SizedBox(width: compact ? 6 : 10),
                        if (avatarUrl != null)
                          _AvatarHeaderButton(
                            url: avatarUrl!,
                            size: compact ? 36 : 42,
                            onPressed: showProfile,
                          )
                        else
                          HeaderIconButton(
                            icon: Icons.person_outline_rounded,
                            tooltip: 'Mi perfil',
                            onPressed: showProfile,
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

  Widget _welcomeCard(String name, bool compact) => Container(
    height: compact ? 112 : 124,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFFFFF5DF),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: compact ? 150 : 280,
          child: Image.asset(
            'assets/images/Mercado vecinal con música y color.png',
            fit: BoxFit.contain,
            alignment: Alignment.bottomRight,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFFFFF5DF),
                const Color(0xFFFFF5DF).withValues(alpha: 0.96),
                const Color(0xFFFFF5DF).withValues(alpha: 0),
              ],
              stops: const [0, 0.49, 1],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 26,
            vertical: compact ? 12 : 16,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: compact ? 0.6 : 0.64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hola, $name',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 18 : 28,
                      height: 1.08,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF10251D),
                    ),
                  ),
                  SizedBox(height: compact ? 2 : 8),
                  // Flexible: con letra grande, la frase se recorta en vez
                  // de salirse de la tarjeta (que tiene alto fijo).
                  Flexible(
                    child: Text(
                      'Todo listo para organizar un gran encuentro.',
                      maxLines: compact ? 3 : null,
                      overflow: compact
                          ? TextOverflow.ellipsis
                          : TextOverflow.fade,
                      style: TextStyle(
                        fontSize: compact ? 13 : 18,
                        height: compact ? 1.25 : 1.35,
                        color: const Color(0xFF172920),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _filterButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    final foreground = selected ? Colors.white : const Color(0xFF17251E);
    return Material(
      color: selected ? const Color(0xFF078B45) : const Color(0xFFFFFEFA),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minWidth: 0, minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: selected
                  ? const Color(0xFF078B45)
                  : const Color(0xFFD8DDD8),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22, color: foreground),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editionCard(
    Map<String, dynamic> item,
    bool compact, {
    required bool archived,
  }) {
    final role = (item['edition_members'] as List).first['role'] as String;
    final title = item['title'] as String;
    final start = DateTime.parse(item['start_date'] as String);
    final end = DateTime.parse(item['end_date'] as String);
    final sameMonth = start.year == end.year && start.month == end.month;
    final dateText = sameMonth
        ? '${DateFormat('d', 'es_ES').format(start)} – ${dateFormat.format(end)}'
        : '${dateFormat.format(start)} – ${dateFormat.format(end)}';
    final roleLabel = role == 'owner'
        ? 'Propietario'
        : role == 'editor'
        ? 'Editor'
        : 'Lector';
    final countdown = FairSchedule.tryOf(item)?.shortLabel(DateTime.now());
    final imageSize = compact ? 64.0 : 120.0;
    final imageHeight = compact ? 72.0 : 112.0;
    final iconSize = compact ? 15.0 : 20.0;
    final detailSize = compact ? 12.0 : 16.0;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      shadowColor: const Color(0x1A23352C),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          Navigator.of(context)
              .push(
                MaterialPageRoute(
                  builder: (_) => EditionWorkspace(edition: item, role: role),
                ),
              )
              .then((_) {
                if (mounted) load();
              });
        },
        child: Padding(
          padding: EdgeInsets.all(compact ? 10 : 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // La portada "vuela" hasta la cabecera al abrir la edición.
              Hero(
                tag: editionHeroTag(item),
                // Las ediciones con foto propia (Feria, MotoGP) la muestran;
                // el resto, el icono.
                child: editionCoverIsPhoto(item)
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          editionCoverAsset(item),
                          width: imageSize,
                          height: imageHeight,
                          fit: BoxFit.cover,
                          alignment: editionCoverAlignment(item),
                        ),
                      )
                    : Container(
                        width: imageSize,
                        height: imageHeight,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE7F7E9),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          Icons.festival_outlined,
                          size: compact ? 32 : 44,
                          color: Color(0xFF087F4E),
                        ),
                      ),
              ),
              SizedBox(width: compact ? 10 : 18),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 15 : 22,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF10251D),
                      ),
                    ),
                    SizedBox(height: compact ? 4 : 8),
                    _editionDetail(
                      Icons.calendar_today_outlined,
                      dateText,
                      iconSize,
                      detailSize,
                    ),
                    SizedBox(height: compact ? 3 : 6),
                    _editionDetail(
                      Icons.location_on_outlined,
                      item['venue'] as String,
                      iconSize,
                      detailSize,
                      maxLines: compact ? 2 : 3,
                    ),
                    SizedBox(height: compact ? 5 : 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 10 : 14,
                            vertical: compact ? 3 : 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD8F6CE),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            roleLabel,
                            style: TextStyle(
                              color: Color(0xFF078B35),
                              fontSize: compact ? 11 : 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        // "Faltan N días" / "En marcha" (sin cuenta atrás
                        // en las archivadas).
                        if (!archived && countdown != null)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 10 : 14,
                              vertical: compact ? 3 : 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1C9),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.hourglass_bottom_rounded,
                                  size: compact ? 12 : 15,
                                  color: const Color(0xFF8A5A00),
                                ),
                                const SizedBox(width: 4),
                                // Si la tarjeta es estrecha, se recorta con
                                // «…» en vez de salirse.
                                Flexible(
                                  child: Text(
                                    countdown,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: const Color(0xFF8A5A00),
                                      fontSize: compact ? 11 : 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: compact ? 2 : 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (archived && role == 'owner')
                    IconButton(
                      tooltip: 'Eliminar edición',
                      onPressed: actionBusy ? null : () => deleteEdition(item),
                      icon: const Icon(Icons.delete_outline_rounded),
                      color: const Color(0xFFB3261E),
                    ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: compact ? 30 : 34,
                    color: const Color(0xFF17251E),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editionDetail(
    IconData icon,
    String text,
    double iconSize,
    double fontSize, {
    int maxLines = 2,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: iconSize, color: const Color(0xFF17251E)),
      ),
      SizedBox(width: iconSize < 18 ? 5 : 8),
      Expanded(
        child: Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: fontSize,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF17251E),
          ),
        ),
      ),
    ],
  );

  Widget empty(
    IconData icon,
    String title,
    String subtitle, {
    bool problem = false,
  }) =>
      EmptyState(icon: icon, title: title, message: subtitle, problem: problem);
}

/// Botón «Mi perfil» de la cabecera cuando el usuario tiene foto: la foto en
/// un círculo del mismo tamaño que los demás botones.
class _AvatarHeaderButton extends StatelessWidget {
  const _AvatarHeaderButton({
    required this.url,
    required this.size,
    required this.onPressed,
  });

  final String url;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Mi perfil',
    child: Material(
      type: MaterialType.transparency,
      shape: CircleBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.6), width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Ink.image(
          image: NetworkImage(url),
          fit: BoxFit.cover,
          width: size,
          height: size,
        ),
      ),
    ),
  );
}

/// Diálogo «Mi perfil». Se abre desde el inicio y desde el menú lateral de
/// una edición en el ordenador.
class ProfileDialog extends StatefulWidget {
  const ProfileDialog({
    required this.name,
    required this.email,
    required this.editionName,
    required this.onSave,
    this.avatarUrl,
    this.onPickAvatar,
    this.onRemoveAvatar,
    this.onAvatarChanged,
    super.key,
  });

  final String name;
  final String email;
  final String? editionName;
  final Future<void> Function(String) onSave;

  /// Foto actual (URL firmada) o null para mostrar la inicial.
  final String? avatarUrl;

  /// Elige y sube una foto nueva; devuelve su URL o null si se cancela.
  final Future<String?> Function()? onPickAvatar;
  final Future<void> Function()? onRemoveAvatar;

  /// Avisa a quien abrió el diálogo de que la foto ha cambiado.
  final ValueChanged<String?>? onAvatarChanged;

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  late final TextEditingController nameController;
  bool saving = false;
  String? saveError;
  late String? avatarUrl = widget.avatarUrl;
  bool avatarBusy = false;
  String? avatarError;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: widget.name);
  }

  Future<void> _changeAvatar(Future<String?> Function() action) async {
    setState(() {
      avatarBusy = true;
      avatarError = null;
    });
    try {
      final previous = avatarUrl;
      final url = await action();
      if (!mounted) return;
      setState(() => avatarUrl = url);
      if (url != previous) widget.onAvatarChanged?.call(url);
    } catch (error) {
      if (mounted) setState(() => avatarError = avatarErrorMessage(error));
    } finally {
      if (mounted) setState(() => avatarBusy = false);
    }
  }

  Future<void> pickAvatar() async {
    final pick = widget.onPickAvatar;
    if (pick == null) return;
    // Cancelar el selector deja la foto que había.
    await _changeAvatar(() async => await pick() ?? avatarUrl);
  }

  Future<void> removeAvatar() async {
    final remove = widget.onRemoveAvatar;
    if (remove == null) return;
    await _changeAvatar(() async {
      await remove();
      return null;
    });
  }

  Widget _avatarCircle(String initial) {
    final fallback = Center(
      child: Text(
        initial,
        style: const TextStyle(
          color: AppColors.greenDeep,
          fontSize: 42,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
    return Container(
      width: 92,
      height: 92,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.mint,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: [
          BoxShadow(
            color: AppColors.greenDeep.withValues(alpha: 0.2),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (avatarUrl == null)
            fallback
          else
            Image.network(
              avatarUrl!,
              fit: BoxFit.cover,
              // Si la foto no carga, se ve la inicial.
              errorBuilder: (_, _, _) => fallback,
            ),
          if (avatarBusy)
            const ColoredBox(
              color: Color(0x66000000),
              child: Center(
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final updatedName = nameController.text.trim();
    if (updatedName.isEmpty || updatedName.length > 80) {
      setState(() {
        saveError = 'El nombre debe tener entre 1 y 80 caracteres.';
      });
      return;
    }

    setState(() {
      saving = true;
      saveError = null;
    });
    try {
      await widget.onSave(updatedName);
      if (mounted) Navigator.pop(context, updatedName);
    } catch (error) {
      if (mounted) {
        setState(() => saveError = authErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
  }) => InputDecoration(labelText: label, prefixIcon: Icon(icon));

  Widget _readOnlyField({
    required String label,
    required String value,
    required IconData icon,
  }) => TextFormField(
    initialValue: value,
    readOnly: true,
    decoration: _fieldDecoration(label: label, icon: icon),
  );

  Widget _editableNameField() => TextFormField(
    controller: nameController,
    readOnly: saving,
    maxLength: 80,
    onChanged: (_) => setState(() => saveError = null),
    decoration: _fieldDecoration(
      label: 'Nombre',
      icon: Icons.person_outline_rounded,
    ).copyWith(counterText: '', errorText: saveError),
  );

  @override
  Widget build(BuildContext context) {
    final name = nameController.text.trim().isEmpty
        ? widget.name
        : nameController.text.trim();
    final initial = name.isEmpty || name == 'No disponible'
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    final screenSize = MediaQuery.sizeOf(context);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: .16),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: screenSize.height * .9,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Banda verde con banderines; el avatar queda montado
              // sobre su borde inferior.
              SizedBox(
                height: 150,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 104,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.greenDeep, AppColors.green],
                        ),
                      ),
                    ),
                    const Positioned(
                      top: -4,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: AnimatedBunting(
                          flagCount: 11,
                          height: 18,
                          sag: 0.4,
                          opacity: 0.9,
                          swayCycles: 1,
                        ),
                      ),
                    ),
                    const Positioned(
                      left: 22,
                      top: 34,
                      child: Text(
                        'Mi perfil',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      top: 24,
                      child: IconButton(
                        tooltip: 'Cerrar perfil',
                        onPressed: saving ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                        color: Colors.white,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Center(
                        child: SizedBox(
                          width: 100,
                          height: 92,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: 4,
                                child: _avatarCircle(initial),
                              ),
                              if (widget.onPickAvatar != null)
                                Positioned(
                                  right: -4,
                                  bottom: 0,
                                  child: Material(
                                    color: AppColors.green,
                                    shape: const CircleBorder(
                                      side: BorderSide(
                                        color: Colors.white,
                                        width: 3,
                                      ),
                                    ),
                                    child: IconButton(
                                      tooltip: avatarUrl == null
                                          ? 'Poner foto'
                                          : 'Cambiar foto',
                                      onPressed: avatarBusy || saving
                                          ? null
                                          : pickAvatar,
                                      iconSize: 18,
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 36,
                                            height: 36,
                                          ),
                                      padding: EdgeInsets.zero,
                                      color: Colors.white,
                                      icon: const Icon(
                                        Icons.photo_camera_rounded,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 9),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF173B2A),
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF45574C),
                        fontSize: 14,
                      ),
                    ),
                    if (avatarUrl != null && widget.onRemoveAvatar != null)
                      TextButton.icon(
                        onPressed: avatarBusy || saving ? null : removeAvatar,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF8E1B1B),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Quitar foto'),
                      ),
                    if (avatarError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          avatarError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                    _editableNameField(),
                    const SizedBox(height: 12),
                    _readOnlyField(
                      label: 'Correo electrónico',
                      value: widget.email,
                      icon: Icons.mail_outline_rounded,
                    ),
                    const SizedBox(height: 12),
                    _readOnlyField(
                      label: 'Edición asociada',
                      value: widget.editionName ?? 'Sin edición seleccionada',
                      icon: Icons.event_outlined,
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: saving ? null : save,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF078B45),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: saving
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Guardar'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
