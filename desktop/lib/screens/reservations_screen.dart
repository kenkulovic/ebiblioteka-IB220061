import 'package:ebiblioteka_api/ebiblioteka_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../ui/api_image.dart';
import '../ui/dialogs.dart';
import '../ui/paged_list_view.dart';
import 'loans_screen.dart';

class ReservationsScreen extends StatefulWidget {
  const ReservationsScreen({super.key});

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen> {
  final _listKey = GlobalKey<PagedListViewState<Reservation>>();
  String? _status;

  LibraryApi get _api => context.read<AppState>().api;

  Future<void> _confirm(Reservation r) async {
    final ok = await runAction(context, () => _api.confirmReservation(r.id),
        success: 'Rezervacija je potvrđena. Član ima 3 dana za preuzimanje.');
    if (ok) _listKey.currentState?.reload();
  }

  static const _minReason = 10;

  // Paneli ispod tabele: razlog odbijanja / otkazivanja i historija statusa odabrane rezervacije.
  final _reason = TextEditingController();
  Reservation? _cancelling;
  Reservation? _selected;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _cancel(Reservation r) => setState(() {
        _cancelling = r;
        _reason.clear();
      });

  void _closeCancel() => setState(() => _cancelling = null);

  Future<void> _submitCancel() async {
    final r = _cancelling!;
    final rejecting = r.status == 'Pending';
    final yes = await confirm(
      context,
      title: rejecting ? 'Odbijanje zahtjeva' : 'Otkazivanje rezervacije',
      message: '${rejecting ? 'Odbiti zahtjev' : 'Otkazati rezervaciju'} za "${r.bookTitle}" (${r.userFullName})? '
          'Član dobija notifikaciju i e-mail s razlogom.',
      confirmText: rejecting ? 'Odbij' : 'Otkaži rezervaciju',
    );
    if (!yes || !mounted) return;

    setState(() => _busy = true);
    final ok = await runAction(context, () => _api.cancelReservation(r.id, reason: _reason.text.trim()),
        success: rejecting ? 'Zahtjev je odbijen, član je obaviješten.' : 'Rezervacija je otkazana, član je obaviješten.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;

    _closeCancel();
    _listKey.currentState?.reload();
    if (_selected?.id == r.id) await _select(r);
  }

  Future<void> _select(Reservation r) async {
    try {
      final details = await _api.reservation(r.id);
      if (mounted) setState(() => _selected = details);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Widget _panel({required Key key, required String title, required List<Widget> children}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: key,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        ...children,
      ]),
    );
  }

  Widget? _footer() {
    final cancelling = _cancelling;
    final selected = _selected;
    if (cancelling == null && selected == null) return null;

    final length = _reason.text.trim().length;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (cancelling != null)
          Expanded(
            child: _panel(
              key: const ValueKey('cancel-panel'),
              title: '${cancelling.status == 'Pending' ? 'Odbijanje zahtjeva' : 'Otkazivanje rezervacije'} – '
                  '${cancelling.bookTitle} (${cancelling.userFullName})',
              children: [
                TextField(
                  key: const ValueKey('cancel-reason'),
                  controller: _reason,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: 'Razlog (obavezno, najmanje $_minReason znakova)',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    helperText: 'Uneseno: $length znakova (najmanje $_minReason)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  FilledButton(
                    onPressed: _busy || length < _minReason ? null : _submitCancel,
                    child: Text(cancelling.status == 'Pending' ? 'Odbij i obavijesti' : 'Otkaži i obavijesti'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(onPressed: _busy ? null : _closeCancel, child: const Text('Odustani')),
                ]),
              ],
            ),
          ),
        if (cancelling != null && selected != null) const SizedBox(width: 12),
        if (selected != null)
          Expanded(
            child: _panel(
              key: const ValueKey('history-panel'),
              title: 'Historija statusa – ${selected.bookTitle}',
              children: [
                Text('Član: ${selected.userFullName} (${selected.membershipNumber})'),
                const SizedBox(height: 4),
                for (final h in selected.history)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${h.fromStatus == null ? 'Kreirano: ${Labels.reservationStatus(h.toStatus)}' : '${Labels.reservationStatus(h.fromStatus!)} → ${Labels.reservationStatus(h.toStatus)}'}'
                      ' – ${h.changedBy}, ${formatDateTime(h.changedAt)}'
                      '${h.reason == null ? '' : '\nRazlog: ${h.reason}'}',
                    ),
                  ),
                if (selected.pickupDeadline != null) Text('Preuzimanje do ${formatDate(selected.pickupDeadline)}'),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => setState(() => _selected = null), child: const Text('Zatvori')),
                ),
              ],
            ),
          ),
      ]),
    );
  }

  // "Preuzeto" vodi na formu izdavanja s odabranom rezervacijom.
  Future<void> _pickup(Reservation r) async {
    final issued = await showDialog<bool>(context: context, builder: (_) => IssueLoanDialog(reservationId: r.id));
    if (issued != true || !mounted) return;

    showMessage(context, 'Knjiga "${r.bookTitle}" je izdata, rezervacija je završena.');
    _listKey.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return PagedListView<Reservation>(
      key: _listKey,
      searchHint: 'Knjiga, član ili broj karte',
      leading: [
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<String?>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder(), isDense: true),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Svi')),
              for (final s in ['Pending', 'Confirmed', 'Completed', 'Cancelled'])
                DropdownMenuItem<String?>(value: s, child: Text(Labels.reservationStatus(s))),
            ],
            onChanged: (v) {
              setState(() => _status = v);
              _listKey.currentState?.load(page: 1);
            },
          ),
        ),
      ],
      footer: _footer(),
      columns: const ['', 'Knjiga', 'Član', 'Zahtjev poslan', 'Preuzimanje do', 'Status', ''],
      fetch: (page, search) => _api.reservations(page: page, search: search, status: _status),
      rowBuilder: (r, reload) => DataRow(cells: [
        DataCell(ApiImage(url: r.bookHasCover ? _api.bookCoverUrl(r.bookId) : null, width: 30, height: 42)),
        DataCell(SizedBox(
          width: 200,
          child: TextButton(
            style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero),
            onPressed: () => _select(r),
            child: Text(r.bookTitle, overflow: TextOverflow.ellipsis),
          ),
        )),
        DataCell(Text('${r.userFullName}\n${r.membershipNumber}', style: Theme.of(context).textTheme.bodySmall)),
        DataCell(Text(formatDateTime(r.createdAt))),
        DataCell(Text(formatDate(r.pickupDeadline))),
        DataCell(Text(
          Labels.reservationStatus(r.status),
          style: r.status == 'Cancelled' ? TextStyle(color: scheme.outline) : null,
        )),
        DataCell(Row(children: [
          if (r.status == 'Pending')
            TextButton(onPressed: () => _confirm(r), child: const Text('Potvrdi')),
          if (r.status == 'Confirmed')
            TextButton(onPressed: () => _pickup(r), child: const Text('Preuzeto')),
          if (r.isOpen)
            TextButton(
              onPressed: () => _cancel(r),
              child: Text(r.status == 'Pending' ? 'Odbij' : 'Otkaži'),
            ),
          IconButton(tooltip: 'Historija statusa', onPressed: () => _select(r), icon: const Icon(Icons.history)),
        ])),
      ]),
    );
  }
}
