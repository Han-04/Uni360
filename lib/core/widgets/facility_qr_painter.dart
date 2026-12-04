import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

class FacilityQrPainter extends CustomPainter {
  FacilityQrPainter(this.value);
  final String value;

  @override
  void paint(Canvas canvas, Size size) {
    final image = QrImage(
      QrCode.fromData(data: value, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
    final module = size.width / (image.moduleCount + 8);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var column = 0; column < image.moduleCount; column++) {
        if (image.isDark(row, column)) {
          canvas.drawRect(
            Rect.fromLTRB(
              ((column + 4) * module).roundToDouble(),
              ((row + 4) * module).roundToDouble(),
              ((column + 5) * module).roundToDouble(),
              ((row + 5) * module).roundToDouble(),
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(FacilityQrPainter oldDelegate) =>
      oldDelegate.value != value;
}
