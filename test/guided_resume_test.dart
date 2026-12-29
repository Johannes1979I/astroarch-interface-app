// Chiudere e riaprire l'app: la sessione guidata e il live stack si ritrovano
// dal bridge, anche dopo un riavvio del bridge o se partiti dal visore.
import 'package:astroarch_interface/state/guided_resume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const now = 100000.0;
  Map<String, dynamic> stack(String t, double ts, {int n = 7}) => {
        'current': {'target': t, 'filter': 'L-Pro', 'frames': n, 'last_ts': ts}
      };

  test('sessione in corso: sempre proposta, con le pose del suo stack', () {
    final r = decideResume(
        run: {'id': 'obs_1', 'status': 'running', 'target_name': 'IC 410', 'created_at': now - 20 * 3600},
        stack: stack('IC410', now - 60),
        now: now)!;
    expect(r.runId, 'obs_1');
    expect(r.running, isTrue);
    expect(r.frames, 7);
    expect(r.filter, 'L-Pro');
  });

  test('sessione finita da poco: proposta; vecchia e senza stack: no', () {
    expect(decideResume(run: {'id': 'a', 'status': 'done', 'target_name': 'M 31', 'created_at': now - 3600},
        stack: null, now: now)?.runId, 'a');
    expect(decideResume(run: {'id': 'a', 'status': 'done', 'target_name': 'M 31', 'created_at': now - 13 * 3600},
        stack: null, now: now), isNull);
    expect(decideResume(run: {'id': 'a', 'status': 'done', 'target_name': 'M 31', 'created_at': now - 4 * 3600},
        stack: null, now: now, maxAge: const Duration(hours: 3)), isNull);
  });

  test('sessione vecchia ma il suo live stack è ancora vivo: proposta', () {
    final r = decideResume(
        run: {'id': 'a', 'status': 'done', 'target_name': 'IC 1848', 'created_at': now - 20 * 3600},
        stack: stack('IC 1848', now - 300),
        now: now)!;
    expect(r.runId, 'a');
    expect(r.frames, 7);
  });

  test('bridge riavviato: sessione interrotta segnalata', () {
    final r = decideResume(
        run: {'id': 'a', 'status': 'failed', 'interrupted': true, 'target_name': 'IC 410', 'created_at': now - 600},
        stack: stack('IC 410', now - 60),
        now: now)!;
    expect(r.interrupted, isTrue);
    expect(r.running, isFalse);
  });

  test('nessuna sessione nota ma live stack aggiornato: solo live stack', () {
    final r = decideResume(run: null, stack: stack('NGC 7000', now - 600), now: now)!;
    expect(r.runId, isNull);
    expect(r.status, 'stack');
    expect(r.target, 'NGC 7000');
    // stack fermo da più di 45 minuti: niente
    expect(decideResume(run: null, stack: stack('NGC 7000', now - 3 * 3600), now: now), isNull);
    expect(decideResume(run: null, stack: {'current': null}, now: now), isNull);
  });

  test('stack di un altro oggetto non si attacca alla sessione vecchia', () {
    final r = decideResume(
        run: {'id': 'a', 'status': 'done', 'target_name': 'M 31', 'created_at': now - 20 * 3600},
        stack: stack('NGC 7000', now - 60),
        now: now)!;
    expect(r.runId, isNull);
    expect(r.target, 'NGC 7000');
  });

  test('sessione eliminata (dismissed): non si ripropone; resta solo il live stack vivo', () {
    expect(decideResume(run: {'id': 'a', 'status': 'failed', 'dismissed': true, 'target_name': 'NGC 7380',
        'created_at': now - 600}, stack: null, now: now), isNull);
    final r = decideResume(run: {'id': 'a', 'status': 'done', 'dismissed': true, 'target_name': 'NGC 7380',
        'created_at': now - 600}, stack: stack('NGC 7380', now - 60), now: now)!;
    expect(r.runId, isNull);
    expect(r.status, 'stack');
  });
}
