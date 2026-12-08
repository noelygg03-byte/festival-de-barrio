import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_repository.dart';
import '../auth/avatar_repository.dart';
import '../agenda/agenda_tab.dart';
import '../documents/documents_tab.dart';
import '../expenses/expenses_tab.dart';
import '../team/team_tab.dart';
import '../../shared/design/tokens.dart';
import '../../shared/widgets/festival_nav_bar.dart';
import '../../shared/widgets/festival_side_nav.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/night_background.dart';
import '../../shared/widgets/workspace_insets.dart';
import 'edition_header.dart';
import 'edition_repository.dart';
import 'editions_page.dart' show ProfileDialog;

import 'package:festival_de_barrio/shared/friendly_error.dart';

class EditionWorkspace extends StatefulWidget {
  const EditionWorkspace({
    required this.edition,
    required this.role,
    super.key,
  });
  final Map<String, dynamic> edition;
  final String role;
  @override
  State<EditionWorkspace> createState() => _EditionWorkspaceState();
}

class _EditionWorkspaceState extends State<EditionWorkspace>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int tab = 0;

  /// Anima la entrada de la pestaña al cambiar de destino.
  late final AnimationController _tabSwitch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  late final Animation<double> _tabFade = CurvedAnimation(
    parent: _tabSwitch,
    curve: Curves.easeOut,
  );
  late final Animation<Offset> _tabSlide = Tween<Offset>(
    begin: const Offset(0, 0.015),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _tabSwitch, curve: AppMotion.emphasized));
  bool busy = false;
  String agendaCategory = 'all';
  late String role = widget.role;
  late Map<String, dynamic> edition = Map<String, dynamic>.from(widget.edition);
  String get id => edition['id'] as String;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadProfileName();
    _loadAvatar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshRole();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabSwitch.dispose();
    _headerOffset.dispose();
    super.dispose();
  }

  static const _destinations = [
    FestivalNavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Inicio',
    ),
    FestivalNavItem(
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month_rounded,
      label: 'Agenda',
    ),
    FestivalNavItem(
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
      label: 'Gastos',
    ),
    FestivalNavItem(
      icon: Icons.folder_outlined,
      activeIcon: Icons.folder_rounded,
      label: 'Archivos',
    ),
    FestivalNavItem(
      icon: Icons.groups_outlined,
      activeIcon: Icons.groups_rounded,
      label: 'Equipo',
    ),
  ];

  static const _sections = [
    ('Agenda', Icons.calendar_month_rounded),
    ('Gastos y balance', Icons.receipt_long_rounded),
    ('Archivos', Icons.folder_rounded),
    ('Equipo', Icons.groups_rounded),
  ];

  /// Desplazamiento vertical de cada pestaña; la cabecera se encoge según
  /// el de la pestaña visible.
  final _tabOffsets = <int, double>{};
  final _headerOffset = ValueNotifier<double>(0);

  bool _onTabScroll(int index, ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _tabOffsets[index] = notification.metrics.pixels;
      if (index == tab) _headerOffset.value = notification.metrics.pixels;
    }
    return false;
  }

  /// "Inicio" (0) vuelve a la lista de ediciones; el resto son pestañas.
  int get _navigationIndex => tab + 1;

  void _selectNavigation(int index) {
    if (index == 0) {
      Navigator.maybePop(context);
    } else if (index - 1 != tab) {
      setState(() => tab = index - 1);
      _headerOffset.value = _tabOffsets[tab] ?? 0;
      if (!MediaQuery.disableAnimationsOf(context)) {
        _tabSwitch.forward(from: 0);
      }
    }
  }

  Future<void> _refreshRole() async {
    try {
      final row = await Supabase.instance.client
          .from('edition_members')
          .select('role')
          .eq('edition_id', id)
          .eq('user_id', Supabase.instance.client.auth.currentUser!.id)
          .maybeSingle();
      if (!mounted) return;
      if (row == null) {
        Navigator.pop(context);
        return;
      }
      final nextRole = row['role'] as String;
      if (nextRole != role) setState(() => role = nextRole);
    } catch (_) {}
  }

  Future<void> _editEdition() async {
    final form = GlobalKey<FormState>();
    final title = TextEditingController(
      text: edition['title'] as String? ?? '',
    );
    final venue = TextEditingController(
      text: edition['venue'] as String? ?? '',
    );
    final description = TextEditingController(
      text: edition['description'] as String? ?? '',
    );
    var start = DateTime.parse(edition['start_date'] as String);
    var end = DateTime.parse(edition['end_date'] as String);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => FestivalDialog(
          icon: Icons.edit_calendar_rounded,
          title: const Text('Editar edición'),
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
                    decoration: const InputDecoration(labelText: 'Título'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Este campo es obligatorio.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: venue,
                    decoration: const InputDecoration(labelText: 'Recinto'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Este campo es obligatorio.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          icon: const Icon(Icons.calendar_month),
                          label: Text(
                            'Desde ${start.day}/${start.month}/${start.year}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: dialogContext,
                              initialDate: start,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (selected != null) {
                              update(() => start = selected);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextButton.icon(
                          icon: const Icon(Icons.event),
                          label: Text(
                            'Hasta ${end.day}/${end.month}/${end.year}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () async {
                            final selected = await showDatePicker(
                              context: dialogContext,
                              initialDate: end.isBefore(start) ? start : end,
                              firstDate: start,
                              lastDate: DateTime(2100),
                            );
                            if (selected != null) update(() => end = selected);
                          },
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
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    setState(() => busy = true);
    try {
      await EditionRepository(Supabase.instance.client).update(
        id: id,
        title: title.text,
        venue: venue.text,
        start: start,
        end: end,
        description: description.text,
      );
      if (mounted) {
        setState(() {
          edition = {
            ...edition,
            'title': title.text.trim(),
            'venue': venue.text.trim(),
            'start_date': start.toIso8601String().substring(0, 10),
            'end_date': end.toIso8601String().substring(0, 10),
            'description': description.text.trim().isEmpty
                ? null
                : description.text.trim(),
          };
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                error,
                'No se pudo guardar la edición. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Nombre guardado tras abrir el perfil (para la inicial del menú).
  String? _profileName;

  String get _displayName {
    final stored = _profileName?.trim();
    if (stored != null && stored.isNotEmpty) return stored;
    final meta = Supabase
        .instance
        .client
        .auth
        .currentUser
        ?.userMetadata?['display_name'];
    return meta is String ? meta.trim() : '';
  }

  /// Nombre del perfil para la inicial del menú lateral (lectura, como en el
  /// inicio).
  Future<void> _loadProfileName() async {
    try {
      final name = await AuthRepository(Supabase.instance.client)
          .loadDisplayName();
      if (mounted && name != null && name.trim().isNotEmpty) {
        setState(() => _profileName = name.trim());
      }
    } catch (_) {
      // Sin conexión, la inicial sale del nombre o del correo de la sesión.
    }
  }

  late final _avatarRepo = AvatarRepository(Supabase.instance.client);

  /// Foto de perfil (URL firmada) para el menú lateral; null = inicial.
  String? _avatarUrl;

  Future<void> _loadAvatar() async {
    try {
      final url = await _avatarRepo.loadAvatarUrl();
      if (mounted) setState(() => _avatarUrl = url);
    } catch (_) {
      // Sin foto se ve la inicial.
    }
  }

  /// El mismo diálogo «Mi perfil» del inicio, abierto desde el menú lateral.
  Future<void> _showProfile() async {
    final authRepo = AuthRepository(Supabase.instance.client);
    try {
      final name = await authRepo.loadDisplayName();
      if (name != null && name.trim().isNotEmpty) _profileName = name.trim();
    } catch (_) {
      // Sin conexión se muestra el nombre que ya se conoce.
    }
    if (!mounted) return;
    final user = Supabase.instance.client.auth.currentUser;
    final email = user?.email?.trim();
    final updatedName = await showDialog<String>(
      context: context,
      builder: (_) => ProfileDialog(
        name: _displayName.isEmpty ? 'No disponible' : _displayName,
        email: email == null || email.isEmpty ? 'No disponible' : email,
        editionName: edition['title'] as String?,
        onSave: authRepo.updateDisplayName,
        avatarUrl: _avatarUrl,
        onPickAvatar: _avatarRepo.pickAndUpload,
        onRemoveAvatar: _avatarRepo.remove,
        onAvatarChanged: (url) {
          if (mounted) setState(() => _avatarUrl = url);
        },
      ),
    );
    if (mounted) {
      setState(() {
        if (updatedName != null) _profileName = updatedName;
      });
    }
  }

  Future<void> _signOut() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await AuthRepository(Supabase.instance.client).signOut();
      if (!mounted) return;
      // Se vuelve a la primera pantalla: allí el control de sesión ya muestra
      // el inicio de sesión y, al entrar otra vez, pasa solo a las ediciones.
      // (Si se abría un AuthPage suelto, quitaba ese control y al iniciar
      // sesión la app se quedaba en el formulario.)
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(authErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _handleMenuSelection(String value) async {
    if (value.startsWith('category:')) {
      setState(() => agendaCategory = value.substring('category:'.length));
      return;
    }
    if (value == 'edit_edition') {
      await _editEdition();
      return;
    }
    if (value == 'sign_out') {
      await _signOut();
      return;
    }
    if (busy) return;
    if (value == 'archive_festival_edition') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => FestivalDialog(
          icon: Icons.inventory_2_outlined,
          title: const Text('Archivar edición'),
          content: Text(
            '¿Archivar «${edition['title']}»? Los miembros podrán '
            'consultarla, pero no modificarla. Podrás reactivarla cuando '
            'quieras.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Archivar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => busy = true);
    try {
      await Supabase.instance.client.rpc(value, params: {'p_edition_id': id});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo completar la acción. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (sectionLabel, sectionIcon) = _sections[tab];
    final expandedHeader = EditionHeader.expandedHeightOf(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 900;
          // En el ordenador, menú lateral; las ventanas muy bajas usan la
          // barra inferior, como el móvil.
          final useRail = desktop && constraints.maxHeight >= 640;
          return Stack(
            fit: StackFit.expand,
            children: [
              // Un mismo fondo de noche para todas las pestañas.
              const NightBackground(),
              // Contenido: ocupa toda la pantalla y la cabecera y la barra
              // flotan encima; cada pestaña reserva ese espacio en su scroll.
              Positioned.fill(
                left: useRail ? FestivalSideNav.collapsedWidth + 32 : 0,
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: WorkspaceInsets(
                    top: expandedHeader + 8,
                    bottom: useRail ? 0 : FestivalNavBar.overlapOf(context),
                    child: OnNight(
                      child: FadeTransition(
                        opacity: _tabFade,
                        child: SlideTransition(
                          position: _tabSlide,
                          child: IndexedStack(
                            index: tab,
                            children:
                                [
                                  AgendaTab(
                                    edition: edition,
                                    role: role,
                                    selectedCategory: agendaCategory,
                                  ),
                                  ExpensesTab(edition: edition, role: role),
                                  DocumentsTab(edition: edition, role: role),
                                  TeamTab(edition: edition, role: role),
                                ].indexed.map((entry) {
                                  final (index, child) = entry;
                                  return NotificationListener<
                                    ScrollNotification
                                  >(
                                    onNotification: (n) =>
                                        _onTabScroll(index, n),
                                    child: child,
                                  );
                                }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: EditionHeader(
                  edition: edition,
                  sectionLabel: sectionLabel,
                  sectionIcon: sectionIcon,
                  scrollOffset: _headerOffset,
                  busy: busy,
                  onBack: () => Navigator.maybePop(context),
                  actions: _headerActions(),
                ),
              ),
              if (useRail)
                // El rail sigue el borde inferior de la cabecera.
                ValueListenableBuilder<double>(
                  valueListenable: _headerOffset,
                  builder: (context, offset, child) {
                    final headerHeight = (expandedHeader - offset).clamp(
                      EditionHeader.collapsedHeightOf(context),
                      expandedHeader,
                    );
                    return Positioned(
                      left: 16,
                      top: headerHeight + 16,
                      child: child!,
                    );
                  },
                  child: FestivalSideNav(
                    items: _destinations,
                    selectedIndex: _navigationIndex,
                    onSelected: _selectNavigation,
                    profileName: _profileInitialSource,
                    profileImageUrl: _avatarUrl,
                    onProfile: _showProfile,
                  ),
                )
              else
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.only(bottom: 12),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: _navigation(Axis.horizontal),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _headerActions() => [
    if (role == 'owner' && edition['archived_at'] == null)
      HeaderIconButton(
        tooltip: 'Editar edición',
        onPressed: busy ? null : _editEdition,
        icon: Icons.edit_outlined,
      ),
    if (role == 'owner')
      PopupMenuButton<String>(
        tooltip: 'Opciones de edición',
        onSelected: _handleMenuSelection,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: edition['archived_at'] == null
                ? 'archive_festival_edition'
                : 'reactivate_festival_edition',
            child: Text(
              edition['archived_at'] == null
                  ? 'Archivar edición'
                  : 'Reactivar edición',
            ),
          ),
        ],
        child: const HeaderGlassCircle(icon: Icons.more_vert_rounded),
      ),
    HeaderIconButton(
      tooltip: 'Cerrar sesión',
      onPressed: busy ? null : _signOut,
      icon: Icons.logout_rounded,
    ),
  ];

  Widget _navigation(Axis direction) => FestivalNavBar(
    direction: direction,
    items: _destinations,
    selectedIndex: _navigationIndex,
    onSelected: _selectNavigation,
    onProfile: _showProfile,
    profileName: _profileInitialSource,
    profileImageUrl: _avatarUrl,
  );

  /// Nombre (o, si no hay, correo) del que sale la inicial del perfil.
  String get _profileInitialSource => _displayName.isNotEmpty
      ? _displayName
      : Supabase.instance.client.auth.currentUser?.email ?? '';
}
