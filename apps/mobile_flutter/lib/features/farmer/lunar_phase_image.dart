import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// A north-up lunar surface lit by the calculated Sun-Moon elongation.
///
/// Projects NASA's equirectangular lunar albedo map onto a sphere. There is no
/// decorative outline or background around the disc. Waxing is lit on the
/// right and waning on the left; shadows change continuously with the phase.
class LunarPhaseImage extends StatefulWidget {
  const LunarPhaseImage({
    super.key,
    required this.phaseDegrees,
    required this.semanticLabel,
    this.size = 72,
  });

  final double phaseDegrees;
  final String semanticLabel;
  final double size;

  @override
  State<LunarPhaseImage> createState() => _LunarPhaseImageState();
}

class _LunarPhaseImageState extends State<LunarPhaseImage> {
  ImageStream? _stream;
  ImageInfo? _image;
  late final _listener = ImageStreamListener((image, synchronousCall) {
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() {
      _image?.dispose();
      _image = image;
    });
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = const AssetImage(
      'assets/images/moon-albedo-nasa.jpg',
    ).resolve(createLocalImageConfiguration(context));
    if (_stream?.key == stream.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.semanticLabel,
    child: RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey('lunar-phase-image'),
        size: Size.square(widget.size),
        painter: _LunarSurfacePainter(_image?.image, widget.phaseDegrees),
      ),
    ),
  );
}

class _LunarSurfacePainter extends CustomPainter {
  _LunarSurfacePainter(this.texture, this.phaseDegrees);

  final ui.Image? texture;
  final double phaseDegrees;

  @override
  void paint(Canvas canvas, Size size) {
    const divisions = 64;
    const side = divisions + 1;
    final positions = Float32List(side * side * 2);
    final coordinates = Float32List(side * side * 2);
    final colors = Int32List(side * side);
    final indices = Uint16List(divisions * divisions * 6);
    final angle = phaseDegrees * math.pi / 180;
    final sunX = math.sin(angle);
    final sunZ = -math.cos(angle);
    for (var row = 0; row < side; row++) {
      final y = 2 * row / divisions - 1;
      for (var column = 0; column < side; column++) {
        final x = 2 * column / divisions - 1;
        final z = math.sqrt(math.max(0, 1 - x * x - y * y));
        final vertex = row * side + column;
        positions[vertex * 2] = (x + 1) * size.width / 2;
        positions[vertex * 2 + 1] = (y + 1) * size.height / 2;
        coordinates[vertex * 2] =
            (.5 + math.atan2(x, z) / (2 * math.pi)) * (texture?.width ?? 1);
        coordinates[vertex * 2 + 1] =
            (.5 + math.asin(y.clamp(-1, 1)) / math.pi) * (texture?.height ?? 1);
        final incidence = math.max(0.0, x * sunX + z * sunZ);
        // A lunar Lommel-Seeliger approximation preserves surface detail at
        // full moon and produces a continuous, curved terminator. A little
        // earthshine retains a faint natural disc at new moon, without a ring.
        final diffuse = incidence <= 0
            ? 0.0
            : math.min(1.0, 2 * incidence / (incidence + z + .000001));
        final light = ((.025 + .975 * diffuse) * 255).round();
        colors[vertex] = 0xff000000 | (light << 16) | (light << 8) | light;
      }
    }
    var index = 0;
    for (var row = 0; row < divisions; row++) {
      for (var column = 0; column < divisions; column++) {
        final top = row * side + column;
        for (final point in [
          top,
          top + 1,
          top + side,
          top + 1,
          top + side + 1,
          top + side,
        ]) {
          indices[index++] = point;
        }
      }
    }
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (texture case final image?) {
      paint.shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
      );
    } else {
      paint.color = const Color(0xffc8c8c8);
    }
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      positions,
      textureCoordinates: coordinates,
      colors: colors,
      indices: indices,
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(Offset.zero & size));
    canvas.drawVertices(vertices, BlendMode.modulate, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LunarSurfacePainter oldDelegate) =>
      texture != oldDelegate.texture ||
      phaseDegrees != oldDelegate.phaseDegrees;
}
