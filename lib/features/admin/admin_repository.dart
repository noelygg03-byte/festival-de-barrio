import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/friendly_error.dart';

/// Acceso a las funciones de superadministración de Supabase.
///
/// Todas las funciones `admin_*` comprueban en la base de datos que quien
/// llama es superadmin; si no lo es, devuelven un error 42501. La app solo
/// enseña el panel a quien lo es, pero la seguridad real está en el servidor.
class AdminRepository {
  AdminRepository(this.client);

  final SupabaseClient client;

  Future<bool> isSuperadmin() async {
    final result = await client.rpc('is_superadmin');
    return result == true;
  }

  Future<Map<String, dynamic>> dashboard() async {
    final result = await client.rpc('admin_dashboard');
    return Map<String, dynamic>.from(result as Map);
  }

  Future<List<Map<String, dynamic>>> users() => _list('admin_list_users');

  Future<List<Map<String, dynamic>>> editions() =>
      _list('admin_list_editions');

  Future<List<Map<String, dynamic>>> payments() =>
      _list('admin_list_payments');

  /// Partes de gastos que aún no se han pagado (deudas pendientes).
  Future<List<Map<String, dynamic>>> debts() => _list('admin_list_debts');

  Future<List<Map<String, dynamic>>> activity({int limit = 12}) =>
      _list('admin_recent_activity', {'p_limit': limit});

  /// Desactiva (o reactiva) una cuenta. Una cuenta desactivada no puede
  /// iniciar sesión, pero sus gastos y pagos se conservan.
  Future<void> setUserDisabled(String userId, {required bool disabled}) =>
      client.rpc(
        'admin_set_user_disabled',
        params: {'p_user_id': userId, 'p_disabled': disabled},
      );

  /// Envía una invitación por correo para crear una cuenta nueva. La
  /// Edge Function admin-invite-user comprueba que quien llama es superadmin.
  Future<void> inviteUser({required String name, required String email}) =>
      client.functions.invoke(
        'admin-invite-user',
        body: {'name': name, 'email': email},
      );

  /// Listados de solo lectura de una edición: actividades, documentos (sin
  /// la ruta del archivo) y gastos.
  Future<Map<String, dynamic>> editionItems(String editionId) async {
    final result = await client.rpc(
      'admin_edition_items',
      params: {'p_edition_id': editionId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Ficha de una edición: datos, miembros y qué impide borrarla.
  Future<Map<String, dynamic>> editionDetail(String editionId) async {
    final result = await client.rpc(
      'admin_edition_detail',
      params: {'p_edition_id': editionId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Ficha de una cuenta: sus ediciones, su historial y qué impide borrarla.
  Future<Map<String, dynamic>> userDetail(String userId) async {
    final result = await client.rpc(
      'admin_user_detail',
      params: {'p_user_id': userId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> updateEdition({
    required String editionId,
    required String title,
    required String venue,
    required DateTime start,
    required DateTime end,
    String? description,
  }) => client.rpc(
    'admin_update_edition',
    params: {
      'p_edition_id': editionId,
      'p_title': title,
      'p_venue': venue,
      'p_start_date': _date(start),
      'p_end_date': _date(end),
      'p_description': description,
    },
  );

  Future<void> changeMemberRole(
    String editionId,
    String userId,
    String role,
  ) => client.rpc(
    'admin_change_member_role',
    params: {'p_edition_id': editionId, 'p_user_id': userId, 'p_role': role},
  );

  /// Quita a alguien de una edición (solo si no tiene gastos en ella).
  Future<void> removeMember(String editionId, String userId) => client.rpc(
    'admin_remove_member',
    params: {'p_edition_id': editionId, 'p_user_id': userId},
  );

  /// Borra una edición archivada sin documentos ni pagos de Stripe.
  Future<void> deleteEdition(String editionId) => client.rpc(
    'admin_delete_edition',
    params: {'p_edition_id': editionId},
  );

  /// Borra una cuenta sin historial. Si tiene historial hay que desactivarla.
  Future<void> deleteUser(String userId) =>
      client.rpc('admin_delete_user', params: {'p_user_id': userId});

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Archiva (o reactiva) cualquier edición. No borra nada.
  Future<void> setEditionArchived(
    String editionId, {
    required bool archived,
  }) => client.rpc(
    'admin_set_edition_archived',
    params: {'p_edition_id': editionId, 'p_archived': archived},
  );

  Future<List<Map<String, dynamic>>> _list(
    String function, [
    Map<String, dynamic>? params,
  ]) async {
    final result = await client.rpc(function, params: params);
    return (result as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }
}

/// Mensaje para el usuario a partir de un error del panel.
String adminErrorMessage(Object error, String fallback) {
  if (error is FunctionException) {
    final details = error.details;
    final code = details is Map ? details['error'] : null;
    return switch (code) {
      'email_exists' => 'Ya existe una cuenta con ese correo.',
      'invalid_email' => 'Escribe un correo electrónico válido.',
      'invalid_name' => 'Escribe el nombre de la persona.',
      'forbidden' => 'Solo la superadministración puede invitar cuentas.',
      _ => fallback,
    };
  }
  if (error is PostgrestException) {
    final raw = error.message;
    final message = raw.toLowerCase();
    // Motivos que da la base de datos al impedir un borrado
    // («No se puede eliminar: Tiene pagos con Stripe, …»).
    if (raw.startsWith('No se puede')) return '$raw.';
    if (message.contains('actividades fuera')) {
      return 'No se pueden cambiar las fechas: hay actividades fuera del '
          'nuevo intervalo.';
    }
    if (message.contains('superadministracion') &&
        message.contains('desactivar')) {
      return 'No se puede desactivar una cuenta de superadministración.';
    }
    if (message.contains('propia cuenta')) {
      return message.contains('eliminar')
          ? 'No puedes eliminar tu propia cuenta.'
          : 'No puedes desactivar tu propia cuenta.';
    }
    if (message.contains('obligatorios')) {
      return 'El título y el recinto son obligatorios.';
    }
    if (message.contains('fechas no son validas')) {
      return 'La fecha de fin no puede ser anterior a la de inicio.';
    }
    if (message.contains('solo se pueden eliminar ediciones archivadas')) {
      return 'Solo se pueden eliminar ediciones archivadas. Archívala primero.';
    }
    if (message.contains('reactivala para editarla')) {
      return 'La edición está archivada: reactívala para editarla.';
    }
    if (error.code == '55000') {
      return 'La edición ya estaba en ese estado. Actualiza el panel.';
    }
    if (error.code == 'P0002') {
      return 'No se ha encontrado. Actualiza el panel.';
    }
  }
  return friendlyError(error, fallback);
}
