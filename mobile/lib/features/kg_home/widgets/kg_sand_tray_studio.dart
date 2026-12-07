/// «صينية الرمل الورقية التفاعلية» (Pillar 2) — tactile finger-tracing sand
/// tray for all 28 Arabic letters (`assets/data/kg_letter_strokes.json`) and
/// pre-writing strokes (`stage == 'pre_strokes'`).
///
/// Designed for parent-child co-play:
/// - Solid paper-cut wooden tray frame + warm ivory sand grain canvas.
/// - Clean SVG path parser (`M`, `L`, `Q`, `Z`) mapped from the 600×600 Noto
///   Naskh Arabic reference coordinates.
/// - Eager pan gesture recognizer inside the sand bed so vertical letter
///   strokes (like `أ` and `ل`) are never stolen by an enclosing `ListView`.
/// - Guided stroke demonstration (`kg_sand_tray_demo`) via `PathMetrics` that
///   respects `reduceMotion(context)` and never loops endlessly.
/// - Gentle eight-point golden paper star badge when ≥ 65% of the letter path
///   is covered — zero scores, zero percentages on screen, zero failure states.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../../core/haptics.dart';
import '../../../core/motion.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../tools/data/hijri_date.dart' show arabicDigits;
import '../data/kg_home_models.dart' show KgStrand;
import 'kg_paper_diorama.dart';

// ── Data Models & SVG Path Parser ───────────────────────────────────────────

class KgStrokeArrow {
  const KgStrokeArrow({required this.x, required this.y, required this.deg});
  final double x;
  final double y;
  final double deg;

  factory KgStrokeArrow.fromJson(Map<String, dynamic> j) => KgStrokeArrow(
    x: (j['x'] as num?)?.toDouble() ?? 300,
    y: (j['y'] as num?)?.toDouble() ?? 300,
    deg: (j['deg'] as num?)?.toDouble() ?? 0,
  );
}

class KgLetterStroke {
  const KgLetterStroke({
    required this.order,
    required this.d,
    required this.start,
    required this.end,
    this.arrows = const [],
  });

  final int order;
  final String d;
  final Offset start;
  final Offset end;
  final List<KgStrokeArrow> arrows;

  factory KgLetterStroke.fromJson(Map<String, dynamic> j) {
    final s = j['start'] is Map ? j['start'] as Map : const {};
    final e = j['end'] is Map ? j['end'] as Map : const {};
    final rawArrows = j['arrows'];
    return KgLetterStroke(
      order: (j['num'] as num?)?.toInt() ?? 1,
      d: (j['d'] as String?) ?? '',
      start: Offset(
        (s['x'] as num?)?.toDouble() ?? 300,
        (s['y'] as num?)?.toDouble() ?? 200,
      ),
      end: Offset(
        (e['x'] as num?)?.toDouble() ?? 300,
        (e['y'] as num?)?.toDouble() ?? 350,
      ),
      arrows: rawArrows is List
          ? [
              for (final a in rawArrows)
                if (a is Map)
                  KgStrokeArrow.fromJson(Map<String, dynamic>.from(a)),
            ]
          : const [],
    );
  }
}

class KgLetterGlyphSpec {
  const KgLetterGlyphSpec({
    required this.letter,
    required this.name,
    required this.summaryBadge,
    required this.glyphD,
    this.dots = const [],
    this.strokes = const [],
  });

  final String letter;
  final String name;
  final String summaryBadge;
  final String glyphD;
  final List<Offset> dots;
  final List<KgLetterStroke> strokes;

  factory KgLetterGlyphSpec.fromJson(String key, Map<String, dynamic> j) {
    final rawDots = j['dots'];
    final rawStrokes = j['strokes'];
    return KgLetterGlyphSpec(
      letter: key,
      name: (j['name'] as String?) ?? key,
      summaryBadge: (j['summary_badge'] as String?) ?? '',
      glyphD: (j['glyph_d'] as String?) ?? '',
      dots: rawDots is List
          ? [
              for (final d in rawDots)
                if (d is Map)
                  Offset(
                    (d['cx'] as num?)?.toDouble() ??
                        (d['x'] as num?)?.toDouble() ??
                        300,
                    (d['cy'] as num?)?.toDouble() ??
                        (d['y'] as num?)?.toDouble() ??
                        250,
                  ),
            ]
          : const [],
      strokes: rawStrokes is List
          ? [
              for (final s in rawStrokes)
                if (s is Map)
                  KgLetterStroke.fromJson(Map<String, dynamic>.from(s)),
            ]
          : const [],
    );
  }
}

class KgLetterStrokesBook {
  const KgLetterStrokesBook({
    required this.canvasSize,
    required this.baselineY,
    required this.letters,
  });

  final double canvasSize;
  final double baselineY;
  final Map<String, KgLetterGlyphSpec> letters;

  static KgLetterStrokesBook? _cached;
  static Future<KgLetterStrokesBook>? _loading;

