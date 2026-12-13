import 'dart:async';

import 'package:ebiblioteka_api/ebiblioteka_api.dart';
import 'package:material_ui/material_ui.dart';

/// Lista sa serverskim straničenjem: sljedeća stranica se učitava pri listanju (ili dugmetom "Prikaži još").
/// Lista se sama osvježava, pa član vidi promjene koje bibliotekar napravi bez ručnog osvježavanja.
class PagedAsyncList<T> extends StatefulWidget {
  const PagedAsyncList({
    super.key,
    required this.loadPage,
    required this.itemBuilder,
    this.header,
    this.sectionOf,
    this.emptyText = 'Nema podataka.',
  });

  final Future<PagedResult<T>> Function(int page) loadPage;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;

  /// Prikazuje se iznad stavki (npr. filter ili upozorenje).
  final Widget Function(List<T> items)? header;

  /// Naslov grupe kojoj stavka pripada; ispisuje se iznad prve stavke svake grupe.
  final String Function(T item)? sectionOf;
  final String emptyText;

  @override
  State<PagedAsyncList<T>> createState() => _PagedAsyncListState<T>();
}

class _PagedAsyncListState<T> extends State<PagedAsyncList<T>> {
  static const _autoRefresh = Duration(seconds: 20);

  final _scroll = ScrollController();
  List<T>? _items;
  int _page = 0;
  int _total = 0;
  bool _loadingMore = false;
  String? _error;
  Timer? _timer;

  bool get _hasMore => (_items?.length ?? 0) < _total;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _loadMore();
    });
    _reload();
    _timer = Timer.periodic(_autoRefresh, (_) => _reload());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Ponovo učitava sve do sada prikazane stranice (najmanje prvu), da se ne izgubi pozicija u listi.
  Future<void> _reload() async {
    try {
      final pages = _page < 1 ? 1 : _page;
      final items = <T>[];
      var total = 0;
      var loaded = 0;
      for (var page = 1; page <= pages; page++) {
        final result = await widget.loadPage(page);
        items.addAll(result.items);
        total = result.totalCount;
        loaded = page;
        if (items.length >= total) break;
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _total = total;
        _page = loaded;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await widget.loadPage(_page + 1);
      if (!mounted) return;
      setState(() {
        _items = [...?_items, ...result.items];
        _total = result.totalCount;
        _page++;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null && _error == null) return const Center(child: CircularProgressIndicator());

    if (items == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: _reload, child: const Text('Pokušaj ponovo')),
          ]),
        ),
      );
    }

    final sectionOf = widget.sectionOf;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          if (widget.header != null) widget.header!(items),
          if (items.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 100), child: Center(child: Text(widget.emptyText))),
          for (var i = 0; i < items.length; i++) ...[
            if (sectionOf != null && (i == 0 || sectionOf(items[i]) != sectionOf(items[i - 1])))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(sectionOf(items[i]), style: Theme.of(context).textTheme.titleSmall),
              ),
            widget.itemBuilder(context, items[i], _reload),
          ],
          if (_hasMore)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: _loadingMore
                    ? const CircularProgressIndicator()
                    : TextButton(
                        key: const ValueKey('load-more'),
                        onPressed: _loadMore,
                        child: Text('Prikaži još (${items.length} od $_total)'),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
