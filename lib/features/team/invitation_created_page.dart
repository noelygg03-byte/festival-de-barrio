import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/design/tokens.dart';
import '../../shared/widgets/bunting.dart';
import '../../shared/widgets/night_background.dart';
import '../editions/edition_header.dart' show HeaderIconButton;

/// Estado del correo con el código de invitación.
enum InvitationEmailStatus { sending, sent, failed }

/// Pantalla que aparece al crear una invitación: con el fondo de noche de
/// feria de la app, el código bien visible y el estado del correo que se
/// envía a la persona invitada.
///
/// [sendEmail] envía el correo y devuelve si ha salido bien. Se llama al
/// abrir la pantalla y otra vez con «Reintentar» si falla.
class InvitationCreatedPage extends StatefulWidget {
  const InvitationCreatedPage({
    required this.email,
    required this.role,
    required this.token,
    this.sendEmail,
    super.key,
  });

  final String email;
  final String role;
  final String token;
  final Future<bool> Function()? sendEmail;

  @override
  State<InvitationCreatedPage> createState() => _InvitationCreatedPageState();
}

class _InvitationCreatedPageState extends State<InvitationCreatedPage> {
  InvitationEmailStatus? _status;

  bool get _editor => widget.role == 'editor';

  @override
  void initState() {
    super.initState();
    _send();
  }