  /// Loads and caches `assets/data/kg_letter_strokes.json`.
  static Future<KgLetterStrokesBook> load() {
    if (_cached != null) return Future.value(_cached!);
    return _loading ??= _loadFromBundle();
  }

  static Future<KgLetterStrokesBook> _loadFromBundle() async {
    try {
      final raw = await rootBundle.loadString(
        'assets/data/kg_letter_strokes.json',
      );
      final parsed = KgLetterStrokesBook.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      _cached = parsed;
      return parsed;
    } finally {
      _loading = null;
    }
  }

  factory KgLetterStrokesBook.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] is Map
        ? Map<String, dynamic>.from(json['meta'] as Map)
        : const <String, dynamic>{};
    final rawLetters = json['letters'] is Map
        ? Map<String, dynamic>.from(json['letters'] as Map)
        : const <String, dynamic>{};
    final map = <String, KgLetterGlyphSpec>{};
    rawLetters.forEach((key, value) {
      if (value is Map) {
        map[key] = KgLetterGlyphSpec.fromJson(
          key,
          Map<String, dynamic>.from(value),
        );
      }
    });
    return KgLetterStrokesBook(
      canvasSize: (meta['canvas'] as num?)?.toDouble() ?? 600.0,
      baselineY: (meta['baseline_y'] as num?)?.toDouble() ?? 360.0,
      letters: map,
    );
  }

  /// Resolves an Arabic letter key (normalizing bare Alif variants to `أ`).
  KgLetterGlyphSpec? lookup(String? rawLetter) {
    if (rawLetter == null || rawLetter.trim().isEmpty) return null;
    final clean = rawLetter.trim();
    if (letters.containsKey(clean)) return letters[clean];
    final first = clean.characters.first;
    if (letters.containsKey(first)) return letters[first];
    if (const {'ا', 'إ', 'آ', 'ء'}.contains(first)) return letters['أ'];
    if (first == 'ة') return letters['ه'];
    if (first == 'ى') return letters['ي'];
    return null;
  }

  /// Four pre-writing strokes (`stage == 'pre_strokes'`) in the same 600×600
  /// coordinate space so pre-writing weeks get the exact same sand tray studio.
  static List<KgLetterGlyphSpec> preStrokes(AppLocalizations l10n) => [
    KgLetterGlyphSpec(
      letter: '|',
      name: l10n.kgAtelierPreStrokeVertical,
      summaryBadge: '',
      glyphD: 'M288 125 L312 125 L312 435 L288 435 Z',
      strokes: const [
        KgLetterStroke(
          order: 1,
          d: 'M300 135 L300 425',
          start: Offset(300, 135),
          end: Offset(300, 425),
          arrows: [KgStrokeArrow(x: 300, y: 280, deg: 90)],
        ),
      ],
    ),
    KgLetterGlyphSpec(
      letter: '—',
      name: l10n.kgAtelierPreStrokeHorizontal,
      summaryBadge: '',
      glyphD: 'M140 348 L460 348 L460 372 L140 372 Z',
      strokes: const [
        KgLetterStroke(
          order: 1,
          d: 'M450 360 L150 360',
          start: Offset(450, 360),
          end: Offset(150, 360),
          arrows: [KgStrokeArrow(x: 300, y: 360, deg: 180)],
        ),
      ],
    ),
    KgLetterGlyphSpec(
      letter: '/',
      name: l10n.kgAtelierPreStrokeSlant,
      summaryBadge: '',
      glyphD: 'M412 140 L432 154 L208 424 L188 410 Z',
      strokes: const [
        KgLetterStroke(
          order: 1,
          d: 'M420 148 L198 416',
          start: Offset(420, 148),
          end: Offset(198, 416),
          arrows: [KgStrokeArrow(x: 309, y: 282, deg: 130)],
        ),
      ],
    ),
    KgLetterGlyphSpec(
      letter: '◠',
      name: l10n.kgAtelierPreStrokeArc,
      summaryBadge: '',
      glyphD:
          'M420 360 Q420 185 300 185 Q180 185 180 360 L206 360 Q206 212 300 212 Q394 212 394 360 Z',
      strokes: const [
        KgLetterStroke(
          order: 1,
          d: 'M407 355 Q407 198 300 198 Q193 198 193 355',
          start: Offset(407, 355),
          end: Offset(193, 355),
          arrows: [KgStrokeArrow(x: 300, y: 198, deg: 180)],
        ),
      ],
    ),
  ];
}

final RegExp _svgTokenRe = RegExp(r'[A-Za-z]|-?\d+(?:\.\d+)?');
final Expando<Rect> _glyphBoundsCache = Expando<Rect>('kgGlyphUnifiedBounds');

