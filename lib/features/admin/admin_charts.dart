import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/design/tokens.dart';

/// Un trozo del gráfico circular del panel.
class DonutSegment {
  const DonutSegment(this.label, this.value, this.color);

  final String label;
  final int value;
  final Color color;
}

/// Gráfico circular con leyenda (estado de las cuentas).
class AdminDonut extends StatelessWidget {
  const AdminDonut({
    required this.segments,
    required this.centerLabel,
    super.key,
  });

  final List<DonutSegment> segments;
  final String centerLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // En una tarjeta estrecha la leyenda va debajo del círculo.
      final narrow = constraints.maxWidth < 300;
      final chart = _chart();
      final legend = _legend();
      return narrow
          ? Column(
              children: [chart, const SizedBox(height: 14), legend],
            )
          : Row(
              children: [
                chart,
                const SizedBox(width: 18),
                Expanded(child: legend),
              ],
            );
    },
  );

  Widget _chart() {
    final total = segments.fold<int>(0, (sum, s) => sum + s.value);
    return
        SizedBox(
          width: 128,
          height: 128,
          child: CustomPaint(
            painter: _DonutPainter(segments),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$total',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                      height: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    centerLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.inkSubtitle,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
  }

  Widget _legend() {
    final total = segments.fold<int>(0, (sum, s) => sum + s.value);
    return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final segment in segments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: segment.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          segment.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        total == 0
                            ? '0'
                            : '${segment.value} · '
                                  '${(segment.value * 100 / total).round()} %',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSubtitle,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.segments);

  final List<DonutSegment> segments;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: math.min(size.width, size.height) / 2 - stroke / 2,
    );
    final total = segments.fold<int>(0, (sum, s) => sum + s.value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    if (total == 0) {
      canvas.drawArc(rect, 0, math.pi * 2, false,
          paint..color = const Color(0xFFE4EAE1));
      return;
    }
    final visible = segments.where((s) => s.value > 0).length;
    final gap = visible > 1 ? 0.04 : 0.0;
    var start = -math.pi / 2;
    for (final segment in segments) {
      if (segment.value <= 0) continue;
      final sweep = math.pi * 2 * segment.value / total;
      canvas.drawArc(
        rect,
        start + gap / 2,
        math.max(0.001, sweep - gap),
        false,
        paint..color = segment.color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.segments != segments;
}

/// Gráfico de barras sencillo (ediciones creadas por mes).
class AdminBarChart extends StatelessWidget {
  const AdminBarChart({
    required this.labels,
    required this.values,
    this.color = AppColors.green,
    this.height = 160,
    super.key,
  });

  final List<String> labels;
  final List<num> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _BarPainter(
        labels: labels,
        values: values,
        color: color,
        fontFamily: DefaultTextStyle.of(context).style.fontFamily,
      ),
    ),
  );
}

/// Gráfico de línea con área (importe cobrado por mes).
class AdminLineChart extends StatelessWidget {
  const AdminLineChart({
    required this.labels,
    required this.values,
    required this.formatValue,
    this.color = AppColors.green,
    this.height = 170,
    super.key,
  });

  final List<String> labels;
  final List<num> values;
  final String Function(num value) formatValue;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _LinePainter(
        labels: labels,
        values: values,
        color: color,
        formatValue: formatValue,
        fontFamily: DefaultTextStyle.of(context).style.fontFamily,
      ),
    ),
  );
}

// ---------------------------------------------------------------------------

const _leftAxis = 44.0;
const _bottomAxis = 22.0;
const _topPad = 16.0;

double _niceMax(num max) {
  if (max <= 0) return 4;
  final magnitude = math.pow(10, (math.log(max) / math.ln10).floor());
  for (final step in [1, 2, 2.5, 5, 10]) {
    final candidate = step * magnitude;
    if (candidate >= max) return candidate.toDouble();
  }
  return (10 * magnitude).toDouble();
}

