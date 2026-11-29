import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:frontend/screen/report/report_date_range_fields.dart';
import 'package:frontend/screen/report/report_visibility_checkbox.dart';
import 'package:frontend/screen/report/report_export_menu.dart';
import 'package:frontend/screen/sale/sale_presentation.dart';
import 'package:frontend/services/main_service/purchase/purchase_service.dart';
import 'package:frontend/ui/app_empty_state.dart';
import 'package:frontend/ui/app_page.dart';
import 'package:frontend/ui/app_section_card.dart';
import 'package:frontend/ui/app_table.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class PurchaseReportScreen extends StatefulWidget {
  const PurchaseReportScreen({super.key, this.service});

  final PurchaseService? service;

  @override
  State<PurchaseReportScreen> createState() => _PurchaseReportScreenState();
}

class _PurchaseReportScreenState extends State<PurchaseReportScreen> {
  late final PurchaseService _service = widget.service ?? PurchaseService();
  final DateFormat _dateFormat = DateFormat('dd MMM yyyy');
  DateTime _startDate = _monthStart();
  DateTime _endDate = _monthEnd();
  List<Map<String, dynamic>> _purchases = [];
  bool _loading = true;
  bool _showChart = true;
  bool _showTable = true;

  static DateTime _monthStart() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  static DateTime _monthEnd() {
    final now = DateTime.now();
    return DateTime(now.year, now.month + 1, 0);
  }

  @override
  void initState() {
    super.initState();
    _loadPurchases();
  }

  DateTime? _purchaseDate(Map<String, dynamic> purchase) {
    final date = DateTime.tryParse(purchase['purchase_date']?.toString() ?? '');
    return date?.toLocal();
  }

  double? _purchaseTotal(Map<String, dynamic> purchase) {
    final amount = double.tryParse(purchase['total_amount']?.toString() ?? '');
    return amount != null && amount.isFinite ? amount : null;
  }

