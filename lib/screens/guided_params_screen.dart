import 'package:flutter/material.dart';

import '../i18n/strings.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/fov_preview.dart';
import '../widgets/responsive.dart';
import '../widgets/shot_block_card.dart';
import 'guided_run_screen.dart';
import 'guided_session_screen.dart' show AltitudeChart;

/// Sessione guidata, passo 2 di 3: parametri di scatto, anche in più
/// blocchi in coda (es. 10 pose L-Pro + 30 L-Ultimate). Partono da quelli
/// consigliati dal bridge (filtro, posa, numero di pose, gain/offset attuali,
/// temperatura se la camera è raffreddata) e l'utente li cambia a piacere:
/// la camera riceve solo quello che si vede qui, dopo la conferma.
class GuidedParamsScreen extends StatefulWidget {
  final TonightPlan plan;
  final PlanObject obj;
  const GuidedParamsScreen({super.key, required this.plan, required this.obj});
  @override
  State<GuidedParamsScreen> createState() => _GuidedParamsScreenState();
}

class _GuidedParamsScreenState extends State<GuidedParamsScreen> {
  static const maxBlocks = 10;
  late final List<ShotParams> _blocks = [ShotParams.fromSuggested(widget.obj.suggested)];
  late final List<int> _ids = [0]; // chiavi stabili delle schede
  int _nextId = 1;
  bool _solve = true, _autofocus = false, _guideCal = true, _guide = true;
  late StartMode _mode = widget.obj.upNow ? StartMode.now : StartMode.onRise;
  DateTime? _at;

  void _addBlock() {
    if (_blocks.length >= maxBlocks) return;
    setState(() {
      _blocks.add(_blocks.last.copy(filter: nextFilter(widget.plan.filters, _blocks)));
      _ids.add(_nextId++);
    });
  }

  void _removeBlock(int i) => setState(() {
        _blocks.removeAt(i);
        _ids.removeAt(i);
      });

  DateTime get _startTime => startTime(widget.obj, _mode, DateTime.now(), at: _at);

