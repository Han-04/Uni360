import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../preventive/admin/admin_widgets.dart';
import '../preventive/admin/admin_location_picker.dart' show ModernAdminPalette;
import '../preventive/admin/modern_admin_theme.dart';
import 'corrective_case_pdf.dart';
import 'corrective_pdf_download_stub.dart'
    if (dart.library.js_interop) 'corrective_pdf_download_web.dart';
import 'corrective_repository.dart';
import 'corrective_widgets.dart';

class CorrectiveAnalyticsScreen extends StatefulWidget {
  const CorrectiveAnalyticsScreen(
    this.incidents, {
    super.key,
    required this.onRefresh,
    required this.onOpenIncident,
  });

  final List<CorrectiveIncident> incidents;
  final VoidCallback onRefresh;
  final ValueChanged<String> onOpenIncident;

  @override
  State<CorrectiveAnalyticsScreen> createState() => _CorrectiveAnalyticsState();
}

class _CorrectiveAnalyticsState extends State<CorrectiveAnalyticsScreen> {
  int? _period;
  DateTimeRange? _dates;

  static DateTime _day(DateTime value) {
    final myt = value.toUtc().add(const Duration(hours: 8));
    return DateTime(myt.year, myt.month, myt.day);
  }

  Future<DateTimeRange?> _chooseDates(int mode) async {
    final today = _day(DateTime.now());
    final earliest = widget.incidents.fold(today, (first, incident) {
      final day = _day(incident.created);
      return day.isBefore(first) ? day : first;
    });
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime(earliest.year),
      lastDate: today,
      initialDate: today,
      initialDatePickerMode: mode <= -2 && mode >= -3
          ? DatePickerMode.year
          : DatePickerMode.day,
      helpText: switch (mode) {
        -2 => 'Choose a date in the month',
        -3 => 'Choose a date in the year',
        -4 => 'Choose the start date',
        _ => 'Choose the report date',
      },
    );
    if (!mounted || day == null) return null;
    final start = switch (mode) {
      -2 => DateTime(day.year, day.month),
      -3 => DateTime(day.year),
      _ => day,
    };
    final end = switch (mode) {
      -2 => DateTime(day.year, day.month + 1, 0),
      -3 => DateTime(day.year, 12, 31),
      -4 => await showDatePicker(
        context: context,
        firstDate: start,
        lastDate: today,
        initialDate: start,
        helpText: 'Choose the end date',
      ),
      _ => day,
    };
    if (!mounted || end == null) return null;
    return DateTimeRange(start: start, end: end);
  }

  Future<void> _pickPeriod(int mode) async {
    final dates = await _chooseDates(mode);
    if (!mounted || dates == null) return;
    setState(() {
      _period = mode;
      _dates = dates;
    });
  }

  bool _exporting = false;

  Future<void> _configureExport() async {
    const periods = <int, String>{
      0: 'All time',
      30: 'Last 30 days',
      90: 'Last 90 days',
      -1: 'Specific day',
      -2: 'Specific month',
      -3: 'Specific year',
      -4: 'Custom date range',
    };
    var mode = _period ?? 0;
    var dates = _dates;
    final sections = {
      'Key statistics',
      for (final (label, _) in _reportFor(mode, dates).$1.groups) label,
    };
    final selected = {...sections};
    var choosingDates = false;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Download management summary'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<int>(
                  key: ValueKey(mode),
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Report period'),
                  items: [
                    for (final entry in periods.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: choosingDates
                      ? null
                      : (value) async {
                          if (value == null) return;
                          if (value >= 0) {
                            update(() {
                              mode = value;
                              dates = null;
                            });
                            return;
                          }
                          update(() => choosingDates = true);
                          final range = await _chooseDates(value);
                          if (!context.mounted) return;
                          update(() {
                            choosingDates = false;
                            if (range != null) {
                              mode = value;
                              dates = range;
                            }
                          });
                        },
                ),
                if (dates != null)
                  TextButton.icon(
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(_reportFor(mode, dates).$2),
                    onPressed: choosingDates
                        ? null
                        : () async {
                            update(() => choosingDates = true);
                            final range = await _chooseDates(mode);
                            if (!context.mounted) return;
                            update(() {
                              choosingDates = false;
                              if (range != null) dates = range;
                            });
                          },
                  ),
                const SizedBox(height: 12),
                const CorrectiveHeading('Include in the PDF'),
                for (final section in sections)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: selected.contains(section),
                    title: Text(section),
                    onChanged: (checked) => update(() {
                      if (checked == true) {
                        selected.add(section);
                      } else {
                        selected.remove(section);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: selected.isEmpty || choosingDates
                  ? null
                  : () => Navigator.pop(dialog, true),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download PDF'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirm != true) return;
    final (analytics, period) = _reportFor(mode, dates);
    await _export(analytics, period, selected);
  }

  Future<void> _export(
    _Analytics analytics,
    String period,
    Set<String> sections,
  ) async {
    setState(() => _exporting = true);
    try {
      final pdf = pw.Document(title: 'Uni360 corrective maintenance summary');
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          header: (_) =>
              uni360PdfHeader('Campus Operations / Corrective Maintenance'),
          footer: (context) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text('Page ${context.pageNumber}'),
          ),
          build: (_) => [
            pw.Header(level: 0, text: 'Management summary'),
            pw.Text('Reports submitted: $period'),
            pw.Text('Generated ${correctiveTime(DateTime.now())}'),
            pw.SizedBox(height: 12),
            if (sections.contains('Key statistics'))
              pw.Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final metric in analytics.metrics)
                    pw.Container(
                      width: 155,
                      padding: const pw.EdgeInsets.all(8),
                      color: PdfColor.fromInt(0xffe8eef4),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            metric.value,
                            style: pw.TextStyle(
                              fontSize: 16,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.Text(metric.label),
                        ],
                      ),
                    ),
                ],
              ),
            for (final (label, counts) in analytics.groups)
              if (sections.contains(label)) ...[
                pw.Header(level: 1, text: label),
                if (counts.isEmpty) pw.Text('No reports in this period.'),
                for (final entry in counts)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 7),
                    child: pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            entry.key,
                            style: const pw.TextStyle(fontSize: 10),
                          ),
                        ),
                        pw.SizedBox(width: 12),
                        pw.Container(
                          width: 180,
                          height: 10,
                          color: PdfColors.grey200,
                          alignment: pw.Alignment.centerLeft,
                          child: pw.Container(
                            width:
                                180 *
                                entry.value /
                                counts.fold(
                                  1,
                                  (peak, row) => math.max(peak, row.value),
                                ),
                            height: 10,
                            color: PdfColor.fromInt(0xff4f46e5),
                          ),
                        ),
                        pw.SizedBox(width: 10),
                        pw.SizedBox(
                          width: 30,
                          child: pw.Text(
                            '${entry.value}',
                            textAlign: pw.TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
          ],
        ),
      );
      downloadCorrectivePdf('Uni360-corrective-summary.pdf', await pdf.save());
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The summary PDF could not be generated.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  (_Analytics, String) _reportFor(int mode, DateTimeRange? dates) {
    final now = DateTime.now();
    final today = _day(now);
    final days = mode;
    final start =
        dates?.start ??
        (days > 0
            ? DateTime(today.year, today.month, today.day - days + 1)
            : null);
    final end = dates?.end ?? today;
    DateTime midnight(DateTime day) =>
        DateTime.utc(day.year, day.month, day.day, -8);
    final analytics = _Analytics(
      widget.incidents.where((incident) {
        final day = _day(incident.created);
        return !incident.isDemo &&
            (start == null || !day.isBefore(start)) &&
            !day.isAfter(end);
      }).toList(),
      since: start == null ? null : midnight(start),
      until: midnight(end),
      now: now,
    );
    final formatter = MaterialLocalizations.of(context);
    final period = start == null
        ? 'All time'
        : dates == null
        ? 'Last $days days'
        : start == end
        ? formatter.formatMediumDate(start)
        : '${formatter.formatMediumDate(start)} – ${formatter.formatMediumDate(end)}';
    return (analytics, period);
  }

  @override
  Widget build(BuildContext context) {
    final (analytics, period) = _reportFor(_period ?? 0, _dates);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1800),
        child: ListView(
          padding: modernAdminPagePadding(context),
          children: [
            AdminHeading(
              'Corrective analytics',
              subtitle: 'Reports include linked submissions. Open, resolved and overdue totals count individual cases.',
              actions: [
                if (kIsWeb)
                  FilledButton.icon(
                    onPressed: _exporting ? null : _configureExport,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Download management summary'),
                  ),
                IconButton(
                  onPressed: widget.onRefresh,
                  tooltip: 'Refresh analytics',
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Wrap(
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 230,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Report submission period',
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _period ?? 0,
                        isDense: true,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('All time')),
                          DropdownMenuItem(
                            value: 30,
                            child: Text('Last 30 days'),
                          ),
                          DropdownMenuItem(
                            value: 90,
                            child: Text('Last 90 days'),
                          ),
                          DropdownMenuItem(
                            value: -1,
                            child: Text('Specific date'),
                          ),
                          DropdownMenuItem(
                            value: -2,
                            child: Text('Specific month'),
                          ),
                          DropdownMenuItem(
                            value: -3,
                            child: Text('Specific year'),
                          ),
                          DropdownMenuItem(
                            value: -4,
                            child: Text('Custom date range'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          if (value < 0) {
                            _pickPeriod(value);
                          } else {
                            setState(() {
                              _period = value == 0 ? null : value;
                              _dates = null;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ),
                if (_dates != null) Text(period),
              ],
            ),
            correctiveGap(),
            if (analytics.incidents.isEmpty)
              const CorrectiveMessage(
                'No reports are available for the selected period and filters.',
              )
            else ...[
              _MetricCards(analytics.metrics),
              correctiveGap(16),
              _ChartPair(
                left: _MonthlyChart(analytics.months),
                right: _PriorityChart(
                  analytics.priorities,
                  analytics.verifiedCount,
                ),
                leftFlex: 3,
                rightFlex: 2,
              ),
              correctiveGap(16),
              _ChartPair(
                left: _ReportCounts(
                  'Reports by current status',
                  analytics.statuses,
                  color: _statusColor,
                ),
                right: _ReportCounts(
                  'Reports by category',
                  analytics.categories,
                ),
              ),
              correctiveGap(16),
              _ReportCounts('Most reported facilities', analytics.facilities),
              correctiveGap(16),
              _FakeReportSection(
                key: const ValueKey('fake-report-browser-pagination'),
                reports: analytics.flaggedReports,
                total: analytics.incidents.length,
                onOpen: widget.onOpenIncident,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _indigo = ModernAdminPalette.indigo;
const _navy = ModernAdminPalette.ink;
const _blue = ModernAdminPalette.indigoDark;
const _green = ModernAdminPalette.emeraldDark;
const _orange = ModernAdminPalette.amberDark;
const _red = ModernAdminPalette.rose;
const _track = ModernAdminPalette.border;

const _priorityColors = {
  'Low': _indigo,
  'Medium': _orange,
  'High': _red,
  'Critical': Color(0xFF823C76),
};

Color _statusColor(String status) => switch (status) {
  'Resolved' => _green,
  'Awaiting review' ||
  'More information needed' ||
  'Inspection requested' => _orange,
  'Evidence submitted' => _blue,
  'Escalated' || 'Withdrawn' || 'Rejected' => _red,
  _ => _indigo,
};

typedef _Metric = ({String label, String value, IconData icon, Color color});
typedef _MonthCount = ({DateTime month, int reports});

class _MetricCards extends StatelessWidget {
  const _MetricCards(this.metrics);

  final List<_Metric> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      const gap = 12.0;
      final columns = size.maxWidth >= 1050
          ? 6
          : (size.maxWidth >= 550 ? 3 : 2);
      final text = Theme.of(context).textTheme;
      return Column(
        children: [
          for (var start = 0; start < metrics.length; start += columns) ...[
            if (start != 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, metric)
                      in metrics.skip(start).take(columns).indexed) ...[
                    if (index != 0) const SizedBox(width: gap),
                    Expanded(
                      child: CorrectivePanel(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: metric.color.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(7),
                                child: Icon(
                                  metric.icon,
                                  color: metric.color,
                                  size: 17,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              metric.value,
                              style: text.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: _navy,
                              ),
                            ),
                            Text(metric.label, style: text.bodySmall),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _ChartPair extends StatelessWidget {
  const _ChartPair({
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
  });

  final Widget left, right;
  final int leftFlex, rightFlex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => size.maxWidth >= 820
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: leftFlex, child: left),
              const SizedBox(width: 16),
              Expanded(flex: rightFlex, child: right),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 16), right],
          ),
  );
}

class _MonthlyChart extends StatelessWidget {
  const _MonthlyChart(this.months);

  final List<_MonthCount> months;
  static const _shortMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    const plotHeight = 224.0;
    const steps = 4;
    final peak = months.fold(1, (max, month) => math.max(max, month.reports));
    final step = (peak / steps).ceil();
    final ceiling = step * steps;
    final localizations = MaterialLocalizations.of(context);
    final start = localizations.formatMonthYear(months.first.month);
    final end = localizations.formatMonthYear(months.last.month);
    final labelStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: ModernAdminPalette.inkMuted, fontSize: 12);
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CorrectiveHeading('Reports by month'),
          const SizedBox(height: 3),
          Text(start == end ? start : '$start – $end', style: labelStyle),
          const SizedBox(height: 16),
          SizedBox(
            height: plotHeight + 20,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var tick = 0; tick <= steps; tick++)
                  Positioned(
                    top: 10 + plotHeight * (steps - tick) / steps - 8,
                    left: 0,
                    right: 0,
                    height: 16,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 33,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text('${step * tick}', style: labelStyle),
                          ),
                        ),
                        const Expanded(
                          child: Divider(height: 1, color: _track),
                        ),
                      ],
                    ),
                  ),
                Positioned.fill(
                  left: 33,
                  top: 10,
                  bottom: 10,
                  child: CustomPaint(
                    painter: _MonthlyArea(months, ceiling),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final month in months)
                          Expanded(
                            child: Tooltip(
                              message:
                                  '${localizations.formatMonthYear(month.month)}: ${month.reports} ${month.reports == 1 ? 'report' : 'reports'}',
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 33),
            child: LayoutBuilder(
              builder: (context, size) => Row(
                children: [
                  for (final (index, item) in months.indexed)
                    Expanded(
                      child: Text(
                        size.maxWidth / months.length >= 27 || index.isEven
                            ? _shortMonths[item.month.month - 1]
                            : '',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        textAlign: TextAlign.center,
                        style: labelStyle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyArea extends CustomPainter {
  const _MonthlyArea(this.months, this.ceiling);

  final List<_MonthCount> months;
  final int ceiling;

  @override
  void paint(Canvas canvas, Size size) {
    final points = [
      for (final (index, month) in months.indexed)
        Offset(
          size.width * (index + .5) / months.length,
          size.height * (1 - month.reports / ceiling),
        ),
    ];
    if (points.isEmpty || size.isEmpty) return;
    final trend = Path()..addPolygon(points, false);
    final area = Path.from(trend)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _indigo.withValues(alpha: .30),
            _indigo.withValues(alpha: .04),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      trend,
      Paint()
        ..color = _indigo
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5,
    );
    final dot = Paint()..color = _indigo;
    for (final point in points) {
      canvas.drawCircle(point, 3.5, dot);
    }
  }

  @override
  bool shouldRepaint(_MonthlyArea oldDelegate) =>
      ceiling != oldDelegate.ceiling || !listEquals(months, oldDelegate.months);
}

class _PriorityChart extends StatelessWidget {
  const _PriorityChart(this.entries, this.total);

  final List<MapEntry<String, int>> entries;
  final int total;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ring = SizedBox.square(
      dimension: 144,
      child: CustomPaint(
        painter: _PriorityRing(entries.map((entry) => entry.value).toList()),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$total',
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _navy,
                ),
              ),
              Text('Reports', style: text.labelSmall),
            ],
          ),
        ),
      ),
    );
    final legend = Column(
      children: [
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Tooltip(
              message: total == 0
                  ? 'No approved reports'
                  : '${(100 * entry.value / total).round()}% of approved reports',
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _priorityColors[entry.key],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(entry.key)),
                  Text(
                    '${entry.value}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return CorrectivePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CorrectiveHeading('Priority breakdown'),
          const SizedBox(height: 3),
          Text('Approved reports by risk level', style: text.labelSmall),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, size) => size.maxWidth >= 275
                ? ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 216),
                    child: Row(
                      children: [
                        ring,
                        const SizedBox(width: 18),
                        Expanded(child: legend),
                      ],
                    ),
                  )
                : Column(children: [ring, const SizedBox(height: 12), legend]),
          ),
        ],
      ),
    );
  }
}

class _PriorityRing extends CustomPainter {
  const _PriorityRing(this.counts);

  final List<int> counts;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 17.0;
    final arc = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - strokeWidth) / 2,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(arc.center, arc.width / 2, paint..color = _track);
    final total = counts.fold<int>(0, (sum, count) => sum + count);
    final hasMultiple = counts.where((count) => count > 0).length > 1;
    var start = -math.pi / 2;
    for (final (index, count) in counts.indexed) {
      if (count == 0) continue;
      final sweep = 2 * math.pi * count / total;
      final gap = hasMultiple ? math.min(.04, sweep / 3) : 0.0;
      canvas.drawArc(
        arc,
        start + gap / 2,
        sweep - gap,
        false,
        paint..color = _priorityColors[correctiveUrgencies[index]]!,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_PriorityRing oldDelegate) =>
      !listEquals(counts, oldDelegate.counts);
}

class _ReportCounts extends StatelessWidget {
  const _ReportCounts(this.label, this.entries, {this.color});

  final String label;
  final List<MapEntry<String, int>> entries;
  final Color Function(String)? color;

  @override
  Widget build(BuildContext context) => CorrectivePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CorrectiveHeading(label),
        const SizedBox(height: 8),
        for (final (index, entry) in entries.indexed) ...[
          if (index > 0) const Divider(height: 1, color: _track),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                if (color case final statusColor?) ...[
                  Icon(Icons.circle, size: 8, color: statusColor(entry.key)),
                  const SizedBox(width: 9),
                ],
                Expanded(child: Text(entry.key)),
                const SizedBox(width: 8),
                Text(
                  '${entry.value}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _FakeReportSection extends StatefulWidget {
  const _FakeReportSection({
    super.key,
    required this.reports,
    required this.total,
    required this.onOpen,
  });

  final List<CorrectiveIncident> reports;
  final int total;
  final ValueChanged<String> onOpen;

  @override
  State<_FakeReportSection> createState() => _FakeReportSectionState();
}

class _FakeReportSectionState extends State<_FakeReportSection> {
  static const _pageSize = 8;
  String _query = '';
  String? _category, _facility;
  bool _latestFirst = true;
  bool _showReports = false;
  int _page = 0;

  DateTime _flaggedAt(CorrectiveIncident incident) =>
      DateTime.tryParse('${incident.data['fake_report_at']}') ??
      incident.created;

  @override
  Widget build(BuildContext context) {
    final reports = widget.reports;
    final categories = reports.map((report) => report.category).toSet().toList()
      ..sort();
    final facilities = reports.map((report) => report.facility).toSet().toList()
      ..sort();
    final category = categories.contains(_category) ? _category : null;
    final facility = facilities.contains(_facility) ? _facility : null;
    final visible =
        reports
            .where(
              (report) =>
                  (category == null || report.category == category) &&
                  (facility == null || report.facility == facility) &&
                  '${report.reference} ${report.title} ${report.facility} ${report.category}'
                      .toLowerCase()
                      .contains(_query),
            )
            .toList()
          ..sort((a, b) {
            final time = _flaggedAt(a).compareTo(_flaggedAt(b));
            final order = time == 0 ? a.reference.compareTo(b.reference) : time;
            return _latestFirst ? -order : order;
          });
    final rate = widget.total == 0 ? 0.0 : 100 * reports.length / widget.total;
    final lastPage = visible.isEmpty ? 0 : (visible.length - 1) ~/ _pageSize;
    final page = _page.clamp(0, lastPage).toInt();
    final start = page * _pageSize;
    final pageReports = visible.skip(start).take(_pageSize).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        CorrectivePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              CorrectiveHeading('Reports marked as fake · ${reports.length}'),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  CorrectiveBadge(
                    '${reports.length} marked as fake',
                    alert: true,
                  ),
                  CorrectiveBadge(
                    '${widget.total - reports.length} not flagged',
                  ),
                  CorrectiveBadge(
                    '${rate.toStringAsFixed(1)}% of all reports in this period',
                  ),
                ],
              ),
              if (reports.isEmpty)
                const Text('No reports marked as fake in this period'),
              if (reports.isNotEmpty)
                OutlinedButton.icon(
                  icon: Icon(_showReports ? Icons.expand_less : Icons.flag_outlined),
                  label: Text(_showReports ? 'Hide fake reports' : 'Browse fake reports'),
                  onPressed: () => setState(() {
                    _showReports = !_showReports;
                    if (!_showReports) {
                      _query = '';
                      _category = _facility = null;
                      _latestFirst = true;
                      _page = 0;
                    }
                  }),
                ),
            ],
          ),
        ),
        if (reports.isNotEmpty && _showReports)
          CorrectivePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                TextField(
                  onChanged: (value) => setState(() {
                    _query = value.trim().toLowerCase();
                    _page = 0;
                  }),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText:
                        'Search by reference, title, facility or category',
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _filter(
                      'Category',
                      categories,
                      category,
                      (value) => _category = value,
                    ),
                    _filter(
                      'Facility',
                      facilities,
                      facility,
                      (value) => _facility = value,
                    ),
                    SizedBox(
                      width: 210,
                      child: DropdownButtonFormField<bool>(
                        initialValue: _latestFirst,
                        decoration: const InputDecoration(
                          labelText: 'Date flagged',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: true,
                            child: Text('Newest first'),
                          ),
                          DropdownMenuItem(
                            value: false,
                            child: Text('Oldest first'),
                          ),
                        ],
                        onChanged: (value) => setState(() {
                          _latestFirst = value ?? true;
                          _page = 0;
                        }),
                      ),
                    ),
                  ],
                ),
                if (visible.isNotEmpty)
                  Text('${start + 1}–${start + pageReports.length} of ${visible.length} matching fake reports'),
                if (visible.isEmpty)
                  const CorrectiveMessage(
                    'No reports match your search and filters.',
                  ),
                for (final incident in pageReports)
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 2,
                      ),
                      leading: const Icon(Icons.flag_outlined, color: _red),
                      title: Text('${incident.reference} · ${incident.title}'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(incident.facility),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              const CorrectiveBadge('Fake report', alert: true),
                              CorrectiveBadge(incident.category),
                              CorrectiveBadge.status(incident),
                              Text(
                                'Flagged ${correctiveTime(_flaggedAt(incident))}',
                              ),
                            ],
                          ),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.onOpen(incident.id),
                    ),
                  ),
                if (lastPage > 0)
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: page == 0 ? null : () => setState(() => _page = page - 1),
                        child: const Text('Previous'),
                      ),
                      OutlinedButton(
                        onPressed: page == lastPage ? null : () => setState(() => _page = page + 1),
                        child: const Text('Next'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _filter(
    String label,
    List<String> options,
    String? selected,
    ValueChanged<String?> apply,
  ) => SizedBox(
    width: 210,
    child: DropdownButtonFormField<String>(
      key: ValueKey((label, selected)),
      isExpanded: true,
      initialValue: selected ?? '',
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('All')),
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: Text(option, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) => setState(() {
        apply(value == '' ? null : value);
        _page = 0;
      }),
    ),
  );
}