  Future<void> _loadPurchases() async {
    if (mounted) setState(() => _loading = true);
    try {
      final response = await _service.getPurchases();
      if (response is! List) {
        throw const FormatException('Unexpected purchase response.');
      }

      final rows = <Map<String, dynamic>>[];
      var invalidCount = 0;
      for (final item in response) {
        if (item is! Map) {
          invalidCount++;
          continue;
        }

        final purchase = <String, dynamic>{
          for (final entry in item.entries)
            if (entry.key is String) entry.key as String: entry.value,
        };
        if (_purchaseDate(purchase) == null ||
            _purchaseTotal(purchase) == null) {
          invalidCount++;
          continue;
        }
        rows.add(purchase);
      }
      rows.sort((a, b) => _purchaseDate(b)!.compareTo(_purchaseDate(a)!));

      if (!mounted) return;
      setState(() => _purchases = rows);
      if (invalidCount > 0) {
        ToastWidget.show(
          message: '$invalidCount invalid purchase record(s) were excluded.',
          type: ToastType.error,
        );
      }
    } catch (error) {
      if (mounted) {
        ToastWidget.show(message: error.toString(), type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredPurchases {
    final start = DateUtils.dateOnly(_startDate);
    final end = DateUtils.dateOnly(_endDate);
    return _purchases.where((purchase) {
      final date = DateUtils.dateOnly(_purchaseDate(purchase)!);
      return !date.isBefore(start) && !date.isAfter(end);
    }).toList();
  }

  Future<void> _chooseDate({required bool start}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _startDate : _endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;

    setState(() {
      if (start) {
        _startDate = picked;
        if (_startDate.isAfter(_endDate)) _endDate = picked;
      } else {
        _endDate = picked;
        if (_endDate.isBefore(_startDate)) _startDate = picked;
      }
    });
  }

  Widget _buildDateFilter() => ReportDateRangeFields(
    startDate: _startDate,
    endDate: _endDate,
    onChooseStart: () => _chooseDate(start: true),
    onChooseEnd: () => _chooseDate(start: false),
  );

  Widget _buildVisibilityOptions() => Wrap(
    spacing: AppSpacing.md,
    runSpacing: AppSpacing.sm,
    children: [
      ReportVisibilityCheckbox(
        label: 'Show Chart'.tr,
        value: _showChart,
        onChanged: (value) => setState(() => _showChart = value ?? true),
      ),
      ReportVisibilityCheckbox(
        label: 'Show Table'.tr,
        value: _showTable,
        onChanged: (value) => setState(() => _showTable = value ?? true),
      ),
    ],
  );

  Widget _buildChart() {
    final totals = <int, Map<DateTime, double>>{};
    final codes = <int, String>{};
    for (final purchase in _filteredPurchases) {
      final id = purchase['currency_id'];
      final code = purchaseCurrencyCode(purchase);
      if (id is! int || code == null) continue;
      codes[id] = code;
      final date = DateUtils.dateOnly(_purchaseDate(purchase)!);
      final days = totals.putIfAbsent(id, () => {});
      days[date] = (days[date] ?? 0) + _purchaseTotal(purchase)!;
    }
    final dates = totals.values.expand((days) => days.keys).toSet().toList()
      ..sort();
    final ids = codes.keys.toList()
      ..sort((a, b) => codes[a]!.compareTo(codes[b]!));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = [
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      scheme.error,
      scheme.onSurfaceVariant,
    ];
    final lines = [
      for (final (index, id) in ids.indexed)
        LineChartBarData(
          spots: [
            for (final (dayIndex, date) in dates.indexed)
              FlSpot(dayIndex.toDouble(), totals[id]![date] ?? 0),
          ],
          color: colors[index % colors.length],
        ),
    ];
    final maxY = lines
        .expand((line) => line.spots)
        .fold<double>(
          0,
          (maxValue, spot) => spot.y > maxValue ? spot.y : maxValue,
        );

    return AppSectionCard(
      title: 'Purchase Chart',
      child: lines.isEmpty
          ? const AppEmptyState(
              message: 'No purchases with a recorded currency',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.lg,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final (index, id) in ids.indexed)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            size: AppSpacing.sm,
                            color: lines[index].color,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(codes[id]!),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  height: 240,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: maxY == 0 ? 1 : maxY * 1.2,
                      minX: 0,
                      maxX: dates.length == 1
                          ? 1
                          : (dates.length - 1).toDouble(),
                      gridData: FlGridData(
                        getDrawingHorizontalLine: (value) =>
                            FlLine(color: theme.colorScheme.outlineVariant),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            interval: dates.length <= 6
                                ? 1
                                : (dates.length / 5).ceilToDouble(),
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index < 0 || index >= dates.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.sm,
                                ),
                                child: Text(
                                  DateFormat('dd/MM').format(dates[index]),
                                  style: theme.textTheme.labelSmall,
                                ),
                              );
                            },
                          ),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 52,
                            getTitlesWidget: (value, meta) => Text(
                              NumberFormat.compact().format(value),
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ),
                      ),
                      lineBarsData: lines,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  String _supplierName(Map<String, dynamic> purchase) {
    final supplier = purchase['supplier'];
    return supplier is Map ? supplier['name']?.toString() ?? '' : '';
  }

  Widget _buildTable() {
    final purchases = _filteredPurchases;
    if (purchases.isEmpty) {
      return const AppEmptyState(message: 'No purchases found');
    }
    return AppTable<Map<String, dynamic>>(
      rows: purchases,
      columns: [
        AppTableColumn(
          title: 'Invoice',
          builder: (context, purchase) =>
              AppTableColumn.value(context, purchase['invoice_no']?.toString()),
        ),
        AppTableColumn(
          title: 'Supplier',
          builder: (context, purchase) =>
              AppTableColumn.value(context, _supplierName(purchase)),
        ),
        AppTableColumn(
          title: 'Date',
          builder: (context, purchase) => AppTableColumn.value(
            context,
            formatSaleDate(purchase['purchase_date']),
          ),
        ),
        AppTableColumn(
          title: 'Status',
          builder: (context, purchase) => AppTableColumn.value(
            context,
            salePaymentStatusLabel(
              purchase['payment_status'] ?? purchase['status'],
            ),
          ),
        ),
        AppTableColumn(
          title: 'Total',
          builder: (context, purchase) =>
              Text(formatPurchaseAmount(purchase['total_amount'], purchase)),
        ),
        AppTableColumn(
          title: 'Paid',
          builder: (context, purchase) =>
              Text(formatPurchaseAmount(purchase['paid_amount'], purchase)),
        ),
        AppTableColumn(
          title: 'Due',
          builder: (context, purchase) =>
              Text(formatPurchaseAmount(purchase['due_amount'], purchase)),
        ),
      ],
    );
  }

  ReportExportData _exportData() => ReportExportData(
    title:
        '${'Purchase Report'.tr} ${_dateFormat.format(_startDate)} - ${_dateFormat.format(_endDate)}',
    headers: [
      'Invoice',
      'Supplier',
      'Date',
      'Status',
      'Currency',
      'Total',
      'Paid',
      'Due',
    ].map((s) => s.tr).toList(),
    rows: [
      for (final purchase in _filteredPurchases)
        [
          purchase['invoice_no'] ?? '',
          _supplierName(purchase),
          formatSaleDate(purchase['purchase_date']),
          salePaymentStatusLabel(
            purchase['payment_status'] ?? purchase['status'],
          ),
          purchaseCurrencyCode(purchase) ?? 'Currency unrecorded'.tr,
          _purchaseTotal(purchase),
          double.tryParse(purchase['paid_amount']?.toString() ?? '') ?? '',
          double.tryParse(purchase['due_amount']?.toString() ?? '') ?? '',
        ],
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CustomAppBar(
      title: 'Purchase Report',
      showRefresh: true,
      onRefresh: _loadPurchases,
      actions: [ReportExportMenu(buildData: _exportData, enabled: !_loading)],
    ),
    body: AppPage(
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                AppSectionCard(
                  title: 'Filter',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildDateFilter(),
                      const SizedBox(height: AppSpacing.lg),
                      _buildVisibilityOptions(),
                    ],
                  ),
                ),

                if (_showChart) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _buildChart(),
                ],
                if (_showTable) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _buildTable(),
                ],
              ],
            ),
    ),
  );
}
