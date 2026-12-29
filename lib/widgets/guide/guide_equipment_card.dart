import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.dart';
import '../../state/app_state.dart';
import '../../state/guide_state.dart';
import '../../theme/app_theme.dart';
import '../common.dart';

/// Posa della camera di guida, periferiche del profilo PHD2, calibrazione.
class GuideEquipmentCard extends StatefulWidget {
  final GuideUi ui;
  const GuideEquipmentCard({super.key, required this.ui});
  @override
  State<GuideEquipmentCard> createState() => _GuideEquipmentCardState();
}

class _GuideEquipmentCardState extends State<GuideEquipmentCard> {
  Map<String, dynamic>? _data;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(GuideEquipmentCard old) {
    super.didUpdateWidget(old);
    // avvio e calibrazione possono aver collegato le periferiche
    if (old.ui.phase != widget.ui.phase) _load();
  }

  Future<void> _load() async {
    final api = context.read<AppState>().api;
    if (api == null) return;
    try {
      final r = await api.guideSettings();
      if (mounted) setState(() => _data = r);
    } catch (_) {/* bridge < 0.14.1: resta la versione di PHD2 */}
  }

  Future<void> _do(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  static String _sec(int ms) =>
      '${(ms / 1000).toStringAsFixed(ms % 1000 == 0 ? 0 : (ms % 100 == 0 ? 1 : 2))} s';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = _data ?? const <String, dynamic>{};
    final linked = d['equipment_connected'] as bool?;
    final exp = (d['exposure_ms'] as num?)?.toInt();
    final options = <int>{
      ...((d['exposure_options'] as List?) ?? const []).whereType<num>().map((e) => e.toInt()),
      if (exp != null) exp,
    }.where((e) => e > 0).toList()..sort();
    final eq = (d['equipment'] as Map?)?.cast<String, dynamic>() ?? const {};
    final scale = (d['pixel_scale'] ?? s.phd2Live['pixel_scale']) as num?;
    final calibrated = d['calibrated'] ?? s.phd2Live['calibrated'];

    Widget row(String k, String v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: Text(k.tr(context),
                style: TextStyle(color: T.muted(context), fontSize: 12.5))),
            Expanded(flex: 3, child: Text(v, textAlign: TextAlign.right,
                style: TextStyle(color: color ?? T.text(context), fontSize: 12.5))),
          ]),
        );
    String dev(String k) {
      final m = eq[k];
      if (m is! Map) return '—';
      return '${m['name'] ?? '—'}${m['connected'] == false ? ' · ${'scollegata'.tr(context)}' : ''}';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: T.panel(context), borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.line(context)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (options.isNotEmpty)
          Row(children: [
            Expanded(child: Text('Posa di guida'.tr(context),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
            DropdownButton<int>(
              value: options.contains(exp) ? exp : null, // 0 = PHD2 appena aperto
              underline: const SizedBox(),
              items: [for (final o in options)
                DropdownMenuItem(value: o, child: Text(_sec(o)))],
              onChanged: _busy || widget.ui.phase == GuidePhase.calibrating
                  ? null
                  : (v) { if (v != null) _do(() => s.api!.guideSetExposure(v)); },
            ),
          ]),
        if (d['profile'] is Map) row('Profilo', '${(d['profile'] as Map)['name'] ?? '—'}'),
        if (eq.isNotEmpty) ...[row('Camera', dev('camera')), row('Montatura', dev('mount'))],
        if (calibrated is bool)
          row('Calibrazione', (calibrated ? 'presente' : 'da fare').tr(context),
              color: calibrated ? T.ok(context) : T.warn(context)),
        if (scale != null) row('Scala', '${scale.toStringAsFixed(2)} ″/px'),
        row('Versione PHD2', '${s.phd2Live['version'] ?? '—'}'),
        if (linked != null) ...[
          const SizedBox(height: 8),
          GhostButton(
            label: (linked ? 'SCOLLEGA PERIFERICHE' : 'COLLEGA PERIFERICHE').tr(context),
            icon: linked ? Icons.link_off : Icons.usb, small: true,
            onPressed: _busy || widget.ui.canStop
                ? null
                : () => _do(() => s.api!.guideConnectEquipment(connected: !linked)),
          ),
        ],
      ]),
    );
  }
}
