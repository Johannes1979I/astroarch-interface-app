import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../i18n/strings.dart';
import '../../state/guide_state.dart';
import '../../theme/app_theme.dart';
import '../common.dart';

/// Errore di inseguimento frame per frame, come il grafico di PHD2.
/// Le linee si interrompono dove la stella era persa.
class GuideChart extends StatefulWidget {
  final List<GuideStep> steps;
  final String unit;
  const GuideChart({super.key, required this.steps, required this.unit});
  @override
  State<GuideChart> createState() => _GuideChartState();
}

class _GuideChartState extends State<GuideChart> {
  int _last = 100;

  @override
  Widget build(BuildContext context) {
    final all = widget.steps;
    final pts = all.length > _last ? all.sublist(all.length - _last) : all;
    final y = guideChartScale(pts);
    final lost = pts.where((p) => p.lost).length;
    final mono = TextStyle(color: T.muted(context), fontSize: 11, fontFamily: 'monospace');

    LineChartBarData line(double? Function(GuideStep) f, Color c) => LineChartBarData(
          spots: [
            for (var i = 0; i < pts.length; i++)
              f(pts[i]) == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), f(pts[i])!),
          ],
          isCurved: false, color: c, barWidth: 1.6,
          dotData: const FlDotData(show: false),
        );
    Widget key(String t, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 2.5, color: c),
          const SizedBox(width: 4),
          Text(t, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
        ]);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 8),
      decoration: BoxDecoration(
        color: T.panel(context), borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.line(context)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          key('RA', T.accent(context)),
          key('DEC', T.accent2(context)),
          Text('±${y.toStringAsFixed(0)}${widget.unit}', style: mono),
          if (lost > 0)
            Text('$lost ${'persi'.tr(context)}', style: mono.copyWith(color: T.err(context))),
          for (final n in const [50, 100, 300])
            ChipToggle(label: '$n', selected: _last == n, onTap: () => setState(() => _last = n)),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 190,
          child: pts.where((p) => !p.lost).length < 2
              ? Center(child: Text('Il grafico parte con la guida.'.tr(context),
                  style: TextStyle(color: T.muted(context), fontSize: 12.5)))
              : LineChart(
                  duration: Duration.zero,
                  LineChartData(
                    minX: 0, maxX: (pts.length - 1).toDouble(), minY: -y, maxY: y,
                    clipData: const FlClipData.all(),
                    gridData: FlGridData(
                      drawVerticalLine: false, horizontalInterval: y / 2,
                      getDrawingHorizontalLine: (v) => FlLine(
                        color: v.abs() < 1e-6
                            ? T.muted(context).withValues(alpha: 0.6)
                            : T.line(context).withValues(alpha: 0.5),
                        strokeWidth: v.abs() < 1e-6 ? 1 : 0.6,
                      ),
                    ),
                    titlesData: FlTitlesData(
                      leftTitles: AxisTitles(sideTitles: SideTitles(
                        showTitles: true, reservedSize: 32, interval: y / 2,
                        getTitlesWidget: (v, _) => Text(
                            v.abs() < 1e-6 ? '0' : v.toStringAsFixed(y <= 2 ? 1 : 0), style: mono),
                      )),
                      rightTitles: const AxisTitles(), topTitles: const AxisTitles(),
                      bottomTitles: const AxisTitles(),
                    ),
                    borderData: FlBorderData(show: false),
                    lineTouchData: const LineTouchData(enabled: false),
                    lineBarsData: [
                      line((p) => p.ra, T.accent(context)),
                      line((p) => p.dec, T.accent2(context)),
                    ],
                  ),
                ),
        ),
      ]),
    );
  }
}
