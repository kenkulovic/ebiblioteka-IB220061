import 'package:ebiblioteka_api/ebiblioteka_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../ui/api_image.dart';
import '../ui/dialogs.dart';
import '../ui/paged_list_view.dart';

class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _listKey = GlobalKey<PagedListViewState<Member>>();
  bool? _blocked;
  int? _cityId;
  List<City> _cities = [];

  @override
  void initState() {
    super.initState();
    _loadCities();
  }

  Future<void> _loadCities() async {
    try {
      final page = await context.read<AppState>().api.cities(pageSize: 50);
      if (mounted) setState(() => _cities = page.items);
    } on ApiException {
      // Bez liste gradova filter jednostavno nije dostupan.
    }
  }

  // Detalji člana; blokiranje i aktiviranje su u detaljima, pa se lista osvježava nakon zatvaranja.
  Future<void> _details(Member member) async {
    await showDialog<void>(context: context, builder: (_) => _MemberDetailsDialog(member: member));
    _listKey.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AppState>().api;

    return PagedListView<Member>(
      key: _listKey,
      searchHint: 'Ime, broj karte, korisničko ime ili e-mail',
      leading: [
        SizedBox(
          width: 170,
          child: DropdownButtonFormField<bool?>(
            initialValue: _blocked,
            decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder(), isDense: true),
            items: const [
              DropdownMenuItem<bool?>(value: null, child: Text('Svi')),
              DropdownMenuItem<bool?>(value: false, child: Text('Aktivni')),
              DropdownMenuItem<bool?>(value: true, child: Text('Blokirani')),
            ],
            onChanged: (v) {
              setState(() => _blocked = v);
              _listKey.currentState?.load(page: 1);
            },
          ),
        ),
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<int?>(
            key: const ValueKey('member-city'),
            initialValue: _cityId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Grad', border: OutlineInputBorder(), isDense: true),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Svi gradovi')),
              for (final c in _cities) DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) {
              setState(() => _cityId = v);
              _listKey.currentState?.load(page: 1);
            },
          ),
        ),
      ],
      columns: const ['', 'Član', 'Broj karte', 'Grad', 'Posudbe', 'Rezerv.', 'Neplaćeno', 'Status', ''],
      fetch: (page, search) => api.members(page: page, search: search, isBlocked: _blocked, cityId: _cityId),
      rowBuilder: (m, reload) => DataRow(cells: [
        DataCell(ApiImage(
          url: m.hasProfileImage ? api.memberImageUrl(m.id) : null,
          width: 36,
          height: 36,
          icon: Icons.person,
        )),
        DataCell(TextButton(onPressed: () => _details(m), child: Text(m.fullName))),
        DataCell(Text(m.membershipNumber)),
        DataCell(Text(m.cityName)),
        DataCell(Text('${m.activeLoans}')),
        DataCell(Text('${m.openReservations}')),
        DataCell(Text(m.unpaidFines > 0 ? '${m.unpaidFines}' : '—',
            style: m.unpaidFines > 0 ? TextStyle(color: Theme.of(context).colorScheme.error) : null)),
        DataCell(m.isBlocked
            ? Tooltip(
                message: m.blockReason ?? '',
                child: Text('Blokiran', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              )
            : const Text('Aktivan')),
        DataCell(TextButton(
          key: ValueKey('member-details-${m.id}'),
          onPressed: () => _details(m),
          child: const Text('Detalji'),
        )),
      ]),
    );
  }
}


/// Detalji člana: lični podaci, blokiranje / aktiviranje i historija (posudbe, rezervacije, zakasnine).
class _MemberDetailsDialog extends StatefulWidget {
  const _MemberDetailsDialog({required this.member});

  final Member member;

  @override
  State<_MemberDetailsDialog> createState() => _MemberDetailsDialogState();
}

class _MemberDetailsDialogState extends State<_MemberDetailsDialog> {
  static const _maxLoans = 3;

  late Member member = widget.member;

  LibraryApi get _api => context.read<AppState>().api;

