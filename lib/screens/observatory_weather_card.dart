import 'package:flutter/material.dart';
import '../i18n/strings.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Meteo di zona dal bridge (Open-Meteo, /api/observatory/weather_online):
/// valori attuali, rischio condensa, stato della messa in sicurezza
/// automatica e previsione ora per ora.
class WeatherOnlineCard extends StatelessWidget {
  final Map<String, dynamic>? data;
  const WeatherOnlineCard({super.key, required this.data});

  static Color riskColor(BuildContext c, String? risk) {
    switch (risk) {
      case 'alto':
        return T.err(c);
      case 'medio':
        return T.warn(c);
      case 'basso':
        return T.ok(c);
      default:
        return T.muted(c);
    }
  }

  static String riskLabel(BuildContext c, String? risk) {
    switch (risk) {
      case 'alto':
        return 'condensa'.tr(c);
      case 'medio':
        return 'attenzione'.tr(c);
      case 'basso':
        return 'nessun rischio'.tr(c);
      default:
        return '—';
    }
  }

  static String _n(dynamic v, {int dec = 1, String unit = ''}) =>
      v is num ? '${v.toStringAsFixed(dec)}$unit' : '—';

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionLabel('Meteo di zona (stima da internet)'.tr(context)),
      Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: T.panel(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: T.line(context)),
        ),
        child: d['available'] != true
            ? Text('${'Meteo non disponibile: '.tr(context)}${d['error'] ?? ''}',
                style: TextStyle(color: T.muted(context), fontSize: 12))
            : _body(context, d),
      ),
    ]);
  }

  Widget _body(BuildContext context, Map<String, dynamic> d) {
    final risk = d['dew_risk'] as String?;
    final rc = riskColor(context, risk);
    final forecast = (d['forecast'] as List? ?? []).cast<Map>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.water_drop_outlined, color: rc, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(
          '${'Rischio condensa'.tr(context)}: ${riskLabel(context, risk)}',
          style: TextStyle(color: rc, fontWeight: FontWeight.w700, fontSize: 14),
        )),
        if (d['stale'] == true)
          Text('dati non aggiornati'.tr(context),
              style: TextStyle(color: T.warn(context), fontSize: 11)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 18, runSpacing: 8, children: [
        _kv(context, 'Temperatura'.tr(context), _n(d['temperature'], unit: ' °C')),
        _kv(context, 'Umidità'.tr(context), _n(d['humidity'], dec: 0, unit: '%')),
        _kv(context, 'Punto di rugiada'.tr(context), _n(d['dew_point'], unit: ' °C')),
        _kv(context, 'Margine'.tr(context), _n(d['dew_margin'], unit: ' °C'), color: rc),
        _kv(context, 'Nuvole'.tr(context), _n(d['cloud_cover'], dec: 0, unit: '%')),
        _kv(context, 'Vento'.tr(context), _n(d['wind_speed'], dec: 0, unit: ' km/h')),
        _kv(context, 'Raffiche'.tr(context), _n(d['wind_gust'], dec: 0, unit: ' km/h')),
        _kv(context, 'Pressione'.tr(context), _n(d['pressure'], dec: 0, unit: ' hPa')),
      ]),
      const SizedBox(height: 10),
      Text(
        d['safety_enabled'] == true
            ? '${'Messa in sicurezza automatica attiva: sotto'.tr(context)} '
              '${_n(d['alert_margin'])} °C ${'di margine ferma le pose, parcheggia e chiude il tetto.'.tr(context)}'
            : 'Messa in sicurezza automatica spenta: solo avviso.'.tr(context),
        style: TextStyle(color: T.muted(context), fontSize: 11),
      ),
      if (forecast.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Prossime ore'.tr(context),
            style: TextStyle(color: T.text(context), fontWeight: FontWeight.w600, fontSize: 12)),
        const SizedBox(height: 6),
        for (final h in forecast) _hourRow(context, h),
      ],
    ]);
  }

  Widget _kv(BuildContext context, String k, String v, {Color? color}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k, style: TextStyle(color: T.muted(context), fontSize: 11)),
        Text(v, style: TextStyle(
            color: color ?? T.text(context), fontWeight: FontWeight.w600, fontSize: 14)),
      ]);

  Widget _hourRow(BuildContext context, Map h) {
    String hour = '—';
    final t = h['time'];
    if (t is String) {
      final dt = DateTime.tryParse('${t}Z')?.toLocal();
      if (dt != null) hour = '${dt.hour.toString().padLeft(2, '0')}:00';
    }
    final rc = riskColor(context, h['dew_risk'] as String?);
    final style = TextStyle(color: T.text(context), fontSize: 12);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        SizedBox(width: 46, child: Text(hour, style: style)),
        SizedBox(width: 58, child: Text(_n(h['temperature'], unit: '°'), style: style)),
        SizedBox(width: 48, child: Text(_n(h['humidity'], dec: 0, unit: '%'), style: style)),
        SizedBox(width: 70, child: Text('Δ ${_n(h['dew_margin'], unit: '°')}',
            style: style.copyWith(color: rc, fontWeight: FontWeight.w600))),
        Expanded(child: Text('☁ ${_n(h['cloud_cover'], dec: 0, unit: '%')}',
            style: TextStyle(color: T.muted(context), fontSize: 12))),
      ]),
    );
  }
}
