import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../i18n/strings.dart';
import '../state/app_state.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/fov_preview.dart';
import 'guided_params_screen.dart';
import 'guided_run_screen.dart';

/// Sessione guidata (v0.14), passo 1 di 3: gli oggetti consigliati per
/// stanotte, divisi per categoria, calcolati dal bridge (/api/planner/tonight)
/// con la posizione dell'osservatorio, la Luna e il campo del sensore.
/// Tocca un oggetto -> passo 2 (parametri di scatto) -> passo 3 (esecuzione
/// automatica con live stack).
class GuidedSessionScreen extends StatefulWidget {
  const GuidedSessionScreen({super.key});
  @override
  State<GuidedSessionScreen> createState() => _GuidedSessionScreenState();
}

class _GuidedSessionScreenState extends State<GuidedSessionScreen> {
  TonightPlan? _plan;
  String? _error;
  bool _loading = false;
  String _cat = 'nebulose';
  Map<String, dynamic>? _last; // ultima sessione guidata ancora viva nel bridge

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final api = context.read<AppState>().api;
    if (api == null) return;
    setState(() { _loading = true; _error = null; });
    _checkLast(api);
    try {
      final p = TonightPlan.fromJson(await api.plannerTonight());
      if (!mounted) return;
      setState(() {
        _plan = p;
        // prima categoria con oggetti, preferendo quella già scelta
        if (!p.categories.any((c) => c.key == _cat && c.objects.isNotEmpty)) {
          final c = p.categories.where((c) => c.objects.isNotEmpty);
          if (c.isNotEmpty) _cat = c.first.key;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.status == 404
          ? 'Il bridge non ha ancora la sessione guidata: aggiornalo alla 0.13 o successiva.'.tr(context)
          : _detail(e.body));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _checkLast(ApiClient api) async {
    final last = await GuidedRunScreen.lastRun();
    Map<String, dynamic>? vivo;
    if (last?['run_id'] != null) {
      try {
        final r = await api.observationStatus(last!['run_id'] as String);
        final st = r['status'];
        final created = (r['created_at'] as num?)?.toDouble() ?? 0;
        final eta = DateTime.now().millisecondsSinceEpoch / 1000 - created;
        if (st == 'running' || st == 'aborting' || (st == 'done' && eta < 12 * 3600)) {
          vivo = {...last, 'status': st};
        }
      } catch (_) {}
    }
    if (mounted) setState(() => _last = vivo);
  }

  String _detail(String body) {
    final m = RegExp(r'"detail"\s*:\s*"([^"]*)"').firstMatch(body);
    return m?.group(1) ?? body;
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    return Scaffold(
      appBar: AppBar(
        title: Text('Sessione guidata'.tr(context)),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Aggiorna'.tr(context),
              onPressed: _loading ? null : _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: AdaptiveListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 80), children: [
          if (_loading && p == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (_error != null)
            StatusCard(header: 'Oggetti di stanotte'.tr(context), value: 'Non disponibile'.tr(context),
                subtitle: _error, badgeColor: T.err(context), badgeText: 'ERRORE'.tr(context),
                leading: Icons.error_outline),
          if (_last != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: StatusCard(
                header: 'Sessione guidata'.tr(context),
                value: '${_last!['target']}',
                subtitle: _last!['status'] == 'done'
                    ? 'Pose avviate: tocca per il live stack'.tr(context)
                    : 'In corso: tocca per seguirla'.tr(context),
                leading: Icons.play_circle_outline,
                badgeText: 'APRI'.tr(context),
                badgeColor: T.ok(context),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GuidedRunScreen.resume(
                    runId: _last!['run_id'] as String, targetName: '${_last!['target']}'))),
              ),
            ),
          if (p != null) ...[
            _nightCard(p),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final c in p.categories)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChipToggle(
                      label: '${c.label.tr(context)} (${c.objects.length})',
                      selected: c.key == _cat,
                      onTap: () => setState(() => _cat = c.key),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            ..._objects(p),
          ],
        ]),
      ),
    );
  }

