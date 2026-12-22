import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/tokens.dart';

class ChartPoint {
  final String label;
  final double value;
  final bool isFuture;

  /// Where the point sits along the line, in any unit that only grows, such
  /// as milliseconds for a line over time. With no x, points are spread evenly.
  final double? x;

  /// A name drawn beside the step that ends at this point, such as the party
  /// of a big jump.
  final String? note;

  const ChartPoint({
    required this.label,
    required this.value,
    this.isFuture = false,
    this.x,
    this.note,
  });
}

/// Three round values for the grid of a line chart. The lowest is at or under
/// the smallest value and the highest is at or under the largest, so the line
/// may start higher than the lowest and end above the highest. Values that
/// never go under zero get no line under zero.
List<double> lineChartTicks(double minV, double maxV) {
  final range = maxV - minV;
  if (!(range > 0)) {
    final step = _roundStep(math.max(minV.abs(), 1) / 2);
    final base = (minV / step).floorToDouble() * step;
    return [base - step, base, base + step];
  }
  final step = _roundStep(range / 2);
  final unit =
      math.pow(10, (math.log(step) / math.ln10 + 1e-9).floor()).toDouble();
  var bottom =
      (math.min(minV, maxV - 2 * step) / unit + 1e-9).floorToDouble() * unit;
  if (bottom > 0 && bottom < step) bottom = 0;
  if (bottom < 0 && minV >= 0) bottom = 0;
  return [bottom, bottom + step, bottom + 2 * step];
}

double _roundStep(double raw) {
  if (!(raw > 0)) return 1;
  final exp = (math.log(raw) / math.ln10).floor();
  final mag = math.pow(10, exp).toDouble();
  final lead = raw / mag;
  double best = 1;
  double bestDist = double.infinity;
  for (final m in const [1.0, 2.0, 2.5, 3.0, 4.0, 5.0, 10.0]) {
    final d = (math.log(m) - math.log(lead)).abs();
    if (d < bestDist) {
      bestDist = d;
      best = m;
    }
  }
  return best * mag;
}

class ChartBand {
  final int startIndex;
  final int endIndex;

  /// The ends of the band in the units of [ChartPoint.x], for a line over
  /// time. When given they are used in place of the two indexes.
  final double? startX;
  final double? endX;

  /// Words over the band, such as the amount of a gap.
  final String? topLabel;

  /// Words under the band, on the line of the first and last day.
  final String? bottomLabel;

  const ChartBand(this.startIndex, this.endIndex)
      : startX = null,
        endX = null,
        topLabel = null,
        bottomLabel = null;

  const ChartBand.span(
    double this.startX,
    double this.endX, {
    this.topLabel,
    this.bottomLabel,
  })  : startIndex = 0,
        endIndex = 0;
}

/// One bar of a chart, from one value to another.
class ChartBar {
  final double from;
  final double to;
  final Color color;
  const ChartBar(this.from, this.to, this.color);
}

/// The bars that stand over one name at the foot of a chart.
class ChartBarGroup {
  final String label;

  /// The name of the thing being read is written in ink.
  final bool strong;
  final List<ChartBar> bars;
  const ChartBarGroup({
    required this.label,
    required this.bars,
    this.strong = false,
  });
}

enum _ChartMode { steppedLine, sparkline, bars }

/// Single chart widget covering stepped balance lines, comparison lines,
/// the bridge, paired bars, and 72x24 account sparklines (05-design.md).
class LedgerChart extends StatefulWidget {
  final _ChartMode _mode;
  final List<ChartPoint> points;
  final List<ChartPoint>? comparePoints;
  final List<ChartBand> alertBands;
  final List<ChartBarGroup> barGroups;

  /// The widest one bar gets, and the space between the bars of a group.
  final double barWidth;
  final double barGap;
  final List<double> sparkValues;
  final String? semanticsLabel;
  final ValueChanged<int?>? onScrubIndex;

  /// Writes a grid value, such as "70,000". The screen gives it, because the
  /// way digits are grouped belongs to the country's pack.
  final String Function(double value)? scaleLabel;

  /// False leaves out the grid and the gutter, for the small line on Home.
  final bool showScale;

  /// The words under the two ends of the line. They default to the labels of
  /// the first and the last point.
  final String? startLabel;
  final String? endLabel;

  /// Where the line begins and ends along x, when the points carry an x.
  final double? domainStart;
  final double? domainEnd;

