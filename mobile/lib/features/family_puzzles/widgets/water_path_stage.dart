/// Interactive rotating Paper-Cut water canal stage («مسار الماء»).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/haptics.dart';
import '../../../theme/app_colors.dart';
import '../data/family_puzzle_models.dart';

class WaterPathStage extends StatefulWidget {
  const WaterPathStage({
    super.key,
    required this.data,
    required this.solved,
    required this.onSolved,
  });

  final WaterPathData data;
  final bool solved;
  final VoidCallback onSolved;

  @override
  State<WaterPathStage> createState() => _WaterPathStageState();
}

class _WaterPathStageState extends State<WaterPathStage> {
  late List<List<int>> _rotations;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant WaterPathStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        (oldWidget.solved && !widget.solved)) {
      _reset();
    }
  }

  void _reset() {
    _rotations = [
      for (final row in widget.data.cells)
        [for (final c in row) c.initialRot],
    ];
  }

  void _rotateTile(int r, int c) {
    if (widget.solved) return;
    final cell = widget.data.cells[r][c];
    if (cell.fixed ||
        cell.type == WaterCellType.empty ||
        cell.type == WaterCellType.rock ||
        cell.type == WaterCellType.basin ||
        cell.type == WaterCellType.cross) {
      return;
    }

    setState(() {
      _rotations[r][c] = (_rotations[r][c] + 1) % 4;
    });
    final flow = WaterPathSolver.computeFlow(widget.data, _rotations);
    if (flow.allSolved) {
      Haptics.success();
      widget.onSolved();
    } else {
      Haptics.selection();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final flow = WaterPathSolver.computeFlow(widget.data, _rotations);
    final targetsByCoord = {
      for (final t in widget.data.targets) math.Point<int>(t.col, t.row): t,
    };

    // Wrap the canal grid in explicit LTR directionality so grid columns
    // c = 0..cols-1 match _CanalTilePainter edges (E = right, W = left)
    // and WaterPathSolver BFS neighbors even when the app locale is Arabic RTL.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        key: const ValueKey('water_path_grid'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: colors.paperShadow.withValues(alpha: 0.45),
            width: 2,
          ),
        ),
        child: Column(
          children: [
            for (var r = 0; r < widget.data.rows; r++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: r < widget.data.rows - 1 ? 6 : 0,
                ),
                child: Row(
                  children: [
                    for (var c = 0; c < widget.data.cols; c++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: c < widget.data.cols - 1 ? 6 : 0,
                          ),
                          child: AspectRatio(
                            aspectRatio: 1.0,
                            child: _WaterTile(
                              tileKey: ValueKey('water_cell_${r}_$c'),
                              cell: widget.data.cells[r][c],
                              rot: _rotations[r][c],
                              entryDir: r == widget.data.sourceRow &&
                                      c == widget.data.sourceCol
                                  ? widget.data.entryDir
                                  : null,
                              isWet: flow.wetCells
                                  .contains(math.Point<int>(c, r)),
                              target: targetsByCoord[math.Point<int>(c, r)],
                              onTap: () => _rotateTile(r, c),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WaterTile extends StatelessWidget {
  const _WaterTile({
    required this.tileKey,
    required this.cell,
    required this.rot,
    this.entryDir,
    required this.isWet,
    this.target,
    required this.onTap,
  });

  final Key tileKey;
  final WaterCellSpec cell;
  final int rot;
  final WaterDir? entryDir;
  final bool isWet;
  final WaterTargetSpec? target;
  final VoidCallback onTap;

  bool get isSource => entryDir != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canRotate = !cell.fixed &&
        (cell.type == WaterCellType.straight ||
            cell.type == WaterCellType.corner ||
            cell.type == WaterCellType.tee);

    return Material(
      color: isWet
          ? colors.primary.withValues(alpha: 0.14)
          : colors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: tileKey,
        borderRadius: BorderRadius.circular(14),
        onTap: canRotate ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSource
                  ? colors.accent
                  : isWet
                      ? colors.primary.withValues(alpha: 0.55)
                      : colors.track,
              width: isSource ? 2.2 : 1.3,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CanalTilePainter(
                    type: cell.type,
                    rot: rot,
                    isWet: isWet,
                    entryDir: entryDir,
                    wallColor: colors.paperShadow.withValues(alpha: 0.72),
                    dryColor: colors.track,
                    waterColor: const Color(0xFF0EA5E9),
                    rockColor: colors.inkSoft.withValues(alpha: 0.65),
                  ),
                ),
              ),
              if (target != null)
                Center(
                  child: SvgPicture.asset(
                    'assets/svg/stories/${isWet ? target!.bloomedProp : target!.thirstyProp}.svg',
                    width: 40,
                    height: 40,
                  ),
                ),
              if (isSource)
                Positioned(
                  key: const ValueKey('water_source_badge'),
                  top: 3,
                  left: 3,
                  child: Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0EA5E9),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF094A40),
                        width: 1.5,
                      ),
                    ),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      size: 11,
                      color: Colors.white,
                    ),
                  ),
                ),
              if (canRotate)
                Positioned(
                  bottom: 2,
                  right: 3,
                  child: Icon(
                    Icons.rotate_right_rounded,
                    size: 13,
                    color: colors.inkSoft.withValues(alpha: 0.55),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CanalTilePainter extends CustomPainter {
  const _CanalTilePainter({
    required this.type,
    required this.rot,
    required this.isWet,
    this.entryDir,
    required this.wallColor,
    required this.dryColor,
    required this.waterColor,
    required this.rockColor,
  });

  final WaterCellType type;
  final int rot;
  final bool isWet;
  final WaterDir? entryDir;
  final Color wallColor;
  final Color dryColor;
  final Color waterColor;
  final Color rockColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final c = Offset(w / 2, h / 2);

    canvas.clipRect(Offset.zero & size);

    if (type == WaterCellType.empty) return;
    if (type == WaterCellType.rock) {
      final p = Path()
        ..moveTo(w * 0.24, h * 0.72)
        ..lineTo(w * 0.36, h * 0.34)
        ..lineTo(w * 0.66, h * 0.28)
        ..lineTo(w * 0.78, h * 0.68)
        ..close();
      canvas.drawPath(p, Paint()..color = rockColor);
      return;
    }

    final outerPaint = Paint()
      ..color = wallColor
      ..strokeWidth = w * 0.32
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final innerPaint = Paint()
      ..color = isWet ? waterColor : dryColor
      ..strokeWidth = w * 0.18
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot * math.pi / 2);
    canvas.translate(-c.dx, -c.dy);

    final path = Path();
    switch (type) {
      case WaterCellType.straight:
        path
          ..moveTo(c.dx, 0)
          ..lineTo(c.dx, h);
      case WaterCellType.corner:
        path
          ..moveTo(c.dx, 0)
          ..lineTo(c.dx, c.dy)
          ..lineTo(w, c.dy);
      case WaterCellType.tee:
        path
          ..moveTo(0, c.dy)
          ..lineTo(w, c.dy)
          ..moveTo(c.dx, 0)
          ..lineTo(c.dx, c.dy);
      case WaterCellType.cross:
        path
          ..moveTo(c.dx, 0)
          ..lineTo(c.dx, h)
          ..moveTo(0, c.dy)
          ..lineTo(w, c.dy);
      case WaterCellType.basin:
        path
          ..moveTo(c.dx, 0)
          ..lineTo(c.dx, c.dy * 0.72);
      case WaterCellType.empty:
      case WaterCellType.rock:
        break;
    }

    canvas.drawPath(path, outerPaint);
    canvas.drawPath(path, innerPaint);
    if (type == WaterCellType.tee || type == WaterCellType.cross) {
      canvas.drawCircle(c, w * 0.16, Paint()..color = wallColor);
      canvas.drawCircle(
        c,
        w * 0.09,
        Paint()..color = isWet ? waterColor : dryColor,
      );
    }

    if (type == WaterCellType.basin) {
      canvas.drawCircle(
        c,
        w * 0.28,
        Paint()..color = isWet ? waterColor.withValues(alpha: 0.25) : wallColor.withValues(alpha: 0.18),
      );
    }

    canvas.restore();

    if (entryDir != null) {
      _paintEntryInlet(canvas, size, c, entryDir!);
    }
  }

  void _paintEntryInlet(
    Canvas canvas,
    Size size,
    Offset c,
    WaterDir dir,
  ) {
    final w = size.width;
    final h = size.height;
    final collarThickness = w * 0.08;
    final collarSpan = w * 0.36;
    late final RRect collar;
    late final Offset tip;
    late final Offset baseLeft;
    late final Offset baseRight;

    switch (dir) {
      case WaterDir.w:
        collar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(collarThickness * 0.5, c.dy),
            width: collarThickness,
            height: collarSpan,
          ),
          const Radius.circular(3),
        );
        tip = Offset(w * 0.24, c.dy);
        baseLeft = Offset(w * 0.11, c.dy - w * 0.08);
        baseRight = Offset(w * 0.11, c.dy + w * 0.08);
      case WaterDir.n:
        collar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(c.dx, collarThickness * 0.5),
            width: collarSpan,
            height: collarThickness,
          ),
          const Radius.circular(3),
        );
        tip = Offset(c.dx, h * 0.24);
        baseLeft = Offset(c.dx - w * 0.08, h * 0.11);
        baseRight = Offset(c.dx + w * 0.08, h * 0.11);
      case WaterDir.e:
        collar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(w - collarThickness * 0.5, c.dy),
            width: collarThickness,
            height: collarSpan,
          ),
          const Radius.circular(3),
        );
        tip = Offset(w * 0.76, c.dy);
        baseLeft = Offset(w * 0.89, c.dy - w * 0.08);
        baseRight = Offset(w * 0.89, c.dy + w * 0.08);
      case WaterDir.s:
        collar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(c.dx, h - collarThickness * 0.5),
            width: collarSpan,
            height: collarThickness,
          ),
          const Radius.circular(3),
        );
        tip = Offset(c.dx, h * 0.76);
        baseLeft = Offset(c.dx - w * 0.08, h * 0.89);
        baseRight = Offset(c.dx + w * 0.08, h * 0.89);
    }

    canvas.drawRRect(
      collar,
      Paint()..color = const Color(0xFF094A40),
    );
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(baseLeft.dx, baseLeft.dy)
      ..lineTo(baseRight.dx, baseRight.dy)
      ..close();
    canvas.drawPath(
      arrow,
      Paint()..color = isWet ? Colors.white : waterColor,
    );
  }

  @override
  bool shouldRepaint(covariant _CanalTilePainter oldDelegate) =>
      oldDelegate.rot != rot ||
      oldDelegate.isWet != isWet ||
      oldDelegate.type != type ||
      oldDelegate.entryDir != entryDir;
}
