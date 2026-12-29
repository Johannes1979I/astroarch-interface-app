import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../i18n/strings.dart';
import '../state/app_state.dart';
import '../state/guided_resume.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';

/// Sessione guidata, passo 3 di 3: il bridge esegue tutto da solo
/// (observation/run: attesa dell'orario, puntamento, centratura, autofocus,
/// calibrazione e guida PHD2, pose in Ekos) e qui si segue l'avanzamento con
/// il live stack delle pose (/api/livestack, bridge >= 0.13).
///
/// Uscire da questa pagina NON ferma niente: la sessione vive nel bridge e
/// si ritrova dalla lista degli oggetti ("Sessione in corso").
class GuidedRunScreen extends StatefulWidget {
  final PlanObject? obj;
  final List<ShotParams>? blocks;
  final DateTime? startAt;
  final bool doPlateSolve, doAutofocus, doGuideCalibrate, doGuideStart;
  final String? runId;
  final String targetName;

  GuidedRunScreen({
    super.key,
    required PlanObject this.obj,
    required List<ShotParams> this.blocks,
    this.startAt,
    this.doPlateSolve = true,
    this.doAutofocus = false,
    this.doGuideCalibrate = false,
    this.doGuideStart = true,
  })  : runId = null,
        targetName = obj.name;

  /// Riaggancia una sessione già avviata (dopo aver chiuso la pagina o l'app).
  /// [runId] null = il bridge non conosce più la sessione: solo live stack.
  const GuidedRunScreen.resume({super.key, required this.runId, required this.targetName})
      : obj = null,
        blocks = null,
        startAt = null,
        doPlateSolve = true,
        doAutofocus = false,
        doGuideCalibrate = false,
        doGuideStart = true;

  static const prefKey = kGuidedLastRunPref;

  /// L'ultima sessione guidata avviata da questo telefono: {run_id, target}.
  static Future<Map<String, dynamic>?> lastRun() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(prefKey);
    if (s == null) return null;
    try {
      return (jsonDecode(s) as Map).cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  @override
  State<GuidedRunScreen> createState() => _GuidedRunScreenState();
}

const Map<String, String> _nomiFasi = {
  'wait_start': 'Attesa della partenza',
  'resolve_target': 'Coordinate',
  'slew': 'Puntamento',
  'tracking': 'Arrivo sul target',
  'plate_solve': 'Plate solving e centratura',
  'sync_mount': 'Sincronizzazione montatura',
  'autofocus': 'Autofocus',
  'guide_calibrate': 'Calibrazione della guida',
  'guide_start': 'Guida PHD2',
  'capture_load': 'Sequenza in Ekos',
  'capture_started': 'Pose',
};

class _GuidedRunScreenState extends State<GuidedRunScreen> {
  String? _runId;
  Map<String, dynamic>? _run;
  Map<String, dynamic>? _cap;
  Map<String, dynamic>? _stack;
  Uint8List? _img;
  String _imgKey = ''; // filtro:versione dell'immagine mostrata
  String? _filtro; // filtro scelto a mano; null = segue la posa in corso
  String? _error;
  bool _starting = false;
  Timer? _timer;
  int _tick = 0;
  final double _openedAt = DateTime.now().millisecondsSinceEpoch / 1000;

  ApiClient? get _api => context.read<AppState>().api;
  bool get _resumed => widget.obj == null;

