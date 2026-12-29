import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../i18n/strings.dart';
import '../../state/app_state.dart';
import '../../state/guide_state.dart';
import '../../theme/app_theme.dart';
import '../responsive.dart';

/// Widget che mostra il riquadro con la stella di guida intercettato da PHD2.
/// Polling ogni 1500 ms (PHD2 espone una nuova frame ~ogni 1-3s di solito).
/// Se PHD2 non ha ancora una stella selezionata (es. utente non ha fatto
/// "Find Star" / "Calibrate"), mostra placeholder con istruzioni.
class GuideStarImageCard extends StatefulWidget {
  final GuideUi ui;
  const GuideStarImageCard({super.key, required this.ui});
  @override
  State<GuideStarImageCard> createState() => _GuideStarImageCardState();
}

class _GuideStarImageCardState extends State<GuideStarImageCard> {
  Timer? _timer;
  Uint8List? _png;
  int? _w, _h;
  double? _starX, _starY;
  int? _frame;
  String? _err;
  bool _inflight = false;
  Object? _seen; // ultimo frame di guida già scaricato

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _tick() async {
    if (_inflight) return; // evita overlap se la rete è lenta
    final s = context.read<AppState>();
    if (s.api == null || !widget.ui.hasImage) return;
    // In guida si scarica solo quando c'è un frame nuovo.
    final frame = widget.ui.phase == GuidePhase.guiding ? s.phd2Live['frame'] : null;
    if (frame != null && frame == _seen) return;
    _inflight = true;
    try {
      final j = await s.api!.guideStarImage();
      _seen = frame;
      final b64 = j['png_base64'] as String?;
      if (b64 == null) throw Exception('missing png');
      final bytes = base64.decode(b64);
      if (!mounted) return;
      setState(() {
        _png = bytes;
        _w = (j['width'] as num?)?.toInt();
        _h = (j['height'] as num?)?.toInt();
        _starX = (j['star_x'] as num?)?.toDouble();
        _starY = (j['star_y'] as num?)?.toDouble();
        _frame = (j['frame'] as num?)?.toInt();
        _err = null;
      });
    } on ApiException catch (e) {
      // 409 = PHD2 senza stella selezionata o app_state non compatibile
      if (mounted) setState(() => _err = e.status == 409
          ? 'Nessuna stella scelta: premi TROVA STELLA o AVVIA GUIDA.'.tr(context)
          : '${'Errore: '.tr(context)}${_extractDetailLocal(e.body)}');
      if (mounted && e.status == 409) _png = null; // niente immagine vecchia
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    } finally {
      _inflight = false;
    }
  }

