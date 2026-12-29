import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../i18n/strings.dart';
import '../state/app_state.dart';
import '../state/guide_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/guide/guide_chart.dart';
import '../widgets/guide/guide_dither_card.dart';
import '../widgets/guide/guide_equipment_card.dart';
import '../widgets/guide/guide_images.dart';
import '../widgets/guide/guide_status_card.dart';
import '../widgets/responsive.dart';
import 'guide_ekos_view.dart';
import 'shell_screen.dart';

/// Guida con PHD2. Cosa si può premere dipende da cosa sta facendo PHD2
/// (state/guide_state.dart); l'esito di avvio e calibrazione arriva dal
/// bridge nei dati live, non dalla risposta del tasto.
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});
  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  // Quale guider usa Ekos ('internal' | 'phd2' | …): con quello interno c'è
  // la vista dedicata.
  String? _backend;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _detectBackend();
    context.read<AppState>().loadGuideHistory();
  }

  Future<void> _detectBackend() async {
    final s = context.read<AppState>();
    if (s.api == null) return;
    String? b;
    try {
      b = (await s.api!.guideBackend())['backend'] as String?;
    } catch (_) {/* bridge vecchio: vista PHD2 */}
    if (mounted) setState(() => _backend = b);
  }

  /// Manda un comando. Un tocco alla volta; il messaggio dice solo ciò che è
  /// certo (comando accettato), l'esito si legge nel riquadro di stato.
  Future<void> _send(Future<void> Function(ApiClient api) fn, [String? ok]) async {
    final api = context.read<AppState>().api;
    if (api == null || _sending) return;
    setState(() => _sending = true);
    try {
      await fn(api);
      if (mounted && ok != null) showSnack(context, ok.tr(context));
    } on ApiException catch (e) {
      if (mounted) showSnack(context, _detail(e.body), error: true);
    } catch (e) {
      if (mounted) showSnack(context, '${'Errore: '.tr(context)}$e', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _detail(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['detail'] != null) return j['detail'].toString();
    } catch (_) {}
    return body;
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title.tr(c)),
          content: Text(body.tr(c)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('ANNULLA'.tr(c))),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(action.tr(c))),
          ],
        ),
      ) ??
      false;

  Future<void> _calibrate(GuideUi ui) async {
    final ok = await _confirm(
        'Rifare la calibrazione?',
        'La montatura si muove di poco per circa 4 minuti, poi la guida riparte da sola. '
            'Non farla durante una posa.',
        'CALIBRA');
    if (ok) await _send((a) => a.guideCalibrate());
  }

  @override
  Widget build(BuildContext context) {
    if (_backend == 'internal') return EkosGuideView(onReload: _detectBackend);
    final s = context.watch<AppState>();
    final live = s.phd2Live;
    final ui = guideUi(s.phd2Conn, live);
    final unit = guideUnit(live);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.menu), onPressed: openShellDrawer),
        title: Text('${'Guide'.tr(context)} · PHD2'),
      ),
      body: AdaptiveListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 80),
        children: [
          GuideStatusBanner(ui: ui, calibrated: live['calibrated'] == true),
          const SizedBox(height: 10),
          if (ui.phase == GuidePhase.offline)
            PrimaryButton(
              label: 'AVVIA PHD2'.tr(context), icon: Icons.power_settings_new,
              onPressed: _sending ? null : () => _send((a) => a.launchPhd2(), 'PHD2 in avvio…'),
            )
          else ...[
            _commands(ui),
            const SizedBox(height: 12),
            AdaptiveColumns(
              left: [
                GuideStarImageCard(ui: ui),
                const SizedBox(height: 10),
              ],
              right: [
                _numbers(live, ui, unit),
                const SizedBox(height: 10),
                GuideChart(steps: s.guideSteps, unit: unit),
              ],
            ),
            const SizedBox(height: 10),
            GuideFullFrameCard(ui: ui),
            SectionLabel('Posa e periferiche'.tr(context)),
            GuideEquipmentCard(ui: ui),
          ],
          SectionLabel('Dither config'.tr(context)),
          const GuideDitherCard(),
        ],
      ),
    );
  }

  Widget _commands(GuideUi ui) {
    VoidCallback? on(bool enabled, VoidCallback f) => enabled && !_sending ? f : null;
    final paused = ui.phase == GuidePhase.paused;
    final running = ui.busy;
    Widget ghost(String label, IconData icon, VoidCallback? f) =>
        GhostButton(label: label.tr(context), icon: icon, small: true, onPressed: f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Un solo tasto grande: avvia da fermo, ferma se sta lavorando.
      running
          ? PrimaryButton(
              label: 'FERMA GUIDA'.tr(context), icon: Icons.stop, color: T.err(context),
              // STOP non aspetta mai un altro comando in volo
              onPressed: () => _send((a) => a.guideStop()))
          : PrimaryButton(
              label: 'AVVIA GUIDA'.tr(context), icon: Icons.play_arrow,
              onPressed: on(ui.canStart, () => _send((a) => a.guideStart()))),
      const SizedBox(height: 8),
      AdaptiveGrid(minTileWidth: 150, maxColumns: 5, spacing: 8, children: [
        ui.phase == GuidePhase.looping
            ? ghost('FERMA POSE', Icons.stop, on(true, () => _send((a) => a.guideStop())))
            : ghost('POSE CONTINUE', Icons.loop,
                on(ui.phase == GuidePhase.stopped, () => _send((a) => a.guideLoop()))),
        ghost('TROVA STELLA', Icons.star_outline,
            on(ui.canStart, () => _send((a) => a.guideFindStar(), 'Stella scelta'))),
        ghost('CALIBRA', Icons.adjust, on(ui.canCalibrate, () => _calibrate(ui))),
        ghost('DITHER', Icons.scatter_plot, on(ui.canDither, () => _dither())),
        ghost(paused ? 'RIPRENDI' : 'PAUSA', paused ? Icons.play_arrow : Icons.pause,
            on(ui.canPause, () => _send((a) => a.guidePause(!paused)))),
      ]),
    ]);
  }

  Future<void> _dither() async {
    final s = context.read<AppState>();
    await _send((a) => a.guideDither(
        amount: s.ditherAmountPx, settleTime: s.ditherSettleSec,
        settlePixels: s.ditherSettlePixels, raOnly: s.ditherRaOnly ?? false, wait: false));
  }

  Widget _numbers(Map<String, dynamic> live, GuideUi ui, String unit) {
    // fuori dalla guida i numeri sarebbero quelli di prima
    final valid = const {GuidePhase.guiding, GuidePhase.settling, GuidePhase.starLost,
        GuidePhase.paused}.contains(ui.phase);
    String v(String k, [int d = 2, String u = '']) {
      final x = (live[k] as num?)?.toDouble();
      return x == null || !valid ? '—' : '${x.toStringAsFixed(d)}$u';
    }
    return AdaptiveGrid(minTileWidth: 130, maxColumns: 4, children: [
      StatusCard(header: 'Errore totale (RMS)'.tr(context), value: v('rms_total', 2, unit),
          badgeColor: T.ok(context)),
      StatusCard(header: 'SNR', value: v('snr', 0), subtitle: 'segnale della stella'.tr(context)),
      StatusCard(header: 'RA RMS'.tr(context), value: v('rms_ra', 2, unit),
          badgeColor: T.accent(context)),
      StatusCard(header: 'DEC RMS'.tr(context), value: v('rms_dec', 2, unit),
          badgeColor: T.accent2(context)),
    ]);
  }
}
