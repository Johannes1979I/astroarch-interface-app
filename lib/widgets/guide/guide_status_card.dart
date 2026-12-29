import 'package:flutter/material.dart';

import '../../i18n/strings.dart';
import '../../state/guide_state.dart';
import '../../theme/app_theme.dart';

/// In alto nella schermata Guida: cosa sta facendo PHD2 adesso, a che punto
/// è, e se l'ultimo avvio è fallito, perché.
class GuideStatusBanner extends StatelessWidget {
  final GuideUi ui;
  final bool calibrated;
  const GuideStatusBanner({super.key, required this.ui, required this.calibrated});

  static const _titles = {
    GuidePhase.offline: 'PHD2 non collegato',
    GuidePhase.stopped: 'Guida ferma',
    GuidePhase.looping: 'Pose di guida in corso',
    GuidePhase.starting: 'Avvio della guida…',
    GuidePhase.calibrating: 'Calibrazione in corso',
    GuidePhase.settling: 'Assestamento',
    GuidePhase.guiding: 'In guida',
    GuidePhase.starLost: 'Stella di guida persa',
    GuidePhase.paused: 'Guida in pausa',
  };
  static const _dirs = {
    'West': 'Ovest', 'East': 'Est', 'North': 'Nord', 'South': 'Sud',
    'Backlash': 'gioco in declinazione', 'NudgeSouth': 'ritorno a sud',
  };

  Color _color(BuildContext c) => switch (ui.phase) {
        GuidePhase.guiding => T.ok(c),
        GuidePhase.starLost => T.err(c),
        GuidePhase.offline || GuidePhase.stopped => T.muted(c),
        GuidePhase.looping => T.accent(c),
        _ => T.warn(c),
      };

  String _detail(BuildContext c) {
    switch (ui.phase) {
      case GuidePhase.offline:
        return 'Avvia PHD2 sul computer del telescopio e abilita il server.'.tr(c);
      case GuidePhase.stopped:
        return (calibrated
                ? 'Calibrazione presente: AVVIA GUIDA sceglie la stella e parte.'
                : 'Nessuna calibrazione: AVVIA GUIDA la fa prima di partire (circa 4 minuti).')
            .tr(c);
      case GuidePhase.calibrating:
        if (ui.lost) return 'Stella persa: se non torna ricomincio con un’altra.'.tr(c);
        final d = ui.calDirection;
        if (d == null) return 'Misuro come si muove la stella: circa 4 minuti.'.tr(c);
        return '${(_dirs[d] ?? d).tr(c)} · ${'passo'.tr(c)} ${ui.calStep ?? 0}';
      case GuidePhase.settling:
        final t = ui.settleTime, g = ui.settleGoal, px = ui.settleDistance;
        return [
          if (px != null) '${'scarto'.tr(c)} ${px.toStringAsFixed(1)} px',
          if (t != null && g != null) '${t.toStringAsFixed(0)}/${g.toStringAsFixed(0)} s',
        ].join(' · ');
      case GuidePhase.starLost:
        return ui.note.isNotEmpty
            ? ui.note
            : 'PHD2 la sta cercando. Nuvole, condensa o guida fuori fuoco?'.tr(c);
      default:
        return ui.note;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _color(context);
    final detail = _detail(context);
    final spin = const {GuidePhase.starting, GuidePhase.calibrating, GuidePhase.settling}
        .contains(ui.phase);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(children: [
          SizedBox(
            width: 22, height: 22,
            child: spin
                ? CircularProgressIndicator(strokeWidth: 2.5, color: color)
                : Icon(switch (ui.phase) {
                    GuidePhase.guiding => Icons.gps_fixed,
                    GuidePhase.starLost => Icons.gps_off,
                    GuidePhase.paused => Icons.pause_circle_outline,
                    GuidePhase.offline => Icons.link_off,
                    GuidePhase.looping => Icons.loop,
                    _ => Icons.stop_circle_outlined,
                  }, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_titles[ui.phase]!.tr(context),
                style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 16)),
            if (detail.isNotEmpty)
              Text(detail, style: TextStyle(color: T.muted(context), fontSize: 12.5)),
          ])),
        ]),
      ),
      if (ui.failure != null && ui.failure!.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: T.err(context).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.err(context).withValues(alpha: 0.55)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.error_outline, color: T.err(context), size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text('${'Guida non partita'.tr(context)}: ${ui.failure}',
                  style: TextStyle(color: T.text(context), fontSize: 13))),
            ]),
          ),
        ),
    ]);
  }
}
