import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Renders exact integer-width modules and a four-module quiet zone. The
/// painter rounds non-integral widths and can otherwise clip dense QR edges.
class InvitationCode extends StatelessWidget {
  /// Encodes a verified private link. Never expose the payload to semantics.
  InvitationCode(String link, {super.key})
    : _code = QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.L);
  final QrCode _code;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final modules = _code.moduleCount + 8;
      final pitch = (constraints.biggest.shortestSide / modules).floor().clamp(1, 4).toDouble();
      return ColoredBox(
        color: Colors.white,
        child: Center(
          child: QrImageView.withQr(
            qr: _code,
            size: modules * pitch,
            padding: EdgeInsets.all(4 * pitch),
            backgroundColor: Colors.white,
          ),
        ),
      );
    },
  );
}