/// Parses an SVG path string (`M`, `L`, `Q`, `Z` — and relative lowercase
/// equivalents) in raw `sourceCanvas` coordinates (`600×600`) without scaling.
Path parseRawKgSvgPath(String d) {
  final path = Path();
  if (d.isEmpty) return path;

  final tokens = _svgTokenRe
      .allMatches(d)
      .map((m) => m.group(0)!)
      .toList(growable: false);

  var i = 0;
  String? cmd;
  var curX = 0.0;
  var curY = 0.0;
  var startX = 0.0;
  var startY = 0.0;

  bool hasNumber() =>
      i < tokens.length && double.tryParse(tokens[i]) != null;
  double nextNum() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    final tok = tokens[i];
    if (double.tryParse(tok) == null) {
      cmd = tok;
      i++;
    } else if (cmd == null) {
      i++;
      continue;
    }

    switch (cmd) {
      case 'M':
        if (!hasNumber()) break;
        curX = nextNum();
        if (!hasNumber()) break;
        curY = nextNum();
        startX = curX;
        startY = curY;
        path.moveTo(curX, curY);
        cmd = 'L';
      case 'm':
        if (!hasNumber()) break;
        curX += nextNum();
        if (!hasNumber()) break;
        curY += nextNum();
        startX = curX;
        startY = curY;
        path.moveTo(curX, curY);
        cmd = 'l';
      case 'L':
        while (hasNumber()) {
          curX = nextNum();
          if (!hasNumber()) break;
          curY = nextNum();
          path.lineTo(curX, curY);
        }
      case 'l':
        while (hasNumber()) {
          curX += nextNum();
          if (!hasNumber()) break;
          curY += nextNum();
          path.lineTo(curX, curY);
        }
      case 'Q':
        while (hasNumber()) {
          final cx = nextNum();
          if (!hasNumber()) break;
          final cy = nextNum();
          if (!hasNumber()) break;
          curX = nextNum();
          if (!hasNumber()) break;
          curY = nextNum();
          path.quadraticBezierTo(cx, cy, curX, curY);
        }
      case 'q':
        while (hasNumber()) {
          final cx = curX + nextNum();
          if (!hasNumber()) break;
          final cy = curY + nextNum();
          if (!hasNumber()) break;
          curX += nextNum();
          if (!hasNumber()) break;
          curY += nextNum();
          path.quadraticBezierTo(cx, cy, curX, curY);
        }
      case 'Z':
      case 'z':
        path.close();
        curX = startX;
        curY = startY;
        cmd = null;
      default:
        cmd = null;
    }
  }
  return path;
}

/// Computes and caches the unified bounding box of [spec] in raw `600×600`
/// coordinates (combining `glyphD`, `strokes`, start/end points, and `dots`),
/// enforcing a minimum `220×220` span so single dots or short strokes never
/// over-inflate.
Rect computeKgGlyphUnifiedBounds(
  KgLetterGlyphSpec spec, {
  double sourceCanvas = 600.0,
  double minSpan = 220.0,
}) {
  final cached = _glyphBoundsCache[spec];
  if (cached != null) return cached;

  Rect? merged;
  void include(Rect r) {
    if (r.isEmpty && r.width == 0 && r.height == 0) return;
    merged = merged == null ? r : merged!.expandToInclude(r);
  }

  final rawGlyph = parseRawKgSvgPath(spec.glyphD);
  if (spec.glyphD.isNotEmpty) {
    final gb = rawGlyph.getBounds();
    if (!gb.isEmpty) include(gb);
  }

  for (final s in spec.strokes) {
    if (s.d.isNotEmpty) {
      final sb = parseRawKgSvgPath(s.d).getBounds();
      if (sb.width > 0 || sb.height > 0) include(sb);
    }
    include(Rect.fromCircle(center: s.start, radius: 10));
    include(Rect.fromCircle(center: s.end, radius: 6));
  }

  for (final dot in spec.dots) {
    include(Rect.fromCircle(center: dot, radius: 19));
  }

  final fallbackCenter = Offset(sourceCanvas / 2.0, sourceCanvas / 2.0);
  final raw =
      merged ??
      Rect.fromCenter(center: fallbackCenter, width: minSpan, height: minSpan);
  final center = raw.center;
  final result = Rect.fromCenter(
    center: center,
    width: math.max(raw.width, minSpan),
    height: math.max(raw.height, minSpan),
  );
  _glyphBoundsCache[spec] = result;
  return result;
}

({double scale, Offset origin, Offset targetCenter}) _resolveKgTransform({
  required Size targetSize,
  required double sourceCanvas,
  KgLetterGlyphSpec? spec,
}) {
  if (spec == null) {
    final side = math.min(targetSize.width, targetSize.height);
    final scale = side / sourceCanvas;
    return (
      scale: scale,
      origin: Offset(sourceCanvas / 2.0, sourceCanvas / 2.0),
      targetCenter: Offset(targetSize.width / 2.0, targetSize.height / 2.0),
    );
  }
  final bounds = computeKgGlyphUnifiedBounds(spec, sourceCanvas: sourceCanvas);
  // Target ~66% of tray height (within 62%–70% sweet spot) and at most 78% of width.
  final scaleY = (targetSize.height * 0.66) / bounds.height;
  final scaleX = (targetSize.width * 0.78) / bounds.width;
  final scale = math.min(scaleX, scaleY);
  return (
    scale: scale,
    origin: bounds.center,
    targetCenter: Offset(targetSize.width / 2.0, targetSize.height / 2.0),
  );
}

