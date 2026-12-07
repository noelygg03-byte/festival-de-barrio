import 'package:festival_de_barrio/features/editions/invitation_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  PostgrestException db(String message, String code) =>
      PostgrestException(message: message, code: code);

  test('código ya usado', () {
    expect(
      invitationErrorMessage(db('La invitacion ya fue utilizada', '55000')),
      startsWith('Este código de invitación ya se ha usado.'),
    );
  });

  test('código caducado, revocado, de otra cuenta y no encontrado', () {
    expect(
      invitationErrorMessage(db('La invitacion ha caducado', '22023')),
      contains('ha caducado'),
    );
    expect(
      invitationErrorMessage(db('La invitacion fue revocada', '55000')),
      contains('anulado'),
    );
    expect(
      invitationErrorMessage(
        db('La invitacion pertenece a otra cuenta', '42501'),
      ),
      contains('otro correo'),
    );
    expect(
      invitationErrorMessage(db('Invitacion no encontrada', 'P0002')),
      contains('no es correcto'),
    );
  });

  test('nunca muestra el texto técnico', () {
    final message = invitationErrorMessage(Exception('SocketException'));
    expect(message, isNot(contains('Exception')));
    expect(message, contains('inténtalo de nuevo'));
  });
}
