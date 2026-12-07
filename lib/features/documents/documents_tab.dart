import 'dart:typed_data';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/edition_banner_layout.dart';
import '../../shared/edition_cover.dart';
import '../../shared/format.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/staggered_entrance.dart';
import '../../shared/design/tokens.dart';
import '../../shared/widgets/festival_dialog.dart';
import '../../shared/widgets/workspace_insets.dart';

import 'package:festival_de_barrio/shared/friendly_error.dart';

class DocumentsTab extends StatefulWidget {
  const DocumentsTab({
    required this.edition,
    required this.role,
    this.initialRows,
    super.key,
  });
  final Map<String, dynamic> edition;
  final String role;
  final List<Map<String, dynamic>>? initialRows;
  @override
  State<DocumentsTab> createState() => _DocumentsTabState();
}

class _DocumentsTabState extends State<DocumentsTab> {
  late final db = Supabase.instance.client;
  late final String id = widget.edition['id'];
  List<Map<String, dynamic>> rows = [];
  bool loading = true, uploading = false;
  String searchQuery = '';
  String? error;
  bool get canEdit =>
      widget.role != 'reader' && widget.edition['archived_at'] == null;
  bool canDelete(Map<String, dynamic> document) =>
      canEdit &&
      (widget.role == 'owner' ||
          document['created_by'] == db.auth.currentUser?.id);
  @override
  void initState() {
    super.initState();
    if (widget.initialRows != null) {
      rows = widget.initialRows!;
      loading = false;
      return;
    }
    load();
  }