class _Analytics {
  _Analytics(
    this.incidents, {
    required this.since,
    required this.until,
    required this.now,
  });

  final List<CorrectiveIncident> incidents;
  final DateTime? since;
  final DateTime until;
  final DateTime now;

  List<_Metric> get metrics {
    final cases = incidents.where((incident) => incident.status != 'merged');
    final resolved = cases
        .where((incident) => incident.status == 'resolved')
        .toList();
    final timed = resolved
        .where((incident) => incident.resolved != null)
        .toList();
    final minutes = timed.fold<int>(
      0,
      (sum, incident) =>
          sum + incident.resolved!.difference(incident.created).inMinutes,
    );
    final open = cases
        .where((incident) => !incident.closed && !incident.archived)
        .length;
    return [
      (
        label: 'Reports',
        value: '${incidents.length}',
        icon: Icons.list_alt_outlined,
        color: _navy,
      ),
      (
        label: 'Open',
        value: '$open',
        icon: Icons.folder_open_outlined,
        color: _blue,
      ),
      (
        label: 'Resolved',
        value: '${resolved.length}',
        icon: Icons.check_circle_outline,
        color: _green,
      ),
      (
        label: 'Overdue',
        value: '${incidents.where((incident) => incident.overdue).length}',
        icon: Icons.warning_amber_outlined,
        color: _red,
      ),
      (
        label: 'Resolution rate',
        value: cases.isEmpty
            ? '—'
            : '${(resolved.length * 100 / cases.length).round()}%',
        icon: Icons.donut_small_outlined,
        color: _indigo,
      ),
      (
        label: 'Mean resolution time',
        value: resolved.isEmpty
            ? 'No resolved cases'
            : timed.isEmpty
            ? 'No recorded time'
            : '${(minutes / timed.length / 60).toStringAsFixed(1)} h',
        icon: Icons.schedule_outlined,
        color: _orange,
      ),
    ];
  }

