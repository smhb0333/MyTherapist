// lib/features/home/therapist_list_screen.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/therapist_model.dart';
import '../../repositories/therapist_repository.dart';

class TherapistListScreen extends StatefulWidget {
  const TherapistListScreen({super.key});

  @override
  State<TherapistListScreen> createState() => _TherapistListScreenState();
}

class _TherapistListScreenState extends State<TherapistListScreen> {
  // ---- data & paging ----
  final _repo = TherapistRepository.instance;
  final _scrollCtrl = ScrollController();
  final _qCtrl = TextEditingController();

  bool _loading = true;
  String? _error;

  final List<Therapist> _items = [];
  DocumentSnapshot? _last;
  bool _hasMore = true;
  bool _loadingMore = false;

  // ---- query / filters ----
  String _query = '';
  double _minRating = 0.0;
  RangeValues _priceRange = const RangeValues(0, 500);
  String _sort = 'Top rated';
  static const _sortOptions = ['Top rated', 'Price: low to high', 'Price: high to low'];

  Timer? _debounce;

  // ===== lifecycle =====
  @override
  void initState() {
    super.initState();
    _qCtrl.addListener(_onQueryInput);
    _bootstrap();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollCtrl.dispose();
    _qCtrl.dispose();
    super.dispose();
  }

