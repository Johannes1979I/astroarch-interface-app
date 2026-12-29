// Ritrovare la sessione guidata e il live stack dopo aver chiuso e riaperto
// l'app (o se la sessione è partita dal visore / da un altro telefono).
// La fonte è il BRIDGE: /api/observation/last (>= 0.14) e /api/livestack/status;
// la memoria del telefono serve solo con i bridge più vecchi.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../i18n/strings.dart';

const String kGuidedLastRunPref = 'guided_last_run';

class GuidedResume {
  final String? runId; // null = solo live stack (sessione non più nota al bridge)
  final String target;
  final String status; // running | done | failed | aborted | stack
  final bool interrupted;
  final String? phase;
  final int frames;
  final String? filter;
  const GuidedResume({
    required this.runId,
    required this.target,
    required this.status,
    this.interrupted = false,
    this.phase,
    this.frames = 0,
    this.filter,
  });
  bool get running => status == 'running' || status == 'aborting';
}

String _norm(String s) => s.replaceAll(' ', '').toLowerCase();

/// Decide se c'è una sessione da riprendere. [maxAge]: quanto a lungo una
/// sessione finita resta proposta (la Dashboard usa un tempo breve, la
/// pagina Sessione guidata 12 ore). Una sessione in corso o un live stack
/// aggiornato negli ultimi 45 minuti si propongono sempre.
GuidedResume? decideResume({
  required Map<String, dynamic>? run,
  required Map<String, dynamic>? stack,
  required double now,
  Duration maxAge = const Duration(hours: 12),
}) {
  final cur = (stack?['current'] as Map?)?.cast<String, dynamic>();
  final stackVivo = cur != null && now - ((cur['last_ts'] as num?)?.toDouble() ?? 0) < 45 * 60;
  if (run != null && run['dismissed'] != true) {
    final st = run['status'] as String? ?? '';
    final age = now - ((run['created_at'] as num?)?.toDouble() ?? 0);
    final target = (run['target_name'] as String?) ?? (cur?['target'] as String?) ?? '';
    final suoStack = stackVivo && _norm(cur['target'] as String? ?? '') == _norm(target);
    final inCorso = st == 'running' || st == 'aborting';
    if (inCorso || suoStack || age < maxAge.inSeconds) {
      return GuidedResume(
        runId: run['id'] as String?,
        target: target,
        status: st,
        interrupted: run['interrupted'] == true,
        phase: run['current_phase'] as String?,
        frames: suoStack ? (cur['frames'] as num?)?.toInt() ?? 0 : 0,
        filter: suoStack ? cur['filter'] as String? : null,
      );
    }
  }
  if (stackVivo) {
    return GuidedResume(
      runId: null,
      target: cur['target'] as String? ?? '',
      status: 'stack',
      frames: (cur['frames'] as num?)?.toInt() ?? 0,
      filter: cur['filter'] as String?,
    );
  }
  return null;
}

/// Chiede al bridge sessione e live stack; null se non c'è niente da riprendere.
Future<GuidedResume?> findGuidedSession(ApiClient api,
    {Duration maxAge = const Duration(hours: 12)}) async {
  Map<String, dynamic>? run;
  try {
    run = await api.observationLast();
  } catch (_) {
    // bridge < 0.14 (o nessuna sessione): la memoria del telefono
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(kGuidedLastRunPref);
      final id = s == null ? null : (jsonDecode(s) as Map)['run_id'] as String?;
      if (id != null) run = await api.observationStatus(id);
    } catch (_) {}
  }
  Map<String, dynamic>? stack;
  try {
    stack = await api.livestackStatus();
  } catch (_) {}
  return decideResume(
      run: run, stack: stack, now: DateTime.now().millisecondsSinceEpoch / 1000, maxAge: maxAge);
}

/// Riga sotto il nome dell'oggetto nella scheda «riprendi».
String resumeSubtitle(BuildContext context, GuidedResume r) {
  final pose = r.frames > 0
      ? ' · ${r.frames} ${'pose nel live stack'.tr(context)}${r.filter != null && r.filter!.isNotEmpty ? ' (${r.filter})' : ''}'
      : '';
  if (r.running) return '${'In corso: tocca per seguirla'.tr(context)}$pose';
  if (r.status == 'done') return '${'Pose avviate: tocca per il live stack'.tr(context)}$pose';
  if (r.interrupted) return '${'Bridge riavviato: tocca per il live stack'.tr(context)}$pose';
  return '${'Live stack: tocca per vederlo'.tr(context)}$pose';
}
