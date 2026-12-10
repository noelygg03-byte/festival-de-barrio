import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../../shared/design/tokens.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/disabled_members.dart';
import '../../shared/widgets/workspace_insets.dart';
import 'invitation_created_page.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

class TeamTab extends StatefulWidget {
  const TeamTab({required this.edition, required this.role, super.key});
  final Map<String, dynamic> edition;
  final String role;
  @override
  State<TeamTab> createState() => _TeamTabState();
}

class _TeamTabState extends State<TeamTab> {
  /// En el móvil todo va algo más compacto, como en Agenda y Gastos.
  bool get _phone => MediaQuery.sizeOf(context).width < 600;

  /// En el móvil las tarjetas de miembros e invitaciones llevan un poco de
  /// aire a los lados. En pantallas grandes ocupan el ancho de la sección,
  /// centrada con el mismo ancho que las demás pestañas (ver [build]).
  Widget _narrowCard(Widget card) => _phone
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: card,
        )
      : card;

  late final db = Supabase.instance.client;
  late final String id = widget.edition['id'];
  List<Map<String, dynamic>> members = [], invites = [];
  bool loading = true;
  bool actionBusy = false;
  bool get owner =>
      widget.role == 'owner' && widget.edition['archived_at'] == null;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (mounted) setState(() => loading = true);
    try {
      final m = await db
          .from('edition_members')
          .select('user_id,role')
          .eq('edition_id', id);
      final ids = m.map((row) => row['user_id'] as String).toList();
      final profiles = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await db
                  .from('profiles')
                  .select('id,display_name')
                  .inFilter('id', ids),
            );
      final names = {
        for (final profile in profiles) profile['id']: profile['display_name'],
      };
      final disabled = await loadDisabledMembers(db, id);
      List<Map<String, dynamic>> i = [];
      // RLS intentionally exposes invitation details only to the owner.
      // Members still need the member list even when this query is forbidden.
      if (widget.role == 'owner') {
        final invitationRows = await db
            .from('edition_invitations')
            .select()
            .eq('edition_id', id)
            .order('created_at', ascending: false);
        i = List<Map<String, dynamic>>.from(invitationRows);
      }
      if (mounted) {
        setState(() {
          members = List<Map<String, dynamic>>.from(m)
              .map(
                (member) => {
                  ...member,
                  'display_name': names[member['user_id']],
                  'disabled': disabled.contains(member['user_id']),
                },
              )
              .toList();
          invites = i;
          loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                error,
                'No se pudo cargar el equipo. Revisa tu conexión e inténtalo '
                'de nuevo.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> invite() async {
    final form = GlobalKey<FormState>();
    final email = TextEditingController();
    var role = 'editor';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, update) => FestivalDialog(
          icon: Icons.person_add_alt_1_rounded,
          title: const Text('Invitar a una persona'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: email,
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                  ),
                  validator: (v) => v == null || !v.contains('@')
                      ? 'Escribe un correo válido.'
                      : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Permiso'),
                  items: const [
                    DropdownMenuItem(
                      value: 'editor',
                      child: Text('Editor · puede colaborar'),
                    ),
                    DropdownMenuItem(
                      value: 'reader',
                      child: Text('Lector · solo consulta'),
                    ),
                  ],
                  onChanged: (v) => update(() => role = v!),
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
              child: const Text('Crear invitación'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true) return;
    if (actionBusy) return;
    setState(() => actionBusy = true);
    final random = Random.secure();
    final token = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      await db.rpc(
        'create_edition_invitation',
        params: {
          'p_edition_id': id,
          'p_email': email.text.trim(),
          'p_role': role,
          'p_token': token,
        },
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InvitationCreatedPage(
            email: email.text.trim(),
            role: role,
            token: token,
            sendEmail: () => _sendInvitationEmail(
              email: email.text.trim(),
              role: role,
              token: token,
            ),
          ),
        ),
      );
      /* await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Invitación creada'),
          content: SelectableText(
            'Comparte este código (válido 7 días):\n\n$token',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Listo'),
            ),
          ],
        ),
      ); */
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo crear la invitación. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  /// Envía el código por correo a la persona invitada (función
  /// send-invitation-email de Supabase, que usa Resend).
  Future<bool> _sendInvitationEmail({
    required String email,
    required String role,
    required String token,
  }) async {
    try {
      final response = await db.functions.invoke(
        'send-invitation-email',
        body: {
          'email': email,
          'festivalTitle':
              widget.edition['title'] as String? ?? 'Festival de Barrio',
          'role': role,
          'invitationCode': token,
        },
      );
      final data = response.data;
      return data is Map && data['success'] == true;
    } catch (error, stack) {
      debugPrint('No se pudo enviar el correo de invitación: $error');
      debugPrintStack(stackTrace: stack);
      return false;
    }
  }

  Future<void> deleteRevokedInvitation(Map<String, dynamic> invitation) async {
    if (actionBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.person_remove_outlined,
        danger: true,
        title: const Text('Borrar invitación'),
        content: Text(
          '¿Quieres borrar la invitación de ${invitation['email']}? Esta acción no se puede deshacer.',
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
    if (confirmed != true || !mounted) return;
    setState(() => actionBusy = true);
    try {
      await db.rpc(
        'delete_revoked_edition_invitation',
        params: {'p_invitation_id': invitation['id']},
      );
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo eliminar la invitación. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Widget _memberCard(Map<String, dynamic> member) {
    final memberRole = member['role'] as String? ?? 'reader';
    final isOwner = memberRole == 'owner';
    final isEditor = memberRole == 'editor';
    final name = (member['display_name'] as String?)?.trim();
    final displayName = name == null || name.isEmpty ? 'Miembro' : name;
    final roleLabel = isOwner
        ? 'Propietario'
        : isEditor
        ? 'Editor'
        : 'Lector';
    final roleColor = isOwner
        ? const Color(0xFF2F8051)
        : isEditor
        ? const Color(0xFF8A6A13)
        : const Color(0xFF6451A6);
    final roleBackground = isOwner
        ? const Color(0xFFE7F2DF)
        : isEditor
        ? const Color(0xFFFFF1CC)
        : const Color(0xFFEDE5FA);
    final roleIcon = isOwner
        ? Icons.workspace_premium_rounded
        : isEditor
        ? Icons.edit_rounded
        : Icons.visibility_rounded;
    final initial = String.fromCharCode(displayName.runes.first).toUpperCase();
    final phone = _phone;

    return Card(
      margin: EdgeInsets.only(bottom: phone ? 8 : 10),
      color: const Color(0xFFFFFEFA),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: .06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(phone ? 16 : 18),
      ),
      child: Padding(
        padding: phone
            ? const EdgeInsets.fromLTRB(10, 5, 2, 5)
            : const EdgeInsets.fromLTRB(12, 7, 6, 7),
        child: Row(
          children: [
            CircleAvatar(
              radius: phone ? 18 : 21,
              backgroundColor: roleBackground,
              child: Text(
                initial,
                style: TextStyle(
                  color: roleColor,
                  fontSize: phone ? 15 : 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            SizedBox(width: phone ? 10 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFF27362B),
                      fontSize: phone ? 14 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: phone ? 2 : 4),
                  Row(
                    children: [
                      Icon(roleIcon, size: phone ? 13 : 15, color: roleColor),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          roleLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFF4A4E46),
                            fontSize: phone ? 11.5 : 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (member['disabled'] == true) ...[
                    SizedBox(height: phone ? 3 : 4),
                    DisabledAccountTag(small: phone),
                  ],
                ],
              ),
            ),
            // El permiso se lee debajo del nombre; a la derecha solo el menú.
            if (owner && member['role'] != 'owner')
              SizedBox(
                width: phone ? 36 : 40,
                height: phone ? 36 : 40,
                child: PopupMenuButton<String>(
                  tooltip: 'Cambiar permiso',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: phone ? 19 : null,
                    color: const Color(0xFF667268),
                  ),
                  onSelected: (value) async {
                    if (actionBusy) return;
                    setState(() => actionBusy = true);
                    try {
                      await db.rpc(
                        'change_edition_member_role',
                        params: {
                          'p_edition_id': id,
                          'p_user_id': member['user_id'],
                          'p_role': value,
                        },
                      );
                      await load();
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              friendlyError(
                                error,
                                'No se pudo cambiar el rol. Inténtalo de nuevo.',
                              ),
                            ),
                          ),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => actionBusy = false);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'editor',
                      child: Text('Cambiar a editor'),
                    ),
                    const PopupMenuItem(
                      value: 'reader',
                      child: Text('Cambiar a lector'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final horizontalPadding = constraints.maxWidth >= 900 ? 28.0 : 16.0;
      final phone = _phone;
      return Center(
        child: ConstrainedBox(
          // Mismo ancho de contenido que Gastos (900) más el margen lateral:
          // en el ordenador todas las pestañas ocupan lo mismo.
          constraints: BoxConstraints(maxWidth: 900 + 2 * horizontalPadding),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              (phone ? 14 : 18) + WorkspaceInsets.topOf(context),
              horizontalPadding,
              28 + WorkspaceInsets.bottomOf(context),
            ),
            children: [
              Row(
                children: [
                  Container(
                    width: phone ? 40 : 48,
                    height: phone ? 40 : 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F2DF),
                      borderRadius: BorderRadius.circular(phone ? 13 : 15),
                    ),
                    child: Icon(
                      Icons.groups_rounded,
                      color: const Color(0xFF2F8051),
                      size: phone ? 22 : 27,
                    ),
                  ),
                  SizedBox(width: phone ? 10 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Equipo',
                          style: TextStyle(
                            color: AppColors.onNight,
                            fontSize: phone ? 21 : 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Gestiona los miembros de esta edición y sus permisos.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.onNightSoft,
                            fontSize: phone ? 11.5 : 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (owner && constraints.maxWidth < 300) ...[
                    // Pantalla muy estrecha: solo el icono, para que quepa
                    // junto al título.
                    const SizedBox(width: 6),
                    IconButton.filled(
                      tooltip: 'Invitar',
                      onPressed: actionBusy ? null : invite,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF2F8051),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 19,
                      ),
                    ),
                  ] else if (owner) ...[
                    const SizedBox(width: 8),
                    // Mismo tamaño que «Añadir actividad».
                    SizedBox(
                      height: phone ? 42 : 48,
                      child: FilledButton.icon(
                        onPressed: actionBusy ? null : invite,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2F8051),
                          foregroundColor: Colors.white,
                          minimumSize: Size(0, phone ? 42 : 48),
                          padding: EdgeInsets.symmetric(
                            horizontal: phone ? 26 : 28,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              phone ? 21 : 24,
                            ),
                          ),
                          textStyle: TextStyle(fontSize: phone ? 14 : 15),
                        ),
                        icon: Icon(
                          Icons.person_add_alt_1_rounded,
                          size: phone ? 20 : 22,
                        ),
                        label: const Text(
                          'Invitar',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: phone ? 14 : 18),
              if (loading)
                const SkeletonList(count: 3)
              else
                ...members.indexed.map(
                  (entry) => StaggeredEntrance(
                    index: entry.$1,
                    child: _narrowCard(_memberCard(entry.$2)),
                  ),
                ),
              if (!loading && widget.role == 'owner') ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.mail_outline_rounded,
                      color: AppColors.mustard,
                      size: phone ? 17 : 19,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Invitaciones',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.onNight,
                          fontSize: phone ? 14.5 : 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...invites.map((invite) {
                  final expired = DateTime.parse(invite['expires_at'])
                      .isBefore(DateTime.now());
                  final status = invite['used_at'] != null
                      ? 'Utilizada'
                      : invite['revoked_at'] != null
                      ? 'Revocada'
                      : expired
                      ? 'Caducada'
                      : 'Pendiente';
                  return _narrowCard(
                    Card(
                      margin: EdgeInsets.only(bottom: phone ? 8 : 10),
                      color: const Color(0xFFFFFEFA),
                      elevation: 1,
                      shadowColor: Colors.black.withValues(alpha: .06),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(phone ? 16 : 17),
                      ),
                      child: Padding(
                        padding: phone
                            ? const EdgeInsets.fromLTRB(10, 5, 2, 5)
                            : const EdgeInsets.fromLTRB(12, 6, 6, 6),
                        child: Row(
                          children: [
                            Container(
                              width: phone ? 36 : 42,
                              height: phone ? 36 : 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEAF1E6),
                                borderRadius: BorderRadius.circular(
                                  phone ? 11 : 13,
                                ),
                              ),
                              child: Icon(
                                Icons.mail_outline_rounded,
                                size: phone ? 19 : null,
                                color: const Color(0xFF587A60),
                              ),
                            ),
                            SizedBox(width: phone ? 10 : 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    invite['email'],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: const Color(0xFF27362B),
                                      fontSize: phone ? 13.5 : 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(height: phone ? 2 : 3),
                                  Text(
                                    '$status · ${_invitationRoleLabel(invite['role'])}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: const Color(0xFF4A4E46),
                                      fontSize: phone ? 11.5 : 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (owner && invite['used_at'] == null)
                              invite['revoked_at'] == null
                                  ? IconButton(
                                      tooltip: 'Revocar',
                                      iconSize: phone ? 20 : null,
                                      style: phone
                                          ? IconButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF4A4E46,
                                              ),
                                              minimumSize: const Size(36, 36),
                                              padding: EdgeInsets.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            )
                                          : IconButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF4A4E46,
                                              ),
                                            ),
                                      icon: const Icon(Icons.block_outlined),
                                      onPressed: actionBusy
                                          ? null
                                          : () async {
                                              if (actionBusy) return;
                                              setState(() => actionBusy = true);
                                              try {
                                                await db.rpc(
                                                  'revoke_edition_invitation',
                                                  params: {
                                                    'p_invitation_id':
                                                        invite['id'],
                                                  },
                                                );
                                                await load();
                                              } catch (error) {
                                                if (mounted) {
                                                  // Contexto de la pantalla.
                                                  ScaffoldMessenger.of(
                                                    this.context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        friendlyError(
                                                          error,
                                                          'No se pudo anular la invitación. Inténtalo de nuevo.',
                                                        ),
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(
                                                    () => actionBusy = false,
                                                  );
                                                }
                                              }
                                            },
                                    )
                                  : IconButton(
                                      tooltip: 'Borrar invitación revocada',
                                      iconSize: phone ? 20 : null,
                                      style: phone
                                          ? IconButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF4A4E46,
                                              ),
                                              minimumSize: const Size(36, 36),
                                              padding: EdgeInsets.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            )
                                          : IconButton.styleFrom(
                                              foregroundColor: const Color(
                                                0xFF4A4E46,
                                              ),
                                            ),
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: actionBusy
                                          ? null
                                          : () =>
                                                deleteRevokedInvitation(invite),
                                    ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      );
    },
  );
}

String _invitationRoleLabel(Object? role) => switch (role) {
  'owner' => 'Propietario',
  'editor' => 'Editor',
  _ => 'Lector',
};
