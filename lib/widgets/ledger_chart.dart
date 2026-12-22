import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/tokens.dart';

class ChartPoint {
  final String label;
  final double value;
  final bool isFuture;

  const ChartPoint({
    required this.label,
    required this.value,
    this.isFuture = false,
  });
}

class ChartBand {
  final int startIndex;
  final int endIndex;
  const ChartBand(this.startIndex, this.endIndex);
}

class BridgeBar {
  final String label;
  final double start;
  final double end;
  final bool isTotal;
  final bool isPositive;

  const BridgeBar({
    required this.label,
    required this.start,
    required this.end,
    this.isTotal = false,
    this.isPositive = false,
  });
}

class PairedBar {
  final String label;
  final double inValue;
  final double outValue;

  const PairedBar({
    required this.label,
    required this.inValue,
    required this.outValue,
  });
}

enum _ChartMode { steppedLine, sparkline, bridge, pairedBars }

/// Single chart widget covering stepped balance lines, comparison lines,
/// bridge/waterfall, paired bars, and 72x24 account sparklines (05-design.md).
class LedgerChart extends StatefulWidget {
  final _ChartMode _mode;
  final List<ChartPoint> points;
  final List<ChartPoint>? comparePoints;
  final List<ChartBand> alertBands;
  final List<BridgeBar> bridgeBars;
  final List<PairedBar> pairedBars;
  final List<double> sparkValues;
  final String? semanticsLabel;
  final ValueChanged<int?>? onScrubIndex;

  const LedgerChart.steppedLine({
    super.key,
    required this.points,
    this.comparePoints,
    this.alertBands = const [],
    this.semanticsLabel,
    this.onScrubIndex,
  })  : _mode = _ChartMode.steppedLine,
        bridgeBars = const [],
        pairedBars = const [],
        sparkValues = const [];

  const LedgerChart.sparkline({
    super.key,
    required List<double> values,
    this.semanticsLabel,
  })  : _mode = _ChartMode.sparkline,
        sparkValues = values,
        points = const [],
        comparePoints = null,
        alertBands = const [],
        bridgeBars = const [],
        pairedBars = const [],
        onScrubIndex = null;

  const LedgerChart.bridge({
    super.key,
    required this.bridgeBars,
    this.semanticsLabel,
  })  : _mode = _ChartMode.bridge,
        points = const [],
        comparePoints = null,
        alertBands = const [],
        pairedBars = const [],
        sparkValues = const [],
        onScrubIndex = null;

  const LedgerChart.pairedBars({
    super.key,
    required this.pairedBars,
    this.semanticsLabel,
  })  : _mode = _ChartMode.pairedBars,
        points = const [],
        comparePoints = null,
        alertBands = const [],
        bridgeBars = const [],
        sparkValues = const [],
        onScrubIndex = null;

  @override
  State<LedgerChart> createState() => _LedgerChartState();
}