  Future<void> _block() async {
    final reason = await askReason(
      context,
      title: 'Blokiranje člana',
      description: '${member.fullName} (${member.membershipNumber}) neće moći rezervisati ni posuđivati knjige. '
          'Već izdate posudbe ostaju aktivne.',
      hint: 'Razlog blokiranja',
      minLength: 10,
      confirmText: 'Blokiraj',
    );
    if (reason == null || !mounted) return;

    try {
      final updated = await _api.blockMember(member.id, reason);
      if (!mounted) return;
      setState(() => member = updated);
      showMessage(context, 'Član ${member.fullName} je blokiran.');
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _activate() async {
    final yes = await confirm(
      context,
      title: 'Aktiviranje člana',
      message: 'Ponovo aktivirati člana ${member.fullName}?',
      confirmText: 'Aktiviraj',
    );
    if (!yes || !mounted) return;

    try {
      final updated = await _api.unblockMember(member.id);
      if (!mounted) return;
      setState(() => member = updated);
      showMessage(context, 'Član ${member.fullName} je ponovo aktivan.');
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const DialogTitle('Detalji člana'),
      content: SizedBox(
        width: 680,
        height: 540,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ApiImage(
              url: member.hasProfileImage ? api.memberImageUrl(member.id) : null,
              width: 90,
              height: 90,
              icon: Icons.person,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(member.fullName, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text('${member.cityName}  ·  član od ${formatDate(member.createdAt)}  ·  '
                    'broj karte ${member.membershipNumber}'),
                Text('${member.email}  ·  ${member.phoneNumber ?? 'bez telefona'}'),
                const SizedBox(height: 4),
                Text(
                  member.isBlocked
                      ? 'Status: Blokiran (${member.blockReason ?? ''})'
                      : 'Status: Aktivan  ·  Aktivne posudbe: ${member.activeLoans} od $_maxLoans',
                  key: const ValueKey('member-status'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: member.isBlocked ? scheme.error : Colors.green.shade700,
                  ),
                ),
              ]),
            ),
            member.isBlocked
                ? OutlinedButton(
                    key: const ValueKey('member-activate'),
                    onPressed: _activate,
                    child: const Text('Aktiviraj člana'),
                  )
                : OutlinedButton(
                    key: const ValueKey('member-block'),
                    onPressed: _block,
                    child: const Text('Blokiraj člana'),
                  ),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: DefaultTabController(
              length: 3,
              child: Column(children: [
                const TabBar(tabs: [Tab(text: 'Posudbe'), Tab(text: 'Rezervacije'), Tab(text: 'Zakasnine')]),
                Expanded(
                  child: TabBarView(children: [
                    _HistoryList<Loan>(
                      load: (search, page) => api.loans(userId: member.id, search: search, page: page, pageSize: 20),
                      line: (l) => ListTile(
                        dense: true,
                        leading: ApiImage(url: l.bookHasCover ? api.bookCoverUrl(l.bookId) : null, width: 30, height: 42),
                        title: Text(l.bookTitle),
                        subtitle: Text('Posuđeno ${formatDate(l.loanDate)}, rok ${formatDate(l.dueDate)}'
                            '${l.returnDate == null ? '' : ', vraćeno ${formatDate(l.returnDate)}'}'),
                        trailing: Text(Labels.loanStatus(l.status, overdue: l.isOverdue)),
                      ),
                    ),
                    _HistoryList<Reservation>(
                      load: (search, page) =>
                          api.reservations(userId: member.id, search: search, page: page, pageSize: 20),
                      line: (r) => ListTile(
                        dense: true,
                        leading: ApiImage(url: r.bookHasCover ? api.bookCoverUrl(r.bookId) : null, width: 30, height: 42),
                        title: Text(r.bookTitle),
                        subtitle: Text('Rezervisano ${formatDate(r.createdAt)}'),
                        trailing: Text(Labels.reservationStatus(r.status)),
                      ),
                    ),
                    _HistoryList<Fine>(
                      load: (search, page) => api.fines(userId: member.id, search: search, page: page, pageSize: 20),
                      line: (f) => ListTile(
                        dense: true,
                        leading: ApiImage(url: f.bookHasCover ? api.bookCoverUrl(f.bookId) : null, width: 30, height: 42),
                        title: Text(f.bookTitle),
                        subtitle: Text('${f.daysLate} d. kašnjenja, ${formatKm(f.amount)}'),
                        trailing: Text(Labels.fineStatus(f.status)),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Zatvori'))],
    );
  }
}

/// Historija člana po stranicama: pretraga po naslovu i dugme "Učitaj još" za sljedeću stranicu.
class _HistoryList<T> extends StatefulWidget {
  const _HistoryList({required this.load, required this.line});

  final Future<PagedResult<T>> Function(String search, int page) load;
  final Widget Function(T item) line;

  @override
  State<_HistoryList<T>> createState() => _HistoryListState<T>();
}

class _HistoryListState<T> extends State<_HistoryList<T>> {
  final List<T> _items = [];
  String _search = '';
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  String? _error;

  bool get _hasMore => _items.length < _total;

  @override
  void initState() {
    super.initState();
    _loadNext();
  }

  void _searchFor(String text) {
    setState(() {
      _search = text.trim();
      _items.clear();
      _page = 0;
      _total = 0;
    });
    _loadNext();
  }

  Future<void> _loadNext() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.load(_search, _page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _total = result.totalCount;
        _page++;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: TextField(
          key: const ValueKey('history-search'),
          decoration: const InputDecoration(
            hintText: 'Pretraga po naslovu knjige (Enter)',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: _searchFor,
        ),
      ),
      Expanded(
        child: _error != null && _items.isEmpty
            ? Center(child: Text(_error!))
            : _items.isEmpty
                ? Center(child: _loading ? const CircularProgressIndicator() : const Text('Nema zapisa.'))
                : ListView(children: [
                    for (final item in _items) widget.line(item),
                    if (_hasMore)
                      Center(
                        child: _loading
                            ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())
                            : TextButton(
                                key: const ValueKey('history-more'),
                                onPressed: _loadNext,
                                child: Text('Učitaj još (${_items.length} od $_total)'),
                              ),
                      ),
                  ]),
      ),
    ]);
  }
}
