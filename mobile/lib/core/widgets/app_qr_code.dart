import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Vector CustomPainter widget rendering a scannable QR code on a crisp
/// high-contrast white surface so scanners read it reliably in both themes.
class AppQrCode extends StatefulWidget {
  final String data;
  final double size;
  final Color moduleColor;
  final Color backgroundColor;

  const AppQrCode({
    super.key,
    required this.data,
    this.size = 180,
    this.moduleColor = const Color(0xFF0A0D14),
    this.backgroundColor = Colors.white,
  });

  @override
  State<AppQrCode> createState() => _AppQrCodeState();
}

class _AppQrCodeState extends State<AppQrCode> {
  late QrImage _qrImage;

  @override
  void initState() {
    super.initState();
    _qrImage = _buildQrImage(widget.data);
  }

  @override
  void didUpdateWidget(covariant AppQrCode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _qrImage = _buildQrImage(widget.data);
    }
  }

  QrImage _buildQrImage(String data) {
    final code = QrCode(
      payload: QrPayload.fromString(
        data.isEmpty ? 'https://www.geters.uz' : data,
      ),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
    return QrImage(code);
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * 0.08),
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(18),
        ),
        child: CustomPaint(
          painter: _QrPainter(
            qrImage: _qrImage,
            moduleColor: widget.moduleColor,
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage qrImage;
  final Color moduleColor;

  const _QrPainter({
    required this.qrImage,
    required this.moduleColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0 || size.isEmpty) return;

    final cellSize = size.width / count;
    final paint = Paint()
      ..color = moduleColor
      ..style = PaintingStyle.fill;

    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!qrImage.isDark(row, col)) continue;
        final rect = Rect.fromLTWH(
          col * cellSize,
          row * cellSize,
          cellSize + 0.35,
          cellSize + 0.35,
        );
        canvas.drawRect(rect, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) {
    return oldDelegate.qrImage != qrImage ||
        oldDelegate.moduleColor != moduleColor;
  }
}