  Widget _nightCard(TonightPlan p) {
    final buio = p.nightStart == null
        ? 'stanotte il cielo non diventa buio'.tr(context)
        : '${fmtClock(p.nightStart!)} – ${fmtClock(p.nightEnd!)} (${p.darkKind})';
    final fov = p.fovArcmin == null
        ? 'campo del sensore sconosciuto (accendi Ekos una volta)'.tr(context)
        : '${'campo'.tr(context)} ${p.fovArcmin![0].round()}′ × ${p.fovArcmin![1].round()}′'
            '${p.camera != null ? ' · ${p.camera}' : ''}';
    return StatusCard(
      header: p.inProgress ? 'Notte in corso'.tr(context) : 'Stanotte'.tr(context),
      value: '${'Buio'.tr(context)} $buio',
      subtitle: '${'Luna'.tr(context)} ${(p.moonIllumination * 100).round()}% · '
          '${'sopra l\'orizzonte per il'.tr(context)} ${(p.moonUpFraction * 100).round()}% ${'della notte'.tr(context)}\n'
          '$fov${p.filters.isNotEmpty ? '\n${'filtri'.tr(context)}: ${p.filters.join(', ')}' : ''}',
      leading: Icons.nightlight_round,
      badgeText: p.rigSource == 'cache' ? 'DATI SALVATI'.tr(context) : null,
      badgeColor: T.warn(context),
    );
  }

  List<Widget> _objects(TonightPlan p) {
    final cat = p.categories.where((c) => c.key == _cat);
    final list = cat.isEmpty ? <PlanObject>[] : cat.first.objects;
    if (list.isEmpty) {
      return [Padding(
        padding: const EdgeInsets.all(20),
        child: Text('Nessun oggetto di questa categoria è abbastanza alto stanotte.'.tr(context),
            style: TextStyle(color: T.muted(context))),
      )];
    }
    return [for (final o in list) _ObjectTile(plan: p, obj: o)];
  }
}

/// Un oggetto della lista. Toccandolo si apre: costellazione e foto del
/// soggetto con il campo reale del setup, poi "Pianifica le pose".
class _ObjectTile extends StatefulWidget {
  final TonightPlan plan;
  final PlanObject obj;
  const _ObjectTile({required this.plan, required this.obj});
  @override
  State<_ObjectTile> createState() => _ObjectTileState();
}

class _ObjectTileState extends State<_ObjectTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.obj, plan = widget.plan;
    final fill = o.fovFill;
    final dettagli = [
      o.typeLabel,
      if (o.mag != null) 'mag ${o.mag!.toStringAsFixed(1)}',
      if (o.sizeArcmin > 0) '${o.sizeArcmin.toStringAsFixed(o.sizeArcmin < 10 ? 1 : 0)}′',
      if (o.constellation != null) o.constellation!,
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(dettagli, style: TextStyle(color: T.muted(context), fontSize: 12)),
              const SizedBox(height: 4),
              Text('${o.usableHours.toStringAsFixed(1)} h ${'utili'.tr(context)} · '
                  '${'max'.tr(context)} ${o.maxAlt.round()}° ${'alle'.tr(context)} ${fmtClock(o.bestTime)} · '
                  '${'Luna a'.tr(context)} ${o.moonSep.round()}°',
                  style: const TextStyle(fontSize: 12)),
              if (fill != null) ...[
                const SizedBox(height: 4),
                Row(children: [
                  Text('${'nel campo'.tr(context)} ', style: TextStyle(color: T.muted(context), fontSize: 11)),
                  Expanded(child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: math.min(fill, 1.0), minHeight: 5,
                      color: fill < 0.15 || fill > 1.2 ? T.warn(context) : T.ok(context),
                      backgroundColor: T.line(context),
                    ),
                  )),
                  Text(' ${(fill * 100).round()}%', style: TextStyle(color: T.muted(context), fontSize: 11)),
                ]),
              ],
            ])),
            const SizedBox(width: 10),
            SizedBox(width: 92, height: 56, child: AltitudeChart(obj: o, plan: plan, compact: true)),
          ]),
          if (_open) ...[
            const SizedBox(height: 10),
            if (o.constellation != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Icon(Icons.auto_awesome, size: 15, color: T.accent(context)),
                  const SizedBox(width: 6),
                  Text('${'Costellazione'.tr(context)}: ', style: TextStyle(color: T.muted(context), fontSize: 13)),
                  Text(o.constellation!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  if (o.constellationAbbr != null)
                    Text(' (${o.constellationAbbr})', style: TextStyle(color: T.muted(context), fontSize: 12)),
                ]),
              ),
            Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: FovPreview(obj: o, fovArcmin: plan.fovArcmin),
            )),
            const SizedBox(height: 8),
            PrimaryButton(
              label: 'PIANIFICA LE POSE'.tr(context),
              icon: Icons.tune,
              onPressed: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => GuidedParamsScreen(plan: plan, obj: o))),
            ),
          ],
          ]),
        ),
      ),
    );
  }
}

