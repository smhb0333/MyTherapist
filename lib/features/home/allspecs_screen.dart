import 'package:flutter/material.dart';

import '../../models/therapist_model.dart';
import '../../repositories/therapist_repository.dart';

const _allSpecs = [
  'Anxiety',
  'Stress',
  'Depression',
  'Couples',
  'Relationships',
  'Teens',
  'Family',
  'Sleep',
  'Addiction',
  'Mindfulness',
];

class AllSpecsScreen extends StatefulWidget {
  const AllSpecsScreen({super.key});

  @override
  State<AllSpecsScreen> createState() => _AllSpecsScreenState();
}

class _AllSpecsScreenState extends State<AllSpecsScreen> {
  final _repo = TherapistRepository.instance;

  String? _selected;
  bool _loading = true;
  String? _error;
  List<Therapist> _items = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_selected == null) {
      final arg = ModalRoute.of(context)?.settings.arguments;
      if (arg is String && arg.trim().isNotEmpty) _selected = arg.trim();
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _items = const [];
    });
    try {
      if (_selected == null) {
        // Featured list as a default view
        _items = await _repo.getFeatured(limit: 20);
      } else {
        // Try server-side specialty search (repo handles fallback/index)
        _items = await _repo.search(query: _selected!, limit: 40);
        // If search returns a lot of unrelated by name, filter tighter by specialty text
        final selLower = _selected!.toLowerCase();
        _items = _items
            .where((t) =>
        t.specialties.any((s) => s.toLowerCase() == selLower) ||
            t.title.toLowerCase().contains(selLower))
            .toList();
      }
    } catch (e) {
      _error = 'Failed to load: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSelect(String? c) {
    setState(() => _selected = c == _selected ? null : c);
    _load();
  }

  void _open(Therapist t) {
    Navigator.pushNamed(context, '/therapist-detail', arguments: {
      'therapistId': t.uid,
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Specialties')),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              scrollDirection: Axis.horizontal,
              itemCount: _allSpecs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final c = _allSpecs[i];
                final selected = c == _selected;
                return ChoiceChip(
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Text(
                      c,
                      style: const TextStyle(
                        height: 1.2, // keeps text vertically balanced
                      ),
                    ),
                  ),
                  selected: selected,
                  onSelected: (_) => _onSelect(c),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
                );
              },
            ),
          ),

          const Divider(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
                : (_items.isEmpty
                ? const _Empty()
                : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              itemCount: _items.length,
              separatorBuilder: (_, __) =>
              const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final t = _items[i];
                final subtitle = t.title.isNotEmpty
                    ? t.title
                    : (t.specialties.isNotEmpty
                    ? t.specialties.join(', ')
                    : '');
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _open(t),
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
                    child: ListTile(
                      leading: CircleAvatar(
                          child: Text(t.avatar ??
                              _initials(t.name))),
                      title: Text(t.name),
                      subtitle: Text(subtitle),
                      trailing: Column(
                        mainAxisAlignment:
                        MainAxisAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded,
                                  size: 16),
                              Text(t.rating
                                  .toStringAsFixed(1)),
                            ],
                          ),
                          Text(
                              '${_currencyPrefix(t.currency)}${t.price}'),
                        ],
                      ),
                    ),
                  ),
                );
              },
            )),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24.0),
        child: Text('No therapists in this category yet.'),
      ),
    );
  }
}

// helpers
String _initials(String name) {
  final parts =
  name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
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