  /// A name beside the dot of the line, and one at the end of the line it
  /// is compared with, so the chart needs no legend.
  final String? mainLabel;
  final String? compareLabel;

  final double height;

  const LedgerChart.steppedLine({
    super.key,
    required this.points,
    this.comparePoints,
    this.alertBands = const [],
    this.semanticsLabel,
    this.onScrubIndex,
    this.scaleLabel,
    this.showScale = true,
    this.startLabel,
    this.endLabel,
    this.domainStart,
    this.domainEnd,
    this.mainLabel,
    this.compareLabel,
    this.height = 156,
  })  : _mode = _ChartMode.steppedLine,
        barGroups = const [],
        barWidth = 0,
        barGap = 0,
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
        barGroups = const [],
        barWidth = 0,
        barGap = 0,
        onScrubIndex = null,
        scaleLabel = null,
        showScale = false,
        startLabel = null,
        endLabel = null,
        domainStart = null,
        domainEnd = null,
        mainLabel = null,
        compareLabel = null,
        height = 24;

  /// The bridge of 14 and the paired bars of 21: bars that start at zero or
  /// float where the one before ended, with a name under each group.
  const LedgerChart.bars({
    super.key,
    required List<ChartBarGroup> groups,
    required this.barWidth,
    this.barGap = 0,
    this.height = 156,
    required String Function(double value) this.scaleLabel,
    required String this.semanticsLabel,
  })  : _mode = _ChartMode.bars,
        barGroups = groups,
        points = const [],
        comparePoints = null,
        alertBands = const [],
        sparkValues = const [],
        onScrubIndex = null,
        showScale = true,
        startLabel = null,
        endLabel = null,
        domainStart = null,
        domainEnd = null,
        mainLabel = null,
        compareLabel = null;

  @override
  State<LedgerChart> createState() => _LedgerChartState();
}

/// Lays the points of a stepped line out along x.
class _LineX {
  final List<ChartPoint> points;
  final double left;
  final double width;
  final double? domainStart;
  final double? domainEnd;

  const _LineX({
    required this.points,
    required this.left,
    required this.width,
    this.domainStart,
    this.domainEnd,
  });

  bool get _timed => points.isNotEmpty && points.every((e) => e.x != null);

  double at(int i) {
    if (points.length <= 1) return left;
    if (!_timed) return left + width * i / (points.length - 1);
    final x0 = domainStart ?? points.first.x!;
    final x1 = domainEnd ?? points.last.x!;
    if (!(x1 > x0)) return left;
    return left + width * ((points[i].x! - x0) / (x1 - x0)).clamp(0.0, 1.0);
  }

  /// Where a moment sits, in the units of [ChartPoint.x].
  double atX(double x) {
    if (points.isEmpty) return left;
    final x0 = domainStart ?? points.first.x ?? 0;
    final x1 = domainEnd ?? points.last.x ?? 0;
    if (!(x1 > x0)) return left;
    return left + width * ((x - x0) / (x1 - x0)).clamp(0.0, 1.0);
  }

  /// The point in force at the horizontal position [dx].
  int indexAt(double dx) {
    if (points.isEmpty) return 0;
    if (!_timed) {
      final ratio = ((dx - left) / math.max(1.0, width)).clamp(0.0, 1.0);
      return (ratio * (points.length - 1)).round();
    }
    int idx = 0;
    for (int i = 0; i < points.length; i++) {
      if (at(i) <= dx + 0.5) idx = i;
    }
    return idx;
  }
}

const double _chartGutter = 56.0;
const double _chartInset = 6.0;

