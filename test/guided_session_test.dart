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
}
