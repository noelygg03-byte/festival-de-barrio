import 'package:festival_de_barrio/features/auth/auth_link_error.dart';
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

  test('otro error: mensaje general, sin texto técnico', () {
    final message = authLinkErrorMessage(Exception('boom'));
    expect(message, 'No se pudo restaurar la sesión. Inicia sesión de nuevo.');
  });
}