class _LedgerChartState extends State<LedgerChart> {
  int? _scrubIdx;

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);

    if (widget._mode == _ChartMode.sparkline) {
      return Semantics(
        label: widget.semanticsLabel ?? '',
        child: CustomPaint(
          painter: _SparklinePainter(widget.sparkValues, p),
        ),
      );
    }

    if (widget._mode == _ChartMode.bars) {
      return _BarsChart(
        groups: widget.barGroups,
        barWidth: widget.barWidth,
        barGap: widget.barGap,
        height: widget.height,
        scaleLabel: widget.scaleLabel!,
        semanticsLabel: widget.semanticsLabel ?? '',
      );
    }

    if (widget._mode == _ChartMode.steppedLine && widget.points.length < 3) {
      // 05-design.md: With under three days of data, leave the chart out.
      return const SizedBox.shrink();
    }

    final scrubs =
        widget._mode == _ChartMode.steppedLine && widget.onScrubIndex != null;

    return Semantics(
      label: widget.semanticsLabel ?? '',
      child: GestureDetector(
        onLongPressStart:
            scrubs ? (d) => _updateScrub(d.localPosition.dx, context) : null,
        onLongPressMoveUpdate:
            scrubs ? (d) => _updateScrub(d.localPosition.dx, context) : null,
        onLongPressEnd: scrubs
            ? (_) {
                setState(() => _scrubIdx = null);
                widget.onScrubIndex?.call(null);
              }
            : null,
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _SteppedLinePainter(
                  points: widget.points,
                  comparePoints: widget.comparePoints,
                  alertBands: widget.alertBands,
                  scrubIdx: _scrubIdx,
                  p: p,
                  scaleLabel: widget.scaleLabel,
                  showScale: widget.showScale,
                  startLabel: widget.startLabel,
                  endLabel: widget.endLabel,
                  domainStart: widget.domainStart,
                  domainEnd: widget.domainEnd,
                  mainLabel: widget.mainLabel,
                  compareLabel: widget.compareLabel,
                ),
          ),
        ),
      ),
    );
  }

  void _updateScrub(double dx, BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || widget.points.isEmpty) return;
    final left = widget.showScale ? 0.0 : _chartInset;
    final plotW = math.max(
      1.0,
      box.size.width - (widget.showScale ? _chartGutter : 2 * _chartInset),
    );
    final idx = _LineX(
      points: widget.points,
      left: left,
      width: plotW,
      domainStart: widget.domainStart,
      domainEnd: widget.domainEnd,
    ).indexAt(dx.clamp(left, left + plotW));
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
  final String Function(double value)? scaleLabel;
  final bool showScale;
  final String? startLabel;
  final String? endLabel;
  final double? domainStart;
  final double? domainEnd;
  final String? mainLabel;
  final String? compareLabel;

  _SteppedLinePainter({
    required this.points,
    this.comparePoints,
    required this.alertBands,
    required this.scrubIdx,
    required this.p,
    this.scaleLabel,
    this.showScale = true,
    this.startLabel,
    this.endLabel,
    this.domainStart,
    this.domainEnd,
    this.mainLabel,
    this.compareLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gutterW = showScale ? _chartGutter : 0.0;
    final left = showScale ? 0.0 : _chartInset;
    const bottomH = 27.0;
    const topPad = 10.0;
    final plotW =
        math.max(1.0, size.width - gutterW - (showScale ? 0.0 : 2 * _chartInset));
    final plotH = math.max(1.0, size.height - bottomH - topPad);
    final right = left + plotW;

    final allVals = <double>[
      ...points.map((e) => e.value),
      if (comparePoints != null) ...comparePoints!.map((e) => e.value),
    ];
    final rawMin = allVals.reduce(math.min);
    final rawMax = allVals.reduce(math.max);

    final ticks = lineChartTicks(rawMin, rawMax);
    final minV = showScale
        ? math.min(ticks.first, rawMin)
        : (rawMin == rawMax ? rawMin - 10 : rawMin);
    final maxV = showScale
        ? math.max(ticks.last, rawMax)
        : (rawMin == rawMax ? rawMax + 10 : rawMax);
    final span = maxV - minV;

    final lineX = _LineX(
      points: points,
      left: left,
      width: plotW,
      domainStart: domainStart,
      domainEnd: domainEnd,
    );
    double yAt(double v) => topPad + plotH - ((v - minV) / span) * plotH;

    // The days of a gap, shaded, with the amount over them and the days
    // under them.
    final bandPaint = Paint()..color = p.alertSoft;
    final bandLabels = <Rect>[];
    for (final b in alertBands) {
      final timed = b.startX != null && b.endX != null;
      final x1 = timed
          ? lineX.atX(b.startX!)
          : lineX.at(b.startIndex.clamp(0, points.length - 1));
      final x2 = timed
          ? lineX.atX(b.endX!)
          : lineX.at(b.endIndex.clamp(0, points.length - 1));
      canvas.drawRect(Rect.fromLTRB(x1, topPad, x2, topPad + plotH), bandPaint);
      for (final (words, y) in [
        (b.topLabel, topPad - 12.0),
        (b.bottomLabel, topPad + plotH + 11),
      ]) {
        if (words == null || words.isEmpty) continue;
        final tp = TextPainter(
          text: TextSpan(text: words, style: LedgerTokens.label(p.alert)),
          textDirection: TextDirection.ltr,
        )..layout();
        final x = ((x1 + x2) / 2 - tp.width / 2)
            .clamp(left, math.max(left, right - tp.width))
            .toDouble();
        tp.paint(canvas, Offset(x, y));
        bandLabels.add(Rect.fromLTWH(x, y, tp.width, tp.height));
      }
    }

    // Three round grid lines, with their values in the gutter on the right.
    if (showScale) {
      final gridPaint = Paint()
        ..color = p.line
        ..strokeWidth = 1;
      for (final val in ticks) {
        final y = yAt(val);
        canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
        _drawRightLabel(
          canvas,
          scaleLabel != null ? scaleLabel!(val) : _shortScale(val),
          Offset(right + 6, y - 8),
          gutterW - 6,
          p.ink3,
        );
      }
    }

    // The line it is compared with.
    if (comparePoints != null && comparePoints!.length >= 2) {
      final cp = Paint()
        ..color = p.barMuted
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      final cx = _LineX(
        points: comparePoints!,
        left: left,
        width: plotW,
        domainStart: domainStart,
        domainEnd: domainEnd,
      );
      if (compareLabel != null && compareLabel!.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: compareLabel,
            style: LedgerTokens.label(p.ink3),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final endX = cx.at(comparePoints!.length - 1);
        tp.paint(
          canvas,
          Offset(
            (endX - tp.width).clamp(left, math.max(left, right - tp.width)),
            math.max(0, yAt(comparePoints!.last.value) - tp.height - 4),
          ),
        );
      }
      _drawSteppedSlice(
        canvas,
        comparePoints!,
        0,
        comparePoints!.length - 1,
        cx.at,
        yAt,
        cp,
        dashed: false,
      );
    }

    // The line itself: solid up to today, dashed for money still ahead.
    int lastPastIdx = -1;
    for (int i = 0; i < points.length; i++) {
      if (!points[i].isFuture) lastPastIdx = i;
    }
    final hasFuture = lastPastIdx < points.length - 1;

    final mainPaint = Paint()
      ..color = p.ink
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    if (lastPastIdx >= 1) {
      _drawSteppedSlice(
          canvas, points, 0, lastPastIdx, lineX.at, yAt, mainPaint,
          dashed: false);
    }
    if (hasFuture && lastPastIdx >= 0) {
      _drawSteppedSlice(
        canvas,
        points,
        lastPastIdx,
        points.length - 1,
        lineX.at,
        yAt,
        mainPaint,
        dashed: true,
      );
    }

    // A round dot at today, and one where the money ahead ends.
    if (lastPastIdx >= 0) {
      canvas.drawCircle(
        Offset(lineX.at(lastPastIdx), yAt(points[lastPastIdx].value)),
        3.5,
        Paint()..color = p.ink,
      );
    }
    if (hasFuture) {
      canvas.drawCircle(
        Offset(lineX.at(points.length - 1), yAt(points.last.value)),
        3.5,
        Paint()..color = p.ink,
      );
    }

    // The name of the line itself, beside its dot.
    if (mainLabel != null && mainLabel!.isNotEmpty && lastPastIdx >= 0) {
      final tp = TextPainter(
        text: TextSpan(text: mainLabel, style: LedgerTokens.label(p.ink)),
        textDirection: TextDirection.ltr,
      )..layout();
      final dotX = lineX.at(lastPastIdx);
      final dotY = yAt(points[lastPastIdx].value);
      final fitsRight = dotX + 8 + tp.width <= right;
      tp.paint(
        canvas,
        Offset(
          fitsRight ? dotX + 8 : dotX - 8 - tp.width,
          math.min(dotY + 4, topPad + plotH - tp.height),
        ),
      );
    }

    // The names of big jumps, beside them.
    _drawNotes(canvas, lineX, yAt, left, right, topPad, topPad + plotH);

    // The first and the last day, under the two ends.
    if (points.isNotEmpty) {
      final labelY = topPad + plotH + 11;
      // The days of a gap take the place of a day they would sit on.
      bool clear(Rect r) => bandLabels.every((b) => !b.overlaps(r.inflate(4)));
      final first = TextPainter(
        text: TextSpan(
          text: startLabel ?? points.first.label,
          style: LedgerTokens.label(p.ink3),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final firstAt = Offset(left - (showScale ? 0 : _chartInset), labelY);
      if (clear(firstAt & first.size)) first.paint(canvas, firstAt);
      final last = endLabel ?? points.last.label;
      final tp = TextPainter(
        text: TextSpan(text: last, style: LedgerTokens.label(p.ink3)),
        textDirection: TextDirection.ltr,
      )..layout();
      final lastAt = Offset(
        math.max(0, right + (showScale ? 0 : _chartInset) - tp.width),
        labelY,
      );
      if (clear(lastAt & tp.size)) tp.paint(canvas, lastAt);
    }

    // The upright line while a finger is held on the chart.
    if (scrubIdx != null && scrubIdx! < points.length) {
      final sx = lineX.at(scrubIdx!);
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

  void _drawNotes(
    Canvas canvas,
    _LineX lineX,
    double Function(double) yAt,
    double left,
    double right,
    double top,
    double bottom,
  ) {
    // Every piece of the line, to keep a name off it.
    final segments = <Rect>[];
    for (int i = 1; i < points.length; i++) {
      final x0 = lineX.at(i - 1);
      final x1 = lineX.at(i);
      final y0 = yAt(points[i - 1].value);
      final y1 = yAt(points[i].value);
      segments.add(Rect.fromLTRB(x0, y0, x1, y0));
      segments.add(Rect.fromLTRB(x1, math.min(y0, y1), x1, math.max(y0, y1)));
    }
    bool free(Rect r) {
      if (r.left < left || r.right > right) return false;
      if (r.top < 0 || r.bottom > bottom) return false;
      final grown = r.inflate(2);
      for (final s in segments) {
        if (s.right >= grown.left &&
            s.left <= grown.right &&
            s.bottom >= grown.top &&
            s.top <= grown.bottom) {
          return false;
        }
      }
      return true;
    }

    for (int i = 1; i < points.length; i++) {
      final note = points[i].note;
      if (note == null || note.isEmpty) continue;
      final tp = TextPainter(
        text: TextSpan(text: note, style: LedgerTokens.label(p.ink2)),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = lineX.at(i);
      final yOld = yAt(points[i - 1].value);
      final yNew = yAt(points[i].value);
      final yMid = (yOld + yNew) / 2;
      final rises = yNew < yOld;
      final nextX = i + 1 < points.length ? lineX.at(i + 1) : right;

      Rect at(double lx, double cy) =>
          Rect.fromLTWH(lx, cy - tp.height / 2, tp.width, tp.height);
      final tries = <Rect>[
        if (rises) at(nextX + 6, yNew),
        if (rises) at(x + 6, yNew),
        at(x + 6, yMid),
        if (!rises) at(x + 6, yNew - tp.height / 2 - 4),
        at(x - 6 - tp.width, yMid),
      ];
      for (final r in tries) {
        if (free(r)) {
          tp.paint(canvas, r.topLeft);
          segments.add(r);
          break;
        }
      }
    }
  }

  void _drawSteppedSlice(
    Canvas canvas,
    List<ChartPoint> pts,
    int start,
    int end,
    double Function(int) xAt,
    double Function(double) yAt,
    Paint paint, {
    required bool dashed,
  }) {
    for (int i = start + 1; i <= end; i++) {
      final x0 = xAt(i - 1);
      final y0 = yAt(pts[i - 1].value);
      final x1 = xAt(i);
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
      old.alertBands != alertBands ||
      old.mainLabel != mainLabel ||
      old.compareLabel != compareLabel ||
      old.scrubIdx != scrubIdx ||
      old.showScale != showScale ||
      old.startLabel != startLabel ||
      old.endLabel != endLabel ||
      old.p != p;
}

String _shortScale(double val) {
  final rounded = val.round();
  if (rounded.abs() >= 100000) {
    return '${(rounded / 1000).round()}k';
  }
  return rounded.toString();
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

/// The bridge of 14 and the paired bars of 21, as they are drawn: bars that
/// start at zero or float where the one before ended, a name centred under
/// each, and round values in a 56 wide gutter on the right.
class _BarsChart extends StatelessWidget {
  final List<ChartBarGroup> groups;

  /// The widest one bar gets, and the space between the bars of a group.
  final double barWidth;
  final double barGap;
  final double height;
  final String Function(double value) scaleLabel;
  final String semanticsLabel;

  const _BarsChart({
    required this.groups,
    required this.barWidth,
    this.barGap = 0,
    this.height = 156,
    required this.scaleLabel,
    required this.semanticsLabel,
  });

  static const double gutter = 56;
  static const double nameBand = 22;
  static const double topPad = 6;

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    double low = 0;
    double high = 0;
    for (final g in groups) {
      for (final b in g.bars) {
        low = math.min(low, math.min(b.from, b.to));
        high = math.max(high, math.max(b.from, b.to));
      }
    }
    // Three round grid lines: zero, a round step, and twice the step. A bar
    // may stand taller than the top one.
    final round = lineChartTicks(0, high > 0 ? high : 1);
    final step = round[1] - round[0];
    final ticks = <double>[0, step, 2 * step];
    final top = math.max(high, 2 * step);
    final plotH = height - nameBand - topPad;
    double yAt(double v) => topPad + plotH * (top - v) / (top - low);

    return Semantics(
      label: semanticsLabel,
      container: true,
      child: ExcludeSemantics(
        // The names sit in a band of a fixed height, like those the shared
        // chart paints.
        child: MediaQuery.withNoTextScaling(
          child: SizedBox(
            height: height,
            child: LayoutBuilder(
              builder: (context, c) {
                final plotW = math.max(1.0, c.maxWidth - gutter);
                final slot = plotW / groups.length;
                // Names that would run into each other are thinned out,
                // counted back from the newest.
                final every = math.max(1, (28 / slot).ceil());
                final nameW = slot * every;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _BarsPainter(
                          groups: groups,
                          ticks: ticks,
                          low: low,
                          top: top,
                          barWidth: barWidth,
                          barGap: barGap,
                          p: p,
                        ),
                      ),
                    ),
                    for (final t in ticks)
                      Positioned(
                        right: 0,
                        top: yAt(t) - 8,
                        width: gutter - 6,
                        child: Text(
                          scaleLabel(t),
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          style: LedgerTokens.label(p.ink3),
                        ),
                      ),
                    for (int i = 0; i < groups.length; i++)
                      if ((groups.length - 1 - i) % every == 0)
                        Positioned(
                          left: ((i + 0.5) * slot - nameW / 2)
                              .clamp(0.0, math.max(0.0, plotW - nameW)),
                          width: nameW,
                          top: topPad + plotH + 6,
                          child: Text(
                            groups[i].label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.visible,
                            style: LedgerTokens.label(
                              groups[i].strong ? p.ink : p.ink3,
                            ),
                          ),
                        ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<ChartBarGroup> groups;
  final List<double> ticks;
  final double low;
  final double top;
  final double barWidth;
  final double barGap;
  final LedgerPalette p;

  _BarsPainter({
    required this.groups,
    required this.ticks,
    required this.low,
    required this.top,
    required this.barWidth,
    required this.barGap,
    required this.p,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (groups.isEmpty) return;
    final plotW = math.max(1.0, size.width - _BarsChart.gutter);
    final plotH = size.height - _BarsChart.nameBand - _BarsChart.topPad;
    double yAt(double v) =>
        _BarsChart.topPad + plotH * (top - v) / (top - low);

    // The grid. Bars start at zero, and that line is the stronger one.
    for (final t in ticks) {
      final y = yAt(t).roundToDouble() + 0.5;
      canvas.drawLine(
        Offset(0, y),
        Offset(plotW, y),
        Paint()
          ..color = t == 0 ? p.lineStrong : p.line
          ..strokeWidth = 1,
      );
    }

    final slot = plotW / groups.length;
    for (int i = 0; i < groups.length; i++) {
      final bars = groups[i].bars;
      if (bars.isEmpty) continue;
      final gaps = barGap * (bars.length - 1);
      final w = math
          .max(1.0, math.min(barWidth, (slot * 0.68 - gaps) / bars.length))
          .floorToDouble();
      var x = (i * slot + (slot - (w * bars.length + gaps)) / 2).roundToDouble();
      for (final b in bars) {
        if (b.from != b.to) {
          var y0 = yAt(math.max(b.from, b.to)).roundToDouble();
          var y1 = yAt(math.min(b.from, b.to)).roundToDouble();
          // The smallest bar is 2 high, around where it belongs.
          if (y1 - y0 < 2) {
            final mid = ((y0 + y1) / 2).roundToDouble();
            y0 = mid - 1;
            y1 = mid + 1;
          }
          canvas.drawRect(
            Rect.fromLTRB(x, y0, x + w, y1),
            Paint()..color = b.color,
          );
        }
        x += w + barGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) => true;
}
