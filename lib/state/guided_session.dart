// Sessione guidata (v0.14, blocchi e anteprima v0.15): modelli del piano "stanotte" del bridge
// (/api/planner/tonight, bridge >= 0.13) e parametri di scatto scelti
// dall'utente. Logica pura, senza widget: si testa da sola.

/// Una categoria di oggetti consigliati (galassie, nebulose, ...).
class PlanCategory {
  final String key;
  final String label;
  final List<PlanObject> objects;
  const PlanCategory(this.key, this.label, this.objects);

  factory PlanCategory.fromJson(Map<String, dynamic> j) => PlanCategory(
        j['key'] as String? ?? '',
        j['label'] as String? ?? '',
        ((j['objects'] as List?) ?? const [])
            .map((o) => PlanObject.fromJson((o as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Parametri di scatto consigliati dal bridge o scelti dall'utente.
class ShotParams {
  double exposureS;
  int count;
  String? filter;
  double gain;
  double offset;
  double? temperatureC; // null = raffreddamento non toccato

  ShotParams({
    required this.exposureS,
    required this.count,
    this.filter,
    this.gain = 100,
    this.offset = 50,
    this.temperatureC,
  });

  factory ShotParams.fromSuggested(Map<String, dynamic>? s) {
    s ??= const {};
    return ShotParams(
      exposureS: (s['exposure_s'] as num?)?.toDouble() ?? 120,
      count: (s['count'] as num?)?.toInt() ?? 30,
      filter: s['filter'] as String?,
      gain: (s['gain'] as num?)?.toDouble() ?? 100,
      offset: (s['offset'] as num?)?.toDouble() ?? 50,
      temperatureC: (s['temperature_c'] as num?)?.toDouble(),
    );
  }

  /// Tempo totale delle pose (senza scaricamento e dither).
  Duration get integration => Duration(seconds: (exposureS * count).round());

  /// Stima realistica della durata: ~8 s di scaricamento/dither a posa.
  Duration get estimated => Duration(seconds: ((exposureS + 8) * count).round());

  /// Copia (per "aggiungi blocco": stessi valori, eventualmente altro filtro).
  ShotParams copy({String? filter}) => ShotParams(
        exposureS: exposureS, count: count, filter: filter ?? this.filter,
        gain: gain, offset: offset, temperatureC: temperatureC);

  /// Messaggio d'errore (da tradurre) se un valore non va bene, altrimenti null.
  /// I campi non numerici arrivano come NaN (double) o 0 (count).
  String? get error {
    if (!(exposureS >= 1 && exposureS <= 1800)) return 'Posa tra 1 e 1800 secondi';
    if (count < 1 || count > 999) return 'Numero di pose tra 1 e 999';
    if (!(gain >= 0)) return 'Gain non valido';
    if (!(offset >= 0)) return 'Offset non valido';
    final t = temperatureC;
    if (t != null && !(t >= -40 && t <= 30)) return 'Temperatura tra -40 e 30 °C';
    return null;
  }

  /// Job nel formato di /api/capture/ekos_run (stesso di CaptureJob.toJson).
  Map<String, dynamic> toJob(String target) => {
        'filter': filter,
        'count': count,
        'exposureSec': exposureS,
        'gain': gain,
        'offset': offset,
        'binX': 1,
        'binY': 1,
        'frameType': 'Light',
        'transferFormat': 'FITS',
        'captureFormat': 'RAW',
        'targetName': target,
        if (temperatureC != null) 'temperatureC': temperatureC,
      };
}

/// Più blocchi in coda (es. 10 pose L-Pro + 30 L-Ultimate): totali.
Duration totalIntegration(List<ShotParams> b) =>
    b.fold(Duration.zero, (t, p) => t + p.integration);
Duration totalEstimated(List<ShotParams> b) =>
    b.fold(Duration.zero, (t, p) => t + p.estimated);

/// Primo filtro della ruota non ancora usato dai blocchi (per un blocco nuovo).
String? nextFilter(List<String> filters, List<ShotParams> blocks) {
  final usati = blocks.map((b) => b.filter).toSet();
  for (final f in filters) {
    if (!usati.contains(f)) return f;
  }
  return blocks.isEmpty ? null : blocks.last.filter;
}

/// Campo dell'anteprima DSS2 in gradi: abbastanza largo da mostrare tutto il
/// campo del setup e l'oggetto con un po' di cielo intorno.
/// [fovArcmin] = [larghezza, altezza] del campo; l'immagine è 4:3, quindi
/// l'altezza del campo deve stare nei 3/4 della larghezza dell'anteprima.
double previewFovDeg(double sizeArcmin, List<double>? fovArcmin) {
  final w = (fovArcmin != null && fovArcmin.isNotEmpty) ? fovArcmin[0] : 0.0;
  final h = (fovArcmin != null && fovArcmin.length > 1) ? fovArcmin[1] : w;
  final m = [w * 1.35, h * 1.8, sizeArcmin * 1.6, 20.0].reduce((a, b) => a > b ? a : b);
  return (m / 60.0).clamp(0.1, 30.0);
}

/// Immagine del cielo DSS2 a colori (CDS hips2fits, CORS aperto), nord in alto.
Uri dssPreviewUrl(double raDeg, double decDeg, double fovDeg, {int width = 640, int height = 480}) =>
    Uri.https('alasky.cds.unistra.fr', '/hips-image-services/hips2fits', {
      'hips': 'CDS/P/DSS2/color',
      'width': '$width',
      'height': '$height',
      'fov': fovDeg.toStringAsFixed(4),
      'projection': 'TAN',
      'coordsys': 'icrs',
      'ra': raDeg.toStringAsFixed(5),
      'dec': decDeg.toStringAsFixed(5),
      'format': 'jpg',
    });

class PlanObject {
  final String id;
  final String name;
  final String commonName;
  final String typeLabel;
  final String category;
  final double raDeg; // J2000
  final double decDeg; // J2000
  final double? mag;
  final double sizeArcmin;
  final double usableHours;
  final double maxAlt;
  final DateTime bestTime;
  final DateTime aboveFrom;
  final DateTime aboveTo;
  final double moonSep;
  final double? fovFill;
  final double score;
  final bool upNow; // già fotografabile: buio e sopra l'altezza minima
  final String? constellation; // nome italiano (bridge >= 0.13.2)
  final String? constellationAbbr;
  final Map<String, dynamic> suggested;
  final List<MapEntry<DateTime, double>> altitudeCurve;

  const PlanObject({
    required this.id,
    required this.name,
    required this.commonName,
    required this.typeLabel,
    required this.category,
    required this.raDeg,
    required this.decDeg,
    required this.mag,
    required this.sizeArcmin,
    required this.usableHours,
    required this.maxAlt,
    required this.bestTime,
    required this.aboveFrom,
    required this.aboveTo,
    required this.moonSep,
    required this.fovFill,
    required this.score,
    required this.upNow,
    this.constellation,
    this.constellationAbbr,
    required this.suggested,
    required this.altitudeCurve,
  });

  static DateTime _t(Object? s) =>
      DateTime.fromMillisecondsSinceEpoch(((s as num?) ?? 0).toDouble() * 1000 ~/ 1);

  factory PlanObject.fromJson(Map<String, dynamic> j) {
    final size = (j['size_arcmin'] as List?) ?? const [0];
    final cost = (j['constellation'] as Map?)?.cast<String, dynamic>();
    return PlanObject(
      id: j['id'] as String? ?? '',
      name: j['name'] as String? ?? '',
      commonName: j['common_name'] as String? ?? '',
      typeLabel: j['type_label'] as String? ?? '',
      category: j['category'] as String? ?? '',
      raDeg: (j['ra_deg'] as num?)?.toDouble() ?? 0,
      decDeg: (j['dec_deg'] as num?)?.toDouble() ?? 0,
      mag: (j['mag'] as num?)?.toDouble(),
      sizeArcmin: (size.isEmpty ? 0 : size.first as num? ?? 0).toDouble(),
      usableHours: (j['usable_hours'] as num?)?.toDouble() ?? 0,
      maxAlt: (j['max_alt'] as num?)?.toDouble() ?? 0,
      bestTime: _t(j['best_time']),
      aboveFrom: _t(j['above_from']),
      aboveTo: _t(j['above_to']),
      moonSep: (j['moon_sep'] as num?)?.toDouble() ?? 0,
      fovFill: (j['fov_fill'] as num?)?.toDouble(),
      score: (j['score'] as num?)?.toDouble() ?? 0,
      upNow: j['up_now'] == true,
      constellation: cost?['name'] as String?,
      constellationAbbr: cost?['abbr'] as String?,
      suggested: ((j['suggested'] as Map?) ?? const {}).cast<String, dynamic>(),
      altitudeCurve: ((j['altitude_curve'] as List?) ?? const [])
          .map((p) => MapEntry(_t((p as List)[0]), (p[1] as num).toDouble()))
          .toList(),
    );
  }

  /// "M 31 · Galassia di Andromeda" oppure solo il nome di catalogo.
  String get title => commonName.isEmpty ? name : '$name · $commonName';

  /// Il piano finisce prima che l'oggetto scenda sotto l'altezza minima?
  /// Ritorna i minuti che mancano (negativo = finisce dopo).
  int marginMinutes(ShotParams p, DateTime start) => marginFor(p.estimated, start);
  int marginFor(Duration estimated, DateTime start) =>
      aboveTo.difference(start.add(estimated)).inMinutes;
}

/// Quando parte la sessione.
enum StartMode { now, onRise, at }

/// Orario di partenza effettivo: [at] per StartMode.at, l'ora in cui
/// l'oggetto supera l'altezza minima col buio per onRise, adesso per now.
/// Mai nel passato.
DateTime startTime(PlanObject o, StartMode m, DateTime now, {DateTime? at}) {
  final t = switch (m) {
    StartMode.now => now,
    StartMode.onRise => o.aboveFrom,
    StartMode.at => at ?? now,
  };
  return t.isBefore(now) ? now : t;
}

/// Ora scelta dall'utente (solo ore:minuti) -> la prossima occorrenza
/// dopo [now], perché una notte attraversa la mezzanotte.
DateTime nextOccurrence(int hour, int minute, DateTime now) {
  var t = DateTime(now.year, now.month, now.day, hour, minute);
  if (t.isBefore(now.subtract(const Duration(minutes: 1)))) t = t.add(const Duration(days: 1));
  return t;
}

/// Il piano completo della notte restituito dal bridge.
class TonightPlan {
  final DateTime? nightStart;
  final DateTime? nightEnd;
  final String darkKind;
  final bool inProgress;
  final double moonIllumination;
  final double moonUpFraction;
  final List<double>? fovArcmin;
  final List<String> filters;
  final bool cooled;
  final String? camera;
  final String? rigSource;
  final List<PlanCategory> categories;

  const TonightPlan({
    required this.nightStart,
    required this.nightEnd,
    required this.darkKind,
    required this.inProgress,
    required this.moonIllumination,
    required this.moonUpFraction,
    required this.fovArcmin,
    required this.filters,
    required this.cooled,
    required this.camera,
    required this.rigSource,
    required this.categories,
  });

  factory TonightPlan.fromJson(Map<String, dynamic> j) {
    final night = ((j['night'] as Map?) ?? const {}).cast<String, dynamic>();
    final moon = ((j['moon'] as Map?) ?? const {}).cast<String, dynamic>();
    final rig = ((j['rig'] as Map?) ?? const {}).cast<String, dynamic>();
    DateTime? t(Object? v) => v == null ? null : PlanObject._t(v);
    return TonightPlan(
      nightStart: t(night['start']),
      nightEnd: t(night['end']),
      darkKind: night['kind'] as String? ?? '',
      inProgress: night['in_progress'] == true,
      moonIllumination: (moon['illumination'] as num?)?.toDouble() ?? 0,
      moonUpFraction: (moon['up_fraction'] as num?)?.toDouble() ?? 0,
      fovArcmin: (j['fov_arcmin'] as List?)?.map((v) => (v as num).toDouble()).toList(),
      filters: ((rig['filters'] as List?) ?? const []).map((f) => '$f').toList(),
      cooled: rig['cooled'] == true,
      camera: rig['camera'] as String?,
      rigSource: rig['source'] as String?,
      categories: ((j['categories'] as List?) ?? const [])
          .map((c) => PlanCategory.fromJson((c as Map).cast<String, dynamic>()))
          .toList(),
    );
  }
}

/// "2 h 05 min" / "45 min".
String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return '$h h ${m.toString().padLeft(2, '0')} min';
}

/// "21:30"
String fmtClock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
