import 'package:ebiblioteka_api/ebiblioteka_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../ui/api_image.dart';
import '../ui/dialogs.dart';
import '../ui/paged_list_view.dart';
import '../ui/remote_picker.dart';

class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key});

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  final _listKey = GlobalKey<PagedListViewState<Loan>>();
  String? _filter;
  DateTime? _dueTo;

  Future<void> _pickDueTo() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueTo ?? today,
      firstDate: DateTime(2020),
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Rok povrata do',
    );
    if (picked != null) _setDueTo(picked);
  }

  void _setDueTo(DateTime? value) {
    setState(() => _dueTo = value);
    _listKey.currentState?.load(page: 1);
  }

  Future<void> _issue() async {
    // Forma se ne otvara dok nisu ispunjeni preduslovi: moraju postojati i knjige i članovi.
    final api = context.read<AppState>().api;
    try {
      final books = await api.books(pageSize: 1);
      final members = await api.members(pageSize: 1);
      if (books.totalCount == 0 || members.totalCount == 0) {
        if (mounted) {
          showMessage(
            context,
            books.totalCount == 0
                ? 'Izdavanje nije moguće jer u sistemu nema knjiga. Prvo dodajte knjigu.'
                : 'Izdavanje nije moguće jer u sistemu nema članova. Članovi se registruju u mobilnoj aplikaciji.',
            error: true,
          );
        }
        return;
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return;
    }
    if (!mounted) return;

    final issued = await showDialog<bool>(context: context, builder: (_) => const IssueLoanDialog());
    if (issued == true) {
      _listKey.currentState?.reload();
    }
  }

  // Panel povrata ispod tabele: odabrana posudba i pregled obračuna (rok, datum povrata, kašnjenje, zakasnina).
  Loan? _returning;
  ReturnPreview? _preview;
  bool _returnBusy = false;

  Future<void> _openReturn(Loan loan) async {
    final api = context.read<AppState>().api;
    try {
      final preview = await api.returnPreview(loan.id);
      if (!mounted) return;
      setState(() {
        _returning = loan;
        _preview = preview;
      });
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  void _closeReturn() => setState(() {
        _returning = null;
        _preview = null;
      });

  Future<void> _confirmReturn() async {
    final loan = _returning!;
    final preview = _preview!;
    final ok = await confirm(
      context,
      title: 'Potvrda povrata',
      message: 'Evidentirati povrat knjige "${loan.bookTitle}" (${loan.userFullName})?'
          '${preview.daysLate == 0 ? '' : ' Bit će obračunata zakasnina od ${formatKm(preview.fineAmountKm)}.'}',
      confirmText: 'Evidentiraj povrat',
    );
    if (!ok || !mounted) return;

    setState(() => _returnBusy = true);
    try {
      final returned = await context.read<AppState>().api.returnLoan(loan.id);
      if (!mounted) return;
      showMessage(
        context,
        returned.fineId == null
            ? 'Povrat knjige "${loan.bookTitle}" je evidentiran.'
            : 'Povrat knjige "${loan.bookTitle}" je evidentiran, obračunata je zakasnina.',
      );
      _closeReturn();
      _listKey.currentState?.reload();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _returnBusy = false);
    }
  }

  Widget? _returnPanel() {
    final loan = _returning;
    final preview = _preview;
    if (loan == null || preview == null) return null;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      key: const ValueKey('return-panel'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Povrat knjige – ${loan.bookTitle} (${loan.userFullName})',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 24, children: [
          Text('Rok povrata: ${formatDate(preview.dueDate)}'),
          Text('Datum povrata: ${formatDate(preview.returnDate)}'),
          Text('Kašnjenje: ${preview.daysLate} dana'),
          Text(
            'Zakasnina: ${formatKm(preview.fineAmountKm)}',
            style: preview.daysLate > 0 ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600) : null,
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          FilledButton(onPressed: _returnBusy ? null : _confirmReturn, child: const Text('Potvrdi povrat')),
          const SizedBox(width: 8),
          TextButton(onPressed: _returnBusy ? null : _closeReturn, child: const Text('Odustani')),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AppState>().api;
    final scheme = Theme.of(context).colorScheme;

    return PagedListView<Loan>(
      key: _listKey,
      searchHint: 'Knjiga, član ili broj karte',
      leading: [
        SizedBox(
          width: 170,
          child: DropdownButtonFormField<String?>(
            initialValue: _filter,
            decoration: const InputDecoration(labelText: 'Prikaz', border: OutlineInputBorder(), isDense: true),
            items: const [
              DropdownMenuItem<String?>(value: null, child: Text('Sve')),
              DropdownMenuItem<String?>(value: 'Active', child: Text('Aktivne')),
              DropdownMenuItem<String?>(value: 'Overdue', child: Text('Kasne')),
              DropdownMenuItem<String?>(value: 'Returned', child: Text('Vraćene')),
            ],
            onChanged: (v) {
              setState(() => _filter = v);
              _listKey.currentState?.load(page: 1);
            },
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('loan-due-filter'),
          onPressed: _pickDueTo,
          icon: const Icon(Icons.event),
          label: Text(_dueTo == null ? 'Rok povrata do' : 'Rok do ${formatDate(_dueTo)}'),
        ),
        if (_dueTo != null)
          IconButton(
            key: const ValueKey('loan-due-clear'),
            tooltip: 'Ukloni filter roka',
            onPressed: () => _setDueTo(null),
            icon: const Icon(Icons.clear),
          ),
      ],
      trailing: [
        FilledButton.icon(onPressed: _issue, icon: const Icon(Icons.add), label: const Text('Izdaj knjigu')),
      ],
      footer: _returnPanel(),
      columns: const ['', 'Knjiga', 'Član', 'Posuđeno', 'Rok povrata', 'Vraćeno', 'Status', ''],
      fetch: (page, search) => api.loans(page: page, search: search, filter: _filter, dueTo: _dueTo),
      rowBuilder: (loan, reload) => DataRow(cells: [
        DataCell(ApiImage(url: loan.bookHasCover ? api.bookCoverUrl(loan.bookId) : null, width: 30, height: 42)),
        DataCell(SizedBox(width: 200, child: Text(loan.bookTitle, overflow: TextOverflow.ellipsis))),
        DataCell(Text('${loan.userFullName}\n${loan.membershipNumber}', style: Theme.of(context).textTheme.bodySmall)),
        DataCell(Text(formatDate(loan.loanDate))),
        DataCell(Text(formatDate(loan.dueDate))),
        DataCell(Text(formatDate(loan.returnDate))),
        DataCell(loan.isOverdue
            ? Text('Kasni ${loan.daysOverdue} d.', style: TextStyle(color: scheme.error, fontWeight: FontWeight.bold))
            : Text(Labels.loanStatus(loan.status))),
        DataCell(loan.isActive
            ? TextButton(onPressed: () => _openReturn(loan), child: const Text('Povrat'))
            : const SizedBox.shrink()),
      ]),
    );
  }
}

/// Izdavanje knjige: preuzimanje potvrđene rezervacije ili direktno izdavanje članu na šalteru.
class IssueLoanDialog extends StatefulWidget {
  const IssueLoanDialog({super.key, this.reservationId});

  /// Potvrđena rezervacija koja je unaprijed odabrana (akcija "Preuzeto" u rezervacijama).
  final int? reservationId;

  @override
  State<IssueLoanDialog> createState() => _IssueLoanDialogState();
}

class _IssueLoanDialogState extends State<IssueLoanDialog> with SingleTickerProviderStateMixin {
  static const _loanDays = 14;

  late final _tabs = TabController(length: 2, vsync: this);

  List<Reservation> _confirmed = [];
  int? _reservationId;
  IssueCheck? _reservationCheck;
  Member? _member;
  BookItem? _book;
  IssueCheck? _check;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  LibraryApi get _api => context.read<AppState>().api;

  @override
  void initState() {
    super.initState();
    _loadConfirmed();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadConfirmed() async {
    try {
      final page = await _api.reservations(status: 'Confirmed', pageSize: 50);
      if (mounted) {
        setState(() {
          _confirmed = page.items;
          _loading = false;
        });
        if (widget.reservationId != null) await _selectReservation(widget.reservationId);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  bool get _canSubmit => _tabs.index == 0
      ? _reservationId != null && _reservationCheck?.canIssue == true
      : (_member != null && _book != null && _check?.canIssue == true);

  /// Odabir rezervacije odmah pokreće provjeru pravila za tog člana i knjigu.
  Future<void> _selectReservation(int? id) async {
    final reservation = _confirmed.where((r) => r.id == id).firstOrNull;
    setState(() {
      _reservationId = reservation?.id;
      _reservationCheck = null;
    });
    if (reservation == null) return;

    try {
      final check = await _api.issueCheck(reservation.userId, reservation.bookId);
      if (mounted && _reservationId == id) setState(() => _reservationCheck = check);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Provjera pravila za odabranog člana i knjigu: prikazuje se prije snimanja.
  Future<void> _runCheck() async {
    setState(() => _check = null);
    final member = _member;
    final book = _book;
    if (member == null || book == null) return;

    try {
      final check = await _api.issueCheck(member.id, book.id);
      if (mounted && _member?.id == member.id && _book?.id == book.id) setState(() => _check = check);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_tabs.index == 0) {
        await _api.issueLoan(reservationId: _reservationId);
      } else {
        await _api.issueLoan(userId: _member!.id, bookId: _book!.id);
      }
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: DialogTitle('Izdavanje knjige'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: Column(children: [
          TabBar(
            controller: _tabs,
            onTap: (_) => setState(() => _error = null),
            tabs: const [Tab(text: 'Iz rezervacije'), Tab(text: 'Direktno na šalteru')],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [_fromReservation(), _direct()],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Datum izdavanja: ${formatDate(DateTime.now())}  ·  '
              'Rok povrata: ${formatDate(DateTime.now().add(const Duration(days: _loanDays)))} ($_loanDays dana)',
              key: const ValueKey('issue-dates'),
            ),
          ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Otkaži')),
        ListenableBuilder(
          listenable: _tabs,
          builder: (context, _) => FilledButton(
            onPressed: _saving || !_canSubmit ? null : _submit,
            child: const Text('Izdaj'),
          ),
        ),
      ],
    );
  }

  Widget _fromReservation() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_confirmed.isEmpty) return const Center(child: Text('Nema potvrđenih rezervacija za preuzimanje.'));

    return RadioGroup<int>(
      groupValue: _reservationId,
      onChanged: _selectReservation,
      child: ListView(children: [
        // Provjera pravila za odabranu rezervaciju prikazuje se na vrhu, prije snimanja.
        if (_reservationCheck != null) _checkPanel(_reservationCheck!),
        for (final r in _confirmed)
          RadioListTile<int>(
            value: r.id,
            secondary: ApiImage(url: r.bookHasCover ? _api.bookCoverUrl(r.bookId) : null, width: 30, height: 42),
            title: Text(r.bookTitle),
            subtitle: Text('${r.userFullName} (${r.membershipNumber}) · preuzimanje do ${formatDate(r.pickupDeadline)}'),
          ),
      ]),
    );
  }

  Widget _checkPanel(IssueCheck check) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      key: const ValueKey('issue-check'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Provjera pravila', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Text('Aktivne posudbe člana: ${check.activeLoans} od ${check.maxActiveLoans}'),
          Text('Neplaćene zakasnine: ${check.unpaidFines}'),
          Text('Slobodnih primjeraka: ${check.availableCopies}'),
          if (check.hasConfirmedReservation)
            const Text('Izdavanje se veže za potvrđenu rezervaciju člana, koja postaje završena.'),
          const SizedBox(height: 6),
          if (check.canIssue)
            const Text('Sva pravila su ispunjena.', style: TextStyle(fontWeight: FontWeight.w600))
          else
            for (final problem in check.problems) Text(problem, style: TextStyle(color: scheme.error)),
        ]),
      ),
    );
  }

  Widget _direct() {
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        if (_member != null)
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(_member!.fullName),
            subtitle: Text(_member!.membershipNumber),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _member = null);
                _runCheck();
              },
            ),
          )
        else
          RemotePicker<Member>(
            label: 'Član',
            hint: 'Ime, prezime ili broj karte',
            search: (text) async => (await _api.members(search: text, pageSize: 10)).items,
            display: (m) => '${m.fullName} (${m.membershipNumber})',
            onSelected: (m) {
              setState(() => _member = m);
              _runCheck();
            },
          ),
        const SizedBox(height: 16),
        if (_book != null)
          ListTile(
            leading: ApiImage(url: _book!.hasCover ? _api.bookCoverUrl(_book!.id) : null, width: 30, height: 42),
            title: Text(_book!.title),
            subtitle: Text('Dostupno: ${_book!.availableCopies} od ${_book!.totalCopies}'),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _book = null);
                _runCheck();
              },
            ),
          )
        else
          RemotePicker<BookItem>(
            label: 'Knjiga',
            hint: 'Naslov ili autor',
            search: (text) async => (await _api.books(search: text, pageSize: 10)).items,
            display: (b) => '${b.title} (dostupno: ${b.availableCopies})',
            onSelected: (b) {
              setState(() => _book = b);
              _runCheck();
            },
          ),
        const SizedBox(height: 12),
        if (_check != null) _checkPanel(_check!),
      ]),
    );
  }
}