  Future<void> _pickTime() async {
    final base = _at ?? widget.obj.bestTime;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null) return;
    setState(() {
      _at = nextOccurrence(t.hour, t.minute, DateTime.now());
      _mode = StartMode.at;
    });
  }

  static String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  /// Primo errore dei blocchi (con avviso), null se è tutto valido.
  bool _valid() {
    for (var i = 0; i < _blocks.length; i++) {
      final e = _blocks[i].error;
      if (e != null) {
        showSnack(context, '${'Blocco'.tr(context)} ${i + 1}: ${e.tr(context)}', error: true);
        return false;
      }
    }
    return true;
  }

  String _blockLine(ShotParams p) =>
      '${p.count} × ${_num(p.exposureS)} s${p.filter != null ? ' · ${p.filter}' : ''} · '
      'gain ${_num(p.gain)} · offset ${_num(p.offset)}'
      '${p.temperatureC != null ? ' · ${_num(p.temperatureC!)} °C' : ''}';

  Future<void> _start() async {
    if (!_valid()) return;
    final o = widget.obj;
    final blocks = List<ShotParams>.of(_blocks);
    final est = totalEstimated(blocks);
    final start = _startTime;
    final margin = o.marginFor(est, start);
    final differita = start.difference(DateTime.now()).inMinutes >= 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${'Avviare la sessione su'.tr(c)} ${o.name}?'),
        content: Text([
          differita
              ? '${'Partenza alle'.tr(c)} ${fmtClock(start)}: ${'il bridge aspetta da solo, il telefono può restare spento.'.tr(c)}\n'
              : '${'Partenza subito.'.tr(c)}\n',
          '${'Puntamento, centratura con plate solving'.tr(c)}'
              '${_autofocus ? ', ${'autofocus'.tr(c)}' : ''}'
              '${_guide && _guideCal ? ', ${'calibrazione della guida'.tr(c)}' : ''}'
              '${_guide ? ', ${'guida PHD2'.tr(c)}' : ''}, ${'poi le pose in Ekos.'.tr(c)}',
          '',
          for (var i = 0; i < blocks.length; i++)
            '${blocks.length > 1 ? '${i + 1}) ' : ''}${_blockLine(blocks[i])}',
          '${'Integrazione'.tr(c)} ${fmtDuration(totalIntegration(blocks))} · '
              '${'durata stimata'.tr(c)}: ${fmtDuration(est)}',
          if (margin < 0)
            '\n⚠ ${'L\'oggetto scende sotto i 30° circa'.tr(c)} ${fmtDuration(Duration(minutes: -margin))} '
                '${'prima della fine: le ultime pose saranno basse.'.tr(c)}',
          '\n${'La camera userà questi valori. Il tetto non viene toccato.'.tr(c)}',
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Annulla'.tr(c))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('AVVIA'.tr(c))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => GuidedRunScreen(
      obj: o, blocks: blocks, startAt: differita ? start : null,
      doPlateSolve: _solve, doAutofocus: _autofocus, doGuideCalibrate: _guide && _guideCal, doGuideStart: _guide,
    )));
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.obj, plan = widget.plan;
    final valid = _blocks.every((b) => b.error == null);
    final est = totalEstimated(_blocks);
    return Scaffold(
      appBar: AppBar(title: Text(o.name)),
      body: AdaptiveListView(kind: ContentKind.form, padding: const EdgeInsets.fromLTRB(14, 12, 14, 80), children: [
        Text(o.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        Text([o.typeLabel, if (o.mag != null) 'mag ${o.mag!.toStringAsFixed(1)}',
              if (o.sizeArcmin > 0) '${o.sizeArcmin.toStringAsFixed(1)}′'].join(' · '),
            style: TextStyle(color: T.muted(context))),
        const SizedBox(height: 10),
        SizedBox(height: 120, child: AltitudeChart(obj: o, plan: plan)),
        const SizedBox(height: 6),
        Text('${'Sopra i 30° dalle'.tr(context)} ${fmtClock(o.aboveFrom)} ${'alle'.tr(context)} ${fmtClock(o.aboveTo)} · '
            '${'massimo'.tr(context)} ${o.maxAlt.round()}° ${'alle'.tr(context)} ${fmtClock(o.bestTime)} · '
            '${'Luna a'.tr(context)} ${o.moonSep.round()}°',
            style: TextStyle(color: T.muted(context), fontSize: 12)),
        const SizedBox(height: 10),
        Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: FovPreview(obj: o, fovArcmin: plan.fovArcmin),
        )),
        SectionLabel('Parametri di scatto'.tr(context)),
        for (var i = 0; i < _blocks.length; i++)
          ShotBlockCard(
            key: ValueKey(_ids[i]),
            index: i,
            block: _blocks[i],
            filters: plan.filters,
            cooled: plan.cooled,
            onChanged: () => setState(() {}),
            onRemove: _blocks.length > 1 ? () => _removeBlock(i) : null,
          ),
        if (_blocks.length < maxBlocks)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _addBlock,
              icon: const Icon(Icons.add),
              label: Text(plan.filters.isNotEmpty
                  ? 'Aggiungi un blocco (altro filtro)'.tr(context)
                  : 'Aggiungi un blocco'.tr(context)),
            ),
          ),
        if (valid) Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${_blocks.length > 1 ? '${_blocks.length} ${'blocchi'.tr(context)} · ' : ''}'
              '${'Integrazione'.tr(context)} ${fmtDuration(totalIntegration(_blocks))} · '
              '${'durata stimata'.tr(context)} ${fmtDuration(est)} · '
              '${'fine verso le'.tr(context)} ${fmtClock(_startTime.add(est))}',
              style: TextStyle(fontSize: 12, color: o.marginFor(est, _startTime) < 0 ? T.warn(context) : null)),
        ),
        SectionLabel('Partenza'.tr(context)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChipToggle(
            label: 'Subito'.tr(context),
            selected: _mode == StartMode.now,
            onTap: o.upNow
                ? () => setState(() => _mode = StartMode.now)
                : () => showSnack(context,
                    'Non ancora: adesso è giorno o l\'oggetto è sotto i 30°. Scegli "Appena sorge" o un orario.'.tr(context)),
          ),
          ChipToggle(
            label: '${'Appena sorge'.tr(context)} (${fmtClock(startTime(o, StartMode.onRise, DateTime.now()))})',
            selected: _mode == StartMode.onRise,
            onTap: () => setState(() => _mode = StartMode.onRise),
          ),
          ChipToggle(
            label: _at == null ? 'Alle…'.tr(context) : '${'Alle'.tr(context)} ${fmtClock(_at!)}',
            selected: _mode == StartMode.at,
            onTap: _pickTime,
          ),
        ]),
        const SizedBox(height: 4),
        Text(_startNote(o), style: TextStyle(color: T.muted(context), fontSize: 11)),
        SectionLabel('Automatismi'.tr(context)),
        _toggle('Centratura con plate solving'.tr(context), 'Ekos Align: scatta, risolve e ripunta'.tr(context),
            _solve, (v) => _solve = v),
        _toggle('Autofocus'.tr(context), 'Ekos Focus prima delle pose'.tr(context), _autofocus, (v) => _autofocus = v),
        _toggle('Guida PHD2'.tr(context),
            'Tutto automatico: apre PHD2, collega camera e montatura, sceglie la stella, calibra e guida'.tr(context),
            _guide, (v) => _guide = v),
        if (_guide)
          _toggle('Nuova calibrazione'.tr(context),
              'Circa 4 minuti. Se la spegni usa quella già fatta; se manca la fa comunque'.tr(context),
              _guideCal, (v) => _guideCal = v),
        const SizedBox(height: 14),
        PrimaryButton(label: 'AVVIA SESSIONE'.tr(context), icon: Icons.play_arrow, onPressed: _start),
      ]),
    );
  }

  String _startNote(PlanObject o) {
    final st = _startTime;
    if (_mode == StartMode.now) return 'È buio e l\'oggetto è già sopra i 30°: si parte appena confermi.'.tr(context);
    if (!o.upNow && _mode != StartMode.at && st.difference(DateTime.now()).inMinutes < 1) {
      return 'Si parte appena confermi.'.tr(context);
    }
    var n = '${'Il bridge aspetta fino alle'.tr(context)} ${fmtClock(st)}, ${'poi parte da solo: il telefono può restare spento.'.tr(context)}';
    if (st.isBefore(o.aboveFrom.subtract(const Duration(minutes: 5)))) {
      n += '\n⚠ ${'A quell\'ora l\'oggetto è ancora sotto i 30° o non è buio.'.tr(context)}';
    } else if (st.isAfter(o.aboveTo)) {
      n += '\n⚠ ${'A quell\'ora l\'oggetto è già sceso sotto i 30°.'.tr(context)}';
    }
    return n;
  }

  Widget _toggle(String t, String sub, bool v, void Function(bool) set) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t),
        subtitle: Text(sub, style: TextStyle(color: T.muted(context), fontSize: 11)),
        value: v,
        onChanged: (x) => setState(() => set(x)),
      );
}
