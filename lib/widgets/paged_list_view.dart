import 'package:flutter/material.dart';

/// Scroll-paginated list: [header] widgets, then [items] [pageSize] at a time.
/// The next page is revealed when the user scrolls near the last shown item.
// shortcut: pages the already-loaded list on the client, move to server paging if lists reach thousands.
class PagedListView<T> extends StatefulWidget {
  const PagedListView({
    super.key,
    required this.header,
    required this.items,
    required this.itemBuilder,
    this.padding,
    this.pageSize = 20,
  });

  final List<Widget> header;
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final EdgeInsetsGeometry? padding;
  final int pageSize;

  @override
  State<PagedListView<T>> createState() => _PagedListViewState<T>();
}

class _PagedListViewState<T> extends State<PagedListView<T>> {
  late int _shown = widget.pageSize;
  bool _growing = false;

  void _showNextPage() {
    if (_growing) return;
    _growing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _growing = false;
      if (mounted) setState(() => _shown += widget.pageSize);
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final header = widget.header;
    final shown = _shown < items.length ? _shown : items.length;
    final hasMore = shown < items.length;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: widget.padding,
      itemCount: header.length + shown + (hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i < header.length) return header[i];
        final index = i - header.length;
        if (index < shown) return widget.itemBuilder(context, items[index]);
        // Loader row is being laid out, so the user reached the end of this page.
        _showNextPage();
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Color(0xff2d7a55),
              ),
            ),
          ),
        );
      },
    );
  }
}
