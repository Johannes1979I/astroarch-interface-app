import 'package:astroarch_interface/state/guide_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('i tasti seguono lo stato di PHD2', () {
    expect(guideUi('reconnect', {'app_state': 'Guiding'}).phase, GuidePhase.offline);
    final ferma = guideUi('connected', {'app_state': 'Stopped'});
    expect([ferma.canStart, ferma.canStop, ferma.canDither, ferma.hasImage],
        [true, false, false, false]);
    final guida = guideUi('connected', {'app_state': 'Guiding'});
    expect([guida.canStart, guida.canStop, guida.canDither, guida.canPause],
        [false, true, true, true]);
  });

  test('stella persa e assestamento non sono "in guida"', () {
    expect(guideUi('connected', {'app_state': 'Guiding', 'star_lost': true}).phase,
        GuidePhase.starLost);
    final s = guideUi('connected', {
      'app_state': 'Guiding', 'settling': true,
      'settle': {'distance': 1.5, 'time': 3, 'settle_time': 30},
    });
    expect(s.phase, GuidePhase.settling);
    expect(s.canDither, isFalse);
    expect(s.settleGoal, 30);
  });

  test('avvio in corso e motivo del fallimento', () {
    final avvio = guideUi('connected', {
      'app_state': 'Stopped', 'job': {'state': 'running', 'msg': 'tentativo 2 di 2'},
    });
    expect(avvio.phase, GuidePhase.starting);
    expect(avvio.canStop, isTrue);
    expect(avvio.note, 'tentativo 2 di 2');
    final no = guideUi('connected', {
      'app_state': 'Stopped', 'job': {'state': 'failed', 'msg': 'stella persa'},
    });
    expect(no.failure, 'stella persa');
    expect(no.canStart, isTrue);
  });

  test('un punto per frame di guida', () {
    final live = {'app_state': 'Guiding', 'frame': 7, 'ra_raw': 0.2, 'dec_raw': -0.1};
    final a = GuideStep.fromLive(live)!;
    expect(a.sameAs(GuideStep.fromLive(live)), isTrue);
    expect(a.sameAs(GuideStep.fromLive({...live, 'frame': 8})), isFalse);
    expect(GuideStep.fromLive({...live, 'app_state': 'Looping'}), isNull);
    final persa = GuideStep.fromLive({...live, 'star_lost': true})!;
    expect([persa.lost, persa.ra], [true, null]);
  });

  test('un salto isolato non schiaccia il grafico', () {
    final p = [for (var i = 0; i < 99; i++) const GuideStep(ra: 0.5, dec: -0.4),
      const GuideStep(ra: 40, dec: 0)];
    expect(guideChartScale(p), 1);
    expect(guideChartScale(const []), 1);
    expect(guideUnit({'units': 'arcsec'}), '″');
    expect(guideUnit({}), ' px');
  });
}
