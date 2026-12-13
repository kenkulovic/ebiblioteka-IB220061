import 'dart:typed_data';

import 'package:ebiblioteka_api/ebiblioteka_api.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../ui/dialogs.dart';

/// Dva izvještaja, svaki sa svojim periodom i filterom, pregledom zbirnih podataka i izvozom u PDF.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _loansKey = GlobalKey<_ReportSectionState<LoanReport>>();
  final _finesKey = GlobalKey<_ReportSectionState<FineReport>>();

  int? _categoryId;
  String? _status;
  List<Lookup> _categories = [];

  LibraryApi get _api => context.read<AppState>().api;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final page = await _api.lookups('categories', pageSize: 50);
      if (mounted) setState(() => _categories = page.items);
    } on ApiException {
      // Bez liste kategorija izvještaj i dalje radi za sve kategorije.
    }
  }

  Widget _bold(String text) => Text(text, style: Theme.of(context).textTheme.labelLarge);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _ReportSection<LoanReport>(
          key: _loansKey,
          title: 'Izvještaj o posudbama',
          fileName: 'izvjestaj-posudbe',
          filter: DropdownButtonFormField<int?>(
            key: const ValueKey('report-category'),
            initialValue: _categoryId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Kategorija', border: OutlineInputBorder(), isDense: true),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Sve kategorije')),
              for (final c in _categories) DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) {
              setState(() => _categoryId = v);
              _loansKey.currentState?.reload();
            },
          ),
          load: (from, to) => _api.loanReport(from, to, categoryId: _categoryId),
          pdf: (from, to) => _api.loanReportPdf(from, to, categoryId: _categoryId),
          summary: (r) => [
            _Row('Ukupno posudbi', '${r.totalLoans}'),
            _Row('Vraćeno', '${r.returned}'),
            _Row('Još aktivno', '${r.active}'),
            _Row('Od toga kasni', '${r.overdueNow}'),
            _Row('Prosječno trajanje (dana)', r.averageLoanDays?.toStringAsFixed(1).replaceAll('.', ',') ?? '—'),
            if (r.byCategory.isNotEmpty) ...[
              const SizedBox(height: 8),
              _bold('Posudbe po kategorijama'),
              for (final c in r.byCategory) Text('${c.name}: ${c.count}'),
            ],
            if (r.topBooks.isNotEmpty) ...[
              const SizedBox(height: 8),
              _bold('10 najposuđivanijih knjiga (posudbi, prosječna ocjena)'),
              for (final b in r.topBooks)
                Text('${b.name}: ${b.count}, ${b.averageRating?.toStringAsFixed(1).replaceAll('.', ',') ?? '—'}'),
            ],
          ],
        ),
        const SizedBox(height: 24),
        _ReportSection<FineReport>(
          key: _finesKey,
          title: 'Izvještaj o zakasninama',
          fileName: 'izvjestaj-zakasnine',
          filter: DropdownButtonFormField<String?>(
            key: const ValueKey('report-status'),
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status zakasnine', border: OutlineInputBorder(), isDense: true),
            items: const [
              DropdownMenuItem<String?>(value: null, child: Text('Sve')),
              DropdownMenuItem<String?>(value: 'Unpaid', child: Text('Neplaćene')),
              DropdownMenuItem<String?>(value: 'Paid', child: Text('Plaćene')),
              DropdownMenuItem<String?>(value: 'Cancelled', child: Text('Stornirane')),
            ],
            onChanged: (v) {
              setState(() => _status = v);
              _finesKey.currentState?.reload();
            },
          ),
          load: (from, to) => _api.fineReport(from, to, status: _status),
          pdf: (from, to) => _api.fineReportPdf(from, to, status: _status),
          summary: (r) => [
            _Row('Ukupno zakasnina (obračunato)', '${r.totalFines} (${formatKm(r.totalAmountKm)})'),
            _Row('Neplaćene', '${r.unpaid.count} (${formatKm(r.unpaid.amountKm)})'),
            _Row('Plaćene', '${r.paid.count} (${formatKm(r.paid.amountKm)})'),
            _Row('Stornirane', '${r.cancelled.count} (${formatKm(r.cancelled.amountKm)})'),
            _Row('Naplaćeno putem PayPal-a', formatKm(r.paidPayPalKm)),
            _Row('Naplaćeno na šalteru', formatKm(r.paidCounterKm)),
            _Row('Vraćene uplate', '${r.refundedCount} (${formatEur(r.refundedEur)})'),
            _Row('Prosječno kašnjenje (dana)', r.averageDaysLate?.toStringAsFixed(1).replaceAll('.', ',') ?? '—'),
            if (r.members.isNotEmpty) ...[
              const SizedBox(height: 8),
              _bold('Članovi sa zakasninama (broj, ukupno, neplaćeno)'),
              for (final m in r.members.take(10))
                Text('${m.member}: ${m.count}, ${formatKm(m.totalKm)}, ${formatKm(m.unpaidKm)}'),
              if (r.members.length > 10) Text('... i još ${r.members.length - 10} (kompletna lista je u PDF-u)'),
            ],
          ],
        ),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        SizedBox(width: 260, child: Text(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// Jedan izvještaj: period (od–do), filter, pregled, preuzimanje PDF-a i ispis.
class _ReportSection<T> extends StatefulWidget {
  const _ReportSection({
    super.key,
    required this.title,
    required this.fileName,
    required this.filter,
    required this.load,
    required this.pdf,
    required this.summary,
  });

  final String title;
  final String fileName;
  final Widget filter;
  final Future<T> Function(DateTime from, DateTime to) load;
  final Future<Uint8List> Function(DateTime from, DateTime to) pdf;
  final List<Widget> Function(T report) summary;

  @override
  State<_ReportSection<T>> createState() => _ReportSectionState<T>();
}

class _ReportSectionState<T> extends State<_ReportSection<T>> {
  late DateTime _from;
  late DateTime _to;
  T? _report;
  String? _error;
  bool _loading = false;

  bool get _validPeriod => !_to.isBefore(_from);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _to = DateTime(now.year, now.month, now.day);
    _from = _to.subtract(const Duration(days: 29));
    WidgetsBinding.instance.addPostFrameCallback((_) => reload());
  }

  Future<void> reload() async {
    if (!_validPeriod) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await widget.load(_from, _to);
      if (mounted) setState(() => _report = report);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pick(bool from) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: from ? 'Od datuma' : 'Do datuma',
    );
    if (picked == null) return;
    setState(() => from ? _from = picked : _to = picked);
    await reload();
  }

  Future<void> _export() async {
    try {
      final bytes = await widget.pdf(_from, _to);
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Sačuvaj izvještaj',
        fileName: '${widget.fileName}-${_stamp(_from)}-${_stamp(_to)}.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      if (saved == null || !mounted) return;
      showMessage(context, 'Izvještaj je sačuvan: ${saved.toFilePath()}');
      await launchUrl(saved);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  /// Ispis: isti PDF sa servera ide u sistemski dijalog za štampanje (izbor štampača, broja kopija...).
  Future<void> _print() async {
    try {
      final bytes = await widget.pdf(_from, _to);
      await Printing.layoutPdf(
        name: '${widget.fileName}-${_stamp(_from)}-${_stamp(_to)}',
        onLayout: (_) async => bytes,
      );
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  String _stamp(DateTime d) => '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  Widget _dateField(String label, DateTime value, bool from) => SizedBox(
        width: 170,
        child: InkWell(
          key: ValueKey('${widget.fileName}-${from ? 'from' : 'to'}'),
          onTap: () => _pick(from),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: const Icon(Icons.calendar_month, size: 20),
            ),
            child: Text(formatDate(value)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final report = _report;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _dateField('Od datuma', _from, true),
        const SizedBox(width: 12),
        _dateField('Do datuma', _to, false),
        const SizedBox(width: 12),
        SizedBox(width: 220, child: widget.filter),
        const SizedBox(width: 12),
        FilledButton.icon(
          onPressed: _validPeriod && !_loading ? _export : null,
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('Generiši PDF'),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          key: ValueKey('${widget.fileName}-print'),
          onPressed: _validPeriod && !_loading ? _print : null,
          icon: const Icon(Icons.print),
          label: const Text('Ispiši'),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(left: 16, top: 8),
            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ]),
      if (!_validPeriod)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Datum „Do“ ne može biti prije datuma „Od“.', style: TextStyle(color: scheme.error)),
        ),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: TextStyle(color: scheme.error))),
      const SizedBox(height: 10),
      if (report != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Pregled', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            ...widget.summary(report),
          ]),
        ),
    ]);
  }
}
