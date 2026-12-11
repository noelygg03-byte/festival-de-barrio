import 'package:festival_de_barrio/features/auth/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final invalid = AuthException(
    'Invalid login credentials',
    code: 'invalid_credentials',
  );

  test('reconoce el error de credenciales de Supabase', () {
    expect(isInvalidCredentials(invalid), isTrue);
    expect(
      isInvalidCredentials(AuthException('Email not confirmed')),
      isFalse,
    );
    expect(isInvalidCredentials(Exception('otra cosa')), isFalse);
  });

  test('correo no registrado y contraseña incorrecta tienen mensajes distintos', () {
    final unregistered = invalidCredentialsMessage(false);
    final wrongPassword = invalidCredentialsMessage(true);

    expect(unregistered, contains('No existe ninguna cuenta'));
    expect(unregistered, contains('Crear cuenta'));
    expect(wrongPassword, contains('La contraseña no es correcta'));
    expect(wrongPassword, contains('He olvidado mi contraseña'));
    expect(unregistered, isNot(wrongPassword));
  });

  test('si no se puede comprobar el correo, da el mensaje general', () {
    expect(
      invalidCredentialsMessage(null),
      allOf(contains('No hay ninguna cuenta'), contains('Crear cuenta')),
    );
    expect(authErrorMessage(invalid), invalidCredentialsMessage(null));
  });
}
