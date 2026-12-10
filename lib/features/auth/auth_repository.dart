import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthRepository {
  AuthRepository(this.client);

  final SupabaseClient client;

  static const mobileRedirectUri = 'festivaldebarrio://login-callback/';

  String get redirectUri => kIsWeb ? Uri.base.origin : mobileRedirectUri;

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) => client.auth.signInWithPassword(email: email, password: password);

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String displayName,
  }) => client.auth.signUp(
    email: email,
    password: password,
    emailRedirectTo: redirectUri,
    data: {'display_name': displayName},
  );

  Future<void> requestPasswordReset(String email) =>
      client.auth.resetPasswordForEmail(email, redirectTo: redirectUri);

  Future<void> updatePassword(String password) async {
    // needs_password: lo marca la invitación del panel de administración
    // hasta que la persona elige su contraseña.
    await client.auth.updateUser(
      UserAttributes(password: password, data: {'needs_password': false}),
    );
  }

  Future<void> signOut() => client.auth.signOut();

  Future<String?> loadDisplayName() async {
    final user = client.auth.currentUser;
    if (user == null) return null;

    final profile = await client
        .from('profiles')
        .select('display_name')
        .eq('id', user.id)
        .maybeSingle();
    return profile?['display_name'] as String?;
  }

  Future<void> updateDisplayName(String displayName) async {
    final user = client.auth.currentUser;
    if (user == null) {
      throw StateError('Inicia sesión para actualizar el nombre.');
    }

    final normalizedName = displayName.trim();
    if (normalizedName.isEmpty || normalizedName.length > 80) {
      throw ArgumentError.value(
        displayName,
        'displayName',
        'El nombre debe tener entre 1 y 80 caracteres.',
      );
    }

    final updatedProfile = await client
        .from('profiles')
        .update({'display_name': normalizedName})
        .eq('id', user.id)
        .select('id')
        .maybeSingle();
    if (updatedProfile == null) {
      throw StateError('No se encontró el perfil para guardar el nombre.');
    }
  }
}

String authErrorMessage(Object error, {bool recovery = false}) {
  if (error is AuthException) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();

    if (code.contains('invalid_credentials') ||
        code.contains('invalid_login') ||
        message.contains('invalid login credentials')) {
      return 'No hay ninguna cuenta con ese correo o la contraseña no es correcta. '
          'Si aún no tienes cuenta, pulsa «Crear cuenta».';
    }
    if (code.contains('email_not_confirmed') ||
        message.contains('email not confirmed')) {
      return 'Confirma tu correo desde el enlace que te enviamos antes de iniciar sesión.';
    }
    if (code.contains('user_already_exists') ||
        message.contains('already registered') ||
        message.contains('user already registered')) {
      return 'Ya existe una cuenta con ese correo. Inicia sesión o recupera la contraseña.';
    }
    if (code.contains('redirect_not_allowed') ||
        (message.contains('redirect url') && message.contains('not allowed'))) {
      return 'El enlace de retorno no está autorizado. Revisa las Redirect URLs de Auth en Supabase.';
    }
    // Cuenta desactivada desde el panel de administración.
    if (code.contains('user_banned') || message.contains('banned')) {
      return 'Esta cuenta está desactivada. Contacta con la administración '
          'de Festival de Barrio si crees que es un error.';
    }
    // Va antes que la contraseña débil: el texto de Supabase también
    // empieza por "password should be".
    if (code.contains('same_password') ||
        message.contains('should be different')) {
      return 'La nueva contraseña tiene que ser distinta de la que ya tenías.';
    }
    if (code.contains('weak_password') ||
        message.contains('password should be') ||
        message.contains('password is too')) {
      return 'Esa contraseña es demasiado débil. Usa al menos 6 caracteres '
          'y evita contraseñas muy comunes.';
    }
    if (code.contains('otp_expired') ||
        code.contains('token_expired') ||
        message.contains('expired') ||
        message.contains('invalid token')) {
      return recovery
          ? 'El enlace de recuperación ha caducado o ya se ha usado. Solicita uno nuevo.'
          : 'El enlace ha caducado. Solicita uno nuevo e inténtalo otra vez.';
    }
    if (error is AuthRetryableFetchException) {
      return 'No se pudo conectar con Supabase. Comprueba tu conexión e inténtalo de nuevo.';
    }
  }

  return 'No se pudo completar la operación. Comprueba los datos y vuelve a intentarlo.';
}