/// Parses an SVG path string (`M`, `L`, `Q`, `Z` — and relative lowercase
/// equivalents) in `[sourceCanvas] × [sourceCanvas]` coordinates into a
/// `dart:ui` [Path] fitted inside [targetSize]. When [spec] is provided,
/// applies the unified auto-zoom & centering transform for that letter.
Path parseKgSvgPath(
  String d, {
  required Size targetSize,
  double sourceCanvas = 600.0,
  KgLetterGlyphSpec? spec,
}) {
  if (d.isEmpty || targetSize.isEmpty || sourceCanvas <= 0) return Path();
  final raw = parseRawKgSvgPath(d);
  final tf = _resolveKgTransform(
    targetSize: targetSize,
    sourceCanvas: sourceCanvas,
    spec: spec,
  );
  final matrix = Matrix4.identity()
    ..translateByDouble(tf.targetCenter.dx, tf.targetCenter.dy, 0.0, 1.0)
    ..scaleByDouble(tf.scale, tf.scale, 1.0, 1.0)
    ..translateByDouble(-tf.origin.dx, -tf.origin.dy, 0.0, 1.0);
  return raw.transform(matrix.storage);
}

Offset mapKgCanvasPoint(
  Offset pt, {
  required Size targetSize,
  double sourceCanvas = 600.0,
  KgLetterGlyphSpec? spec,
}) {
  final tf = _resolveKgTransform(
    targetSize: targetSize,
    sourceCanvas: sourceCanvas,
    spec: spec,
  );
  return Offset(
    tf.targetCenter.dx + (pt.dx - tf.origin.dx) * tf.scale,
    tf.targetCenter.dy + (pt.dy - tf.origin.dy) * tf.scale,
  );
}

// ── Smart Gesture Recognizer for Sand Drawing Inside Vertical ListView ──────
//
// Wins the gesture arena immediately for:
//   • any downward stroke (dy > 2 — vertical Arabic stems like أ, ل, ط, ك),
//   • any horizontal or diagonal motion (|dx| > 2 — curves, loops, bowls),
//   • or any finger resting >= 35ms on the sand before moving.
// Yields cleanly to the parent ListView ONLY on an instantaneous upward flick
// (dy < -8 with |dx| <= 2 before winning), so scrolling down the day card never
// gets trapped inside the sand tray!

class _EagerSandPanRecognizer extends PanGestureRecognizer {
  Offset? _downPosition;
  Duration? _downTimestamp;
  bool _claimed = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _downPosition = event.position;
    _downTimestamp = event.timeStamp;
    _claimed = false;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_claimed && _downPosition != null) {
      if (event is PointerMoveEvent) {
        final delta = event.position - _downPosition!;
        final elapsedMs = _downTimestamp == null
            ? 0
            : (event.timeStamp - _downTimestamp!).inMilliseconds;
        final isInstantScrollUpFlick =
            elapsedMs < 35 && delta.dy < -6 && delta.dx.abs() <= 2.5;
        if (isInstantScrollUpFlick) {
          resolve(GestureDisposition.rejected);
          _downPosition = null;
          return;
        }
        if (delta.dy > 2.0 || delta.dx.abs() > 2.0 || elapsedMs >= 35) {
          _claimed = true;
          resolve(GestureDisposition.accepted);
        }
      } else if (event is PointerUpEvent || event is PointerCancelEvent) {
        _downPosition = null;
        _downTimestamp = null;
      }
    }
    super.handleEvent(event);
  }
}

// ── Pillar 2 Widget: KgSandTrayStudio ───────────────────────────────────────

class KgSandTrayStudio extends StatefulWidget {
  const KgSandTrayStudio({
    super.key,
    this.letter,
    this.stage,
    this.compact = false,
  });

  /// Arabic letter (e.g. `'م'`, `'ب'`, `'أ'`) when `stage == 'letter'`.
  final String? letter;

  /// `'letter'` or `'pre_strokes'`.
  final String? stage;

  /// Slightly shorter tray height for week overview previews.
  final bool compact;

  static bool supports({String? stage, String? letter}) =>
      stage == 'pre_strokes' ||
      (letter != null && letter.trim().isNotEmpty);

  @override
  State<KgSandTrayStudio> createState() => _KgSandTrayStudioState();
}