  late final flaggedReports = incidents
      .where((incident) => incident.fakeReport)
      .toList();

  List<MapEntry<String, int>> get fakeReports => [
    MapEntry('Marked as fake', flaggedReports.length),
    MapEntry('Not flagged', incidents.length - flaggedReports.length),
  ];

  late final statuses = _counts((incident) => incident.statusLabel);
  late final categories = _counts((incident) => incident.category);
  late final facilities = _counts((incident) => incident.facility)
      .take(8)
      .toList();
  int get verifiedCount =>
      incidents.where((incident) => incident.verifiedPriority).length;
  late final priorities = [
    for (final urgency in correctiveUrgencies)
      MapEntry(
        urgency,
        incidents
            .where(
              (incident) =>
                  incident.verifiedPriority && incident.urgency == urgency,
            )
            .length,
      ),
  ];

  late final List<_MonthCount> months = _monthlyCounts();

  List<_MonthCount> _monthlyCounts() {
    DateTime monthOf(DateTime timestamp) {
      final local = timestamp.toUtc().add(const Duration(hours: 8));
      return DateTime.utc(local.year, local.month);
    }

    final counts = <DateTime, int>{};
    for (final incident in incidents) {
      counts.update(
        monthOf(incident.created),
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final reportedMonths = counts.keys.toList()..sort();
    final cutoff = since;
    final last = cutoff != null || reportedMonths.isEmpty
        ? monthOf(until)
        : reportedMonths.last;
    final DateTime first;
    if (cutoff != null || reportedMonths.isEmpty) {
      first = monthOf(cutoff ?? now);
    } else {
      final earliest = reportedMonths.first;
      final span =
          (last.year - earliest.year) * 12 + last.month - earliest.month + 1;
      first = DateTime.utc(last.year, last.month - span.clamp(6, 12) + 1);
    }
    return [
      for (
        var month = first;
        !month.isAfter(last);
        month = DateTime.utc(month.year, month.month + 1)
      )
        (month: month, reports: counts[month] ?? 0),
    ];
  }

  List<(String, List<MapEntry<String, int>>)> get groups => [
    ('Status', statuses),
    ('Priority', priorities),
    ('Categories', categories),
    ('Most reported facilities', facilities),
    ('Reports marked as fake', fakeReports),
    (
      'Recent monthly submissions',
      [
        for (final item in months)
          MapEntry(
            '${item.month.year}-${item.month.month.toString().padLeft(2, '0')}',
            item.reports,
          ),
      ],
    ),
  ];

  List<MapEntry<String, int>> _counts(
    String Function(CorrectiveIncident) field,
  ) {
    final counts = <String, int>{};
    for (final incident in incidents) {
      counts.update(field(incident), (count) => count + 1, ifAbsent: () => 1);
    }
    return counts.entries.toList()..sort((a, b) {
      final difference = b.value.compareTo(a.value);
      return difference == 0 ? a.key.compareTo(b.key) : difference;
    });
  }
}
