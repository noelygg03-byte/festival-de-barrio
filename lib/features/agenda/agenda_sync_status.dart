import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/design/tokens.dart';
import 'agenda_cache.dart';

/// Indica cuándo se sincronizó la agenda por última vez y, sin conexión,
/// que se está viendo la copia guardada en el dispositivo.
class AgendaSyncStatus extends StatefulWidget {
  const AgendaSyncStatus({
    required this.syncedAt,
    required this.offline,
    required this.retrying,
    required this.onRetry,
    super.key,
  });

  final DateTime syncedAt;
  final bool offline;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  State<AgendaSyncStatus> createState() => _AgendaSyncStatusState();
}

class _AgendaSyncStatusState extends State<AgendaSyncStatus> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // «hace 3 min» se pone al día solo, sin tener que recargar.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    final label = lastSyncLabel(widget.syncedAt);

    if (!widget.offline) {
      return Semantics(
        liveRegion: true,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.cloud_done_outlined,
              size: phone ? 15 : 16,
              color: AppColors.onNightSoft,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Agenda sincronizada $label',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.onNightSoft,
                  fontSize: phone ? 12 : 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // En el móvil va debajo del texto, para que este tenga todo el ancho.
    final retry = widget.retrying
        ? const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.greenDeep,
              ),
            ),
          )
        : TextButton(
            onPressed: widget.onRetry,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.greenDeep,
              textStyle: TextStyle(
                fontSize: phone ? 13 : 14,
                fontWeight: FontWeight.w800,
              ),
            ),
            child: const Text('Reintentar'),
          );

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          phone ? 12 : 16,
          phone ? 10 : 12,
          phone ? 6 : 10,
          phone ? 10 : 12,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3DC),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.mustard, width: 1.4),
        ),
        child: Row(
          children: [
            Container(
              width: phone ? 34 : 40,
              height: phone ? 34 : 40,
              decoration: const BoxDecoration(
                color: AppColors.mustard,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                color: Colors.white,
                size: phone ? 18 : 21,
              ),
            ),
            SizedBox(width: phone ? 10 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sin conexión',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: phone ? 14 : 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ves la agenda guardada $label. '
                    'Para añadir o cambiar actividades hace falta conexión.',
                    style: TextStyle(
                      color: AppColors.inkSoft,
                      fontSize: phone ? 12 : 13,
                      height: 1.3,
                    ),
                  ),
                  if (phone)
                    Transform.translate(
                      offset: const Offset(-8, 0),
                      child: retry,
                    ),
                ],
              ),
            ),
            if (!phone) ...[const SizedBox(width: 4), retry],
          ],
        ),
      ),
    );
  }
}
