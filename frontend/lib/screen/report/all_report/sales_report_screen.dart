import 'package:flutter/material.dart';
import 'package:frontend/screen/report/report_money_chart.dart';
import 'package:frontend/constants/constant.dart';
import 'package:frontend/controllers/report_export_controller.dart';
import 'package:frontend/screen/report/pdf_preview_screen.dart';
import 'package:frontend/screen/report/report_date_range_fields.dart';
import 'package:frontend/screen/report/report_visibility_checkbox.dart';
import 'package:frontend/services/main_service/sale_service.dart';
import 'package:frontend/services/main_service/currency_service.dart';
import 'package:frontend/ui/app_section_card.dart';
import 'package:frontend/ui/app_tokens.dart';
import 'package:frontend/utils/currency_formatter.dart';
import 'package:frontend/utils/sales_report_utils.dart';
import 'package:frontend/widget/custom_app_bar.dart';
import 'package:frontend/widget/toast_widget.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';

class SalesReportScreen extends StatefulWidget {
  const SalesReportScreen({super.key});

  @override
  State<SalesReportScreen> createState() => _SalesReportScreenState();
}

class _SalesReportScreenState extends State<SalesReportScreen> {
  DateTime startDate = _monthStart();
  DateTime endDate = _monthEnd();

  bool showKpi = true;
  bool showChart = true;
  bool showTable = true;
  bool loading = true;

  String searchText = '';
  String currencyFilter = '';
  List<String> currencies = [];
  Map<String, String> configuredCurrencies = {};
  final TextEditingController searchController = TextEditingController();

  final dateFormat = DateFormat('dd MMM yyyy');

  final SaleService service = SaleService();
  final ReportExportController exportCtr = ReportExportController();
  List<Map<String, dynamic>> sales = [];

  final Set<String> _expandedInvoices = <String>{};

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
    loadCurrencies();
    loadSales();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadCurrencies() async {
    try {
      final response = await CurrencyService().getCurrencies();
      if (!mounted || response is! List) return;
      setState(() {
        configuredCurrencies = {
          for (final currency in response.whereType<Map>())
            (currency['code'] ?? '').toString().trim().toUpperCase():
                (currency['symbol'] ?? '').toString().trim(),
        };
        updateCurrencyOptions();
      });
    } catch (e) {
      if (mounted)
        ToastWidget.show(message: e.toString(), type: ToastType.error);
    }
  }

  void updateCurrencyOptions() {
    currencies = {
      ...configuredCurrencies.keys,
      ...sales.map(saleReportCurrency),
    }.where((code) => code.isNotEmpty).toList()..sort();
    if (!currencies.contains(currencyFilter)) currencyFilter = '';
  }

