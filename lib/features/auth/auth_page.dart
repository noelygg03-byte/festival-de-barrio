import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/widgets/bunting.dart';
import 'auth_repository.dart';
import 'ferris_wheel_background.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({
    this.recoveryMode = false,
    this.inviteMode = false,
    this.sessionMessage,
    super.key,
  });

  final bool recoveryMode;

  /// Cuenta creada por invitación del panel de administración: la persona
  /// entra desde el correo y elige su contraseña por primera vez.
  final bool inviteMode;
  final String? sessionMessage;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage>
    with SingleTickerProviderStateMixin {
  /// Móvil en vertical: formulario más compacto (lo decide el layout).
  bool _phone = false;

  /// Móvil en vertical y bajo (p. ej. con la barra del navegador).
  bool _shortPhone = false;

  /// Solo decorativo: hace caer la guirnalda de banderitas al entrar.
  late final AnimationController _garland = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _name = TextEditingController();
  final _auth = AuthRepository(Supabase.instance.client);
  bool _register = false;
  bool _busy = false;
  bool _passwordVisible = false;
  bool _confirmPasswordVisible = false;
  String? _error;
  String? _notice;

  bool get _isRecovery => widget.recoveryMode;

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'Introduce un correo electrónico válido.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.length < 6) {
      return 'Usa una contraseña de al menos 6 caracteres.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });

    try {
      if (_register) {
        final response = await _auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _name.text.trim(),
        );
        if (mounted && response.session == null) {
          setState(() {
            _notice = 'Cuenta creada. Revisa tu correo y confirma la dirección para iniciar sesión.';
          });
        }
      } else {
        await _auth.signIn(email: _email.text.trim(), password: _password.text);
      }
    } catch (error) {
      var message = authErrorMessage(error);
      // Supabase no dice si falló el correo o la contraseña: se pregunta
      // si el correo tiene cuenta para dar un mensaje distinto.
      if (!_register && isInvalidCredentials(error)) {
        final registered = await _auth.isEmailRegistered(_email.text);
        message = invalidCredentialsMessage(registered);
      }
      if (mounted) setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestRecovery() async {
    final validation = _validateEmail(_email.text);
    if (validation != null) {
      setState(() {
        _error = validation;
        _notice = null;
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      if (await _auth.isEmailRegistered(_email.text) == false) {
        if (mounted) setState(() => _error = unregisteredRecoveryMessage);
        return;
      }
      await _auth.requestPasswordReset(_email.text.trim());
      if (mounted) {
        setState(() {
          _notice = 'Te hemos enviado un enlace para recuperar la contraseña. Revisa tu correo.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = authErrorMessage(error, recovery: true));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveNewPassword() async {
    if (!_form.currentState!.validate()) return;
    if (Supabase.instance.client.auth.currentSession == null) {
      setState(() {
        _error = 'El enlace de recuperación no es válido o ha caducado. Solicita uno nuevo.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.updatePassword(_password.text);
    } catch (error) {
      if (mounted) {
        setState(() => _error = authErrorMessage(error, recovery: true));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recover() async {
    setState(() {
      _error = null;
      _notice = null;
    });
    await _requestRecovery();
  }

  bool _garlandStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_garlandStarted) return;
    _garlandStarted = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _garland.value = 1;
    } else {
      _garland.forward();
    }
  }

  @override
  void dispose() {
    _garland.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recovery = _isRecovery;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          return _buildFullscreenLayout(constraints, recovery);
        },
      ),
    );
  }

  Widget _buildFullscreenLayout(BoxConstraints constraints, bool recovery) {
    final compact = constraints.maxWidth < 600;
    // Móvil en vertical: la tarjeta se compacta para que debajo quede
    // sitio para los puestos y la noria del fondo.
    final phone =
        compact &&
        constraints.maxWidth / constraints.maxHeight <
            FerrisWheelBackground.portraitAspect;
    _phone = phone;
    _shortPhone = phone && constraints.maxHeight < 760;
    final horizontalPadding = constraints.maxWidth < 360 ? 16.0 : 24.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(child: FerrisWheelBackground()),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, safeConstraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  0,
                  horizontalPadding,
                  phone ? 8 : 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Justo debajo del logo de la ilustración (en
                    // ordenador acaba al 27 % de la altura; en móvil se ve
                    // más pequeño y se pregunta al fondo dónde acaba).
                    SizedBox(
                      height: phone
                          ? FerrisWheelBackground.logoBottomFor(
                                  constraints.biggest,
                                ) -
                                MediaQuery.paddingOf(context).top +
                                14
                          : safeConstraints.maxHeight * 0.34,
                    ),
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: phone ? 330 : 460,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: _buildForm(
                            recovery: recovery,
                            compact: compact,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildForm({required bool recovery, required bool compact}) {
    final form = Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recovery)
            Text(
              widget.inviteMode ? 'Activa tu cuenta' : 'Recuperar contraseña',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF10251D),
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            )
          else if (_register)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.chevron_left, color: Color(0xFFFFA600)),
                Flexible(
                  child: Text(
                    'Únete al equipo',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xFF10251D),
                      fontSize: _phone ? 20 : (compact ? 25 : 28),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Color(0xFFFFA600)),
              ],
            )
          else
            Text(
              'Bienvenido al festival',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF101820),
                fontSize: _phone ? 20 : (compact ? 25 : 28),
                fontWeight: FontWeight.w800,
              ),
            ),
          // En móviles bajos el lema de bienvenida se omite para que quepan
          // los puestos y la noria; los textos de registro y recuperación
          // explican qué hacer y se mantienen.
          if (!(_shortPhone && !recovery && !_register)) ...[
            const SizedBox(height: 5),
            Text(
              recovery
                  ? (widget.inviteMode
                        ? 'Te han invitado a Festival de Barrio. Elige tu contraseña para entrar.'
                        : 'Elige una contraseña para volver a tu cuenta.')
                  : _register
                  ? 'Crea tu cuenta para coordinar la próxima edición.'
                  : 'Organiza el festival junto a tu equipo.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF10251D), fontSize: 13),
            ),
          ],
          SizedBox(height: _phone ? 10 : 16),
          if (!recovery && _register) ...[
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: _fieldDecoration(
                'Nombre visible',
                Icons.person_outline,
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Indica tu nombre.'
                  : null,
            ),
            const SizedBox(height: 10),
          ],
          if (!recovery) ...[
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: _fieldDecoration(
                'Correo electrónico',
                Icons.mail_outline,
              ),
              validator: _validateEmail,
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            controller: _password,
            obscureText: !_passwordVisible,
            autofillHints: recovery
                ? const [AutofillHints.newPassword]
                : const [AutofillHints.password],
            decoration:
                _fieldDecoration(
                  recovery ? 'Nueva contraseña' : 'Contraseña',
                  Icons.lock_outline,
                ).copyWith(
                  suffixIcon: IconButton(
                    tooltip: _passwordVisible
                        ? 'Ocultar contraseña'
                        : 'Mostrar contraseña',
                    onPressed: () =>
                        setState(() => _passwordVisible = !_passwordVisible),
                    icon: Icon(
                      _passwordVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
            validator: _validatePassword,
            onFieldSubmitted: (_) => recovery ? _saveNewPassword() : _submit(),
          ),
          if (recovery) ...[
            const SizedBox(height: 10),
            TextFormField(
              controller: _confirmPassword,
              obscureText: !_confirmPasswordVisible,
              autofillHints: const [AutofillHints.newPassword],
              decoration:
                  _fieldDecoration(
                    'Repite la nueva contraseña',
                    Icons.lock_outline,
                  ).copyWith(
                    suffixIcon: IconButton(
                      tooltip: _confirmPasswordVisible
                          ? 'Ocultar contraseña'
                          : 'Mostrar contraseña',
                      onPressed: () => setState(
                        () =>
                            _confirmPasswordVisible = !_confirmPasswordVisible,
                      ),
                      icon: Icon(
                        _confirmPasswordVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
              validator: (value) => value != _password.text
                  ? 'Las contraseñas no coinciden.'
                  : null,
              onFieldSubmitted: (_) => _saveNewPassword(),
            ),
          ],
          if (!recovery && !_register)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF087F4E),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: _phone ? const Size(0, 40) : null,
                  tapTargetSize: _phone
                      ? MaterialTapTargetSize.shrinkWrap
                      : null,
                ),
                onPressed: _busy ? null : _recover,
                child: const Text('He olvidado mi contraseña'),
              ),
            ),
          if (widget.sessionMessage != null && !recovery)
            _MessageBox(message: widget.sessionMessage!, isError: false),
          if (_error != null) _MessageBox(message: _error!, isError: true),
          if (_notice != null) _MessageBox(message: _notice!, isError: false),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: _phone ? 42 : 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF078849),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              onPressed: _busy
                  ? null
                  : recovery
                  ? _saveNewPassword
                  : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      recovery
                          ? 'Guardar contraseña'
                          : _register
                          ? 'Crear cuenta'
                          : 'Iniciar sesión',
                    ),
            ),
          ),
          if (!recovery)
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF10251D),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: _phone ? const Size(0, 40) : null,
                  tapTargetSize: _phone
                      ? MaterialTapTargetSize.shrinkWrap
                      : null,
                ),
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _register = !_register;
                        _error = null;
                        _notice = null;
                      }),
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      color: Color(0xFF10251D),
                      fontSize: 13,
                    ),
                    children: [
                      TextSpan(
                        text: _register
                            ? 'Ya tengo una cuenta · '
                            : '¿Nuevo en el equipo? ',
                      ),
                      TextSpan(
                        text: _register ? 'Iniciar sesión' : 'Crear cuenta',
                        style: const TextStyle(
                          color: Color(0xFF087F4E),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Card(
      color: const Color(0xFFFEFEFC),
      elevation: 8,
      shadowColor: const Color(0x44082B1A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: const BorderSide(color: Color(0xFFF0EDE4)),
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              _phone ? 16 : (compact ? 20 : 32),
              _phone ? 28 : (compact ? 36 : 44),
              _phone ? 16 : (compact ? 20 : 32),
              _phone ? 12 : (compact ? 20 : 32),
            ),
            child: form,
          ),
          // Guirnalda decorativa colgada del borde de la tarjeta.
          Positioned(
            top: 0,
            left: 18,
            right: 18,
            child: IgnorePointer(
              child: AnimatedBunting(
                reveal: _garland,
                flagCount: compact ? 11 : 14,
                height: 34,
                sag: 0.5,
                swayCycles: 3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _fieldDecoration(String label, IconData icon) {
    // Relleno, bordes y colores vienen del tema común de formularios.
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      isDense: _phone,
      contentPadding: _phone
          ? EdgeInsets.symmetric(horizontal: 16, vertical: _shortPhone ? 9 : 11)
          : null,
    );
  }
}

class _MessageBox extends StatelessWidget {
  const _MessageBox({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(message, style: TextStyle(color: color)),
    );
  }
}
