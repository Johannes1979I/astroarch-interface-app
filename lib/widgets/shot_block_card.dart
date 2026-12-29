import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n/strings.dart';
import '../state/guided_session.dart';
import '../theme/app_theme.dart';

/// Un blocco di pose della sessione guidata (filtro, posa, n pose, gain,
/// offset, temperatura). Scrive i valori direttamente in [block]: un campo
/// non numerico diventa NaN / 0 e lo segnala [ShotParams.error].
class ShotBlockCard extends StatefulWidget {
  final int index;
  final ShotParams block;
  final List<String> filters;
  final bool cooled;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;
  const ShotBlockCard({
    super.key,
    required this.index,
    required this.block,
    required this.filters,
    required this.cooled,
    required this.onChanged,
    this.onRemove,
  });

  @override
  State<ShotBlockCard> createState() => _ShotBlockCardState();
}

class _ShotBlockCardState extends State<ShotBlockCard> {
  ShotParams get _b => widget.block;
  late final _exp = TextEditingController(text: _num(_b.exposureS));
  late final _count = TextEditingController(text: '${_b.count}');
  late final _gain = TextEditingController(text: _num(_b.gain));
  late final _offset = TextEditingController(text: _num(_b.offset));
  late final _temp = TextEditingController(text: _num(_b.temperatureC ?? -10));
  late bool _cool = _b.temperatureC != null;

  static String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
  static double _d(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? double.nan;

  void _write() {
    _b
      ..exposureS = _d(_exp)
      ..count = int.tryParse(_count.text.trim()) ?? 0
      ..gain = _d(_gain)
      ..offset = _d(_offset)
      ..temperatureC = _cool ? _d(_temp) : null;
    widget.onChanged();
    setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_exp, _count, _gain, _offset, _temp]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, {String? suffix, bool decimal = true, bool signed = false}) =>
      Expanded(child: TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal, signed: signed),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(signed ? r'[-0-9.,]' : r'[0-9.,]'))],
        onChanged: (_) => _write(),
        decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
      ));

  @override
  Widget build(BuildContext context) {
    final filtri = <String?>[null, ...widget.filters];
    if (_b.filter != null && !filtri.contains(_b.filter)) filtri.add(_b.filter);
    final err = _b.error;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('${'Blocco'.tr(context)} ${widget.index + 1}',
                style: TextStyle(color: T.accent(context), fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Expanded(child: Text(
              err == null
                  ? '${_b.count} × ${_num(_b.exposureS)} s = ${fmtDuration(_b.integration)}'
                  : err.tr(context),
              style: TextStyle(color: err == null ? T.muted(context) : T.err(context), fontSize: 12),
              overflow: TextOverflow.ellipsis,
            )),
            if (widget.onRemove != null)
              IconButton(
                tooltip: 'Togli il blocco'.tr(context),
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: widget.onRemove,
              )
            else
              const SizedBox(height: 40),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.filters.isNotEmpty)
                DropdownButtonFormField<String?>(
                  value: _b.filter,
                  decoration: InputDecoration(labelText: 'Filtro'.tr(context), isDense: true),
                  items: [for (final f in filtri)
                    DropdownMenuItem(value: f, child: Text(f ?? 'quello già montato'.tr(context)))],
                  onChanged: (v) {
                    _b.filter = v;
                    _write();
                  },
                ),
              const SizedBox(height: 8),
              Row(children: [
                _field('Posa'.tr(context), _exp, suffix: 's'),
                const SizedBox(width: 10),
                _field('N. pose'.tr(context), _count, decimal: false),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _field('Gain', _gain),
                const SizedBox(width: 10),
                _field('Offset', _offset),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('Raffredda il sensore'.tr(context)),
                subtitle: widget.index == 0
                    ? Text(widget.cooled
                        ? 'Parte già durante il puntamento'.tr(context)
                        : 'La camera non sembra raffreddata'.tr(context),
                        style: TextStyle(color: T.muted(context), fontSize: 11))
                    : null,
                value: _cool,
                onChanged: (v) {
                  _cool = v;
                  _write();
                },
              ),
              if (_cool)
                Row(children: [_field('Temperatura'.tr(context), _temp, suffix: '°C', signed: true), const Spacer()]),
            ]),
          ),
        ]),
      ),
    );
  }
}
