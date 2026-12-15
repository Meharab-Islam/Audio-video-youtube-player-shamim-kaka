import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../services/equalizer.dart';

/// Opens the equalizer as a bottom sheet.
void showEqualizer(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _EqualizerSheet(),
  );
}

String _hz(int f) => f >= 1000 ? '${f ~/ 1000}k' : '$f';

String _db(double v) {
  final r = v.round() == v ? v.round().toString() : v.toStringAsFixed(1);
  return v > 0 ? '+$r' : r;
}

class _EqualizerSheet extends StatelessWidget {
  const _EqualizerSheet();

  @override
  Widget build(BuildContext context) {
    final eq = Equalizer.instance;
    final t = Theme.of(context);
    final s = t.colorScheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: eq,
        builder: (context, _) {
          final on = eq.enabled;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Equalizer',
                        style: t.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: eq.isFlat && eq.preset == 'Flat'
                          ? null
                          : eq.reset,
                      child: const Text('Reset'),
                    ),
                    Switch(value: on, onChanged: eq.setEnabled),
                  ],
                ),
                const SizedBox(height: 6),
                // Presets
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: Equalizer.presets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final p = Equalizer.presets[i];
                      return ChoiceChip(
                        label: Text(p.name),
                        selected: eq.preset == p.name,
                        onSelected: (_) => eq.applyPreset(p),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Opacity(
                  opacity: on ? 1 : 0.45,
                  child: IgnorePointer(
                    ignoring: !on,
                    child: Column(
                      children: [
                        // Frequency response curve
                        SizedBox(
                          height: 64,
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _CurvePainter(
                              gains: eq.gains,
                              color: s.primary,
                              grid: s.outlineVariant,
                            ),
                          ),
                        ),
                        // Band sliders
                        SizedBox(
                          height: 200,
                          child: Row(
                            children: [
                              for (var i = 0; i < Equalizer.bands.length; i++)
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        _db(eq.gains[i]),
                                        style: t.textTheme.labelSmall?.copyWith(
                                          color: s.onSurfaceVariant,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: RotatedBox(
                                          quarterTurns: 3,
                                          child: SliderTheme(
                                            data: SliderTheme.of(context)
                                                .copyWith(
                                                  trackHeight: 3,
                                                  overlayShape:
                                                      SliderComponentShape
                                                          .noOverlay,
                                                  thumbShape:
                                                      const RoundSliderThumbShape(
                                                        enabledThumbRadius: 7,
                                                      ),
                                                ),
                                            child: Slider(
                                              value: eq.gains[i],
                                              min: -Equalizer.maxDb,
                                              max: Equalizer.maxDb,
                                              divisions: 48,
                                              onChanged: (v) =>
                                                  eq.setBand(i, v),
                                              onChangeEnd: (_) => eq.commit(),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Text(
                                        _hz(Equalizer.bands[i]),
                                        style: t.textTheme.labelSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        _Knob(
                          label: 'Bass boost',
                          value: eq.bass,
                          min: 0,
                          max: 12,
                          onChanged: eq.setBass,
                        ),
                        _Knob(
                          label: 'Preamp',
                          value: eq.preamp,
                          min: -12,
                          max: 12,
                          onChanged: eq.setPreamp,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Knob extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  const _Knob({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: t.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) * 2).round(),
            onChanged: onChanged,
            onChangeEnd: (_) => Equalizer.instance.commit(),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            '${_db(value)} dB',
            textAlign: TextAlign.end,
            style: t.textTheme.labelMedium?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Smooth response curve through the band gains, with a 0 dB centre line.
class _CurvePainter extends CustomPainter {
  final List<double> gains;
  final Color color;
  final Color grid;
  _CurvePainter({required this.gains, required this.color, required this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    final n = gains.length;
    final pts = [
      for (var i = 0; i < n; i++)
        Offset(
          size.width * (i + 0.5) / n,
          mid - gains[i] / Equalizer.maxDb * (mid - 4),
        ),
    ];
    final path = Path()..moveTo(0, pts.first.dy);
    path.lineTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final cx = (a.dx + b.dx) / 2;
      path.cubicTo(cx, a.dy, cx, b.dy, b.dx, b.dy);
    }
    path.lineTo(size.width, pts.last.dy);
    final fill = Path.from(path)
      ..lineTo(size.width, mid)
      ..lineTo(0, mid)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.color != color || !listEquals(old.gains, gains);
}
