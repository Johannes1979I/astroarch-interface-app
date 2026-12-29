import 'package:flutter_test/flutter_test.dart';
import 'package:astroarch_interface/state/guided_session.dart';

double _s(DateTime t) => t.millisecondsSinceEpoch / 1000;

void main() {
  final sera = DateTime(2026, 12, 29, 18, 30);
  final obj = {
    'id': 'IC 1805', 'name': 'IC 1805', 'common_name': 'Nebulosa Cuore', 'type_label': 'Nebulosa',
    'category': 'nebulose', 'ra_deg': 38.17, 'dec_deg': 61.45, 'mag': 7.0, 'size_arcmin': [60, 60],
    'usable_hours': 9.5, 'max_alt': 75.2, 'best_time': _s(DateTime(2026, 12, 29, 20, 10)),
    'above_from': _s(DateTime(2026, 12, 29, 19, 0)), 'above_to': _s(DateTime(2026, 12, 30, 4, 30)),
    'moon_sep': 70.1, 'fov_fill': 1.34, 'score': 81.2, 'up_now': false,
    'suggested': {'exposure_s': 180, 'count': 65, 'filter': 'L-Ultimate', 'gain': 100, 'offset': 30,
                  'temperature_c': -10},
    'altitude_curve': [[_s(sera), 25.0], [_s(DateTime(2026, 12, 29, 19, 0)), 30.0]],
  };
  final plan = TonightPlan.fromJson({
    'night': {'start': _s(sera), 'end': _s(DateTime(2026, 12, 30, 5, 55)), 'kind': 'astronomico',
              'in_progress': false},
    'moon': {'illumination': 0.59, 'up_fraction': 0.55},
    'fov_arcmin': [67.0, 44.9],
    'rig': {'filters': ['L-Pro', 'L-Ultimate'], 'cooled': true, 'camera': 'ATR2600C', 'source': 'live'},
    'categories': [{'key': 'nebulose', 'label': 'Nebulose', 'objects': [obj]}],
  });

  test('il piano del bridge si legge tutto', () {
    final o = plan.categories.single.objects.single;
    expect(o.title, 'IC 1805 · Nebulosa Cuore');
    expect(o.sizeArcmin, 60);
    expect(o.upNow, isFalse);
    expect(o.altitudeCurve.length, 2);
    expect(plan.filters, ['L-Pro', 'L-Ultimate']);
    expect(plan.cooled, isTrue);
    expect(plan.nightStart, sera);
  });

  test('parametri consigliati -> job di Ekos', () {
    final p = ShotParams.fromSuggested(plan.categories.single.objects.single.suggested);
    final j = p.toJob('IC 1805');
    expect(j['exposureSec'], 180);
    expect(j['count'], 65);
    expect(j['filter'], 'L-Ultimate');
    expect(j['temperatureC'], -10);
    expect(j['frameType'], 'Light');
    expect(j['targetName'], 'IC 1805');
    expect(p.integration, const Duration(minutes: 195));
    p.temperatureC = null;
    expect(p.toJob('x').containsKey('temperatureC'), isFalse);
  });

  test('orario di partenza: subito, al sorgere, a un orario', () {
    final o = plan.categories.single.objects.single;
    final now = DateTime(2026, 12, 29, 18, 40);
    expect(startTime(o, StartMode.now, now), now);
    expect(startTime(o, StartMode.onRise, now), DateTime(2026, 12, 29, 19, 0));
    // già sorto: "appena sorge" vuol dire subito, mai nel passato
    expect(startTime(o, StartMode.onRise, DateTime(2026, 12, 29, 21)), DateTime(2026, 12, 29, 21));
    expect(startTime(o, StartMode.at, now, at: DateTime(2026, 12, 29, 22)), DateTime(2026, 12, 29, 22));
  });

  test("un'ora dopo mezzanotte scelta la sera è domani", () {
    final now = DateTime(2026, 12, 29, 21, 15);
    expect(nextOccurrence(1, 30, now), DateTime(2026, 12, 30, 1, 30));
    expect(nextOccurrence(23, 0, now), DateTime(2026, 12, 29, 23, 0));
    expect(nextOccurrence(21, 15, now), DateTime(2026, 12, 29, 21, 15));
  });

  test("margine: avvisa se l'oggetto scende prima della fine", () {
    final o = plan.categories.single.objects.single;
    final p = ShotParams(exposureS: 300, count: 120); // ~10 h 16 min
    expect(o.marginMinutes(p, DateTime(2026, 12, 29, 19)), lessThan(0));
    expect(o.marginMinutes(ShotParams(exposureS: 180, count: 20), DateTime(2026, 12, 29, 19)), greaterThan(0));
  });

  test('più blocchi: totali, filtro successivo, errori', () {
    final a = ShotParams(exposureS: 120, count: 10, filter: 'Optolong L-Pro');
    final b = a.copy(filter: nextFilter(['Optolong L-Pro', 'Optolong L-Ultimate', 'Ha'], [a]));
    b.count = 30;
    expect(b.filter, 'Optolong L-Ultimate');
    expect(b.exposureS, 120);
    expect(totalIntegration([a, b]), const Duration(minutes: 80));
    expect(totalEstimated([a, b]), const Duration(seconds: 40 * 128));
    expect(nextFilter(['L'], [ShotParams(exposureS: 1, count: 1, filter: 'L')]), 'L');
    expect(a.error, isNull);
    expect((a.copy()..exposureS = double.nan).error, 'Posa tra 1 e 1800 secondi');
    expect((a.copy()..count = 0).error, 'Numero di pose tra 1 e 999');
    expect((a.copy()..temperatureC = -60).error, 'Temperatura tra -40 e 30 °C');
    final jobs = [for (final p in [a, b]) p.toJob('IC 410')];
    expect(jobs.map((j) => j['filter']), ['Optolong L-Pro', 'Optolong L-Ultimate']);
    expect(jobs.map((j) => j['count']), [10, 30]);
  });

  test('anteprima DSS2: campo che contiene setup e oggetto, costellazione', () {
    // campo 67'×45': l'altezza (45×1.8 = 81') comanda sulla larghezza (90')
    expect(previewFovDeg(10, [67, 45]), closeTo(90.45 / 60, 1e-9));
    expect(previewFovDeg(180, [67, 45]), closeTo(288 / 60, 1e-9)); // M 31 grande
    expect(previewFovDeg(1, null), closeTo(20 / 60, 1e-9));
    final u = dssPreviewUrl(83.8187, -5.3897, 1.5);
    expect(u.host, 'alasky.cds.unistra.fr');
    expect(u.queryParameters['hips'], 'CDS/P/DSS2/color');
    expect(u.queryParameters['fov'], '1.5000');
    expect(u.queryParameters['dec'], '-5.38970');
    final o = PlanObject.fromJson({
      'name': 'M 42', 'ra_deg': 83.82, 'dec_deg': -5.39,
      'constellation': {'abbr': 'Ori', 'name': 'Orione'},
    });
    expect(o.constellation, 'Orione');
    expect(o.constellationAbbr, 'Ori');
    expect(PlanObject.fromJson({'name': 'X'}).constellation, isNull);
  });
}
