import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_section_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

typedef ReportChartEntry = ({
  DateTime date,
  double amount,
  Map<String, String> currency,
});

class ReportMoneyChart extends StatelessWidget {
  const ReportMoneyChart({
    super.key,
    required this.title,
    required this.emptyMessage,
    required this.entries,
    this.start,
    this.end,
  });

  final String title;
  final String emptyMessage;
  final List<ReportChartEntry> entries;
  final DateTime? start, end;

  @override
  Widget build(BuildContext context) {
    final totals = <String, Map<DateTime, double>>{};
    final currencies = <String, Map<String, String>>{};
    for (final entry in entries) {
      final key = entry.currency['code'] ?? '';
      currencies[key] = entry.currency;
      final day = DateUtils.dateOnly(entry.date);
      (totals[key] ??= {}).update(
        day,
        (v) => v + entry.amount,
        ifAbsent: () => entry.amount,
      );
    }
    if (totals.isEmpty) {
      return AppSectionCard(
        title: title,
        child: AppEmptyState(message: emptyMessage),
      );
    }
    final days = entries.map((e) => DateUtils.dateOnly(e.date)).toList()
      ..sort();
    final first = start ?? days.first;
    final last = end ?? days.last;
    final dates = [
      for (
        var day = DateUtils.dateOnly(first);
        !day.isAfter(last);
        day = DateTime(day.year, day.month, day.day + 1)
      )
        day,
    ];
    final keys = totals.keys.toList()..sort();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = [
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.error,
      scheme.onSurfaceVariant,
    ];
    final lines = [
      for (final (i, key) in keys.indexed)
        LineChartBarData(
          color: colors[i % colors.length],
          spots: [
            for (final (x, day) in dates.indexed)
              FlSpot(x.toDouble(), totals[key]![day] ?? 0),
          ],
          dotData: FlDotData(show: dates.length <= 31),
        ),
    ];
    String legend(String key) {
      final symbol = currencies[key]?['symbol'] ?? '';
      if (key.isEmpty) return 'Unknown currency'.tr;
      return symbol.isEmpty || symbol == key ? key : '$key ($symbol)';
    }

    final compact = NumberFormat.compact();
    final dateFormat = DateFormat('dd/MM');
    final peak = totals.values.expand((days) => days.values).reduce(math.max);
    final style = theme.textTheme.labelSmall!;
    double labelWidth(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final axisWidth =
        labelWidth(compact.format(math.max(1, peak) * 1.2)) + AppSpacing.lg;
    return AppSectionCard(
      title: title,
      child: Column(
        children: [
          Wrap(
            spacing: AppSpacing.lg,
            children: [
              for (final (i, key) in keys.indexed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: AppSpacing.sm,
                      color: colors[i % colors.length],
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(legend(key)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            height: AppTokens.reportChartHeight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final slots =
                    ((constraints.maxWidth - axisWidth) /
                            (labelWidth('00/00') + AppSpacing.lg))
                        .floor()
                        .clamp(2, 8);
                final lastIndex = dates.length - 1;
                final step = math
                    .max(1, (lastIndex / (slots - 1)).ceil())
                    .toDouble();
                const hidden = AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                );
                return LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: math.max(1, lastIndex).toDouble(),
                    minY: 0,
                    maxY: peak > 0 ? peak * 1.2 : 1,
                    borderData: FlBorderData(show: false),
                    lineBarsData: lines,
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        fitInsideHorizontally: true,
                        getTooltipItems: (spots) => spots.map((spot) {
                          final key = keys[spot.barIndex];
                          final date = DateFormat(
                            'dd MMM yyyy',
                          ).format(dates[spot.x.toInt()]);
                          final amount = CurrencyFormatter.format(
                            spot.y,
                            currencies[key],
                          );
                          return LineTooltipItem(
                            '$date\n${legend(key)}  $amount',
                            style.copyWith(color: Colors.white),
                          );
                        }).toList(),
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: hidden,
                      rightTitles: hidden,
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: axisWidth,
                          maxIncluded: false,
                          getTitlesWidget: (value, meta) => Text(
                            compact.format(value),
                            style: style,
                            maxLines: 1,
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: step,
                          getTitlesWidget: (value, meta) {
                            final i = value.toInt();
                            if (i > lastIndex ||
                                (i > 0 &&
                                    i < lastIndex &&
                                    lastIndex - i < step / 2))
                              return const SizedBox.shrink();
                            return SideTitleWidget(
                              meta: meta,
                              fitInside: SideTitleFitInsideData.fromTitleMeta(
                                meta,
                              ),
                              child: Text(
                                dateFormat.format(dates[i]),
                                style: style,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