  String _extractDetailLocal(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['detail'] != null) return j['detail'].toString();
    } catch (_) {}
    return body;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.line(context)),
      ),
      clipBehavior: Clip.antiAlias,
      // Limitata in altezza su schermo largo; il LayoutBuilder interno
      // (crosshair) riceve comunque il riquadro reale.
      child: AdaptivePreview(
        aspectRatio: 1.6,
        child: Stack(fit: StackFit.expand, children: [
          if (!widget.ui.hasImage)
            Center(child: Text('La stella si vede quando PHD2 sta riprendendo.'.tr(context),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 12.5)))
          else if (_png != null)
            InteractiveViewer(
              minScale: 1, maxScale: 6,
              child: LayoutBuilder(builder: (ctx, constraints) {
                // Disegna il PNG ridimensionato al riquadro mantenendo
                // l'aspect ratio del crop di PHD2. Calcolo scale per
                // posizionare il crosshair sul punto giusto.
                final cw = constraints.maxWidth;
                final ch = constraints.maxHeight;
                final iw = (_w ?? 1).toDouble();
                final ih = (_h ?? 1).toDouble();
                final scale = (cw / iw < ch / ih) ? cw / iw : ch / ih;
                final dispW = iw * scale, dispH = ih * scale;
                final offX = (cw - dispW) / 2, offY = (ch - dispH) / 2;
                final crossX = _starX == null
                    ? null : offX + _starX! * scale;
                final crossY = _starY == null
                    ? null : offY + _starY! * scale;
                return Stack(children: [
                  // riempie il riquadro: il ritaglio è di poche decine di pixel
                  Positioned.fill(child: Image.memory(_png!,
                      fit: BoxFit.contain, gaplessPlayback: true,
                      filterQuality: FilterQuality.medium)),
                  if (crossX != null && crossY != null)
                    Positioned(
                      left: crossX - 22, top: crossY - 22,
                      width: 44, height: 44,
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _CrosshairPainter(color: T.accent(context)),
                        ),
                      ),
                    ),
                ]);
              }),
            )
          else if (_err != null)
            Center(child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                Icon(Icons.search_off, color: T.muted(context), size: 28),
                const SizedBox(height: 8),
                Text(_err!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: T.muted(context), fontSize: 12)),
              ]),
            ))
          else
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          // HUD top-left: frame + crop size
          if (widget.ui.hasImage && _png != null && _w != null && _h != null) Positioned(
            top: 8, left: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54,
                  borderRadius: BorderRadius.circular(6)),
              child: Text(
                '★ ${_starX?.toStringAsFixed(1) ?? "—"}, '
                '${_starY?.toStringAsFixed(1) ?? "—"} · '
                '${_w}×$_h · #${_frame ?? "—"}',
                style: const TextStyle(color: Colors.white,
                    fontFamily: 'monospace', fontSize: 9),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// v0.2.34: Mostra il FRAME COMPLETO della camera di guida PHD2 (non solo
/// il crop intorno alla stella). Internamente chiama /api/guide/full_frame
/// che usa PHD2 `save_image` → FITS → auto-stretch → PNG.
///
/// Polling più lento del crop (4s) perché ogni richiesta scrive/legge un
/// FITS dal disco del RPi (costo I/O).
class GuideFullFrameCard extends StatefulWidget {
  final GuideUi ui;
  const GuideFullFrameCard({super.key, required this.ui});
  @override
  State<GuideFullFrameCard> createState() => _GuideFullFrameCardState();
}

class _GuideFullFrameCardState extends State<GuideFullFrameCard> {
  Timer? _timer;
  Uint8List? _png;
  int? _w, _h;
  String? _err;
  bool _inflight = false;
  bool _enabled = false; // OFF di default — la richiesta è pesante (FITS)

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    setState(() => _enabled = !_enabled);
    if (_enabled) {
      _tick();
      _timer = Timer.periodic(const Duration(seconds: 4), (_) => _tick());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> _tick() async {
    if (_inflight) return;
    final s = context.read<AppState>();
    if (s.api == null || !widget.ui.hasImage) return;
    _inflight = true;
    try {
      final j = await s.api!.guideFullFrame(maxDim: 1024);
      final b64 = j['png_base64'] as String?;
      if (b64 == null) throw Exception('missing png');
      final bytes = base64.decode(b64);
      if (!mounted) return;
      setState(() {
        _png = bytes;
        _w = (j['width'] as num?)?.toInt();
        _h = (j['height'] as num?)?.toInt();
        _err = null;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _err = e.status == 409
            ? 'PHD2 non sta riprendendo: premi POSE CONTINUE.'.tr(context)
            : '${'Errore: '.tr(context)}${_extractDetailLocalFF(e.body)}');
      }
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    } finally {
      _inflight = false;
    }
  }

  String _extractDetailLocalFF(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['detail'] != null) return j['detail'].toString();
    } catch (_) {}
    return body;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: T.panel(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.line(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(children: [
              Icon(_enabled ? Icons.videocam : Icons.videocam_off,
                  color: _enabled ? T.ok(context) : T.muted(context), size: 18),
              const SizedBox(width: 8),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Immagine intera della camera di guida'.tr(context),
                      style: TextStyle(color: T.text(context),
                          fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(_enabled
                      ? 'Si aggiorna ogni 4 secondi'.tr(context)
                      : 'Tocca per vederla (serve PHD2 in ripresa)'.tr(context),
                      style: TextStyle(color: T.muted(context), fontSize: 10.5)),
                ],
              )),
              Switch(value: _enabled, onChanged: (_) => _toggle()),
            ]),
          ),
        ),
        if (_enabled) Container(
          color: Colors.black,
          child: AdaptivePreview(
            aspectRatio: (_w != null && _h != null && _w! > 0 && _h! > 0)
                ? _w! / _h! : 1.5,
            child: Stack(fit: StackFit.expand, children: [
              if (_png != null)
                InteractiveViewer(minScale: 1, maxScale: 8,
                    child: Image.memory(_png!, fit: BoxFit.contain,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium))
              else if (_err != null)
                Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(_err!, textAlign: TextAlign.center,
                      style: TextStyle(color: T.muted(context), fontSize: 12)),
                ))
              else if (!widget.ui.hasImage)
                Center(child: Text('PHD2 non sta riprendendo: premi POSE CONTINUE.'.tr(context),
                    style: const TextStyle(color: Colors.white54, fontSize: 12)))
              else
                const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              if (_png != null && _w != null && _h != null) Positioned(
                top: 6, left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54,
                      borderRadius: BorderRadius.circular(6)),
                  child: Text('${_w}×$_h',
                      style: const TextStyle(color: Colors.white,
                          fontFamily: 'monospace', fontSize: 9)),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _CrosshairPainter extends CustomPainter {
  final Color color;
  _CrosshairPainter({required this.color});
  @override
  void paint(Canvas c, Size s) {
    final cx = s.width / 2, cy = s.height / 2;
    final r = s.width * 0.35;
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    // Cerchio centrale
    c.drawCircle(Offset(cx, cy), r, p);
    // Tick orizzontale/verticale
    c.drawLine(Offset(0, cy), Offset(cx - r * 0.5, cy), p);
    c.drawLine(Offset(cx + r * 0.5, cy), Offset(s.width, cy), p);
    c.drawLine(Offset(cx, 0), Offset(cx, cy - r * 0.5), p);
    c.drawLine(Offset(cx, cy + r * 0.5), Offset(cx, s.height), p);
  }
  @override
  bool shouldRepaint(covariant _CrosshairPainter old) => old.color != color;
}