/// Curva di altezza dell'oggetto nella notte: linea a 30°, adesso, ore utili.
class AltitudeChart extends StatelessWidget {
  final PlanObject obj;
  final TonightPlan plan;
  final bool compact;
  final double minAlt;
  const AltitudeChart({super.key, required this.obj, required this.plan, this.compact = false, this.minAlt = 30});

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _AltitudePainter(obj.altitudeCurve, minAlt, DateTime.now(), compact,
            T.accent(context), T.muted(context), T.line(context), T.warn(context)),
      );
}

class _AltitudePainter extends CustomPainter {
  final List<MapEntry<DateTime, double>> curve;
  final double minAlt;
  final DateTime now;
  final bool compact;
  final Color line, muted, grid, nowColor;
  _AltitudePainter(this.curve, this.minAlt, this.now, this.compact, this.line, this.muted, this.grid, this.nowColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (curve.length < 2) return;
    final t0 = curve.first.key.millisecondsSinceEpoch.toDouble();
    final t1 = curve.last.key.millisecondsSinceEpoch.toDouble();
    double x(DateTime t) => (t.millisecondsSinceEpoch - t0) / (t1 - t0) * size.width;
    double y(double a) => size.height - (a.clamp(0, 90) / 90) * size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = grid.withValues(alpha: 0.25));
    final soglia = Paint()..color = muted..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(minAlt)), Offset(size.width, y(minAlt)), soglia);
    final path = Path()..moveTo(x(curve.first.key), y(curve.first.value));
    for (final p in curve.skip(1)) {
      path.lineTo(x(p.key), y(p.value));
    }
    canvas.drawPath(path, Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = compact ? 2 : 2.5);
    final xn = x(now);
    if (xn >= 0 && xn <= size.width) {
      canvas.drawLine(Offset(xn, 0), Offset(xn, size.height), Paint()..color = nowColor..strokeWidth = 1.5);
    }
    if (!compact) {
      final tp = TextPainter(textDirection: TextDirection.ltr);
      for (final p in curve) {
        if (p.key.minute != 0 || p.key.hour % 2 != 0) continue;
        tp.text = TextSpan(text: '${p.key.hour}', style: TextStyle(color: muted, fontSize: 10));
        tp.layout();
        tp.paint(canvas, Offset(x(p.key) - tp.width / 2, size.height - tp.height));
      }
      tp.text = TextSpan(text: '${minAlt.round()}°', style: TextStyle(color: muted, fontSize: 10));
      tp.layout();
      tp.paint(canvas, Offset(2, y(minAlt) - tp.height));
    }
  }

  @override
  bool shouldRepaint(covariant _AltitudePainter old) => old.curve != curve || old.now != now;
}