  Future<void> load() async {
    if (widget.initialRows != null) return;
    try {
      final r = await db
          .from('edition_documents')
          .select()
          .eq('edition_id', id)
          .order('created_at', ascending: false);
      final documents = List<Map<String, dynamic>>.from(r);
      final creatorIds = documents
          .map((document) => document['created_by'])
          .whereType<String>()
          .toSet()
          .toList();
      final profiles = creatorIds.isEmpty
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(
              await db
                  .from('profiles')
                  .select('id,display_name')
                  .inFilter('id', creatorIds),
            );
      final names = {
        for (final profile in profiles) profile['id']: profile['display_name'],
      };
      if (mounted) {
        setState(() {
          rows = documents
              .map(
                (document) => {
                  ...document,
                  'uploader_display_name': names[document['created_by']],
                },
              )
              .toList();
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

  String uuid() {
    final r = Random.secure(),
        b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final h = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> upload() async {
    // Evita abrir el selector o subir dos veces mientras hay una subida.
    if (uploading) return;
    try {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      await _uploadFile(f.name, f.extension, bytes);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                error,
                'No se pudo leer el archivo. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    }
  }

  /// Sube el archivo y guarda sus datos. Si falla, borra la copia subida
  /// (para que no quede nada a medias) y ofrece reintentar con el mismo
  /// archivo.
  Future<void> _uploadFile(
    String name,
    String? extension,
    Uint8List bytes,
  ) async {
    if (uploading) return;
    String? uploadedPath;
    try {
      if (bytes.isEmpty || bytes.length > 10485760) {
        throw Exception('El archivo debe ocupar entre 1 byte y 10 MB.');
      }
      final ext = extension?.toLowerCase() ?? '',
          mime = ext == 'pdf'
              ? 'application/pdf'
              : (ext == 'jpg' || ext == 'jpeg')
              ? 'image/jpeg'
              : ext == 'png'
              ? 'image/png'
              : '';
      if (mime.isEmpty) throw Exception('Formato no permitido.');
      setState(() => uploading = true);
      final uid = db.auth.currentUser!.id,
          docId = uuid(),
          path = '$id/$uid/$docId/${name.replaceAll('/', '_')}';
      uploadedPath = path;
      await db.storage
          .from('festival-documents')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: mime),
          );
      await db.from('edition_documents').insert({
        'id': docId,
        'edition_id': id,
        'created_by': uid,
        'title': name,
        'storage_path': path,
        'mime_type': mime,
        'size_bytes': bytes.length,
      });
      await load();
    } catch (error) {
      final invalidFile =
          '$error'.contains('entre 1 byte y 10 MB') ||
          '$error'.contains('Formato no permitido');
      final message = '$error'.contains('entre 1 byte y 10 MB')
          ? 'El archivo debe ocupar como máximo 10 MB.'
          : '$error'.contains('Formato no permitido')
          ? 'Solo se pueden subir archivos PDF, JPEG o PNG.'
          : friendlyError(
              error,
              'No se pudo subir el archivo. Inténtalo de nuevo.',
            );
      if (uploadedPath != null) {
        try {
          await db.storage.from('festival-documents').remove([uploadedPath]);
        } catch (_) {
          // Si no se puede borrar la copia subida, no se molesta al usuario.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            // Un archivo no válido no se arregla reintentando.
            action: invalidFile
                ? null
                : SnackBarAction(
                    label: 'Reintentar',
                    onPressed: () => _uploadFile(name, extension, bytes),
                  ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> open(Map<String, dynamic> d) async {
    try {
      final url = await db.storage
          .from('festival-documents')
          .createSignedUrl(d['storage_path'], 300);
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => FestivalDialog(
            icon: Icons.link_rounded,
            title: const Text('Enlace privado temporal'),
            content: SelectableText(url),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo abrir el archivo. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> remove(Map<String, dynamic> d) async {
    if (!canDelete(d)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => FestivalDialog(
        icon: Icons.delete_outline_rounded,
        danger: true,
        title: const Text('Eliminar documento'),
        content: Text('¿Eliminar «${d['title']}»?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await db.from('edition_documents').delete().eq('id', d['id']);
      try {
        await db.storage.from('festival-documents').remove([d['storage_path']]);
      } catch (cleanupError) {
        // El documento ya no aparece para nadie; el detalle técnico solo
        // se anota para depurar.
        logTechnicalError(cleanupError);
      }
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyError(
                e,
                'No se pudo eliminar el archivo. Inténtalo de nuevo.',
              ),
            ),
          ),
        );
      }
    }
  }

  String _extension(Map<String, dynamic> document) {
    final title = document['title'] as String? ?? '';
    final dot = title.lastIndexOf('.');
    if (dot >= 0) return title.substring(dot + 1).toLowerCase();
    final mime = document['mime_type'] as String? ?? '';
    if (mime.startsWith('image/')) return 'image';
    if (mime == 'application/pdf') return 'pdf';
    return '';
  }

  IconData _fileIcon(Map<String, dynamic> document) {
    switch (_extension(document)) {
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'doc':
      case 'docx':
      case 'txt':
        return Icons.description_rounded;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart_rounded;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'image':
        return Icons.image_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  Color _fileColor(Map<String, dynamic> document) {
    switch (_extension(document)) {
      case 'pdf':
        return const Color(0xFFC9483B);
      case 'doc':
      case 'docx':
      case 'txt':
        return const Color(0xFF3B72B9);
      case 'xls':
      case 'xlsx':
      case 'csv':
        return const Color(0xFF43875E);
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'image':
        return const Color(0xFF9A69B5);
      default:
        return const Color(0xFF73806F);
    }
  }

  String _fileSize(Map<String, dynamic> document) {
    final rawSize = document['size_bytes'];
    final bytes = rawSize is num ? rawSize.toInt() : int.tryParse('$rawSize');
    if (bytes == null || bytes <= 0) return '';
    if (bytes >= 1048576) {
      return '${(bytes / 1048576).toStringAsFixed(1).replaceFirst('.', ',')} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  String _createdDate(Map<String, dynamic> document) {
    final rawDate = document['created_at'] as String?;
    if (rawDate == null || rawDate.length < 10) return '';
    try {
      return dateLabel(rawDate.substring(0, 10));
    } on FormatException {
      return '';
    }
  }

  Widget _editionBanner() {
    final title = widget.edition['title'] as String? ?? 'Festival de barrio';
    final startDate = widget.edition['start_date'] as String?;
    final endDate = widget.edition['end_date'] as String?;
    final start = startDate == null ? null : DateTime.tryParse(startDate);
    final end = endDate == null ? null : DateTime.tryParse(endDate);
    final shortDateFormat = DateFormat('d MMM', 'es_ES');
    final dateRange = start == null || end == null
        ? ''
        : start.year == end.year
        ? '${shortDateFormat.format(start)} – ${dateFormat.format(end)}'
        : '${dateFormat.format(start)} – ${dateFormat.format(end)}';
    // Misma foto de portada que la cabecera de la edición (Feria, MotoGP);
    // si no tiene, la ilustración del festival.
    final hasPhoto = editionCoverIsPhoto(widget.edition);
    final imagePath = hasPhoto
        ? editionCoverAsset(widget.edition)
        : 'assets/images/Festival de barrio bajo cielo abierto.png';
    // La Feria se ve centrada, como hasta ahora; MotoGP y Zambombas, con su
    // encuadre.
    final imageAlignment = editionCoverHasCustomFraming(widget.edition)
        ? editionCoverAlignment(widget.edition)
        : Alignment.center;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: editionBannerMaxWidth),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = editionBannerHeight(constraints.maxWidth);
            return SizedBox(
              width: double.infinity,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      imagePath,
                      fit: BoxFit.cover,
                      alignment: imageAlignment,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: .68),
                          ],
                          stops: const [0.28, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 15,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          if (dateRange.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              dateRange,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _documentCard(Map<String, dynamic> document) {
    final fileColor = _fileColor(document);
    final uploader =
        document['uploader_display_name'] as String? ??
        document['display_name'] as String? ??
        'Participante';
    final createdDate = _createdDate(document);
    final details = [
      uploader,
      createdDate,
    ].where((part) => part.isNotEmpty).join(' · ');
    final size = _fileSize(document);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: const Color(0xFFFFFEFA),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: .06),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: () => open(document),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 7, 9),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: fileColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(_fileIcon(document), color: fileColor, size: 23),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document['title'] as String? ?? 'Archivo sin nombre',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF27362B),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF4A4E46),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: PopupMenuButton<String>(
                      tooltip: 'Acciones del archivo',
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        color: Color(0xFF737B70),
                      ),
                      onSelected: (action) {
                        if (action == 'open') open(document);
                        if (action == 'delete') remove(document);
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'open',
                          child: Text('Abrir / descargar'),
                        ),
                        if (canDelete(document))
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Eliminar'),
                          ),
                      ],
                    ),
                  ),
                  if (size.isNotEmpty)
                    Text(
                      size,
                      style: const TextStyle(
                        color: Color(0xFF4A4E46),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredRows = rows.where((document) {
      final title = (document['title'] as String? ?? '').toLowerCase();
      return title.contains(searchQuery.trim().toLowerCase());
    }).toList();
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = width >= 900 ? 28.0 : 16.0;
    // En el móvil, más compacto (como Agenda y Gastos).
    final phone = width < 600;

    return Stack(
      fit: StackFit.expand,
      children: [
        // El fondo (noche de feria) lo pone el espacio de la edición.
        SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              12 + WorkspaceInsets.topOf(context),
              horizontalPadding,
              28 + WorkspaceInsets.bottomOf(context),
            ),
            child: Center(
              child: ConstrainedBox(
                // Mismo ancho de contenido que Agenda, Gastos y Equipo.
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Dentro de la edición la foto ya está en la cabecera.
                    if (!WorkspaceInsets.hasHeader(context)) ...[
                      _editionBanner(),
                      const SizedBox(height: 18),
                    ],
                    if (canEdit)
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          // Mismo botón que «Añadir actividad»: en el móvil,
                          // píldora del ancho de su texto.
                          child: SizedBox(
                            height: phone ? 42 : 48,
                            child: FilledButton.icon(
                              onPressed: uploading ? null : upload,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF388A4A),
                                foregroundColor: Colors.white,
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
                              icon: uploading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      Icons.upload_file_rounded,
                                      size: phone ? 20 : 22,
                                    ),
                              label: Text(
                                uploading
                                    ? 'Subiendo archivo…'
                                    : 'Subir archivo',
                              ),
                            ),
                          ),
                        ),
                      ),
                    SizedBox(height: phone ? 12 : 17),
                    TextField(
                      onChanged: (value) => setState(() => searchQuery = value),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Buscar archivo...',
                        hintStyle: TextStyle(
                          color: const Color(0xFF8A9086),
                          fontSize: phone ? 13.5 : 14,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: phone ? 20 : null,
                          color: const Color(0xFF6D786D),
                        ),
                        filled: true,
                        fillColor: const Color(0xFFFFFEFA),
                        isDense: phone,
                        contentPadding: EdgeInsets.symmetric(
                          vertical: phone ? 11 : 14,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFFE8E5D9),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFF4F8B5C),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: phone ? 12 : 17),
                    if (loading)
                      const SkeletonList(
                        count: 3,
                        leading: SkeletonLeading.thumbnail,
                        thumbnailSize: Size(48, 48),
                      )
                    else if (error != null)
                      _emptyState(
                        Icons.cloud_off_outlined,
                        'No se pudieron cargar los archivos.',
                        error!,
                        problem: true,
                      )
                    else if (rows.isEmpty)
                      _emptyState(
                        Icons.folder_open_rounded,
                        'Aún no hay archivos',
                        'Los documentos de esta edición aparecerán aquí.',
                      )
                    else if (filteredRows.isEmpty)
                      _emptyState(
                        Icons.search_off_rounded,
                        'No hay resultados',
                        'Prueba con otro nombre de archivo.',
                      )
                    else
                      ...filteredRows.indexed.map(
                        (entry) => StaggeredEntrance(
                          key: ObjectKey(entry.$2),
                          index: entry.$1,
                          child: _documentCard(entry.$2),
                        ),
                      ),
                    const SizedBox(height: 4),
                    if (canEdit)
                      const Text(
                        'Archivos privados · PDF, JPEG o PNG · Máximo 10 MB',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.onNightSoft,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyState(
    IconData icon,
    String title,
    String subtitle, {
    bool problem = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: EmptyState(
      icon: icon,
      title: title,
      message: subtitle,
      problem: problem,
    ),
  );
}
