import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../stats/model.dart';
import 'theme.dart';

/// A 6-axis polygon radar chart showing player skill dimensions.
class StatsRadar extends StatelessWidget {
  const StatsRadar({super.key, required this.summary, this.size = 240});

  final StatsSummary summary;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: RadarChart(
          RadarChartData(
            radarShape: RadarShape.polygon,
            dataSets: [
              RadarDataSet(
                fillColor: Palette.red.withValues(alpha: 0.22),
                borderColor: Palette.red,
                borderWidth: 2,
                entryRadius: 2.5,
                dataEntries: [for (final axis in radarAxes) RadarEntry(value: axis.normalize(summary))],
              ),
            ],
            radarBackgroundColor: Colors.transparent,
            borderData: FlBorderData(show: false),
            radarBorderData: const BorderSide(color: Palette.line, width: 1),
            gridBorderData: const BorderSide(color: Palette.line, width: 1),
            tickBorderData: const BorderSide(color: Palette.line, width: 1),
            tickCount: 3,
            ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 0),
            titlePositionPercentageOffset: 0.22,
            titleTextStyle: const TextStyle(
              fontFamily: body,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: Palette.muted,
            ),
            getTitle: (index, angle) {
              if (index < 0 || index >= radarAxes.length) return const RadarChartTitle(text: '');
              final axis = radarAxes[index];
              return RadarChartTitle(
                text: '${axis.label}\n',
                children: [
                  TextSpan(
                    text: axis.display(summary),
                    style: const TextStyle(fontFamily: display, fontSize: 14, color: Palette.bone),
                  ),
                ],
                positionPercentageOffset: 0.2,
              );
            },
          ),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
        ),
      ),
    );
  }
}
