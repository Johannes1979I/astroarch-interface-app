import 'package:flutter/material.dart';

import '../i18n/strings.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';

/// Anteprima del soggetto: foto del cielo DSS2 (CDS hips2fits) centrata
/// sull'oggetto, con sopra il rettangolo del campo REALE del setup
/// (fov_arcmin del bridge). Nord in alto, est a sinistra; l'angolo della
/// camera non è noto, quindi il rettangolo è dritto.
class FovPreview extends StatelessWidget {
  final PlanObject obj;
  final List<double>? fovArcmin;
  const FovPreview({super.key, required this.obj, required this.fovArcmin});

  @override
  Widget build(BuildContext context) {
    final fovDeg = previewFovDeg(obj.sizeArcmin, fovArcmin);
    final url = dssPreviewUrl(obj.raDeg, obj.decDeg, fovDeg).toString();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 4 / 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Colors.black),
            Image.network(
              url,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: (c, child, frame, sync) => frame == null && !sync
                  ? const Center(child: SizedBox(width: 22, height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54)))
                  : child,
              loadingBuilder: (c, child, p) => p == null
                  ? child
                  : const Center(child: SizedBox(width: 22, height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54))),
              errorBuilder: (c, e, st) => Center(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Foto del cielo non disponibile (serve Internet).'.tr(c),
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12)),
              )),
            ),
            CustomPaint(painter: _FovPainter(
              fovDeg: fovDeg,
              campo: fovArcmin,
              colore: T.accent(context),
              nomeCampo: 'campo del setup'.tr(context),
            )),
          ]),
        ),
      ),
      const SizedBox(height: 3),
      Text(
        [
          if (fovArcmin != null && fovArcmin!.length > 1)
            '${'Campo'.tr(context)} ${fovArcmin![0].toStringAsFixed(0)}′ × ${fovArcmin![1].toStringAsFixed(0)}′',
          '${'foto'.tr(context)} ${(fovDeg * 60).toStringAsFixed(0)}′',
          'DSS2 (STScI/NASA, CDS)',
        ].join(' · '),
        style: TextStyle(color: T.muted(context), fontSize: 10),
      ),
    ]);
  }
}

class _FovPainter extends CustomPainter {
  final double fovDeg;
  final List<double>? campo;
  final Color colore;
  final String nomeCampo;
  _FovPainter({required this.fovDeg, required this.campo, required this.colore, required this.nomeCampo});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final line = Paint()
      ..color = colore
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    if (campo != null && campo!.length > 1 && campo![0] > 0) {
      final pxPerArcmin = size.width / (fovDeg * 60);
      final r = Rect.fromCenter(center: c, width: campo![0] * pxPerArcmin, height: campo![1] * pxPerArcmin);
      canvas.drawRect(r, line);
      _testo(canvas, nomeCampo, Offset(r.left + 4, r.top + 3), colore);
    } else {
      // Campo non noto: solo un mirino al centro.
      canvas.drawLine(c.translate(-10, 0), c.translate(10, 0), line);
      canvas.drawLine(c.translate(0, -10), c.translate(0, 10), line);
    }
    _testo(canvas, 'N', Offset(size.width / 2 - 4, 3), Colors.white70);
    _testo(canvas, 'E', Offset(5, size.height / 2 - 7), Colors.white70);
  }

  void _testo(Canvas canvas, String t, Offset at, Color col) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: col, fontSize: 10, fontWeight: FontWeight.w600,
          shadows: const [Shadow(blurRadius: 2)])),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_FovPainter o) => o.fovDeg != fovDeg || o.campo != campo || o.colore != colore;
}