  Future<void> loadSales() async {
    if (mounted) setState(() => loading = true);
    try {
      final resp = await service.getSales();
      final rows = <Map<String, dynamic>>[];
      var invalidSaleCount = 0;

      if (resp is List) {
        for (final item in resp) {
          if (item is! Map) {
            invalidSaleCount++;
            continue;
          }
          final sale = Map<String, dynamic>.from(item);

          if (sale['deleted_at'] != null) continue;
          if ((sale['status'] ?? '').toString().toLowerCase() == 'cancelled') {
            continue;
          }

          final row = saleReportRow(sale);
          if (row == null) {
            invalidSaleCount++;
            continue;
          }
          rows.add(row);
        }
      }

      if (!mounted) return;
      setState(() {
        sales = rows;
        updateCurrencyOptions();
      });
      if (invalidSaleCount > 0) {
        ToastWidget.show(
          message: '$invalidSaleCount invalid sale record(s) were excluded.',
          type: ToastType.error,
        );
      }
    } catch (e) {
      if (mounted) {
        ToastWidget.show(message: e.toString(), type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  List<Map<String, dynamic>> get filteredSales {
    final query = searchText.trim().toLowerCase();
    return sales.where((sale) {
      final DateTime date = sale['date'];

      return saleDateInRange(date, startDate, endDate) &&
          (currencyFilter.isEmpty ||
              saleReportCurrency(sale) == currencyFilter) &&
          saleMatchesSearch(sale, query);
    }).toList();
  }

  Future<void> chooseDate(bool isStart) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isStart ? startDate : endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );

    if (picked == null) return;

    setState(() {
      if (isStart) {
        startDate = picked;

        if (startDate.isAfter(endDate)) {
          endDate = startDate;
        }
      } else {
        endDate = picked;

        if (endDate.isBefore(startDate)) {
          startDate = endDate;
        }
      }
    });
  }

  Widget sectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: Colors.blue),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Widget buildDateFilter() => AppSectionCard(
    title: 'Filter',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportDateRangeFields(
          startDate: startDate,
          endDate: endDate,
          onChooseStart: () => chooseDate(true),
          onChooseEnd: () => chooseDate(false),
        ),
        const SizedBox(height: AppSpacing.lg),
        DropdownButtonFormField<String>(
          initialValue: currencyFilter,
          decoration: InputDecoration(labelText: 'Currency'.tr),
          items: [
            DropdownMenuItem(value: '', child: Text('All currencies'.tr)),
            for (final currency in currencies)
              DropdownMenuItem(value: currency, child: Text(currency)),
          ],
          onChanged: (value) => setState(() => currencyFilter = value ?? ''),
        ),
        const SizedBox(height: AppSpacing.lg),
        buildCustomizeReport(),
      ],
    ),
  );

  Widget buildKpiCard({
    required String title,
    required String value,
    required Color color,
  }) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildKpiSection() {
    final rows = filteredSales;
    final totals = <String, double>{};
    final counts = <String, int>{};
    final symbols = Map.of(configuredCurrencies);
    for (final sale in rows) {
      final code = saleReportCurrency(sale);
      totals.update(
        code,
        (sum) => sum + (sale['total'] as double),
        ifAbsent: () => sale['total'] as double,
      );
      counts.update(code, (count) => count + 1, ifAbsent: () => 1);
      final symbol = sale['currencySymbol']?.toString().trim() ?? '';
      if (symbol.isNotEmpty) symbols[code] = symbol;
    }
    if (rows.isEmpty) totals[currencyFilter] = 0;
    final codes = totals.keys.toList()..sort();
    String amounts({bool average = false}) => codes
        .map((code) {
          final amount = totals[code]! / (average ? counts[code] ?? 1 : 1);
          final symbol = symbols[code] ?? '';
          return CurrencyFormatter.format(amount, {
            'code': code,
            'symbol': symbol.isEmpty ? code : symbol,
          });
        })
        .join('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionTitle('Sales Overview', Icons.dashboard),
        const SizedBox(height: 12),

        LayoutBuilder(
          builder: (context, constraints) {
            final int columns = constraints.maxWidth >= 900
                ? 3
                : constraints.maxWidth >= 500
                ? 3
                : 1;

            final double itemWidth =
                (constraints.maxWidth - (columns - 1) * 12) / columns;

            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: itemWidth,
                  child: buildKpiCard(
                    title: 'Total Sales',
                    value: amounts(),

                    color: Colors.green,
                  ),
                ),
                SizedBox(
                  width: itemWidth,
                  child: buildKpiCard(
                    title: 'Total Orders',
                    value: '${rows.length}',

                    color: Colors.blue,
                  ),
                ),
                SizedBox(
                  width: itemWidth,
                  child: buildKpiCard(
                    title: 'Average Order',
                    value: amounts(average: true),
                    color: Colors.orange,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget buildChartSection() => ReportMoneyChart(
    title: 'Sales Chart',
    emptyMessage: 'No sales found',
    start: startDate,
    end: endDate,
    entries: [
      for (final row in filteredSales)
        (
          date: row['date'] as DateTime,
          amount: (row['total'] as num).toDouble(),
          currency: {
            'code': saleReportCurrency(row),
            'symbol': saleExportSymbol(row, configuredCurrencies),
          },
        ),
    ],
  );

  void _toggleInvoice(String key) {
    setState(() {
      if (!_expandedInvoices.remove(key)) {
        _expandedInvoices.add(key);
      }
    });
  }

  String get _exportTitle =>
      'Sales Report ${dateFormat.format(startDate)} - '
      '${dateFormat.format(endDate)}';

  Future<PdfPageFormat?> _askPdfOrientation() {
    return showDialog<PdfPageFormat>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('PDF Orientation'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, PdfPageFormat.a4),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.crop_portrait),
              title: Text('Portrait'),
              subtitle: Text('A4 portrait'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, PdfPageFormat.a4.landscape),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.crop_landscape),
              title: Text('Landscape'),
              subtitle: Text('A4 landscape'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleExportAction(String action) async {
    if (filteredSales.isEmpty) {
      ToastWidget.show(
        message: 'No sales data to export.',
        type: ToastType.error,
      );
      return;
    }

    final title = _exportTitle;
    final headers = salesExportHeaders;
    final sales = filteredSales;
    final rows = saleExportRows(sales, symbols: configuredCurrencies);
    final totals = <String, double>{};
    final symbols = <String, String>{};
    for (final sale in sales) {
      final code = saleReportCurrency(sale);
      final amount = parseAmount(sale['total']);
      totals.update(code, (total) => total + amount, ifAbsent: () => amount);
      symbols[code] = saleExportSymbol(sale, configuredCurrencies);
    }
    final notes = [
      for (final entry in totals.entries)
        'Total Amount: ${CurrencyFormatter.format(entry.value, {'code': entry.key, 'symbol': symbols[entry.key]})}',
    ];

    if (action == 'excel') {
      final path = await exportCtr.exportExcel(
        notes: notes,
        title: title,
        headers: headers,
        rows: rows,
      );
      if (mounted && path != null) {
        ToastWidget.show(
          message: '${'Excel'.tr} ${'Report saved to:'.tr}\n$path',
          type: ToastType.success,
        );
      }
    } else if (action == 'pdf') {
      final pageFormat = await _askPdfOrientation();
      if (pageFormat == null || !mounted) return;

      final path = await exportCtr.exportPdf(
        title: title,
        headers: headers,
        rows: rows,
        pageFormat: pageFormat,
        notes: notes,
      );
      if (mounted && path != null) {
        ToastWidget.show(
          message: '${'PDF'.tr} ${'Report saved to:'.tr}\n$path',
          type: ToastType.success,
        );
      }
    } else if (action == 'preview') {
      Get.to(
        () => PdfPreviewScreen(
          title: title,
          headers: headers,
          rows: rows,
          notes: notes,
        ),
      );
    }
  }

  Widget buildTableSection() {
    final sales = filteredSales;
    final dataRows = <DataRow>[];

    for (var index = 0; index < sales.length; index++) {
      final sale = sales[index];
      final currency = {
        'code': saleReportCurrency(sale),
        'symbol': saleExportSymbol(sale, configuredCurrencies),
      };
      String formatMoney(dynamic value) =>
          CurrencyFormatter.format(parseAmount(value), currency);

      final items = mergeSaleItems((sale['items'] as List?) ?? const []);
      final invoice = sale['invoice'].toString();

      final key = invoice.isNotEmpty ? invoice : 'row_$index';
      final isExpanded = _expandedInvoices.contains(key);
      final isPaid = sale['status'] == 'Paid';

      dataRows.add(
        DataRow(
          color: WidgetStatePropertyAll<Color?>(
            isExpanded ? Colors.blue.withValues(alpha: 0.06) : null,
          ),
          cells: [
            DataCell(
              InkWell(
                onTap: () => _toggleInvoice(key),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        size: 20,
                        color: Colors.blue,
                      ),
                      const SizedBox(width: 4),
                      Text(invoice),
                    ],
                  ),
                ),
              ),
            ),
            DataCell(Text(dateFormat.format(sale['date'] as DateTime))),
            DataCell(
              Text('${items.length} item${items.length == 1 ? '' : 's'}'),
            ),
            const DataCell(Text('')),
            const DataCell(Text('')),
            DataCell(
              Text(
                formatMoney(sale['total']),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            DataCell(
              Text(
                sale['status'].toString(),
                style: TextStyle(
                  color: isPaid ? Colors.green : Colors.orange,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

      if (!isExpanded) continue;

      if (items.isEmpty) {
        dataRows.add(
          DataRow(
            cells: const [
              DataCell(Text('')),
              DataCell(Text('')),
              DataCell(
                Padding(
                  padding: EdgeInsets.only(left: 24),
                  child: Text('No items recorded'),
                ),
              ),
              DataCell(Text('-')),
              DataCell(Text('-')),
              DataCell(Text('-')),
              DataCell(Text('')),
            ],
          ),
        );
        continue;
      }

      for (final item in items) {
        final data = item;
        final qty = data['qty'].toString();
        final unit = data['unit'].toString().trim();

        dataRows.add(
          DataRow(
            color: WidgetStatePropertyAll<Color?>(
              Colors.blue.withValues(alpha: 0.025),
            ),
            cells: [
              const DataCell(Text('')),
              const DataCell(Text('')),
              DataCell(
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: Text(data['product'].toString()),
                ),
              ),
              DataCell(Text(unit.isEmpty ? qty : '$qty $unit')),
              DataCell(Text(formatMoney(data['price']))),
              DataCell(Text(formatMoney(data['amount']))),
              const DataCell(Text('')),
            ],
          ),
        );
      }
    }

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            sectionTitle('Sales Details', Icons.receipt_long),

            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Invoice')),
                        DataColumn(label: Text('Date')),
                        DataColumn(label: Text('Product')),
                        DataColumn(label: Text('Qty'), numeric: true),
                        DataColumn(label: Text('Price'), numeric: true),
                        DataColumn(label: Text('Amount'), numeric: true),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: dataRows,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget buildCustomizeReport() {
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        ReportVisibilityCheckbox(
          label: 'Show KPI Cards',
          value: showKpi,
          onChanged: (value) {
            setState(() => showKpi = value ?? true);
          },
        ),
        ReportVisibilityCheckbox(
          label: 'Show Sales Chart',
          value: showChart,
          onChanged: (value) {
            setState(() => showChart = value ?? true);
          },
        ),
        ReportVisibilityCheckbox(
          label: 'Show Sales Table',
          value: showTable,
          onChanged: (value) {
            setState(() => showTable = value ?? true);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar(
        title: "Sales Report",
        centerTitle: false,
        showRefresh: true,
        onRefresh: loadSales,
        actions: [
          Obx(() {
            if (exportCtr.isExporting.value) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
            }

            return PopupMenuButton<String>(
              tooltip: 'Export / Print',
              icon: Icon(Icons.print_outlined, color: darkColor),
              onSelected: _handleExportAction,
              itemBuilder: (context) => const [
                PopupMenuItem<String>(
                  value: 'preview',
                  child: Row(
                    children: [
                      Icon(Icons.visibility, size: 20),
                      SizedBox(width: 12),
                      Text('Print Preview'),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'pdf',
                  child: Row(
                    children: [
                      Icon(Icons.picture_as_pdf, size: 20),
                      SizedBox(width: 12),
                      Text('Export PDF'),
                    ],
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'excel',
                  child: Row(
                    children: [
                      Icon(Icons.table_chart, size: 20),
                      SizedBox(width: 12),
                      Text('Export Excel'),
                    ],
                  ),
                ),
              ],
            );
          }),
          IconButton(
            tooltip: 'Reset filters',
            icon: Icon(Icons.filter_alt_off_outlined, color: darkColor),
            onPressed: () {
              setState(() {
                startDate = _monthStart();
                endDate = _monthEnd();
                searchText = '';
              });
              searchController.clear();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double contentWidth = constraints.maxWidth > 1200
                ? 1200
                : constraints.maxWidth;

            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: contentWidth,
                child: loading
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.only(top: 48),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          // The two date filters stay grouped.
                          buildDateFilter(),

                          if (showKpi) ...[
                            const SizedBox(height: 16),
                            buildKpiSection(),
                          ],

                          if (showChart) ...[
                            const SizedBox(height: 16),
                            buildChartSection(),
                          ],

                          if (showTable) ...[
                            const SizedBox(height: 16),
                            buildTableSection(),
                          ],

                          const SizedBox(height: 24),
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}
