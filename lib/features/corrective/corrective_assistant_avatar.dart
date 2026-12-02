import 'package:flutter/material.dart';

class CorrectiveAssistantAvatar extends StatelessWidget {
  const CorrectiveAssistantAvatar({super.key, this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _AssistantFace()),
  );
}

class _AssistantFace extends CustomPainter {
  const _AssistantFace();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 32);
    final paint = Paint()..color = const Color(0xFFDCEAFF);
    canvas.drawCircle(const Offset(16, 16), 16, paint);
    paint.color = const Color(0xFF1859C7);
    paint.strokeWidth = 1.7;
    canvas.drawLine(const Offset(16, 7), const Offset(16, 11), paint);
    canvas.drawCircle(const Offset(16, 6), 2.2, paint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(4.5, 15, 27.5, 22),
        const Radius.circular(3),
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(7.5, 10, 24.5, 26),
        const Radius.circular(5),
      ),
      paint..color = Colors.white,
    );
    paint.color = const Color(0xFF163568);
    canvas.drawCircle(const Offset(12, 17), 1.6, paint);
    canvas.drawCircle(const Offset(20, 17), 1.6, paint);
    final smile = Path()
      ..moveTo(13.5, 21)
      ..quadraticBezierTo(16, 24, 18.5, 21);
    canvas.drawPath(
      smile,
      paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(_AssistantFace oldDelegate) => false;
}
