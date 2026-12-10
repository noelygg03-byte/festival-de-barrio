import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'design/tokens.dart';

/// Miembros de la edición con la cuenta desactivada por la
/// superadministración. Si no se puede consultar, se devuelve un conjunto
/// vacío: la etiqueta es solo informativa y no debe impedir ver la pantalla.
Future<Set<String>> loadDisabledMembers(
  SupabaseClient db,
  String editionId,
) async {
  try {
    final rows = await db.rpc(
      'edition_disabled_members',
      params: {'p_edition_id': editionId},
    );
    return {
      for (final row in rows as List)
        if (row is String) row else if (row is Map) '${row.values.first}',
    };
  } catch (_) {
    return <String>{};
  }
}

/// Etiqueta «Cuenta desactivada»: la persona sigue en la edición con su
/// nombre y su historial, pero ya no puede iniciar sesión.
class DisabledAccountTag extends StatelessWidget {
  const DisabledAccountTag({this.small = false, super.key});

  final bool small;

  @override
  Widget build(BuildContext context) => Tooltip(
    message:
        'La administración ha desactivado esta cuenta: no puede iniciar '
        'sesión, pero sus gastos y pagos se conservan.',
    child: Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 7 : 8,
        vertical: small ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFBE3E1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.block_rounded,
            size: small ? 12 : 13,
            color: AppColors.danger,
          ),
          const SizedBox(width: 4),
          Text(
            'Cuenta desactivada',
            style: TextStyle(
              color: AppColors.danger,
              fontSize: small ? 11 : 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );
}
