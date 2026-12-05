import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../shared/design/tokens.dart';
import '../../shared/edition_cover.dart';

/// Cabecera de una edición con su foto de portada.
///
/// Se superpone al contenido y se encoge según [scrollOffset]: la foto se
/// desplaza más despacio (parallax), se tiñe de verde y el título grande da
/// paso a una barra compacta con el nombre de la sección. Si se tira hacia
/// abajo (rebote en iOS), la foto se estira.
class EditionHeader extends StatelessWidget {
  const EditionHeader({
    required this.edition,
    required this.sectionLabel,
    required this.sectionIcon,
    required this.scrollOffset,
    required this.onBack,
    this.actions = const [],
    this.busy = false,
    super.key,
  });

  final Map<String, dynamic> edition;
  final String sectionLabel;
  final IconData sectionIcon;
  final ValueListenable<double> scrollOffset;
  final VoidCallback onBack;
  final List<Widget> actions;
  final bool busy;

  static const toolbarHeight = 64.0;

  /// En el móvil la cabecera es algo más baja.
  static bool _isPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

  static double toolbarHeightOf(BuildContext context) =>
      _isPhone(context) ? 56.0 : toolbarHeight;

  static double expandedHeightOf(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Lo justo para la etiqueta de sección, el título en una línea y el
    // recinto con las fechas, sin que la foto ocupe media pantalla.
    final base = size.height < 600
        ? 170.0
        : _isPhone(context)
        ? 172.0
        : 196.0;
    return base + MediaQuery.paddingOf(context).top;
  }

  static double collapsedHeightOf(BuildContext context) =>
      toolbarHeightOf(context) + MediaQuery.paddingOf(context).top;

  String get _title => edition['title'] as String? ?? 'Festival de Barrio';