class _LedgerChartState extends State<LedgerChart> {
  int? _scrubIdx;

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);

    if (widget._mode == _ChartMode.sparkline) {
      return Semantics(
        label: widget.semanticsLabel ?? 'Balance trend',
        child: CustomPaint(
          painter: _SparklinePainter(widget.sparkValues, p),
        ),
      );
    }

    if (widget._mode == _ChartMode.steppedLine && widget.points.length < 3) {
      // 05-design.md: With under three days of data, leave the chart out.
      return const SizedBox.shrink();
    }

    return Semantics(
      label: widget.semanticsLabel ?? 'Financial chart',
      child: GestureDetector(
        onLongPressStart: widget._mode == _ChartMode.steppedLine
            ? (d) => _updateScrub(d.localPosition.dx, context)
            : null,
        onLongPressMoveUpdate: widget._mode == _ChartMode.steppedLine
            ? (d) => _updateScrub(d.localPosition.dx, context)
            : null,
        onLongPressEnd: widget._mode == _ChartMode.steppedLine
            ? (_) {
                setState(() => _scrubIdx = null);
                widget.onScrubIndex?.call(null);
              }
            : null,
        child: SizedBox(
          height: 156,
          width: double.infinity,
          child: CustomPaint(
            painter: switch (widget._mode) {
              _ChartMode.steppedLine => _SteppedLinePainter(
                  points: widget.points,
                  comparePoints: widget.comparePoints,
                  alertBands: widget.alertBands,
                  scrubIdx: _scrubIdx,
                  p: p,
                ),
              _ChartMode.bridge => _BridgePainter(bars: widget.bridgeBars, p: p),
              _ChartMode.pairedBars =>
                _PairedBarsPainter(bars: widget.pairedBars, p: p),
              _ChartMode.sparkline => _SparklinePainter(widget.sparkValues, p),
            },
          ),
        ),
      ),
    );
  }

  void _updateScrub(double dx, BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || widget.points.isEmpty) return;
    final plotW = math.max(1.0, box.size.width - 56.0);
    final ratio = (dx / plotW).clamp(0.0, 1.0);
    final idx = (ratio * (widget.points.length - 1)).round();
    if (idx != _scrubIdx) {
      setState(() => _scrubIdx = idx);
      widget.onScrubIndex?.call(idx);
    }
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final LedgerPalette p;
  _SparklinePainter(this.values, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = (maxV - minV).abs() < 1e-6 ? 1.0 : (maxV - minV);

    final paint = Paint()
      ..color = p.ink
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final path = Path();
    for (int i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - ((values[i] - minV) / span) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        final prevY =
            size.height - ((values[i - 1] - minV) / span) * (size.height - 4) - 2;
        path.lineTo(x, prevY);
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values || old.p != p;
}

class _SteppedLinePainter extends CustomPainter {
  final List<ChartPoint> points;
  final List<ChartPoint>? comparePoints;
  final List<ChartBand> alertBands;
  final int? scrubIdx;
  final LedgerPalette p;

  _SteppedLinePainter({
    required this.points,
    this.comparePoints,
    required this.alertBands,
    required this.scrubIdx,
    required this.p,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const gutterW = 56.0;
    const bottomH = 22.0;
    const topPad = 10.0;
    final plotW = math.max(1.0, size.width - gutterW);
    final plotH = math.max(1.0, size.height - bottomH - topPad);

    final allVals = <double>[
      ...points.map((e) => e.value),
      if (comparePoints != null) ...comparePoints!.map((e) => e.value),
    ];
    final rawMin = allVals.reduce(math.min);
    final rawMax = allVals.reduce(math.max);
    final minV = rawMin == rawMax ? rawMin - 10 : rawMin;
    final maxV = rawMin == rawMax ? rawMax + 10 : rawMax;
    final span = maxV - minV;

    double xAt(int i, int total) =>
        total <= 1 ? 0 : plotW * i / (total - 1);
    double yAt(double v) =>
        topPad + plotH - ((v - minV) / span) * plotH;

    // Alert shaded bands
    final bandPaint = Paint()..color = p.alertSoft;
    for (final b in alertBands) {
      final x1 = xAt(b.startIndex.clamp(0, points.length - 1), points.length);
      final x2 = xAt(b.endIndex.clamp(0, points.length - 1), points.length);
      canvas.drawRect(Rect.fromLTRB(x1, topPad, x2, topPad + plotH), bandPaint);
    }

    // 3 horizontal grid lines + right gutter labels
    final gridPaint = Paint()
      ..color = p.line
      ..strokeWidth = 1;
    for (int g = 0; g < 3; g++) {
      final frac = g / 2;
      final val = minV + span * frac;
      final y = yAt(val);
      canvas.drawLine(Offset(0, y), Offset(plotW, y), gridPaint);
      _drawRightLabel(
        canvas,
        _shortScale(val),
        Offset(plotW + 6, y - 8),
        gutterW - 6,
        p.ink3,
      );
    }

    // Comparison line (barMuted)
    if (comparePoints != null && comparePoints!.length >= 2) {
      final cp = Paint()
        ..color = p.barMuted
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      _drawStepped(canvas, comparePoints!, xAt, yAt, cp, dashed: false);
    }

    // Main stepped line (split past solid & future dashed)
    final past = <ChartPoint>[];
    final future = <ChartPoint>[];
    int lastPastIdx = -1;
    for (int i = 0; i < points.length; i++) {
      if (!points[i].isFuture) {
        past.add(points[i]);
        lastPastIdx = i;
      } else {
        if (future.isEmpty && past.isNotEmpty) future.add(past.last);
        future.add(points[i]);
      }
    }

    final mainPaint = Paint()
      ..color = p.ink
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    if (past.length >= 2) {
      _drawSteppedSlice(canvas, points, 0, lastPastIdx, xAt, yAt, mainPaint, dashed: false);
    }
    if (future.length >= 2 && lastPastIdx >= 0) {
      _drawSteppedSlice(
        canvas,
        points,
        lastPastIdx,
        points.length - 1,
        xAt,
        yAt,
        mainPaint,
        dashed: true,
      );
    }

    // Round dot at today (last non-future point)
    if (lastPastIdx >= 0) {
      final cx = xAt(lastPastIdx, points.length);
      final cy = yAt(points[lastPastIdx].value);
      canvas.drawCircle(Offset(cx, cy), 3.5, Paint()..color = p.ink);
    }

    // X-axis first & last labels
    if (points.isNotEmpty) {
      _drawLabel(canvas, points.first.label, Offset(0, topPad + plotH + 4), p.ink3);
      _drawLabel(
        canvas,
        points.last.label,
        Offset(math.max(0, plotW - 44), topPad + plotH + 4),
        p.ink3,
      );
    }

    // Scrub cursor
    if (scrubIdx != null && scrubIdx! < points.length) {
      final sx = xAt(scrubIdx!, points.length);
      canvas.drawLine(
        Offset(sx, topPad),
        Offset(sx, topPad + plotH),
        Paint()
          ..color = p.ink2
          ..strokeWidth = 1,
      );
      canvas.drawCircle(
        Offset(sx, yAt(points[scrubIdx!].value)),
        4,
        Paint()..color = p.ink,
      );
    }
  }

  void _drawStepped(
    Canvas canvas,
    List<ChartPoint> pts,
    double Function(int, int) xAt,
    double Function(double) yAt,
    Paint paint, {
    required bool dashed,
  }) {
    _drawSteppedSlice(canvas, pts, 0, pts.length - 1, xAt, yAt, paint, dashed: dashed);
  }

  void _drawSteppedSlice(
    Canvas canvas,
    List<ChartPoint> pts,
    int start,
    int end,
    double Function(int, int) xAt,
    double Function(double) yAt,
    Paint paint, {
    required bool dashed,
  }) {
    for (int i = start + 1; i <= end; i++) {
      final x0 = xAt(i - 1, pts.length);
      final y0 = yAt(pts[i - 1].value);
      final x1 = xAt(i, pts.length);
      final y1 = yAt(pts[i].value);
      if (dashed) {
        _drawDashedLine(canvas, Offset(x0, y0), Offset(x1, y0), paint);
        _drawDashedLine(canvas, Offset(x1, y0), Offset(x1, y1), paint);
      } else {
        canvas.drawLine(Offset(x0, y0), Offset(x1, y0), paint);
        canvas.drawLine(Offset(x1, y0), Offset(x1, y1), paint);
      }
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total <= 0) return;
    const dash = 4.0;
    const gap = 3.0;
    double d = 0;
    while (d < total) {
      final t0 = d / total;
      final t1 = math.min(d + dash, total) / total;
      canvas.drawLine(Offset.lerp(a, b, t0)!, Offset.lerp(a, b, t1)!, paint);
      d += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SteppedLinePainter old) =>
      old.points != points ||
      old.comparePoints != comparePoints ||
      old.scrubIdx != scrubIdx ||
      old.p != p;
}

class _BridgePainter extends CustomPainter {
  final List<BridgeBar> bars;
  final LedgerPalette p;
  _BridgePainter({required this.bars, required this.p});

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    const gutterW = 56.0;
    const bottomH = 22.0;
    const topPad = 10.0;
    final plotW = math.max(1.0, size.width - gutterW);
    final plotH = math.max(1.0, size.height - bottomH - topPad);

    double maxV = 0;
    for (final b in bars) {
      maxV = math.max(maxV, math.max(b.start, b.end));
    }
    if (maxV <= 0) maxV = 1;

    double yAt(double v) => topPad + plotH - (v / maxV) * plotH;

    // Baseline at 0 in lineStrong
    canvas.drawLine(
      Offset(0, topPad + plotH),
      Offset(plotW, topPad + plotH),
      Paint()
        ..color = p.lineStrong
        ..strokeWidth = 1,
    );
    // Mid and top grid lines
    final gridPaint = Paint()
      ..color = p.line
      ..strokeWidth = 1;
    for (final frac in [0.5, 1.0]) {
      final y = yAt(maxV * frac);
      canvas.drawLine(Offset(0, y), Offset(plotW, y), gridPaint);
      _drawRightLabel(canvas, _shortScale(maxV * frac), Offset(plotW + 6, y - 8), gutterW - 6, p.ink3);
    }

    final slotW = plotW / bars.length;
    final barW = math.min(28.0, slotW * 0.56);

    for (int i = 0; i < bars.length; i++) {
      final b = bars[i];
      final left = i * slotW + (slotW - barW) / 2;
      final top = yAt(math.max(b.start, b.end));
      final bottom = yAt(math.min(b.start, b.end));
      final h = math.max(2.0, bottom - top);

      final Color color;
      if (b.isTotal) {
        color = p.ink;
      } else if (b.isPositive) {
        color = p.inColor;
      } else {
        color = p.barMuted;
      }

      canvas.drawRect(Rect.fromLTWH(left, top, barW, h), Paint()..color = color);
      _drawLabel(
        canvas,
        b.label,
        Offset(left, topPad + plotH + 4),
        p.ink3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BridgePainter old) => old.bars != bars || old.p != p;
}

class _PairedBarsPainter extends CustomPainter {
  final List<PairedBar> bars;
  final LedgerPalette p;
  _PairedBarsPainter({required this.bars, required this.p});

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    const gutterW = 56.0;
    const bottomH = 22.0;
    const topPad = 10.0;
    final plotW = math.max(1.0, size.width - gutterW);
    final plotH = math.max(1.0, size.height - bottomH - topPad);

    double maxV = 0;
    for (final b in bars) {
      maxV = math.max(maxV, math.max(b.inValue, b.outValue));
    }
    if (maxV <= 0) maxV = 1;

    double yAt(double v) => topPad + plotH - (v / maxV) * plotH;

    canvas.drawLine(
      Offset(0, topPad + plotH),
      Offset(plotW, topPad + plotH),
      Paint()
        ..color = p.lineStrong
        ..strokeWidth = 1,
    );
    final gridPaint = Paint()
      ..color = p.line
      ..strokeWidth = 1;
    for (final frac in [0.5, 1.0]) {
      final y = yAt(maxV * frac);
      canvas.drawLine(Offset(0, y), Offset(plotW, y), gridPaint);
      _drawRightLabel(canvas, _shortScale(maxV * frac), Offset(plotW + 6, y - 8), gutterW - 6, p.ink3);
    }

    final slotW = plotW / bars.length;
    final barW = math.min(14.0, slotW * 0.32);

    for (int i = 0; i < bars.length; i++) {
      final b = bars[i];
      final cx = i * slotW + slotW / 2;
      final inTop = yAt(b.inValue);
      final outTop = yAt(b.outValue);

      canvas.drawRect(
        Rect.fromLTRB(cx - barW - 1, inTop, cx - 1, topPad + plotH),
        Paint()..color = p.inColor,
      );
      canvas.drawRect(
        Rect.fromLTRB(cx + 1, outTop, cx + barW + 1, topPad + plotH),
        Paint()..color = p.ink,
      );
      _drawLabel(canvas, b.label, Offset(cx - 12, topPad + plotH + 4), p.ink3);
    }
  }

  @override
  bool shouldRepaint(covariant _PairedBarsPainter old) => old.bars != bars || old.p != p;
}

String _shortScale(double val) {
  final rounded = val.round();
  if (rounded.abs() >= 100000) {
    return '${(rounded / 1000).round()}k';
  }
  return rounded.toString();
}

void _drawLabel(Canvas canvas, String text, Offset offset, Color color) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: LedgerTokens.label(color)),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, offset);
}

void _drawRightLabel(
  Canvas canvas,
  String text,
  Offset offset,
  double width,
  Color color,
) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: LedgerTokens.label(color)),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.right,
  )..layout(minWidth: width, maxWidth: width);
  tp.paint(canvas, offset);
}
