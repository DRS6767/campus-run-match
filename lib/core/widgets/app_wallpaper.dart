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
          ],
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