part of 'main.dart';

// 108-DesktopLanguage.swift. Windows renders pairs of regional indicators
// as letters. Keep the existing menu artwork for that platform.
class _LocaleFlag extends StatelessWidget {
  const _LocaleFlag(this.language);

  final String language;
  static const flags = {'en': '🇬🇧', 'es': '🇪🇸', 'nb': '🇳🇴'};

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    return ExcludeSemantics(
        key: ValueKey('locale-flag-$language'),
        child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: platform == TargetPlatform.windows
                ? CustomPaint(
                    size: const Size(18, 12),
                    painter: _LocaleFlagPainter(language))
                : Text(flags[language]!,
                    style: TextStyle(
                        fontFamily: platform == TargetPlatform.macOS
                            ? 'Apple Color Emoji'
                            : 'Noto Color Emoji',
                        fontWeight: FontWeight.normal,
                        fontSize: 15,
                        letterSpacing: 0,
                        height: 1.22))));
  }
}

class _LocaleFlagPainter extends CustomPainter {
  const _LocaleFlagPainter(this.language);

  final String language;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final outline = RRect.fromRectAndRadius(bounds, const Radius.circular(1.5));
    canvas.save();
    canvas.clipRRect(outline);
    final background = Paint()..style = PaintingStyle.fill;
    if (language == 'es') {
      background.color = const Color(0xffaa151b);
      canvas.drawRect(bounds, background);
      background.color = const Color(0xfff1bf00);
      canvas.drawRect(Rect.fromLTWH(0, 3, size.width, 6), background);
    } else if (language == 'nb') {
      background.color = const Color(0xffba0c2f);
      canvas.drawRect(bounds, background);
      final white = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6;
      final blue = Paint()
        ..color = const Color(0xff00205b)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3;
      final crossX = size.width * .36;
      canvas.drawLine(Offset(crossX, 0), Offset(crossX, size.height), white);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), white);
      canvas.drawLine(Offset(crossX, 0), Offset(crossX, size.height), blue);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), blue);
    } else {
      background.color = const Color(0xff012169);
      canvas.drawRect(bounds, background);
      final white = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2;
      final red = Paint()
        ..color = const Color(0xffc8102e)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9;
      canvas.drawLine(Offset.zero, Offset(size.width, size.height), white);
      canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), white);
      canvas.drawLine(Offset.zero, Offset(size.width, size.height), red);
      canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), red);
      final crossWhite = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.8;
      final crossRed = Paint()
        ..color = const Color(0xffc8102e)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4;
      canvas.drawLine(Offset(size.width * .5, 0),
          Offset(size.width * .5, size.height), crossWhite);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), crossWhite);
      canvas.drawLine(Offset(size.width * .5, 0),
          Offset(size.width * .5, size.height), crossRed);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), crossRed);
    }
    canvas.restore();
    canvas.drawRRect(
        outline,
        Paint()
          ..color = const Color(0x29000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .5);
  }

  @override
  bool shouldRepaint(covariant _LocaleFlagPainter oldDelegate) =>
      oldDelegate.language != language;
}