  // ===== data =====
  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
      _items.clear();
      _last = null;
      _hasMore = true;
    });

    try {
      if (_query.trim().isNotEmpty) {
        // single-page search
        final res = await _repo.search(query: _query.trim(), limit: 50);
        _items
          ..clear()
          ..addAll(res);
        _hasMore = false;
      } else {
        // paged listing
        final page = await _repo.listPaged(limit: 20);
        _items
          ..clear()
          ..addAll(page.items);
        _last = page.last;
        _hasMore = page.items.isNotEmpty && page.last != null;
      }
    } catch (e) {
      _error = 'Failed to load therapists: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore || _query.trim().isNotEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.listPaged(limit: 20, startAfter: _last);
      _items.addAll(page.items);
      _last = page.last;
      _hasMore = page.items.isNotEmpty && page.last != null;
    } catch (_) {
      _hasMore = false;
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  // ===== query / filters =====
  void _onScroll() {
    if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 250) {
      _loadMore();
    }
  }

  void _onQueryInput() {
    final v = _qCtrl.text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _query = v);
      _bootstrap();
    });
  }

  int get _activeFiltersCount {
    int n = 0;
    if (_minRating > 0) n++;
    if (_priceRange.start > 0 || _priceRange.end < 500) n++;
    if (_sort != 'Top rated') n++;
    return n;
  }

  void _clearQuery() {
    _qCtrl.clear(); // listener will trigger reload
  }

  void _openFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FilterSheet(
        sortOptions: _sortOptions,
        initialSort: _sort,
        initialMinRating: _minRating,
        initialPriceRange: _priceRange,
        onApply: (sort, minRating, priceRange) {
          setState(() {
            _sort = sort;
            _minRating = minRating;
            _priceRange = priceRange;
          });
          Navigator.pop(ctx);
        },
      ),
    );
  }

  void _resetFilterMinRating() {
    setState(() => _minRating = 0.0);
  }

  void _resetFilterPrice() {
    setState(() => _priceRange = const RangeValues(0, 500));
  }

  // apply client-side filters and sort over current items
  List<Therapist> get _visible {
    var list = _items.where((t) {
      final ratingOk = t.rating >= _minRating;
      final priceOk = t.price >= _priceRange.start && t.price <= _priceRange.end;
      return ratingOk && priceOk;
    }).toList();

    switch (_sort) {
      case 'Price: low to high':
        list.sort((a, b) => a.price.compareTo(b.price));
        break;
      case 'Price: high to low':
        list.sort((a, b) => b.price.compareTo(a.price));
        break;
      default:
        list.sort((a, b) {
          final cmp = b.rating.compareTo(a.rating);
          if (cmp != 0) return cmp;
          return b.reviewsCount.compareTo(a.reviewsCount);
        });
    }
    return list;
  }

  // ===== navigation =====
  void _openDetail(Therapist t) {
    Navigator.pushNamed(
      context,
      '/therapist-detail',
      arguments: {
        'therapistId': t.uid, // detail can resolve by uid or docId
        'uid': t.uid,
        '__docId': t.docId,
        'name': t.name,
        'specialty': t.title,
        'title': t.title,
        'rating': t.rating,
        'reviews': t.reviewsCount,
        'price': t.price,
        'avatar': t.avatar ?? _initials(t.name),
        'currency': t.currency,
        'sessionMinutes': t.sessionMinutes,
      },
    );
  }

  Future<void> _onRefresh() => _bootstrap();

  // ===== UI =====
  @override
  Widget build(BuildContext context) {
    final filterFabLabel = _activeFiltersCount > 0
        ? 'Filters (${_activeFiltersCount})'
        : 'Filters';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find a therapist'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openFilterSheet,
        icon: const Icon(Icons.filter_list_rounded),
        label: Text(filterFabLabel),
      ),
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        child: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            // --- Search ---
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _qCtrl,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search by name or specialty',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                      tooltip: 'Clear',
                      onPressed: _clearQuery,
                      icon: const Icon(Icons.clear_rounded),
                    ),
                  ),
                ),
              ),
            ),

            // --- Active filter chips ---
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (_minRating > 0)
                      InputChip(
                        label: Text('≥ ${_minRating.toStringAsFixed(1)} ★'),
                        onDeleted: _resetFilterMinRating,
                      ),
                    if (_priceRange.start > 0 || _priceRange.end < 500)
                      InputChip(
                        label: Text('Price ${_currencyPrefix('USD')}${_priceRange.start.toInt()}–${_currencyPrefix('USD')}${_priceRange.end.toInt()}'),
                        onDeleted: _resetFilterPrice,
                      ),
                    if (_sort != 'Top rated')
                      InputChip(
                        label: Text(_sort),
                        onDeleted: () => setState(() => _sort = 'Top rated'),
                      ),
                  ],
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            const SliverToBoxAdapter(child: Divider(height: 0)),

            // --- Content states ---
            if (_loading)
              const _LoadingListSliver()
            else if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: _ErrorCard(
                    message: _error!,
                    onRetry: _bootstrap,
                  ),
                ),
              )
            else if (_visible.isEmpty)
                const SliverToBoxAdapter(
                  child: _EmptyList(),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  sliver: SliverList.separated(
                    itemCount: _visible.length + (_loadingMore ? 1 : 0),
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      if (_loadingMore && i == _visible.length) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      final t = _visible[i];
                      return _TherapistCard(
                        t: t,
                        onTap: () => _openDetail(t),
                      );
                    },
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ===== Filter bottom sheet =====
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.sortOptions,
    required this.initialSort,
    required this.initialMinRating,
    required this.initialPriceRange,
    required this.onApply,
  });

  final List<String> sortOptions;
  final String initialSort;
  final double initialMinRating;
  final RangeValues initialPriceRange;
  final void Function(String sort, double minRating, RangeValues priceRange) onApply;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String _sort;
  late double _minRating;
  late RangeValues _price;

  @override
  void initState() {
    super.initState();
    _sort = widget.initialSort;
    _minRating = widget.initialMinRating;
    _price = widget.initialPriceRange;
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Filter Options',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),

          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _sort,
            decoration: const InputDecoration(labelText: 'Sort by'),
            items: widget.sortOptions.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _sort = v ?? _sort),
          ),

          const SizedBox(height: 12),
          Text('Minimum rating: ${_minRating.toStringAsFixed(1)}', style: Theme.of(context).textTheme.bodyMedium),
          Slider(
            value: _minRating,
            min: 0,
            max: 5,
            divisions: 10,
            label: _minRating.toStringAsFixed(1),
            onChanged: (v) => setState(() => _minRating = v),
          ),

          const SizedBox(height: 8),
          Text(
            'Price range: ${_currencyPrefix('USD')}${_price.start.toInt()} – ${_currencyPrefix('USD')}${_price.end.toInt()}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          RangeSlider(
            min: 0,
            max: 500,
            divisions: 100,
            values: _price,
            onChanged: (v) => setState(() => _price = v),
          ),

          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => widget.onApply(_sort, _minRating, _price),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('Apply filters'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ===== Cards / tiles / states =====
class _TherapistCard extends StatelessWidget {
  final Therapist t;
  final VoidCallback onTap;
  const _TherapistCard({required this.t, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtitle = t.title.isNotEmpty
        ? t.title
        : (t.specialties.isNotEmpty ? t.specialties.join(', ') : '');

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Ink(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withOpacity(0.06),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(14.0),
          child: Row(
            children: [
              CircleAvatar(radius: 28, child: Text(t.avatar ?? _initials(t.name))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).textTheme.bodyMedium?.color?.withOpacity(0.75),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.star_rounded, size: 18),
                        const SizedBox(width: 2),
                        Text('${t.rating.toStringAsFixed(1)} • ${t.reviewsCount} reviews'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${_currencyPrefix(t.currency)}${t.price}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Text('per session'),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: onTap, child: const Text('Book')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingListSliver extends StatelessWidget {
  const _LoadingListSliver();

  @override
  Widget build(BuildContext context) {
    // Lightweight skeletons (no shimmer package)
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      sliver: SliverList.separated(
        itemCount: 6,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          return _SkeletonCard();
        },
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: scheme.surfaceVariant.withOpacity(0.6),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bar(context, width: 160),
                const SizedBox(height: 8),
                _bar(context, width: 220),
                const SizedBox(height: 8),
                _bar(context, width: 120),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(context, width: 80),
              const SizedBox(height: 8),
              _bar(context, width: 60, height: 32, radius: 8),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar(BuildContext ctx, {double width = 100, double height = 12, double radius = 6}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(ctx).colorScheme.surfaceVariant.withOpacity(0.6),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: border),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList();
  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
    return Card(
      elevation: 0,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: border),
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: Text('No therapists match your filters.')),
      ),
    );
  }
}

// ===== small helpers =====
String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'TH';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _currencyPrefix(String cur) {
  switch (cur.toUpperCase()) {
    case 'USD':
      return '\$';
    case 'PKR':
      return '₨ ';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    default:
      return '';
  }
}