class _KgSandTrayStudioState extends State<KgSandTrayStudio>
    with SingleTickerProviderStateMixin {
  KgLetterStrokesBook? _book;
  int _preStrokeIndex = 0;

  final List<List<Offset>> _userStrokes = [];
  Size _lastCanvasSize = Size.zero;
  bool _completed = false;
  bool _showStaticDemo = false;

  late final AnimationController _demoController;

  @override
  void initState() {
    super.initState();
    _demoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _loadBook();
  }

  @override
  void didUpdateWidget(covariant KgSandTrayStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.letter != widget.letter || oldWidget.stage != widget.stage) {
      _clearSand(silent: true);
    }
  }

  Future<void> _loadBook() async {
    try {
      final book = await KgLetterStrokesBook.load();
      if (mounted) setState(() => _book = book);
    } catch (_) {
      // Degrades gracefully if asset bundle is unavailable.
    }
  }

  @override
  void dispose() {
    _demoController.dispose();
    super.dispose();
  }

  KgLetterGlyphSpec? _activeSpec(AppLocalizations l10n) {
    if (widget.stage == 'pre_strokes') {
      final list = KgLetterStrokesBook.preStrokes(l10n);
      return list[_preStrokeIndex.clamp(0, list.length - 1)];
    }
    return _book?.lookup(widget.letter);
  }

  double get _sourceCanvas => _book?.canvasSize ?? 600.0;
  double get _baselineY => _book?.baselineY ?? 360.0;

  void _playDemo() {
    unawaited(Haptics.selection());
    if (reduceMotion(context)) {
      setState(() => _showStaticDemo = true);
      return;
    }
    setState(() => _showStaticDemo = false);
    _demoController.forward(from: 0);
  }

  void _clearSand({bool silent = false}) {
    if (!silent) unawaited(Haptics.selection());
    _demoController.stop();
    _demoController.value = 0;
    setState(() {
      _userStrokes.clear();
      _completed = false;
      _showStaticDemo = false;
    });
  }

  void _onPanStart(Offset localPos, Size canvasSize, KgLetterGlyphSpec spec) {
    unawaited(Haptics.sandBrush());
    _lastCanvasSize = canvasSize;
    final clamped = _clampToSand(localPos, canvasSize);
    setState(() {
      _showStaticDemo = false;
      _userStrokes.add([clamped]);
    });
    _evaluateCoverage(spec, canvasSize);
  }

  void _onPanUpdate(Offset localPos, Size canvasSize, KgLetterGlyphSpec spec) {
    if (_userStrokes.isEmpty) {
      _onPanStart(localPos, canvasSize, spec);
      return;
    }
    _lastCanvasSize = canvasSize;
    final clamped = _clampToSand(localPos, canvasSize);
    final current = _userStrokes.last;
    if (current.isEmpty || (current.last - clamped).distance >= 2.0) {
      setState(() {
        current.add(clamped);
      });
      _evaluateCoverage(spec, canvasSize);
    }
  }

  Offset _clampToSand(Offset p, Size s) => Offset(
    p.dx.clamp(6.0, math.max(6.0, s.width - 6.0)),
    p.dy.clamp(6.0, math.max(6.0, s.height - 6.0)),
  );

  void _evaluateCoverage(KgLetterGlyphSpec spec, Size canvasSize) {
    if (canvasSize.isEmpty || _userStrokes.isEmpty) return;
    final samples = _sampleReferencePoints(spec, canvasSize);
    if (samples.isEmpty) return;

    final side = math.min(canvasSize.width, canvasSize.height);
    final tolerance = side * 0.115;
    final tolSq = tolerance * tolerance;

    var covered = 0;
    for (final target in samples) {
      var hit = false;
      for (final stroke in _userStrokes) {
        for (var i = 0; i < stroke.length; i++) {
          final d = stroke[i] - target;
          if (d.dx * d.dx + d.dy * d.dy <= tolSq) {
            hit = true;
            break;
          }
          if (i > 0 && _segmentDistSq(stroke[i - 1], stroke[i], target) <= tolSq) {
            hit = true;
            break;
          }
        }
        if (hit) break;
      }
      if (hit) covered++;
    }

    final ratio = covered / samples.length;
    if (!_completed && ratio >= 0.65) {
      setState(() => _completed = true);
      unawaited(Haptics.selection());
    }
  }

  static double _segmentDistSq(Offset a, Offset b, Offset p) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq <= 1e-6) {
      final d = p - a;
      return d.dx * d.dx + d.dy * d.dy;
    }
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq)
        .clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    final d = p - proj;
    return d.dx * d.dx + d.dy * d.dy;
  }

  List<Offset> _sampleReferencePoints(KgLetterGlyphSpec spec, Size canvasSize) {
    final points = <Offset>[];
    final strokePaths = spec.strokes.isNotEmpty
        ? [
            for (final s in spec.strokes)
              parseKgSvgPath(
                s.d,
                targetSize: canvasSize,
                sourceCanvas: _sourceCanvas,
                spec: spec,
              ),
          ]
        : [
            parseKgSvgPath(
              spec.glyphD,
              targetSize: canvasSize,
              sourceCanvas: _sourceCanvas,
              spec: spec,
            ),
          ];

    for (final p in strokePaths) {
      for (final metric in p.computeMetrics()) {
        final len = metric.length;
        if (len <= 0) continue;
        final steps = math.max(6, (len / 9.0).round());
        for (var i = 0; i <= steps; i++) {
          final tangent = metric.getTangentForOffset((len * i) / steps);
          if (tangent != null) points.add(tangent.position);
        }
      }
    }
    for (final dot in spec.dots) {
      points.add(
        mapKgCanvasPoint(
          dot,
          targetSize: canvasSize,
          sourceCanvas: _sourceCanvas,
          spec: spec,
        ),
      );
    }
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final spec = _activeSpec(l10n);
    if (spec == null) return const SizedBox.shrink();

    final isPreStrokes = widget.stage == 'pre_strokes';
    final preStrokeList = isPreStrokes
        ? KgLetterStrokesBook.preStrokes(l10n)
        : const <KgLetterGlyphSpec>[];
    final trayHeight = widget.compact ? 188.0 : 228.0;

    // Warm wooden paper frame tones (dark-mode aware, zero literal white grounds)
    final woodFrame = c.isDark
        ? const Color(0xFF4A3520)
        : const Color(0xFFC69762);
    final woodRim = c.isDark
        ? const Color(0xFF6B4D30)
        : const Color(0xFF9E703F);
    final woodShadow = c.isDark ? c.paperShadow : const Color(0xFF7D562D);

    return Padding(
      padding: const EdgeInsets.only(top: Dt.s12),
      child: KgPaperCard(
        key: const ValueKey('kg_sand_tray'),
        fill: c.surfaceAlt,
        borderColor: c.primary.withValues(alpha: .35),
        padding: const EdgeInsets.all(Dt.s12),
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const KgStrandPaperBadge(strand: KgStrand.arabic, size: 28),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        l10n.kgAtelierSandTrayTitle,
                        style: TextStyle(
                          color: c.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
                if (spec.summaryBadge.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      spec.summaryBadge,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        color: c.isDark ? c.primary : c.primaryDeep,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.kgAtelierSandTrayHint,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            if (isPreStrokes) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < preStrokeList.length; i++)
                    ChoiceChip(
                      key: ValueKey('kg_sand_pre_stroke_$i'),
                      label: Text(preStrokeList[i].name),
                      selected: _preStrokeIndex == i,
                      onSelected: (_) {
                        setState(() => _preStrokeIndex = i);
                        _clearSand();
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            // Wooden paper-cut sand tray bed
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: woodFrame,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: woodRim, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: woodShadow,
                    offset: const Offset(2, 3),
                    blurRadius: 0,
                  ),
                ],
              ),
              child: SizedBox(
                height: trayHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasSize = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    return Semantics(
                      container: true,
                      label: '${l10n.kgAtelierSandTrayTitle} — ${spec.name}',
                      value: _completed
                          ? l10n.kgAtelierSandTrayWellDone
                          : l10n.kgAtelierSandTrayHint,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: RawGestureDetector(
                          key: const ValueKey('kg_sand_tray_canvas'),
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          gestures: <Type, GestureRecognizerFactory>{
                            _EagerSandPanRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  _EagerSandPanRecognizer
                                >(_EagerSandPanRecognizer.new, (instance) {
                                  instance.onStart = (details) => _onPanStart(
                                    details.localPosition,
                                    canvasSize,
                                    spec,
                                  );
                                  instance.onUpdate = (details) => _onPanUpdate(
                                    details.localPosition,
                                    canvasSize,
                                    spec,
                                  );
                                }),
                          },
                          child: ExcludeSemantics(
                            child: AnimatedBuilder(
                              animation: _demoController,
                              builder: (context, _) => CustomPaint(
                                size: canvasSize,
                                painter: _KgSandBedPainter(
                                  spec: spec,
                                  sourceCanvas: _sourceCanvas,
                                  baselineY: _baselineY,
                                  userStrokes: _userStrokes,
                                  strokeRevision: _userStrokes.fold<int>(
                                    0,
                                    (sum, s) => sum + s.length,
                                  ),
                                  demoProgress: _showStaticDemo
                                      ? 1.0
                                      : (_demoController.isAnimating ||
                                                _demoController.value > 0
                                            ? _demoController.value
                                            : 0.0),
                                  completed: _completed,
                                  isDark: c.isDark,
                                  arabicNumbers:
                                      Localizations.localeOf(
                                        context,
                                      ).languageCode ==
                                      'ar',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (_completed) ...[
              const SizedBox(height: 10),
              Semantics(
                container: true,
                liveRegion: true,
                child: Container(
                  key: const ValueKey('kg_sand_tray_done_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: kPaperGold.withValues(alpha: c.isDark ? .18 : .22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kPaperGold, width: 1.4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CustomPaint(
                            painter: _GoldStarSealPainter(
                              shadow: c.paperShadow,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.kgAtelierSandTrayWellDone,
                          style: TextStyle(
                            color: c.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('kg_sand_tray_demo'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(Dt.minTouch, Dt.minTouch),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: _playDemo,
                  icon: const Icon(Icons.gesture_rounded, size: 18),
                  label: Text(l10n.kgAtelierSandTrayDemo),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('kg_sand_tray_clear'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(Dt.minTouch, Dt.minTouch),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: _clearSand,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                  label: Text(l10n.kgAtelierSandTrayClear),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Exposed for widget tests to inspect coverage dimensions cleanly.
  @visibleForTesting
  Size get debugLastCanvasSize => _lastCanvasSize;
}

class _GoldStarSealPainter extends CustomPainter {
  const _GoldStarSealPainter({required this.shadow});
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    drawEightPointStar(
      canvas,
      Offset(size.width / 2, size.height / 2),
      size.width * 0.44,
      kPaperGold,
      shadow: shadow,
      shadowOffset: const Offset(1.2, 1.5),
    );
  }

  @override
  bool shouldRepaint(_GoldStarSealPainter old) => old.shadow != shadow;
}

class _KgSandBedPainter extends CustomPainter {
  const _KgSandBedPainter({
    required this.spec,
    required this.sourceCanvas,
    required this.baselineY,
    required this.userStrokes,
    required this.strokeRevision,
    required this.demoProgress,
    required this.completed,
    required this.isDark,
    required this.arabicNumbers,
  });

  final KgLetterGlyphSpec spec;
  final double sourceCanvas;
  final double baselineY;
  final List<List<Offset>> userStrokes;
  final int strokeRevision;
  final double demoProgress;
  final bool completed;
  final bool isDark;
  final bool arabicNumbers;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // 1. Warm sand surface + inner wooden rim shadow
    final sandBg = isDark ? const Color(0xFF262018) : kPaperIvory;
    final sandGroove = isDark ? const Color(0xFF3C3224) : kPaperSandMid;
    final sandDeep = isDark ? const Color(0xFF4D402E) : kPaperSandDark;
    final grainColor = isDark
        ? kPaperSandDark.withValues(alpha: .16)
        : kPaperSandDark.withValues(alpha: .45);

    canvas.drawRect(Offset.zero & size, Paint()..color = sandBg);

    // Subtle paper sand ripples & grains (deterministic positions)
    final ripplePaint = Paint()
      ..color = grainColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var row = 1; row <= 4; row++) {
      final y = size.height * (row / 5.0);
      final wave = Path()
        ..moveTo(14, y)
        ..quadraticBezierTo(size.width * 0.35, y - 4, size.width * 0.65, y + 3)
        ..quadraticBezierTo(size.width * 0.85, y + 6, size.width - 14, y);
      canvas.drawPath(wave, ripplePaint);
    }

    final dotGrainPaint = Paint()..color = grainColor;
    for (var g = 0; g < 26; g++) {
      final gx = ((g * 73 + 19) % 97) / 97.0 * (size.width - 20) + 10;
      final gy = ((g * 41 + 11) % 89) / 89.0 * (size.height - 20) + 10;
      canvas.drawCircle(Offset(gx, gy), g.isEven ? 1.3 : 0.9, dotGrainPaint);
    }

    // 2. Dashed baseline (`baseline_y`) transformed identically to the glyph
    final basePt = mapKgCanvasPoint(
      Offset(sourceCanvas / 2.0, baselineY),
      targetSize: size,
      sourceCanvas: sourceCanvas,
      spec: spec,
    );
    final baseY =
        basePt.dy.clamp(14.0, math.max(14.0, size.height - 14.0)).toDouble();
    final baselinePaint = Paint()
      ..color = sandDeep
      ..strokeWidth = 1.4;
    for (var x = 16.0; x < size.width - 16.0; x += 12.0) {
      canvas.drawLine(
        Offset(x, baseY),
        Offset(math.min(x + 6.0, size.width - 16.0), baseY),
        baselinePaint,
      );
    }

    // 3. Carved glyph template in the sand
    final glyphPath = parseKgSvgPath(
      spec.glyphD,
      targetSize: size,
      sourceCanvas: sourceCanvas,
      spec: spec,
    );
    canvas.save();
    canvas.translate(1.5, 2.0);
    canvas.drawPath(glyphPath, Paint()..color = sandDeep);
    canvas.restore();
    canvas.drawPath(glyphPath, Paint()..color = sandGroove);

    // Guide centerline strokes, direction arrows & numbered starting points
    final side = math.min(size.width, size.height);
    final strokePaths = <Path>[];
    final guidePaint = Paint()
      ..color = (isDark ? kPaperIvory : kPaperEmerald).withValues(alpha: .32)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.0;

    for (final s in spec.strokes) {
      final sp = parseKgSvgPath(
        s.d,
        targetSize: size,
        sourceCanvas: sourceCanvas,
        spec: spec,
      );
      strokePaths.add(sp);
      canvas.drawPath(sp, guidePaint);

      // Direction arrows
      for (final arrow in s.arrows) {
        final ap = mapKgCanvasPoint(
          Offset(arrow.x, arrow.y),
          targetSize: size,
          sourceCanvas: sourceCanvas,
          spec: spec,
        );
        _drawDirectionChevron(canvas, ap, arrow.deg);
      }
    }

    // Letter dots (if any)
    for (final dot in spec.dots) {
      final dp = mapKgCanvasPoint(
        dot,
        targetSize: size,
        sourceCanvas: sourceCanvas,
        spec: spec,
      );
      canvas.drawCircle(dp + const Offset(1.2, 1.5), 6.5, Paint()..color = sandDeep);
      canvas.drawCircle(
        dp,
        6.5,
        Paint()..color = kPaperGold.withValues(alpha: .55),
      );
    }

    // 4. Child's carved finger groove in the sand
    final fingerWidth = math.max(14.0, side * 0.085);
    final ridgePaint = Paint()
      ..color = isDark ? const Color(0xFF5D4C35) : kPaperSandDark
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = fingerWidth + 5;
    final furrowPaint = Paint()
      ..color = completed ? kPaperGold : kPaperEmerald
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = fingerWidth;
    final highlightPaint = Paint()
      ..color = kPaperGold.withValues(alpha: completed ? .9 : .5)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = fingerWidth * 0.35;

    final mappedDots = [
      for (final dot in spec.dots)
        mapKgCanvasPoint(
          dot,
          targetSize: size,
          sourceCanvas: sourceCanvas,
          spec: spec,
        ),
    ];
    final dotHitRadius = math.max(22.0, fingerWidth * 1.35);

    for (final pts in userStrokes) {
      if (pts.isEmpty) continue;
      if (pts.length == 1) {
        // Ignore stray single-point touches (e.g. scroll start) unless the user
        // intentionally tapped right on one of the letter's diacritical dots.
        final intentionalDotTap = mappedDots.any(
          (dp) => (dp - pts.first).distance <= dotHitRadius,
        );
        if (!intentionalDotTap) continue;
        canvas.drawCircle(
          pts.first,
          (fingerWidth + 4) / 2,
          Paint()..color = ridgePaint.color,
        );
        canvas.drawCircle(
          pts.first,
          fingerWidth / 2,
          Paint()..color = furrowPaint.color,
        );
        continue;
      }
      final p = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        p.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(p, ridgePaint);
      canvas.drawPath(p, furrowPaint);
      canvas.drawPath(p, highlightPaint);
    }

    // 5. Guided stroke demonstration (`أرِني الجرّة`)
    if (demoProgress > 0 && strokePaths.isNotEmpty) {
      _paintDemoProgress(canvas, strokePaths, demoProgress, fingerWidth * 0.65);
    }

    // 6. Numbered start badges (drawn on top so child always sees where to start)
    for (final s in spec.strokes) {
      final startPt = mapKgCanvasPoint(
        s.start,
        targetSize: size,
        sourceCanvas: sourceCanvas,
        spec: spec,
      );
      canvas.drawCircle(
        startPt + const Offset(1.2, 1.6),
        9.5,
        Paint()..color = kPaperHillNear,
      );
      canvas.drawCircle(startPt, 9.5, Paint()..color = kPaperCoral);
      final label = arabicNumbers ? arabicDigits(s.order) : '${s.order}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: kPaperInk,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(startPt.dx - tp.width / 2, startPt.dy - tp.height / 2),
      );
    }
  }

  void _drawDirectionChevron(Canvas canvas, Offset center, double deg) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(deg * math.pi / 180.0);
    final chevron = Path()
      ..moveTo(-4, -3.5)
      ..lineTo(2.5, 0)
      ..lineTo(-4, 3.5);
    canvas.drawPath(
      chevron,
      Paint()
        ..color = (isDark ? kPaperGold : kPaperEmerald).withValues(alpha: .72)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.0,
    );
    canvas.restore();
  }

  void _paintDemoProgress(
    Canvas canvas,
    List<Path> strokePaths,
    double progress,
    double strokeWidth,
  ) {
    final metrics = [
      for (final sp in strokePaths) ...sp.computeMetrics(),
    ];
    final totalLen = metrics.fold<double>(0, (sum, m) => sum + m.length);
    if (totalLen <= 0) return;

    var remaining = totalLen * progress.clamp(0.0, 1.0);
    Offset? tip;
    final demoPaint = Paint()
      ..color = kPaperGold
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    for (final m in metrics) {
      if (remaining <= 0) break;
      final drawLen = math.min(remaining, m.length);
      final sub = m.extractPath(0, drawLen);
      canvas.drawPath(sub, demoPaint);
      tip = m.getTangentForOffset(drawLen)?.position ?? tip;
      remaining -= drawLen;
    }

    if (tip != null) {
      canvas.drawCircle(
        tip + const Offset(1.5, 2),
        8.5,
        Paint()..color = kPaperHillNear,
      );
      canvas.drawCircle(tip, 8.5, Paint()..color = kPaperGold);
      canvas.drawCircle(tip, 3.5, Paint()..color = kPaperIvory);
    }
  }

  @override
  bool shouldRepaint(_KgSandBedPainter old) =>
      old.spec != spec ||
      old.strokeRevision != strokeRevision ||
      old.demoProgress != demoProgress ||
      old.completed != completed ||
      old.isDark != isDark;
}
