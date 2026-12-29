// Stato della guida PHD2 letto dai dati live del bridge: una sola logica per
// titolo, colore e tasti attivi della schermata Guida (testabile senza UI).

enum GuidePhase {
  offline, stopped, looping, starting, calibrating, settling, guiding, starLost, paused,
}

class GuideUi {
  final GuidePhase phase;

  /// Avviso lungo del bridge sul lavoro in corso (es. "tentativo 2 di 3: …").
  final String note;

  /// Motivo dell'ultimo avvio fallito, finché non se ne prova un altro.
  final String? failure;
  /// La stella manca adesso (anche durante la calibrazione).
  final bool lost;
  final String? calDirection;
  final int? calStep;
  final double? settleDistance, settleTime, settleGoal;

  const GuideUi(this.phase, {this.note = '', this.failure, this.lost = false, this.calDirection, this.calStep,
      this.settleDistance, this.settleTime, this.settleGoal});

  /// PHD2 sta guidando o ci sta lavorando: START no, STOP sì.
  bool get busy => switch (phase) {
        GuidePhase.offline || GuidePhase.stopped || GuidePhase.looping => false,
        _ => true,
      };
  bool get canStart => phase == GuidePhase.stopped || phase == GuidePhase.looping;
  bool get canStop => phase != GuidePhase.offline && phase != GuidePhase.stopped;
  bool get canCalibrate => canStart || phase == GuidePhase.guiding || phase == GuidePhase.starLost;
  bool get canDither => phase == GuidePhase.guiding;
  bool get canPause => phase == GuidePhase.guiding || phase == GuidePhase.paused;
  /// C'è un'immagine della camera di guida da mostrare.
  bool get hasImage => phase != GuidePhase.offline && phase != GuidePhase.stopped;
}

double? _d(Object? v) => (v as num?)?.toDouble();

GuideUi guideUi(String conn, Map<String, dynamic> live) {
  if (conn != 'connected') return const GuideUi(GuidePhase.offline);
  final job = (live['job'] as Map?)?.cast<String, dynamic>();
  final running = job?['state'] == 'running';
  final note = running ? (job?['msg'] as String? ?? '') : '';
  final failure = job?['state'] == 'failed' ? (job?['msg'] as String?) : null;
  final cal = (live['calibration'] as Map?)?.cast<String, dynamic>();
  final settle = (live['settle'] as Map?)?.cast<String, dynamic>();

  GuidePhase phase;
  switch (live['app_state']?.toString()) {
    case 'Calibrating':
      phase = GuidePhase.calibrating;
    case 'Guiding':
      phase = live['star_lost'] == true
          ? GuidePhase.starLost
          : (live['settling'] == true ? GuidePhase.settling : GuidePhase.guiding);
    case 'LostLock':
      phase = GuidePhase.starLost;
    case 'Paused':
      phase = GuidePhase.paused;
    case 'Looping' || 'Selected':
      phase = running ? GuidePhase.starting : GuidePhase.looping;
    default:
      phase = running ? GuidePhase.starting : GuidePhase.stopped;
  }
  return GuideUi(phase,
      note: note,
      failure: phase == GuidePhase.guiding ? null : failure,
      lost: live['star_lost'] == true,
      calDirection: cal?['dir'] as String?,
      calStep: (cal?['step'] as num?)?.toInt(),
      settleDistance: _d(settle?['distance']),
      settleTime: _d(settle?['time']),
      settleGoal: _d(settle?['settle_time']));
}

/// Un frame di guida: errori con segno, null se la stella era persa.
class GuideStep {
  final int? frame;
  final double? ra, dec, snr;
  final bool lost;
  const GuideStep({this.frame, this.ra, this.dec, this.snr, this.lost = false});

  factory GuideStep.fromJson(Map<String, dynamic> j) => GuideStep(
      frame: (j['frame'] as num?)?.toInt(),
      ra: _d(j['ra']), dec: _d(j['dec']), snr: _d(j['snr']), lost: j['lost'] == true);

  /// Il passo descritto da un messaggio live; null se non è un frame di guida.
  static GuideStep? fromLive(Map<String, dynamic> l) {
    if (l['app_state'] != 'Guiding' || l['frame'] == null) return null;
    final lost = l['star_lost'] == true;
    if (!lost && l['ra_raw'] == null && l['dec_raw'] == null) return null;
    return GuideStep(
        frame: (l['frame'] as num?)?.toInt(),
        ra: lost ? null : _d(l['ra_raw']), dec: lost ? null : _d(l['dec_raw']),
        snr: _d(l['snr']), lost: lost);
  }

  bool sameAs(GuideStep? o) =>
      o != null && o.frame == frame && o.ra == ra && o.dec == dec && o.lost == lost;
}

/// Scala verticale del grafico: il 95° percentile, così un singolo salto
/// (dither, raffica) non schiaccia tutto il resto.
double guideChartScale(List<GuideStep> steps) {
  final v = <double>[
    for (final s in steps) ...[if (s.ra != null) s.ra!.abs(), if (s.dec != null) s.dec!.abs()]
  ]..sort();
  if (v.isEmpty) return 1;
  final p = v[((v.length - 1) * 0.95).floor()] * 1.15;
  for (final y in const [1.0, 2.0, 4.0, 8.0, 16.0, 32.0]) {
    if (p <= y) return y;
  }
  return p.ceilToDouble();
}

/// "″" se il bridge converte in arcosecondi (>= 0.14.1), altrimenti sono pixel.
String guideUnit(Map<String, dynamic> live) => live['units'] == 'arcsec' ? '″' : ' px';