  String _dateRange() {
    try {
      final start = DateTime.parse(edition['start_date'] as String);
      final end = DateTime.parse(edition['end_date'] as String);
      final short = DateFormat('d MMM', 'es_ES');
      final full = DateFormat('d MMM y', 'es_ES');
      return start.year == end.year
          ? '${short.format(start)} – ${full.format(end)}'
          : '${full.format(start)} – ${full.format(end)}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxH = expandedHeightOf(context);
    final minH = collapsedHeightOf(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final phone = _isPhone(context);
    final toolbar = toolbarHeightOf(context);

    return ValueListenableBuilder<double>(
      valueListenable: scrollOffset,
      builder: (context, offset, _) {
        final h = (maxH - offset).clamp(minH, maxH + 140.0);
        final t = ((maxH - h) / (maxH - minH)).clamp(0.0, 1.0);
        final stretch = math.max(0.0, h - maxH);
        final radius = BorderRadius.vertical(
          bottom: Radius.circular(28 * (1 - t)),
        );

        return SizedBox(
          height: h,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: AppColors.greenDeep.withValues(alpha: 0.12 + 0.16 * t),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _cover(maxH, h, stretch, width),
                  // Degradado para que el texto blanco siempre se lea.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x73000000),
                          Color(0x00000000),
                          Color(0x1A000000),
                          Color(0xB8000000),
                        ],
                        stops: [0, 0.34, 0.55, 1],
                      ),
                    ),
                  ),
                  // Tinte verde al plegarse.
                  Opacity(
                    opacity: Curves.easeIn.transform(t),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xF505603A), Color(0xE6087F4E)],
                        ),
                      ),
                    ),
                  ),
                  // Bloque grande: sección, título, recinto y fechas.
                  Positioned(
                    left: wide ? 32 : 20,
                    right: wide ? 32 : 20,
                    bottom: 18,
                    child: IgnorePointer(
                      ignoring: t > 0.5,
                      child: Opacity(
                        opacity: (1 - t * 1.7).clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, -16 * t),
                          child: _expandedInfo(
                            wide,
                            phone,
                            maxH - topPad - toolbar - 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Barra superior: volver, título compacto y acciones.
                  Positioned(
                    top: topPad,
                    left: wide ? 16 : 8,
                    right: wide ? 16 : 8,
                    height: toolbar,
                    child: Row(
                      children: [
                        HeaderIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Volver',
                          onPressed: onBack,
                        ),
                        SizedBox(width: phone ? 10 : 12),
                        Expanded(
                          child: Opacity(
                            opacity: ((t - 0.45) / 0.55).clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, 10 * (1 - t)),
                              child: _compactTitle(phone),
                            ),
                          ),
                        ),
                        for (final action in actions) ...[
                          SizedBox(width: phone ? 6 : 8),
                          action,
                        ],
                      ],
                    ),
                  ),
                  if (busy)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: Colors.transparent,
                        color: AppColors.flagYellow,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _cover(double maxH, double h, double stretch, double width) {
    // Parallax: la foto sube a menos velocidad que el contenido.
    final parallax = -(maxH - h).clamp(0.0, maxH) * 0.45;
    final photo = editionCoverIsPhoto(edition);
    final asset = editionCoverAsset(edition);
    final Widget image;
    if (photo) {
      // Cada foto tiene su encuadre (ver editionCoverAlignment).
      image = Image.asset(
        asset,
        fit: BoxFit.cover,
        alignment: editionCoverAlignment(edition),
      );
    } else {
      // La ilustración es recortada: se pinta sobre un cielo. En pantallas
      // anchas se ajusta a la altura y queda a la derecha, dejando el
      // texto sobre el cielo.
      final veryWide = width / maxH > 2.4;
      image = DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF7FCBEA), Color(0xFFCDEEF8), AppColors.paper],
          ),
        ),
        child: Image.asset(
          asset,
          fit: veryWide ? BoxFit.fitHeight : BoxFit.cover,
          alignment: veryWide ? Alignment.centerRight : const Alignment(0, 0.3),
        ),
      );
    }
    return Positioned(
      top: parallax,
      left: 0,
      right: 0,
      height: maxH + stretch,
      child: Hero(
        tag: editionHeroTag(edition),
        flightShuttleBuilder: _coverShuttle,
        child: image,
      ),
    );
  }

  /// Durante el vuelo se ve siempre la portada grande, con las esquinas
  /// pasando de las de la tarjeta (14) a rectas en la cabecera.
  static Widget _coverShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final headerHero =
        (direction == HeroFlightDirection.push
                ? toHeroContext.widget
                : fromHeroContext.widget)
            as Hero;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => ClipRRect(
        borderRadius: BorderRadius.circular(14 * (1 - animation.value)),
        child: child,
      ),
      child: headerHero.child,
    );
  }

  /// [available] es el alto libre entre la barra superior y el borde
  /// inferior; según cuánto haya se muestra más o menos información.
  Widget _expandedInfo(bool wide, bool phone, double available) {
    final dates = _dateRange();
    final archived = edition['archived_at'] != null;
    final venue = edition['venue'] as String? ?? '';
    final roomy = available >= 125;
    final showPill = available >= 95;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showPill) ...[
          Row(
            children: [
              _Pill(icon: sectionIcon, label: sectionLabel),
              if (archived) ...[
                const SizedBox(width: 8),
                const _ArchivedPill(),
              ],
            ],
          ),
          const SizedBox(height: 10),
        ],
        Text(
          _title,
          maxLines: roomy ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: wide
                ? 34
                : (phone ? (showPill ? 24 : 21) : (showPill ? 27 : 23)),
            height: 1.05,
            letterSpacing: -0.5,
            fontWeight: FontWeight.w900,
            shadows: const [Shadow(color: Color(0x66000000), blurRadius: 14)],
          ),
        ),
        SizedBox(height: showPill ? 8 : 5),
        Row(
          children: [
            if (venue.isNotEmpty)
              Flexible(
                child: _Meta(icon: Icons.place_outlined, text: venue),
              ),
            if (venue.isNotEmpty && dates.isNotEmpty) const SizedBox(width: 14),
            // También flexible: en pantallas estrechas se recorta con «…»
            // en vez de salirse por la derecha.
            if (dates.isNotEmpty)
              Flexible(
                child: _Meta(icon: Icons.event_outlined, text: dates),
              ),
          ],
        ),
      ],
    );
  }

  Widget _compactTitle(bool phone) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        sectionLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: phone ? 17 : 19,
          height: 1.1,
          fontWeight: FontWeight.w900,
        ),
      ),
      Text(
        _title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.8),
          fontSize: phone ? 11.5 : 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    const color = Colors.white;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Etiqueta sólida (no de cristal) para que se lea sobre cualquier foto.
class _ArchivedPill extends StatelessWidget {
  const _ArchivedPill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
    decoration: BoxDecoration(
      color: AppColors.flagYellow,
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.inventory_2_outlined, size: 15, color: AppColors.ink),
        SizedBox(width: 6),
        Text(
          'Archivada',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
      ],
    ),
  );
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.9)),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.92),
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

/// Círculo de cristal translúcido para los iconos de la cabecera.
class HeaderGlassCircle extends StatelessWidget {
  const HeaderGlassCircle({required this.icon, this.enabled = true, super.key});

  final IconData icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
          ),
          child: SizedBox.square(
            dimension: phone ? 36 : 42,
            child: Icon(
              icon,
              size: phone ? 19 : 21,
              color: Colors.white.withValues(alpha: enabled ? 1 : 0.45),
            ),
          ),
        ),
      ),
    );
  }
}

class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: HeaderGlassCircle(icon: icon, enabled: onPressed != null),
      ),
    ),
  );
}
