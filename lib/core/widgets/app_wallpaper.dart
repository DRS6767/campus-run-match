import 'package:flutter/cupertino.dart';

/// 液态玻璃专用动态壁纸背景：高饱和柔光色块让玻璃的折射、色散和镜面
/// 高光真正可见（不是纯色底上的假模糊）。
class AppWallpaper extends StatelessWidget {
  const AppWallpaper({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    return IgnorePointer(
      child: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: dark ? Alignment.topLeft : Alignment.topCenter,
                  end: dark ? Alignment.bottomRight : Alignment.bottomCenter,
                  colors: dark
                      ? const <Color>[
                          Color(0xFF070B1A),
                          Color(0xFF101A3A),
                          Color(0xFF0A2430),
                        ]
                      : const <Color>[
                          Color(0xFFE9F1FF),
                          Color(0xFFF4ECFF),
                          Color(0xFFE6FAF4),
                        ],
                ),
              ),
            ),
            _Blob(
              alignment: const Alignment(-1.15, -1.05),
              size: 360,
              colors: dark
                  ? const <Color>[Color(0xFF2563EB), Color(0x002563EB)]
                  : const <Color>[Color(0xFF7FB2FF), Color(0x007FB2FF)],
              opacity: dark ? 0.72 : 0.78,
            ),
            _Blob(
              alignment: const Alignment(1.2, -0.55),
              size: 320,
              colors: dark
                  ? const <Color>[Color(0xFF7C3AED), Color(0x007C3AED)]
                  : const <Color>[Color(0xFFB79CFF), Color(0x00B79CFF)],
              opacity: dark ? 0.64 : 0.72,
            ),
            _Blob(
              alignment: const Alignment(-0.9, 0.72),
              size: 320,
              colors: dark
                  ? const <Color>[Color(0xFF06B6D4), Color(0x0006B6D4)]
                  : const <Color>[Color(0xFF63E2D0), Color(0x0063E2D0)],
              opacity: dark ? 0.55 : 0.7,
            ),
            _Blob(
              alignment: const Alignment(1.15, 1.08),
              size: 300,
              colors: dark
                  ? const <Color>[Color(0xFF4F46E5), Color(0x004F46E5)]
                  : const <Color>[Color(0xFFFFE3B0), Color(0x00FFE3B0)],
              opacity: dark ? 0.55 : 0.62,
            ),
            _Ring(
              alignment: const Alignment(-0.78, -0.66),
              size: 170,
              width: dark ? 20 : 16,
              color: dark ? const Color(0x662563EB) : const Color(0x4D5B9BFF),
            ),
            _Ring(
              alignment: const Alignment(0.86, 0.44),
              size: 214,
              width: dark ? 18 : 14,
              color: dark ? const Color(0x557C3AED) : const Color(0x45A585FF),
            ),
            _Ring(
              alignment: const Alignment(-0.92, 0.18),
              size: 76,
              width: 9,
              color: dark ? const Color(0x5506B6D4) : const Color(0x4D45CDBB),
            ),
            _GlossyOrb(
              alignment: const Alignment(0.72, -0.18),
              size: 112,
              colors: dark
                  ? const <Color>[Color(0x994F8BFF), Color(0x225B21B6)]
                  : const <Color>[Color(0x8CB9D7FF), Color(0x33FFDDA6)],
            ),
          ],
        ),
      ),
    );
  }
}

/// 清晰的半透明色环：让玻璃面板采样到明确边缘，折射与色散才真正可见。
class _Ring extends StatelessWidget {
  const _Ring({
    required this.alignment,
    required this.size,
    required this.width,
    required this.color,
  });

  final Alignment alignment;
  final double size;
  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: width),
          ),
        ),
      ),
    );
  }
}

/// 略带硬边的高光圆片，给玻璃提供可折射的明暗边界。
class _GlossyOrb extends StatelessWidget {
  const _GlossyOrb({
    required this.alignment,
    required this.size,
    required this.colors,
  });

  final Alignment alignment;
  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: -0.35,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({
    required this.alignment,
    required this.size,
    required this.colors,
    required this.opacity,
  });

  final Alignment alignment;
  final double size;
  final List<Color> colors;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Opacity(
        opacity: opacity,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: colors),
          ),
        ),
      ),
    );
  }
}