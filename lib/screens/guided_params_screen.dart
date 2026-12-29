import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/strings.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import 'guided_run_screen.dart';
import 'guided_session_screen.dart' show AltitudeChart;

/// Sessione guidata, passo 2 di 3: parametri di scatto. Partono da quelli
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
  late final ShotParams _p = ShotParams.fromSuggested(widget.obj.suggested);
  late final _exp = TextEditingController(text: _num(_p.exposureS));
  late final _count = TextEditingController(text: '${_p.count}');
  late final _gain = TextEditingController(text: _num(_p.gain));
  late final _offset = TextEditingController(text: _num(_p.offset));
  late final _temp = TextEditingController(text: _num(_p.temperatureC ?? -10));
  late bool _cool = _p.temperatureC != null;
  bool _solve = true, _autofocus = false, _guideCal = false, _guide = true;
  late StartMode _mode = widget.obj.upNow ? StartMode.now : StartMode.onRise;
  DateTime? _at;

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

  @override
  void dispose() {
    for (final c in [_exp, _count, _gain, _offset, _temp]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Legge i campi; null se un valore non è valido (con avviso).
  ShotParams? _read() {
    double? d(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    final exp = d(_exp), count = int.tryParse(_count.text.trim()), gain = d(_gain), off = d(_offset);
    final temp = d(_temp);
    String? err;
    if (exp == null || exp <= 0 || exp > 1800) err = 'Posa tra 1 e 1800 secondi'.tr(context);
    if (count == null || count < 1 || count > 999) err ??= 'Numero di pose tra 1 e 999'.tr(context);
    if (gain == null || gain < 0) err ??= 'Gain non valido'.tr(context);
    if (off == null || off < 0) err ??= 'Offset non valido'.tr(context);
    if (_cool && (temp == null || temp < -40 || temp > 30)) err ??= 'Temperatura tra -40 e 30 °C'.tr(context);
    if (err != null) {
      showSnack(context, err, error: true);
      return null;
    }
    return ShotParams(exposureS: exp!, count: count!, filter: _p.filter, gain: gain!, offset: off!,
        temperatureC: _cool ? temp : null);
  }

  Future<void> _start() async {
    final p = _read();
    if (p == null) return;
    final o = widget.obj;
    final start = _startTime;
    final margin = o.marginMinutes(p, start);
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
              '${_guideCal ? ', ${'calibrazione della guida'.tr(c)}' : ''}'
              '${_guide ? ', ${'guida PHD2'.tr(c)}' : ''}, ${'poi le pose in Ekos.'.tr(c)}',
          '',
          '${p.count} × ${_num(p.exposureS)} s${p.filter != null ? ' · ${p.filter}' : ''} · '
              'gain ${_num(p.gain)} · offset ${_num(p.offset)}'
              '${p.temperatureC != null ? ' · ${_num(p.temperatureC!)} °C' : ''}',
          '${'Durata stimata'.tr(c)}: ${fmtDuration(p.estimated)}',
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
      obj: o, params: p, startAt: differita ? start : null,
      doPlateSolve: _solve, doAutofocus: _autofocus, doGuideCalibrate: _guideCal, doGuideStart: _guide,
    )));
  }

  Widget _field(String label, TextEditingController c, {String? suffix, bool decimal = true, bool signed = false}) =>
      Expanded(child: TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal, signed: signed),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(signed ? r'[-0-9.,]' : r'[0-9.,]'))],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
      ));

  @override
  Widget build(BuildContext context) {
    final o = widget.obj, plan = widget.plan;
    final filtri = <String?>[null, ...plan.filters];
    if (_p.filter != null && !filtri.contains(_p.filter)) filtri.add(_p.filter);
    final cur = _read0();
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
        SectionLabel('Parametri di scatto'.tr(context)),
        if (plan.filters.isNotEmpty)
          DropdownButtonFormField<String?>(
            value: _p.filter,
            decoration: InputDecoration(labelText: 'Filtro'.tr(context), isDense: true),
            items: [for (final f in filtri)
              DropdownMenuItem(value: f, child: Text(f ?? 'quello già montato'.tr(context)))],
            onChanged: (v) => setState(() => _p.filter = v),
          ),
        const SizedBox(height: 10),
        Row(children: [
          _field('Posa'.tr(context), _exp, suffix: 's'),
          const SizedBox(width: 10),
          _field('N. pose'.tr(context), _count, decimal: false),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _field('Gain', _gain),
          const SizedBox(width: 10),
          _field('Offset', _offset),
        ]),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Raffredda il sensore'.tr(context)),
          subtitle: Text(plan.cooled
              ? 'Parte già durante il puntamento'.tr(context)
              : 'La camera non sembra raffreddata'.tr(context),
              style: TextStyle(color: T.muted(context), fontSize: 11)),
          value: _cool,
          onChanged: (v) => setState(() => _cool = v),
        ),
        if (_cool) Row(children: [_field('Temperatura'.tr(context), _temp, suffix: '°C', signed: true), const Spacer()]),
        if (cur != null) Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('${'Integrazione'.tr(context)} ${fmtDuration(cur.integration)} · '
              '${'durata stimata'.tr(context)} ${fmtDuration(cur.estimated)} · '
              '${'fine verso le'.tr(context)} ${fmtClock(_startTime.add(cur.estimated))}',
              style: TextStyle(fontSize: 12, color: o.marginMinutes(cur, _startTime) < 0 ? T.warn(context) : null)),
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
        _toggle('Calibrazione della guida'.tr(context), 'Nuova calibrazione PHD2 (~2 min)'.tr(context),
            _guideCal, (v) => _guideCal = v),
        _toggle('Guida PHD2'.tr(context), 'Avvia la guida e aspetta che si stabilizzi'.tr(context), _guide, (v) => _guide = v),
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

  /// Come _read ma senza avvisi: per il riepilogo che cambia mentre si scrive.
  ShotParams? _read0() {
    final e = double.tryParse(_exp.text.replaceAll(',', '.')), n = int.tryParse(_count.text);
    if (e == null || n == null || e <= 0 || n <= 0) return null;
    return ShotParams(exposureS: e, count: n);
  }

  Widget _toggle(String t, String sub, bool v, void Function(bool) set) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t),
        subtitle: Text(sub, style: TextStyle(color: T.muted(context), fontSize: 11)),
        value: v,
        onChanged: (x) => setState(() => set(x)),
      );
}