  Future<void> _send() async {
    final send = widget.sendEmail;
    if (send == null) return;
    setState(() => _status = InvitationEmailStatus.sending);
    var ok = false;
    try {
      ok = await send();
    } catch (_) {
      ok = false;
    }
    if (mounted) {
      setState(
        () => _status = ok
            ? InvitationEmailStatus.sent
            : InvitationEmailStatus.failed,
      );
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.token));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Código copiado')));
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      backgroundColor: AppColors.nightMid,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const NightBackground(),
          SafeArea(
            child: OnNight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      phone ? 12 : 20,
                      phone ? 10 : 14,
                      phone ? 12 : 20,
                      phone ? 8 : 12,
                    ),
                    child: Row(
                      children: [
                        HeaderIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Volver',
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        SizedBox(width: phone ? 12 : 14),
                        Expanded(
                          child: Text(
                            'Invitación creada',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.onNight,
                              fontSize: phone ? 22 : 26,
                              letterSpacing: -0.3,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        phone ? 12 : 20,
                        phone ? 6 : 16,
                        phone ? 12 : 20,
                        phone ? 20 : 32,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: _card(phone),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(bool phone) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(phone ? 24 : 28),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.28),
          blurRadius: 28,
          offset: const Offset(0, 12),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(phone),
        Padding(
          padding: phone
              ? const EdgeInsets.fromLTRB(18, 18, 18, 20)
              : const EdgeInsets.fromLTRB(26, 24, 26, 26),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: AppColors.ink),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_status != null) ...[
                  _emailStatus(),
                  SizedBox(height: phone ? 16 : 20),
                ],
                _detail(
                  icon: Icons.alternate_email_rounded,
                  label: 'Correo electrónico',
                  child: Text(
                    widget.email,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _detail(
                  icon: _editor
                      ? Icons.edit_note_rounded
                      : Icons.visibility_outlined,
                  label: 'Permiso',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.mint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _editor ? 'Editor' : 'Lector',
                          style: const TextStyle(
                            color: AppColors.greenDeep,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _editor
                            ? 'Puede consultar y colaborar en la edición.'
                            : 'Puede consultar la edición, pero no '
                                  'modificarla.',
                        style: const TextStyle(
                          color: AppColors.inkSoft,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: phone ? 18 : 22),
                _codeBox(phone),
                const SizedBox(height: 10),
                const Text(
                  'Caduca en 7 días. La persona invitada lo introduce desde '
                  '«Mis ediciones» › «Aceptar invitación».',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.inkSoft, fontSize: 13),
                ),
                SizedBox(height: phone ? 18 : 22),
                OutlinedButton.icon(
                  onPressed: _copy,
                  style: _buttonStyle(phone, outlined: true),
                  icon: Icon(Icons.copy_rounded, size: phone ? 20 : 22),
                  label: const Text('Copiar código'),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  style: _buttonStyle(phone),
                  child: const Text('Volver al equipo'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  ButtonStyle _buttonStyle(bool phone, {bool outlined = false}) {
    final height = phone ? 42.0 : 48.0;
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: phone ? 26 : 28),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(phone ? 21 : 24),
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: phone ? 14 : 15, fontWeight: FontWeight.w800),
      ),
      foregroundColor: outlined
          ? const WidgetStatePropertyAll(AppColors.greenDeep)
          : null,
      side: outlined
          ? const WidgetStatePropertyAll(
              BorderSide(color: AppColors.fieldBorder, width: 1.5),
            )
          : null,
    );
  }

  /// Cabecera verde con banderines, como las de los diálogos de la app.
  Widget _header(bool phone) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.greenDeep, AppColors.green],
      ),
    ),
    child: Stack(
      children: [
        const Positioned(
          top: -4,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedBunting(
              flagCount: 13,
              height: 20,
              sag: 0.4,
              opacity: 0.9,
              swayCycles: 1,
            ),
          ),
        ),
        Padding(
          padding: phone
              ? const EdgeInsets.fromLTRB(18, 30, 18, 20)
              : const EdgeInsets.fromLTRB(26, 36, 26, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: phone ? 56 : 64,
                  height: phone ? 56 : 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Icon(
                    Icons.mark_email_read_outlined,
                    color: Colors.white,
                    size: phone ? 28 : 32,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '¡Invitación lista!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: phone ? 21 : 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Comparte el código con la persona invitada.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: phone ? 13.5 : 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// Aviso del correo: enviándose, enviado o no se pudo enviar.
  Widget _emailStatus() {
    final status = _status!;
    final (
      Color bg,
      Color border,
      Color fg,
      IconData icon,
      String text,
    ) = switch (status) {
      InvitationEmailStatus.sending => (
        AppColors.field,
        AppColors.fieldBorder,
        AppColors.inkSoft,
        Icons.outgoing_mail,
        'Enviando el código a ${widget.email}…',
      ),
      InvitationEmailStatus.sent => (
        AppColors.mint,
        const Color(0xFFA9DDB4),
        AppColors.greenDeep,
        Icons.mark_email_read_rounded,
        'Hemos enviado el código por correo a ${widget.email}.',
      ),
      InvitationEmailStatus.failed => (
        const Color(0xFFFFF3D6),
        const Color(0xFFF0CF85),
        const Color(0xFF7A4B00),
        Icons.warning_amber_rounded,
        'No se pudo enviar el correo. Copia el código y compártelo tú, '
            'o vuelve a intentarlo.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            if (status == InvitationEmailStatus.sending)
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
              )
            else
              Icon(icon, color: fg, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (status == InvitationEmailStatus.failed)
              TextButton(
                onPressed: _send,
                style: TextButton.styleFrom(foregroundColor: fg),
                child: const Text('Reintentar'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detail({
    required IconData icon,
    required String label,
    required Widget child,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: AppColors.field,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppColors.greenDeep, size: 20),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: AppColors.inkSoft,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            child,
          ],
        ),
      ),
    ],
  );

  /// El código, en un recuadro crema con borde de color, como en el correo.
  Widget _codeBox(bool phone) => Container(
    padding: EdgeInsets.fromLTRB(16, phone ? 12 : 14, 16, phone ? 14 : 16),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.flagYellow, width: 2),
    ),
    child: Column(
      children: [
        const Text(
          'CÓDIGO DE INVITACIÓN',
          style: TextStyle(
            color: AppColors.flagOrange,
            fontSize: 11.5,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        SelectableText(
          widget.token,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.ink,
            fontFamily: 'monospace',
            fontFamilyFallback: const ['Courier New', 'Courier'],
            fontSize: phone ? 15 : 17,
            height: 1.45,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}
