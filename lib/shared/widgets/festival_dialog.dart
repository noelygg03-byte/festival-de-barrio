import 'package:flutter/material.dart';

import '../design/tokens.dart';
import 'bunting.dart';

/// Diálogo con la estética de la app: cabecera verde con banderines e
/// icono, cuerpo blanco y botones abajo a la derecha.
///
/// Se usa como un [AlertDialog] (mismos [title], [content] y [actions]),
/// así que cambiarlo no toca la lógica de cada formulario. Con [danger] la
/// cabecera pasa a rojo, para confirmaciones de borrado.
class FestivalDialog extends StatelessWidget {
  const FestivalDialog({
    required this.title,
    required this.icon,
    this.content,
    this.actions = const [],
    this.footer,
    this.danger = false,
    super.key,
  });

  final Widget title;
  final IconData icon;
  final Widget? content;
  final List<Widget> actions;

  /// Franja fija entre el contenido y los botones (no se desplaza con el
  /// contenido). Sirve para avisos que deben verse siempre al pulsar un
  /// botón, como un error al guardar.
  final Widget? footer;
  final bool danger;

  static const _dangerColors = [Color(0xFF8E1B1B), Color(0xFFC0392B)];
  static const _greenColors = [AppColors.greenDeep, AppColors.green];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // En el móvil todo el diálogo va más compacto.
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      insetPadding: EdgeInsets.symmetric(
        horizontal: phone ? 16 : 20,
        vertical: 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(phone ? 24 : 28),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(phone),
            if (content != null)
              Flexible(
                // Con poca altura (móvil en horizontal) el contenido se
                // desplaza en vez de salirse del diálogo.
                child: SingleChildScrollView(
                  child: Padding(
                    padding: phone
                        ? const EdgeInsets.fromLTRB(18, 16, 18, 4)
                        : const EdgeInsets.fromLTRB(24, 22, 24, 8),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: phone ? 14 : 15,
                        height: 1.4,
                      ),
                      // Los botones de fecha y hora de los formularios se
                      // ven como un campo más, no como un enlace suelto.
                      child: Theme(
                        data: theme.copyWith(
                          // Campos algo más bajos en el móvil.
                          inputDecorationTheme: phone
                              ? theme.inputDecorationTheme.copyWith(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 13,
                                  ),
                                )
                              : theme.inputDecorationTheme,
                          textButtonTheme: TextButtonThemeData(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.greenDeep,
                              backgroundColor: AppColors.field,
                              minimumSize: Size(48, phone ? 46 : 52),
                              alignment: Alignment.centerLeft,
                              padding: EdgeInsets.symmetric(
                                horizontal: phone ? 12 : 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: const BorderSide(
                                  color: AppColors.fieldBorder,
                                ),
                              ),
                              textStyle: TextStyle(
                                fontSize: phone ? 13.5 : null,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        child: content!,
                      ),
                    ),
                  ),
                ),
              ),
            if (footer != null)
              Padding(
                padding: phone
                    ? const EdgeInsets.fromLTRB(18, 8, 18, 0)
                    : const EdgeInsets.fromLTRB(24, 10, 24, 0),
                child: footer,
              ),
            if (actions.isNotEmpty)
              Padding(
                padding: phone
                    ? const EdgeInsets.fromLTRB(12, 8, 16, 16)
                    : const EdgeInsets.fromLTRB(16, 10, 20, 20),
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 10,
                  overflowSpacing: 8,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: actions,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(bool phone) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: danger ? _dangerColors : _greenColors,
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
              flagCount: 11,
              height: 18,
              sag: 0.4,
              opacity: 0.9,
              swayCycles: 1,
            ),
          ),
        ),
        Padding(
          padding: phone
              ? const EdgeInsets.fromLTRB(18, 24, 18, 14)
              : const EdgeInsets.fromLTRB(22, 30, 22, 18),
          child: Row(
            children: [
              Container(
                width: phone ? 38 : 44,
                height: phone ? 38 : 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(icon, color: Colors.white, size: phone ? 20 : 22),
              ),
              SizedBox(width: phone ? 12 : 14),
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: phone ? 18 : 20,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.2,
                  ),
                  child: title,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