void _drawText(
  Canvas canvas,
  String text,
  Offset at, {
  String? fontFamily,
  double size = 10.5,
  Color color = AppColors.inkSubtitle,
  FontWeight weight = FontWeight.w600,
  TextAlign align = TextAlign.center,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        color: color,
        fontWeight: weight,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  var dx = at.dx;
  if (align == TextAlign.center) dx -= painter.width / 2;
  if (align == TextAlign.right) dx -= painter.width;
  painter.paint(canvas, Offset(dx, at.dy - painter.height / 2));
}

void _drawGrid(
  Canvas canvas,
  Size size,
  double maxValue,
  String Function(num) format,
  String? fontFamily,
) {
  final grid = Paint()
    ..color = const Color(0xFFE6ECE3)
    ..strokeWidth = 1;
  final chartHeight = size.height - _bottomAxis - _topPad;
  for (var i = 0; i <= 4; i++) {
    final y = _topPad + chartHeight * (1 - i / 4);
    canvas.drawLine(Offset(_leftAxis, y), Offset(size.width, y), grid);
    _drawText(
      canvas,
      format(maxValue * i / 4),
      Offset(_leftAxis - 6, y),
      fontFamily: fontFamily,
      align: TextAlign.right,
      size: 10,
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.labels,
    required this.values,
    required this.color,
    this.fontFamily,
  });

  final List<String> labels;
  final List<num> values;
  final Color color;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    // Son recuentos: el eje va de entero en entero (0, 1, 2, 3, 4…).
    final step = math.max(1, (values.reduce(math.max) / 4).ceil());
    final maxValue = (step * 4).toDouble();
    _drawGrid(canvas, size, maxValue, (v) => '${v.round()}', fontFamily);
    final chartWidth = size.width - _leftAxis;
    final chartHeight = size.height - _bottomAxis - _topPad;
    final slot = chartWidth / values.length;
    final barWidth = math.min(28.0, slot * 0.55);
    for (var i = 0; i < values.length; i++) {
      final centerX = _leftAxis + slot * (i + 0.5);
      final barHeight = chartHeight * values[i] / maxValue;
      final top = _topPad + chartHeight - barHeight;
      if (values[i] > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(centerX - barWidth / 2, top, barWidth, barHeight),
            topLeft: const Radius.circular(6),
            topRight: const Radius.circular(6),
          ),
          Paint()..color = color,
        );
        _drawText(
          canvas,
          '${values[i]}',
          Offset(centerX, top - 8),
          fontFamily: fontFamily,
          color: AppColors.ink,
          weight: FontWeight.w800,
        );
      }
      _drawText(
        canvas,
        labels[i],
        Offset(centerX, size.height - _bottomAxis / 2),
        fontFamily: fontFamily,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.values != values || old.labels != labels || old.color != color;
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.labels,
    required this.values,
    required this.color,
    required this.formatValue,
    this.fontFamily,
  });

  final List<String> labels;
  final List<num> values;
  final Color color;
  final String Function(num) formatValue;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = _niceMax(values.reduce(math.max));
    _drawGrid(canvas, size, maxValue, formatValue, fontFamily);
    final chartWidth = size.width - _leftAxis;
    final chartHeight = size.height - _bottomAxis - _topPad;
    final slot = chartWidth / values.length;
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
          _leftAxis + slot * (i + 0.5),
          _topPad + chartHeight * (1 - values[i] / maxValue),
        ),
    ];

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1];
      final current = points[i];
      final midX = (previous.dx + current.dx) / 2;
      line.cubicTo(midX, previous.dy, midX, current.dy, current.dx, current.dy);
    }
    final baseY = _topPad + chartHeight;
    final area = Path.from(line)
      ..lineTo(points.last.dx, baseY)
      ..lineTo(points.first.dx, baseY)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Rect.fromLTRB(0, _topPad, size.width, baseY)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 4.2, Paint()..color = Colors.white);
      canvas.drawCircle(
        points[i],
        4.2,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      _drawText(
        canvas,
        labels[i],
        Offset(points[i].dx, size.height - _bottomAxis / 2),
        fontFamily: fontFamily,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.values != values || old.labels != labels || old.color != color;
}