  @override
  void initState() {
    super.initState();
    _runId = widget.runId;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_resumed) await _start();   // ripresa: mai una sessione nuova
      _refresh();
      _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final api = _api, o = widget.obj!, blocks = widget.blocks!;
    if (api == null) return;
    setState(() => _starting = true);
    try {
      final r = await api.observationRun(
        targetName: o.name,
        raHours: o.raDeg / 15.0,
        decDeg: o.decDeg,
        epoch: 'J2000',
        jobs: [for (final b in blocks) b.toJob(o.name)],
        doPlateSolve: widget.doPlateSolve,
        doAutofocus: widget.doAutofocus,
        doGuideCalibrate: widget.doGuideCalibrate,
        doGuideStart: widget.doGuideStart,
        livestack: true,
        startAt: widget.startAt,
      );
      _runId = r['run_id'] as String?;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(GuidedRunScreen.prefKey, jsonEncode({'run_id': _runId, 'target': o.name}));
    } on ApiException catch (e) {
      final m = RegExp(r'"detail"\s*:\s*"([^"]*)"').firstMatch(e.body);
      _error = m?.group(1) ?? e.body;
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  String get _status => (_run?['status'] as String?) ?? (_runId == null ? '' : 'running');
  bool get _running => _status == 'running' || _status == 'aborting';
  bool get _capturing => (_cap?['active_job_id'] as num? ?? -1) >= 0;

  Future<void> _refresh() async {
    final api = _api;
    if (api == null || !mounted) return;
    _tick++;
    try {
      if (_runId != null && (_running || _run == null)) {
        _run = await api.observationStatus(_runId!);
      }
    } on ApiException catch (e) {
      if (e.status == 404 && mounted) {
        _error = 'Il bridge non ricorda più questa sessione (riavviato?). Il live stack resta qui sotto.'.tr(context);
        _runId = null;
      }
    } catch (_) {}
    // Avanzamento di Ekos e live stack: solo quando le pose sono partite.
    final inPose = _status != 'running' && _status != 'aborting';   // pose in Ekos (o solo live stack)
    if (inPose || _tick % 4 == 0) {
      try { _cap = await api.captureEkosStatus(); } catch (_) {}
    }
    // Il live stack si legge sempre: anche a sessione finita o interrotta
    // (bridge riavviato) le pose di Ekos possono continuare ad arrivare.
    {
      try {
        _stack = await api.livestackStatus();
        final sel = _shown();
        if (sel != null) {
          final key = '${sel['filter']}:${sel['version']}';
          if (key != _imgKey) {
            _img = await api.livestackImage(target: sel['target'] as String?, filter: sel['filter'] as String?);
            _imgKey = key;
          }
        }
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  /// Gli stack di questa sessione, uno per filtro (più recente prima).
  List<Map<String, dynamic>> get _ourStacks => [
        for (final m in (_stack?['stacks'] as List? ?? const []))
          if (_ourStack((m as Map).cast<String, dynamic>())) m.cast<String, dynamic>()
      ];

  /// Lo stack da mostrare: quello del filtro scelto, altrimenti quello in corso.
  Map<String, dynamic>? _shown() {
    final ours = _ourStacks;
    if (ours.isEmpty) return null;
    if (_filtro != null) {
      final f = ours.where((m) => m['filter'] == _filtro);
      if (f.isNotEmpty) return f.first;
    }
    final cur = (_stack?['current'] as Map?)?.cast<String, dynamic>();
    if (cur != null && _ourStack(cur)) return cur;
    return ours.first;
  }

  /// Lo stack è di questa sessione: stesso oggetto (OBJECT del FITS) oppure
  /// aggiornato dopo l'avvio.
  bool _ourStack(Map<String, dynamic> cur) {
    final t = (cur['target'] as String? ?? '').replaceAll(' ', '').toLowerCase();
    if (t == widget.targetName.replaceAll(' ', '').toLowerCase()) return true;
    final created = (_run?['created_at'] as num?)?.toDouble() ?? _openedAt;
    return ((cur['last_ts'] as num?)?.toDouble() ?? 0) >= created;
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('No'.tr(c))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Sì'.tr(c))),
          ],
        ),
      ) ==
      true;

  Future<void> _abortRun() async {
    if (!await _confirm('Annullare la sessione?'.tr(context),
        'Il bridge si ferma alla fase in corso. La montatura resta dov\'è e continua a inseguire.'.tr(context))) return;
    try {
      await _api!.observationAbort(_runId!);
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
    }
  }

  /// Toglie la sessione (fallita, annullata o finita) da Dashboard e
  /// «riprendi». Le pose già salvate e il live stack restano.
  Future<void> _dismissRun() async {
    final inEkos = _capturing;
    final testo = (inEkos ? '${'Ekos continua le pose già caricate: per fermarle usa FERMA LE POSE.'.tr(context)} ' : '') +
        'La sessione sparisce dalla Dashboard. Le pose salvate e il live stack restano.'.tr(context);
    if (!await _confirm('Eliminare la sessione?'.tr(context), testo)) return;
    try {
      await _api!.observationDismiss(_runId!);
    } on ApiException catch (e) {
      // bridge < 0.14.1 (o sessione già dimenticata): basta toglierla dal telefono
      if (e.status != 404) {
        if (mounted) showSnack(context, '${'Errore: '.tr(context)}${e.body}', error: true);
        return;
      }
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(GuidedRunScreen.prefKey);
    if (!mounted) return;
    showSnack(context, 'Sessione eliminata'.tr(context));
    Navigator.of(context).maybePop();
  }

  Future<void> _stopCapture() async {
    if (!await _confirm('Fermare le pose?'.tr(context),
        'Ekos interrompe la sequenza. Le pose già salvate restano.'.tr(context))) return;
    try {
      await _api!.captureEkosAbort();
      if (mounted) showSnack(context, 'Sequenza fermata'.tr(context));
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
    }
  }

  Future<void> _resetStack() async {
    if (!await _confirm('Azzerare il live stack?'.tr(context),
        'Lo stack riparte dalla prossima posa. Le pose salvate non si toccano.'.tr(context))) return;
    try {
      await _api!.livestackReset(target: (_shown() ?? const {})['target'] as String? ?? widget.targetName);
      setState(() { _img = null; _imgKey = ''; });
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.targetName)),
      body: AdaptiveListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 80), children: [
        if (_starting) const LinearProgressIndicator(),
        if (_error != null)
          StatusCard(header: 'Sessione guidata'.tr(context), value: 'Non avviata'.tr(context),
              subtitle: _error, badgeText: 'ERRORE'.tr(context), badgeColor: T.err(context),
              leading: Icons.error_outline),
        if (_runId != null || _resumed) ...[
          _header(),
          const SizedBox(height: 10),
          _liveStack(),
          const SizedBox(height: 10),
          _buttons(),
          SectionLabel('Fasi'.tr(context)),
          ..._phases(),
        ],
      ]),
    );
  }

