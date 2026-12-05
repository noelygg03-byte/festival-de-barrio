import 'package:flutter/material.dart';

import '../../shared/design/tokens.dart';
import '../../shared/widgets/festival_dialog.dart';

/// Elegir una hora en formato de 24 horas tocando casillas: primero la hora
/// (00–23) y después los minutos, de 5 en 5. Todo queda a la vista, sin el
/// reloj redondo, y con casillas grandes para el móvil.
Future<TimeOfDay?> showHourGridPicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String title = 'Elige la hora',
}) => showDialog<TimeOfDay>(
  context: context,
  builder: (_) => HourGridPicker(initialTime: initialTime, title: title),
);

class HourGridPicker extends StatefulWidget {
  const HourGridPicker({
    required this.initialTime,
    this.title = 'Elige la hora',
    super.key,
  });

  final TimeOfDay initialTime;
  final String title;

  @override
  State<HourGridPicker> createState() => _HourGridPickerState();
}

class _HourGridPickerState extends State<HourGridPicker> {
  late int _hour = widget.initialTime.hour;
  late int _minute = widget.initialTime.minute;

  /// Minutos de 5 en 5; si la actividad ya tenía otro minuto (p. ej. 08:42)
  /// también se ofrece, para no cambiarlo sin querer.
  List<int> get _minutes {
    final values = [for (var m = 0; m < 60; m += 5) m];
    if (!values.contains(widget.initialTime.minute)) {
      values
        ..add(widget.initialTime.minute)
        ..sort();
    }
    return values;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.inkSoft,
        fontSize: 13,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _grid({
    required List<int> values,
    required int selected,
    required String semanticsPrefix,
    required ValueChanged<int> onTap,
  }) {
    const columns = 6;
    const gap = 6.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final value in values)
              _Cell(
                width: width,
                text: _two(value),
                selected: value == selected,
                semanticsLabel: '$semanticsPrefix ${_two(value)}',
                onTap: () => onTap(value),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FestivalDialog(
      icon: Icons.schedule_rounded,
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Semantics(
                liveRegion: true,
                label: 'Hora elegida',
                child: Text(
                  '${_two(_hour)}:${_two(_minute)}',
                  style: const TextStyle(
                    color: AppColors.greenDeep,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _label('Hora'),
            _grid(
              values: [for (var h = 0; h < 24; h++) h],
              selected: _hour,
              semanticsPrefix: 'Hora',
              onTap: (h) => setState(() => _hour = h),
            ),
            const SizedBox(height: 16),
            _label('Minutos'),
            _grid(
              values: _minutes,
              selected: _minute,
              semanticsPrefix: 'Minuto',
              onTap: (m) => setState(() => _minute = m),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, TimeOfDay(hour: _hour, minute: _minute)),
          child: const Text('Aceptar'),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.width,
    required this.text,
    required this.selected,
    required this.semanticsLabel,
    required this.onTap,
  });

  final double width;
  final String text;
  final bool selected;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: 40,
        child: Material(
          color: selected ? AppColors.greenDeep : AppColors.field,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? AppColors.greenDeep : AppColors.fieldBorder,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Center(
              child: Text(
                text,
                style: TextStyle(
                  color: selected ? Colors.white : AppColors.ink,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
