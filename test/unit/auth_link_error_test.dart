import 'package:festival_de_barrio/features/auth/auth_link_error.dart';
import 'package:festival_de_barrio/features/auth/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('enlace abierto en otro navegador', () {
    expect(
      authLinkErrorMessage(
        AuthException('Code verifier could not be found in local storage.'),
      ),
      contains('mismo navegador'),
    );
  });

  test('enlace ya usado o caducado', () {
    expect(
      authLinkErrorMessage(
        AuthException(
          'Email link is invalid or has expired',
          code: 'otp_expired',
        ),
      ),
      contains('ya se ha usado o ha caducado'),
    );
  });

  test('contraseña igual a la anterior no se confunde con débil', () {
    expect(
      authErrorMessage(
        AuthException(
          'New password should be different from the old password.',
          code: 'same_password',
        ),
        recovery: true,
      ),
      'La nueva contraseña tiene que ser distinta de la que ya tenías.',
    );
    expect(
      authErrorMessage(
        AuthException(
          'Password should be at least 6 characters.',
          code: 'weak_password',
        ),
      ),
      contains('demasiado débil'),
    );
  });

  test('correo sin cuenta o contraseña mal: sugiere crear cuenta', () {
    expect(
      authErrorMessage(
        AuthException('Invalid login credentials', code: 'invalid_credentials'),
      ),
      allOf(contains('No hay ninguna cuenta'), contains('Crear cuenta')),
    );
  });

  test('otro error: mensaje general, sin texto técnico', () {
    final message = authLinkErrorMessage(Exception('boom'));
    expect(message, 'No se pudo restaurar la sesión. Inicia sesión de nuevo.');
  });
}