  Widget _header() {
    final fase = _run?['current_phase'] as String?;
    String titolo, sotto = '';
    Color colore = T.accent(context);
    switch (_status) {
      case 'done':
        titolo = _capturing ? 'Pose in corso'.tr(context) : 'Sequenza caricata in Ekos'.tr(context);
        final n = _cap?['job_image_progress'], tot = _cap?['job_image_count'];
        final resto = (_cap?['overall_remaining_seconds'] as num?)?.toInt();
        if (_capturing && n != null && tot != null) sotto = '${'Posa'.tr(context)} ${(n as num) + 1} ${'di'.tr(context)} $tot';
        if (_capturing && resto != null && resto > 0) {
          sotto += ' · ${'fine verso le'.tr(context)} ${fmtClock(DateTime.now().add(Duration(seconds: resto)))}';
        }
        colore = T.ok(context);
        break;
      case 'failed':
        if (_run?['interrupted'] == true && _capturing) {
          titolo = 'Pose in corso'.tr(context);
          final n = _cap?['job_image_progress'], tot = _cap?['job_image_count'];
          if (n != null && tot != null) sotto = '${'Posa'.tr(context)} ${(n as num) + 1} ${'di'.tr(context)} $tot\n';
          sotto += 'Il bridge si è riavviato: Ekos continua le pose e il live stack le segue.'.tr(context);
          colore = T.ok(context);
          break;
        }
        titolo = 'Sessione fermata'.tr(context);
        sotto = _run?['error'] as String? ?? '';
        colore = T.err(context);
        break;
      case 'aborted':
        titolo = 'Sessione annullata'.tr(context);
        colore = T.muted(context);
        break;
      case '':
        titolo = _capturing ? 'Pose in corso'.tr(context) : 'Live stack'.tr(context);
        colore = _capturing ? T.ok(context) : T.accent(context);
        break;
      default:
        titolo = (_nomiFasi[fase] ?? 'Avvio…').tr(context);
        if (fase == 'wait_start') {
          final at = (_run?['start_at'] as num?)?.toDouble();
          if (at != null) {
            final t = DateTime.fromMillisecondsSinceEpoch((at * 1000).round());
            final manca = t.difference(DateTime.now());
            sotto = '${'Partenza alle'.tr(context)} ${fmtClock(t)} · '
                '${'tra'.tr(context)} ${fmtDuration(manca.isNegative ? Duration.zero : manca)}\n'
                '${'Il bridge parte da solo: puoi chiudere l\'app.'.tr(context)}';
          }
        } else {
          final p = (_run?['phases'] as List? ?? []).cast<Map>().where((p) => p['name'] == fase);
          if (p.isNotEmpty) sotto = p.first['msg'] as String? ?? '';
        }
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T.panel(context), borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colore.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        if (_running && _status != 'done')
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: colore))
        else
          Icon(_status == 'done' ? Icons.camera : (_status == 'failed' ? Icons.error : Icons.stop_circle),
              color: colore),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titolo, style: TextStyle(color: colore, fontWeight: FontWeight.w700, fontSize: 16)),
          if (sotto.isNotEmpty) Text(sotto, style: TextStyle(color: T.muted(context), fontSize: 12)),
        ])),
      ]),
    );
  }

  Widget _liveStack() {
    final cur = _shown();
    final mio = cur != null;
    final ours = _ourStacks;
    final frames = mio ? (cur['frames'] as num?)?.toInt() ?? 0 : 0;
    final scartate = mio ? (cur['rejected'] as num?)?.toInt() ?? 0 : 0;
    final integr = mio ? Duration(seconds: ((cur['exposure_s'] as num?) ?? 0).round()) : Duration.zero;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 960),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 3 / 2,
        child: Container(
          decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: _img != null
              ? InteractiveViewer(maxScale: 6, child: Image.memory(_img!, fit: BoxFit.contain, gaplessPlayback: true))
              : Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    _status == 'done' || _capturing
                        ? 'Il live stack compare dopo la prima posa salvata da Ekos.'.tr(context)
                        : 'Live stack: parte con le pose.'.tr(context),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                )),
        ),
      ),
      if (ours.length > 1) Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in ours)
            ChipToggle(
              label: '${(m['filter'] as String?)?.isNotEmpty == true ? m['filter'] : 'senza filtro'.tr(context)}'
                  ' (${m['frames']})',
              selected: m['filter'] == cur?['filter'],
              onTap: () => setState(() { _filtro = m['filter'] as String?; _imgKey = ''; _refresh(); }),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Text(
        frames == 0
            ? '${'Live stack'.tr(context)}: ${'nessuna posa impilata'.tr(context)}'
            : '${'Live stack'.tr(context)}: $frames ${'pose impilate'.tr(context)}'
                '${scartate > 0 ? ' · $scartate ${'scartate'.tr(context)}' : ''}'
                ' · ${'integrazione'.tr(context)} ${fmtDuration(integr)}'
                '${(cur?['filter'] as String?)?.isNotEmpty == true ? ' · ${cur!['filter']}' : ''}'
                '${cur?['flipped'] == true ? ' · ${'dopo il flip'.tr(context)}' : ''}',
        style: TextStyle(color: T.muted(context), fontSize: 12),
      ),
      if ((_stack?['last_error'] as String?)?.isNotEmpty == true)
        Text('${'Ultimo errore'.tr(context)}: ${_stack!['last_error']}',
            style: TextStyle(color: T.warn(context), fontSize: 11)),
    ])));
  }

  Widget _buttons() => Wrap(spacing: 8, runSpacing: 8, children: [
        if (_running && _status != 'done')
          GhostButton(label: 'ANNULLA SESSIONE'.tr(context), icon: Icons.stop, danger: true,
              onPressed: _status == 'aborting' ? null : _abortRun),
        if (_capturing)
          GhostButton(label: 'FERMA LE POSE'.tr(context), icon: Icons.stop_circle_outlined, danger: true,
              onPressed: _stopCapture),
        if (_img != null)
          GhostButton(label: 'AZZERA STACK'.tr(context), icon: Icons.restart_alt, onPressed: _resetStack),
        // Fallita, annullata o finita: si toglie (prima restava in Dashboard
        // senza modo di chiuderla). Anche "aborting" rimasto appeso.
        if (_runId != null && _run != null && _status != 'running')
          GhostButton(label: 'ELIMINA SESSIONE'.tr(context), icon: Icons.delete_outline,
              danger: true, onPressed: _dismissRun),
      ]);

  List<Widget> _phases() {
    final phases = (_run?['phases'] as List? ?? []).cast<Map>();
    return [
      for (final p in phases) _phaseTile(p),
    ];
  }

  Widget _phaseTile(Map p) {
    final status = p['status'] ?? 'pending';
    Color color; IconData icon;
    switch (status) {
      case 'done': color = T.ok(context); icon = Icons.check_circle; break;
      case 'failed': color = T.err(context); icon = Icons.error; break;
      case 'running': color = T.accent(context); icon = Icons.sync; break;
      case 'skipped': color = T.muted(context); icon = Icons.remove_circle_outline; break;
      default: color = T.muted(context); icon = Icons.radio_button_unchecked;
    }
    final msg = status == 'skipped' ? '' : (p['msg'] as String? ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: status == 'running'
              ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: color))
              : Icon(icon, color: color, size: 16),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((_nomiFasi[p['name']] ?? '${p['name']}').tr(context) +
              (status == 'skipped' ? ' · ${'saltata'.tr(context)}' : ''),
              style: TextStyle(color: status == 'pending' || status == 'skipped' ? T.muted(context) : null,
                  fontSize: 13, fontWeight: status == 'running' ? FontWeight.w700 : FontWeight.w500)),
          if (msg.isNotEmpty)
            Text(msg, style: TextStyle(color: T.muted(context), fontSize: 11), maxLines: 2,
                overflow: TextOverflow.ellipsis),
        ])),
      ]),
    );
  }
}
