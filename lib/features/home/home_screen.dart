// lib/features/home/home_screen.dart
import 'dart:async';
import 'dart:math' as math;

import '../../repositories/therapist_repository.dart';
import '../../models/therapist_model.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _currentIndex = 0;

  bool _loading = true;
  String? _error;

  AppUser? _me;
  bool get _isTherapist => _me?.role == AppUserRole.therapist;

  // PATIENT data
  List<Map<String, dynamic>> _featuredTherapists = const [];
  final _therapistRepo = TherapistRepository.instance;
  Timer? _searchDebounce;
  String _searchQ = '';
  bool _searchLoading = false;
  String? _searchError;
  List<Map<String, dynamic>> _searchResults = const [];

  // THERAPIST KPIs
  int _kpiReviews = 0;
  int _kpiBookings = 0;
  int _kpiPatients = 0;
  num _kpiRevenue = 0;

  // THERAPIST middle + bottom data
  List<_PatientRow> _patients = const [];
  List<_ReviewRow> _recentReviews = const [];
  List<_ActivityRow> _recentActivities = const [];

  // ---- NEW: activity pagination/scroll state ----
  int _activityVisibleCount = 5; // default show 5
  static const int _activityStep = 5;
  static const int _activityMaxCap = 1500;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => _onSearchText(_searchCtrl.text));
    _bootstrap();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }
  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;
      if (u == null || u.email.isEmpty) {
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        return;
      }
      _me = u;

      if (_isTherapist) {
        await _loadTherapistData();
      } else {
        await _loadPatientData();
      }
    } catch (e) {
      _error = 'Failed to load home: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // -----------------------------
  // PATIENT SIDE (featured list)
  // -----------------------------
  Future<void> _loadPatientData() async {
    try {
      final q = FirebaseFirestore.instance
          .collection('therapists')
          .orderBy('rating', descending: true)
          .limit(10);

      final snap = await q.get();
      _featuredTherapists = [
        for (final d in snap.docs)
          {
            ...d.data(),       // data can have its own `id`
            'docId': d.id,     // ✅ guaranteed Firestore doc id
          }
      ];
    } catch (_) {
      _featuredTherapists = [];
    }
  }

  void _onSearchText(String v) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      final q = v.trim();
      if (!mounted) return;

      // If cleared, reset to idle (we’ll show Featured list)
      if (q.isEmpty) {
        setState(() {
          _searchQ = '';
          _searchLoading = false;
          _searchError = null;
          _searchResults = const [];
        });
        return;
      }

      setState(() {
        _searchQ = q;
        _searchLoading = true;
        _searchError = null;
      });

      try {
        final hits = await _therapistRepo.search(query: q, limit: 40);
        // Map results into the same shape used by _TherapistListCard
        final mapped = <Map<String, dynamic>>[
          for (final Therapist t in hits)
            {
              'uid': t.uid,
              'docId': t.docId,
              'name': t.name,
              'title': t.title.isNotEmpty
                  ? t.title
                  : (t.specialties.isNotEmpty ? t.specialties.join(', ') : ''),
              'rating': t.rating,
              'reviews': t.reviewsCount,
              'avatar': t.avatar ?? _initials(t.name),

              // NEW: rich fields for the card
              'photoUrl': t.photoUrl,
              'bio': t.bio,
              'experienceYears': t.experienceYears,
              'pricePerSession': t.price,
              'currency': t.currency,
              'sessionMinutes': t.sessionMinutes,
              'languages': t.languages,
              'availableSlots': t.availableSlots,
            }
        ];

        if (!mounted) return;
        setState(() => _searchResults = mapped);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _searchError = 'Search failed: $e';
          _searchResults = const [];
        });
      } finally {
        if (!mounted) return;
        setState(() => _searchLoading = false);
      }
    });
  }


  // -----------------------------
  // THERAPIST SIDE (KPIs + lists)
  // -----------------------------
  Future<void> _loadTherapistData() async {
    final uid = _me!.uid;

    await Future.wait([
      _loadKpiReviews(uid),
      _loadKpiBookings(uid),
      _loadKpiPatients(uid),
      _loadKpiRevenue(uid),
    ]);

    await _loadPatients(uid);

    await Future.wait([
      _loadRecentReviews(uid),
      _loadRecentActivities(uid),
      _loadRecentNotifications(uid),
    ]);

    // reset visible count when feed refreshes
    _activityVisibleCount = 5;
  }

  Future<void> _loadKpiReviews(String uid) async {
    try {
      final agg = await FirebaseFirestore.instance
          .collection('reviews')
          .where('therapistId', isEqualTo: uid)
          .count()
          .get();
      _kpiReviews = agg.count ?? 0;
    } catch (_) {
      _kpiReviews = 0;
    }
  }

  Future<void> _loadKpiBookings(String uid) async {
    try {
      final agg = await FirebaseFirestore.instance
          .collection('bookings')
          .where('therapistId', isEqualTo: uid)
          .count()
          .get();
      _kpiBookings = agg.count ?? 0;
    } catch (_) {
      _kpiBookings = 0;
    }
  }

  Future<void> _loadKpiPatients(String uid) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('bookings')
          .where('therapistId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(1000)
          .get();

      final set = <String>{};
      for (final d in snap.docs) {
        final m = d.data();
        final String? userId = (m['userId'] as String?)?.trim();
        if (userId != null && userId.isNotEmpty) set.add(userId);
      }
      _kpiPatients = set.length;
    } catch (_) {
      _kpiPatients = 0;
    }
  }

  num? _extractPrice(Map<String, dynamic> m) {
    if (m['price'] is num) return m['price'] as num;
    if (m['amount'] is num) return m['amount'] as num;
    final ac = m['amountCents'];
    if (ac is num) return ac / 100;
    return null;
  }

  Future<void> _loadKpiRevenue(String uid) async {
    _kpiRevenue = 0;
    try {
      final completed = await FirebaseFirestore.instance
          .collection('bookings')
          .where('therapistId', isEqualTo: uid)
          .where('status', isEqualTo: 'completed')
          .orderBy('completedAt', descending: true)
          .limit(500)
          .get();

      num sum = 0;
      for (final d in completed.docs) {
        final price = _extractPrice(d.data()) ?? await _fallbackPricePerSession(uid);
        if (price != null) sum += price;
      }
      _kpiRevenue = sum;
    } catch (_) {
      _kpiRevenue = 0;
    }
  }

  Future<num?> _fallbackPricePerSession(String therapistUid) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('therapists')
          .where('uid', isEqualTo: therapistUid)
          .limit(1)
          .get();
      if (snap.docs.isEmpty) return null;
      final t = snap.docs.first.data();
      final p = t['pricePerSession'];
      if (p is num) return p;
    } catch (_) {}
    return null;
  }

  Future<void> _loadPatients(String uid) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('bookings')
          .where('therapistId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(200)
          .get();

      final seen = <String>{};
      final temp = <_PatientRow>[];

      for (final d in snap.docs) {
        final m = d.data();
        final userId = (m['userId'] as String?)?.trim();
        if (userId == null || userId.isEmpty || seen.contains(userId)) continue;

        seen.add(userId);
        final lastAt = (m['createdAt'] is Timestamp)
            ? (m['createdAt'] as Timestamp).toDate()
            : null;

        String name = 'Patient';
        String email = '';
        try {
          final usnap = await FirebaseFirestore.instance
              .collection('users')
              .where('uid', isEqualTo: userId)
              .limit(1)
              .get();
          if (usnap.docs.isNotEmpty) {
            final u = usnap.docs.first.data();
            name = (u['name'] as String?)?.trim().isNotEmpty == true
                ? u['name'] as String
                : name;
            email = (u['email'] as String?) ?? '';
          }
        } catch (_) {}

        temp.add(_PatientRow(
          uid: userId,
          name: name,
          email: email,
          lastInteraction: lastAt,
        ));
      }
      _patients = temp;
    } catch (_) {
      _patients = const [];
    }
  }

  Future<void> _loadRecentReviews(String uid) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('reviews')
          .where('therapistId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(5)
          .get();

      _recentReviews = [
        for (final d in snap.docs)
          _ReviewRow(
            authorName: (d['userName'] as String?) ??
                (d['authorName'] as String?) ??
                'Patient',
            rating: ((d['rating'] as num?) ?? 0).toInt().clamp(0, 5),
            text: (d['text'] as String?) ?? '',
            createdAt: (d['createdAt'] is Timestamp)
                ? (d['createdAt'] as Timestamp).toDate()
                : null,
          ),
      ];
    } catch (_) {
      _recentReviews = const [];
    }
  }

  Future<void> _loadRecentActivities(String uid) async {
    try {
      final activities = <_ActivityRow>[];

      // --- Bookings (index-first, then fallback, now with schedule extraction) ---
      try {
        Query<Map<String, dynamic>> q = FirebaseFirestore.instance
            .collection('bookings')
            .where('therapistId', isEqualTo: uid)
            .orderBy('updatedAt', descending: true)
            .limit(8);

        QuerySnapshot<Map<String, dynamic>> snap;
        try {
          snap = await q.get(); // ideal (composite index)
        } catch (_) {
          // index-free fallback
          snap = await FirebaseFirestore.instance
              .collection('bookings')
              .where('therapistId', isEqualTo: uid)
              .limit(100)
              .get();
        }

        final docs = snap.docs.map((d) => d.data()).toList()
          ..sort((a, b) {
            final ta = _asDateTime(a['updatedAt']) ?? _asDateTime(a['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final tb = _asDateTime(b['updatedAt']) ?? _asDateTime(b['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return tb.compareTo(ta);
          });

        for (final m in docs.take(8)) {
          final status = (m['status'] as String?) ?? 'updated';
          final when   = _asDateTime(m['updatedAt']) ?? _asDateTime(m['createdAt']);
          final patient = (m['userName'] as String?) ??
              (m['patientName'] as String?) ??
              'Patient';

          // pull schedule from booking itself, or from nested maps like 'schedule'
          final Map<String, dynamic> scheduleMap =
          (m['schedule'] is Map)
              ? Map<String, dynamic>.from(m['schedule'] as Map)
              : const <String, dynamic>{};
          final start = _scheduledStartFrom(m) ?? _scheduledStartFrom(scheduleMap);
          final end   = _scheduledEndFrom(m)   ?? _scheduledEndFrom(scheduleMap);
          final meta  = (start != null) ? 'Scheduled • ${_fmtDateTimeRange(start, end)}' : null;

          String label;
          IconData icon;
          switch (status) {
            case 'completed':
              label = 'Session completed with $patient';
              icon = Icons.check_circle_rounded;
              break;
            case 'cancelled':
              label = 'Booking cancelled by $patient';
              icon = Icons.cancel_rounded;
              break;
            case 'rescheduled':
              label = 'Session rescheduled with $patient';
              icon = Icons.schedule_rounded;
              break;
            default:
              label = 'New booking with $patient';
              icon = Icons.event_rounded;
          }

          activities.add(_ActivityRow(label: label, when: when, icon: icon, meta: meta));
        }
      } catch (_) {/* ignore bookings errors */ }

      // --- Reviews (unchanged) ---
      try {
        Query<Map<String, dynamic>> q = FirebaseFirestore.instance
            .collection('reviews')
            .where('therapistId', isEqualTo: uid)
            .orderBy('createdAt', descending: true)
            .limit(8);

        QuerySnapshot<Map<String, dynamic>> rs;
        try {
          rs = await q.get();
        } catch (_) {
          rs = await FirebaseFirestore.instance
              .collection('reviews')
              .where('therapistId', isEqualTo: uid)
              .limit(8)
              .get();
        }

        for (final d in rs.docs) {
          final m = d.data();
          final author = (m['userName'] as String?) ??
              (m['authorName'] as String?) ??
              'Patient';
          final rating = ((m['rating'] as num?) ?? 0).toInt().clamp(0, 5);
          final when = _asDateTime(m['createdAt']);
          final stars = '★' * rating;
          activities.add(_ActivityRow(
            label: 'New review from $author — $stars',
            when: when,
            icon: Icons.star_rate_rounded,
          ));
        }
      } catch (_) {/* ignore review errors */ }

      _recentActivities = activities
        ..sort((a, b) {
          final ta = a.when?.millisecondsSinceEpoch ?? 0;
          final tb = b.when?.millisecondsSinceEpoch ?? 0;
          return tb.compareTo(ta);
        });
    } catch (_) {
      _recentActivities = const [];
    }
  }

  Future<void> _loadRecentNotifications(String uid) async {
    try {
      Query<Map<String, dynamic>> q = FirebaseFirestore.instance
          .collection('notifications')
          .where('recipientId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(8);

      QuerySnapshot<Map<String, dynamic>> snap;
      try {
        snap = await q.get(); // ideal (composite index)
      } catch (_) {
        snap = await FirebaseFirestore.instance
            .collection('notifications')
            .where('recipientId', isEqualTo: uid)
            .limit(50)
            .get();
      }

      final extra = snap.docs.map((d) => d.data()).toList()
        ..sort((a, b) {
          final ta = _asDateTime(a['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
          final tb = _asDateTime(b['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
          return tb.compareTo(ta);
        });

      final rows = extra.take(8).map((m) {
        final msg  = (m['message'] as String?) ?? 'Notification';
        final when = _asDateTime(m['createdAt']);
        final type = (m['type'] as String?) ?? '';

        // schedule fields may be top-level or under a 'data' payload
        final Map<String, dynamic> data =
        (m['data'] is Map)
            ? Map<String, dynamic>.from(m['data'] as Map)
            : const <String, dynamic>{};
        final start = _scheduledStartFrom(m) ?? _scheduledStartFrom(data);
        final end   = _scheduledEndFrom(m)   ?? _scheduledEndFrom(data);
        final meta  = (start != null) ? 'Scheduled • ${_fmtDateTimeRange(start, end)}' : null;

        final icon = switch (type) {
          'booking' => Icons.event_rounded,
          'booking_rescheduled' => Icons.schedule_rounded,
          'booking_cancelled' => Icons.cancel_rounded,
          _ => Icons.notifications_rounded,
        };

        return _ActivityRow(label: msg, when: when, icon: icon, meta: meta);
      }).toList();

      _recentActivities = [..._recentActivities, ...rows]
        ..sort((a, b) {
          final ta = a.when?.millisecondsSinceEpoch ?? 0;
          final tb = b.when?.millisecondsSinceEpoch ?? 0;
          return tb.compareTo(ta);
        });
    } catch (_) {
      // ignore if collection not present
    }
  }


  void _onLogout() {
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
  }

  void _openSettings() => Navigator.pushNamed(context, '/settings');
  void _openProfile() => Navigator.pushNamed(context, '/user-profile');

  Future<void> _onRefresh() => _bootstrap();

  // ---- NEW: activity controls ----
  void _onShowMoreActivities() {
    final cap = _recentActivities.length < _activityMaxCap
        ? _recentActivities.length
        : _activityMaxCap;
    setState(() {
      _activityVisibleCount =
      (_activityVisibleCount + _activityStep > cap)
          ? cap
          : _activityVisibleCount + _activityStep;
    });
  }

  void _onShowLessActivities() {
    setState(() => _activityVisibleCount = 5);
  }

  @override
  Widget build(BuildContext context) {
    // compute show-more/less flags
    final cap = _recentActivities.length < _activityMaxCap
        ? _recentActivities.length
        : _activityMaxCap;
    final canShowMore = cap > _activityVisibleCount;
    final canShowLess = _activityVisibleCount > 5;

    final tabs = [
      _HomeTab(
        loading: _loading,
        error: _error,
        isTherapist: _isTherapist,
        searchCtrl: _searchCtrl,
        featuredTherapists: _featuredTherapists,
        onRefresh: _onRefresh,
        // therapist data...
        kpiReviews: _kpiReviews,
        kpiBookings: _kpiBookings,
        kpiPatients: _kpiPatients,
        kpiRevenue: _kpiRevenue,
        patients: _patients,
        recentReviews: _recentReviews,
        recentActivities: _recentActivities,
        activityVisibleCount: _activityVisibleCount,
        canShowMoreActivities: canShowMore,
        canShowLessActivities: canShowLess,
        onShowMoreActivities: _onShowMoreActivities,
        onShowLessActivities: _onShowLessActivities,

        // NEW ↓↓↓
        searchQ: _searchQ,
        searchLoading: _searchLoading,
        searchError: _searchError,
        searchResults: _searchResults,
      ),

      const _BookingsTab(),
      const _MessagesTab(),
      const _ProfileTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('MyTherapist'),
        leading: IconButton(
          tooltip: 'Profile',
          onPressed: _openProfile,
          icon: const CircleAvatar(
            radius: 16,
            child: Icon(Icons.person_rounded, size: 18),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_rounded),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: _onLogout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: tabs[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event_rounded),
              label: 'Bookings'),
          NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: Icon(Icons.chat_bubble_rounded),
              label: 'Chats'),
          NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Profile'),
        ],
      ),
      floatingActionButton: (!_isTherapist && _currentIndex == 0)
          ? FloatingActionButton.extended(
        onPressed: () => Navigator.pushNamed(context, '/therapist-list'),
        icon: const Icon(Icons.search_rounded),
        label: const Text('Find Therapist'),
      )
          : null,
    );
  }
}

/// ------------------------------
/// Unified "Home" tab (role-aware)
/// ------------------------------
class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.loading,
    required this.error,
    required this.isTherapist,
    required this.searchCtrl,
    required this.featuredTherapists,
    required this.onRefresh,
    // therapist
    required this.kpiReviews,
    required this.kpiBookings,
    required this.kpiPatients,
    required this.kpiRevenue,
    required this.patients,
    required this.recentReviews,
    required this.recentActivities,
    // NEW
    required this.activityVisibleCount,
    required this.canShowMoreActivities,
    required this.canShowLessActivities,
    required this.onShowMoreActivities,
    required this.onShowLessActivities,

    // NEW (patient search on home)
    required this.searchQ,
    required this.searchLoading,
    required this.searchError,
    required this.searchResults,
  });

  // NEW (patient search on home)
  final String searchQ;
  final bool searchLoading;
  final String? searchError;
  final List<Map<String, dynamic>> searchResults;

  final bool loading;
  final String? error;
  final bool isTherapist;

  // patient
  final TextEditingController searchCtrl;
  final List<Map<String, dynamic>> featuredTherapists;

  final Future<void> Function() onRefresh;

  // therapist
  final int kpiReviews;
  final int kpiBookings;
  final int kpiPatients;
  final num kpiRevenue;
  final List<_PatientRow> patients;
  final List<_ReviewRow> recentReviews;
  final List<_ActivityRow> recentActivities;

  // NEW
  final int activityVisibleCount;
  final bool canShowMoreActivities;
  final bool canShowLessActivities;
  final VoidCallback onShowMoreActivities;
  final VoidCallback onShowLessActivities;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          children: [
            const SizedBox(height: 60),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(error!, textAlign: TextAlign.center),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: isTherapist
          ? _TherapistHome(
        kpiReviews: kpiReviews,
        kpiBookings: kpiBookings,
        kpiPatients: kpiPatients,
        kpiRevenue: kpiRevenue,
        patients: patients,
        recentReviews: recentReviews,
        recentActivities: recentActivities,
        // NEW (activity controls)
        activityVisibleCount: activityVisibleCount,
        canShowMoreActivities: canShowMoreActivities,
        canShowLessActivities: canShowLessActivities,
        onShowMoreActivities: onShowMoreActivities,
        onShowLessActivities: onShowLessActivities,
      )
          : _PatientHome(
        searchCtrl: searchCtrl,
        featuredTherapists: featuredTherapists,
        // NEW
        searchQ: searchQ,
        searchLoading: searchLoading,
        searchError: searchError,
        searchResults: searchResults,
      ),
    );
  }
}

/// ------------------------------
/// PATIENT HOME (functional)
/// ------------------------------
class _PatientHome extends StatelessWidget {
  const _PatientHome({
    required this.searchCtrl,
    required this.featuredTherapists,
    // NEW
    required this.searchQ,
    required this.searchLoading,
    required this.searchError,
    required this.searchResults,
  });

  final TextEditingController searchCtrl;
  final List<Map<String, dynamic>> featuredTherapists;

  // NEW
  final String searchQ;
  final bool searchLoading;
  final String? searchError;
  final List<Map<String, dynamic>> searchResults;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        // Search
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: searchCtrl,
              // We now search inline; no navigation on submit
              decoration: InputDecoration(
                hintText: 'Search therapists, specialties…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: searchQ.isEmpty
                    ? IconButton(
                  tooltip: 'Filters',
                  onPressed: () => Navigator.pushNamed(context, '/allSpecs'),
                  icon: const Icon(Icons.tune_rounded),
                )
                    : IconButton(
                  tooltip: 'Clear',
                  onPressed: () => searchCtrl.clear(),
                  icon: const Icon(Icons.clear_rounded),
                ),
              ),
            ),
          ),
        ),

        // allSpecs (quick filters)
        if (searchQ.isEmpty)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                scrollDirection: Axis.horizontal,
                children: const [
                  _Chip('Anxiety'),
                  _Chip('Stress'),
                  _Chip('Depression'),
                  _Chip('Couples'),
                  _Chip('Teens'),
                  _Chip('Addiction'),
                ],
              ),
            ),
          ),
        // Featured list (from Firestore)
// ------- RESULTS MODE (when searching) -------
        if (searchQ.isNotEmpty) ...[
          // Results header
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Row(
                children: [
                  Text(
                    'Results',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
          // State handling
          if (searchLoading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24.0),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (searchError != null)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24.0),
                child: _EmptyCard(text: 'Search failed. Try another term.'),
              ),
            )
          else if (searchResults.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: _EmptyCard(text: 'No results found. Try another term.'),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                sliver: SliverList.separated(
                  itemCount: searchResults.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) {
                    final t = searchResults[i];
                    final name = (t['name'] as String?) ?? 'Therapist';
                    final title = (t['title'] as String?) ?? '';
                    final rating = ((t['rating'] as num?) ?? 0).toDouble();
                    final reviews = ((t['reviews'] as num?) ?? 0).toInt();
                    final avatar = (t['avatar'] as String?) ?? _initials(name);

                    return _TherapistListCard(
                      name: name,
                      subtitle: title,
                      rating: rating,
                      reviews: reviews,
                      avatarText: avatar,
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/therapist-detail',
                        arguments: {
                          'therapistId': (t['uid'] ?? t['docId']).toString(),
                        },
                      ),
                      onBook: () => Navigator.pushNamed(
                        context,
                        '/booking',
                        arguments: {
                          'therapistId': t['uid'] ?? t['docId'],
                          'therapistName': name,
                        },
                      ),
                      // NEW
                      data: t,
                      onBookSlot: (day, time) => Navigator.pushNamed(
                        context,
                        '/booking',
                        arguments: {
                          'therapistId': t['uid'] ?? t['docId'],
                          'therapistName': name,
                          'slot': {'day': day, 'time': time},
                          'price': t['pricePerSession'] ?? t['price'] ?? 50,
                        },
                      ),
                    );

                  },
                ),
              ),
        ]
        else ...[
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Row(
                children: [
                  Text(
                    'Featured therapists',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/therapist-list'),
                    child: const Text('See all'),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverList.separated(
              itemCount: featuredTherapists.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final t = featuredTherapists[i];
                final name = (t['name'] as String?) ?? 'Therapist';
                final title = (t['title'] as String?) ?? '';
                final rating = ((t['rating'] as num?) ?? 0).toDouble();
                final reviews = ((t['reviews'] as num?) ?? 0).toInt();
                final avatar = (t['avatar'] as String?) ?? _initials(name);

                return _TherapistListCard(
                  name: name,
                  subtitle: title,
                  rating: rating,
                  reviews: reviews,
                  avatarText: avatar,
                  onTap: () => Navigator.pushNamed(
                    context,
                    '/therapist-detail',
                    arguments: {
                      'therapistId': (t['uid'] ?? t['docId']).toString(),
                    },
                  ),
                  onBook: () => Navigator.pushNamed(
                    context,
                    '/booking',
                    arguments: {
                      'therapistId': t['uid'] ?? t['docId'],
                      'therapistName': name,
                    },
                  ),
                  // NEW
                  data: t,
                  onBookSlot: (day, time) => Navigator.pushNamed(
                    context,
                    '/booking',
                    arguments: {
                      'therapistId': t['uid'] ?? t['docId'],
                      'therapistName': name,
                      'slot': {'day': day, 'time': time},
                      'price': t['pricePerSession'] ?? t['price'] ?? 50,
                    },
                  ),
                );

              },
            ),
          ),
        ],
      ],
    );
  }
}

/// ------------------------------
/// THERAPIST HOME (dashboard)
/// ------------------------------
class _TherapistHome extends StatelessWidget {
  const _TherapistHome({
    required this.kpiReviews,
    required this.kpiBookings,
    required this.kpiPatients,
    required this.kpiRevenue,
    required this.patients,
    required this.recentReviews,
    required this.recentActivities,
    // NEW
    required this.activityVisibleCount,
    required this.canShowMoreActivities,
    required this.canShowLessActivities,
    required this.onShowMoreActivities,
    required this.onShowLessActivities,
  });

  final int kpiReviews;
  final int kpiBookings;
  final int kpiPatients;
  final num kpiRevenue;

  final List<_PatientRow> patients;
  final List<_ReviewRow> recentReviews;

  /// merged Bookings + Notifications + Reviews (activity)
  final List<_ActivityRow> recentActivities;

  // NEW (activity controls)
  final int activityVisibleCount;
  final bool canShowMoreActivities;
  final bool canShowLessActivities;
  final VoidCallback onShowMoreActivities;
  final VoidCallback onShowLessActivities;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // how many to show now (cap at 15, default 5)
    final cap = recentActivities.length < 15 ? recentActivities.length : 15;
    final showCount = activityVisibleCount < cap ? activityVisibleCount : cap;
    final hasInternalScroll = showCount > 5;

    // estimate a nice height when scroll is enabled (about 5.5 tiles)
    final double scrollHeight = 72.0 * 5.5;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPIs 2x2 (fixed)
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, // always 2x2
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.9,
            ),
            children: [
              _KpiCard(
                label: 'Total Reviews',
                value: kpiReviews.toString(),
                icon: Icons.reviews_rounded,
              ),
              _KpiCard(
                label: 'Total Bookings',
                value: kpiBookings.toString(),
                icon: Icons.event_available_rounded,
              ),
              _KpiCard(
                label: 'Total Patients',
                value: kpiPatients.toString(),
                icon: Icons.group_rounded,
              ),
              _KpiCard(
                label: 'Total Revenue',
                value: _fmtCurrency(kpiRevenue),
                icon: Icons.payments_rounded,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Patients list
          Text(
            'Patients',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (patients.isEmpty)
            _EmptyCard(
              text:
              'Patients you’ve met with will appear here after their first booking.',
            )
          else
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(context).dividerColor.withOpacity(0.5),
                ),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: patients.length,
                separatorBuilder: (_, __) => const Divider(height: 0),
                itemBuilder: (ctx, i) {
                  final p = patients[i];
                  return ListTile(
                    leading: CircleAvatar(child: Text(_initials(p.name))),
                    title: Text(
                      p.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      p.lastInteraction != null
                          ? 'Last session • ${_fmtDate(p.lastInteraction!)}'
                          : 'Last session • —',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: FilledButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        ctx,
                        '/chats',
                        arguments: {
                          'peerId': p.uid,
                          'peerName': p.name,
                          'peerEmail': p.email,
                        },
                      ),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                      label: const Text('Chat'),
                    ),
                    onTap: () => Navigator.pushNamed(
                      ctx,
                      '/chats',
                      arguments: {
                        'peerId': p.uid,
                        'peerName': p.name,
                        'peerEmail': p.email,
                      },
                    ),
                  );
                },
              ),
            ),

          const SizedBox(height: 16),

          // Recent activity
          Text(
            'Recent activity',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (recentReviews.isEmpty && recentActivities.isEmpty)
            const _EmptyCard(
              text: 'New reviews, bookings, and alerts will show here.',
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ——— Recent Reviews (header + tiny count pill + tighter spacing)
                if (recentReviews.isNotEmpty) ...[
                  Row(
                    children: [
                      const _SectionCaption('Recent Reviews'),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${recentReviews.length}',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < recentReviews.length; i++) ...[
                    _ReviewTile(recentReviews[i]),
                    if (i != recentReviews.length - 1) const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                ],

                // ——— Activities (bookings • notifications • reviews) with internal scroll
                if (recentActivities.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const _SectionCaption('Latest Bookings • Notifications • Reviews'),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$showCount',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: Theme.of(context).dividerColor.withOpacity(0.5),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeInOut,
                      child: SizedBox(
                        height: hasInternalScroll ? scrollHeight : null,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          shrinkWrap: !hasInternalScroll,
                          primary: false,
                          physics: hasInternalScroll
                              ? const ClampingScrollPhysics()
                              : const NeverScrollableScrollPhysics(),
                          itemCount: showCount,
                          separatorBuilder: (_, __) => const Divider(height: 0),
                          itemBuilder: (_, i) => _ActivityTile(row: recentActivities[i]),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 8),

                  // ——— Actions (responsive; sits under the card)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (canShowLessActivities)
                          OutlinedButton.icon(
                            onPressed: onShowLessActivities,
                            icon: const Icon(Icons.expand_less_rounded, size: 18),
                            label: const Text('Show less'),
                          ),
                        if (canShowMoreActivities)
                          FilledButton.icon(
                            onPressed: onShowMoreActivities,
                            icon: const Icon(Icons.expand_more_rounded, size: 18),
                            label: const Text('Show more'),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// =======================
/// BOOKINGS TAB
/// =======================
class _BookingsTab extends StatelessWidget {
  const _BookingsTab();

  @override
  Widget build(BuildContext context) {
    return _TabWrap(
      icon: Icons.event_rounded,
      title: 'Your bookings',
      child: Column(
        children: [
          _TabButton(
            icon: Icons.history_rounded,
            label: 'View booking history',
            onTap: () => Navigator.pushNamed(context, '/booking-history'),
          ),
          _TabButton(
            icon: Icons.add_rounded,
            label: 'Book a new session',
            onTap: () => Navigator.pushNamed(context, '/therapist-list'),
          ),
        ],
      ),
    );
  }
}

/// =======================
/// MESSAGES TAB
/// =======================
class _MessagesTab extends StatelessWidget {
  const _MessagesTab();

  @override
  Widget build(BuildContext context) {
    return _TabWrap(
      icon: Icons.chat_bubble_rounded,
      title: 'Your messages',
      child: Column(
        children: [
          _TabButton(
            icon: Icons.forum_rounded,
            label: 'Open chat list',
            onTap: () => Navigator.pushNamed(context, '/chats'),
          ),
          _TabButton(
            icon: Icons.add_comment_rounded,
            label: 'Start a new chat',
            onTap: () => Navigator.pushNamed(context, '/therapist-list'),
          ),
        ],
      ),
    );
  }
}

/// =======================
/// PROFILE TAB
/// =======================
class _ProfileTab extends StatelessWidget {
  const _ProfileTab();

  @override
  Widget build(BuildContext context) {
    return _TabWrap(
      icon: Icons.person_rounded,
      title: 'Your profile',
      child: Column(
        children: [
          _TabButton(
            icon: Icons.person_outline_rounded,
            label: 'View profile',
            onTap: () => Navigator.pushNamed(context, '/user-profile'),
          ),
          _TabButton(
            icon: Icons.edit_rounded,
            label: 'Edit profile',
            onTap: () => Navigator.pushNamed(context, '/edit-profile'),
          ),
          _TabButton(
            icon: Icons.payment_rounded,
            label: 'Payment methods',
            onTap: () => Navigator.pushNamed(context, '/payment-methods'),
          ),
          _TabButton(
            icon: Icons.settings_rounded,
            label: 'Settings',
            onTap: () => Navigator.pushNamed(context, '/settings'),
          ),
        ],
      ),
    );
  }
}

/// ==============
/// Shared pieces
/// ==============
class _TabWrap extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;

  const _TabWrap({required this.icon, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56),
              const SizedBox(height: 10),
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _TabButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  const _Chip(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: ActionChip(
        label: Text(label),
        onPressed: () =>
            Navigator.pushNamed(context, '/allSpecs', arguments: label),
      ),
    );
  }
}

// ==============================
// Preply-style responsive card
// Drop-in replacement for _TherapistListCard
// ==============================


class _TherapistListCard extends StatelessWidget {
  const _TherapistListCard({
    required this.name,
    required this.subtitle,
    required this.rating,
    required this.reviews,
    required this.avatarText,
    required this.onTap,
    required this.onBook, // kept for slot / availability taps
    this.data,
    this.onBookSlot,
  });

  final String name;
  final String subtitle;
  final double rating;
  final int reviews;
  final String avatarText;
  final VoidCallback onTap;
  final VoidCallback onBook;
  final Map<String, dynamic>? data;
  final void Function(String day, String time)? onBookSlot;

  @override
  Widget build(BuildContext context) {
    final m = data ?? const <String, dynamic>{};
    final scheme = Theme.of(context).colorScheme;
    final text   = Theme.of(context).textTheme;

    // ---------- Resolve data safely ----------
    final String? photoUrl = _str(m['photoUrl']);
    final bool verified    = (m['licenseVerified'] == true);
    final bool isOnline    = (m['isOnline'] == true);

    final int priceMajor = _asInt(m['pricePerSession'])
        ?? _asInt(m['price'])
        ?? (_asInt(m['amountCents']) != null ? (_asInt(m['amountCents'])! / 100).round() : null)
        ?? 0;
    final int sessionMin  = _asInt(m['sessionMinutes']) ?? 50;
    final String currency = (_str(m['currency']) ?? 'USD').toUpperCase();

    final int? expYears   = _asInt(m['experienceYears']);
    final int students    = _asInt(m['students']) ?? _asInt(m['studentsCount']) ?? 0;
    final int lessons     = _asInt(m['lessons'])  ?? _asInt(m['lessonsCount'])  ?? 0;

    final List<String> langs = ((m['languages'] as List?)?.whereType<String>().toList() ?? const [])
        .map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final String? quote = _str(m['quote']) ?? _str(m['studentsSay']);
    final String bio    = (_str(m['bio']) ?? '').trim();

    final List<_SlotView> slots = _readSlots(m).take(4).toList();

    final bool tagProfessional = (expYears ?? 0) >= 3;
    final bool tagTopTutor     = rating >= 4.8 && reviews >= 20;

    final String? countryCode = _str(m['country']) ?? _str(m['countryCode']);
    final String? flag        = countryCode == null ? null : _flagEmoji(countryCode);

    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final bool tiny    = w < 340;
        final bool tight   = w < 360;
        final bool medium  = w < 420;

        final double ph        = math.max(80, math.min(112, w * 0.22));
        final double titleFs   = tiny ? 15 : (tight ? 16 : 18);
        final double priceFs   = tiny ? 18 : (tight ? 20 : 22);
        final int taglineLines = tight ? 1 : 2;
        final double starSz    = tiny ? 14 : 18;

        final ratingSummary = Flexible(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _RatingSummary(
                rating: rating,
                reviews: reviews,
                starSize: starSz,
              ),
            ),
          ),
        );

        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.5)),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withOpacity(0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ================= TOP ROW =================
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Avatar (rating/reviews badge REMOVED)
                      SizedBox(
                        width: ph, height: ph,
                        child: Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                color: scheme.surfaceVariant.withOpacity(.35),
                                child: (photoUrl == null || photoUrl.isEmpty)
                                    ? Center(child: CircleAvatar(radius: ph / 3, child: Text(avatarText)))
                                    : Image.network(
                                  photoUrl, width: ph, height: ph, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Center(child: CircleAvatar(radius: ph / 3, child: Text(avatarText))),
                                ),
                              ),
                            ),
                            if (isOnline)
                              Positioned(
                                right: 6, bottom: 6,
                                child: Container(
                                  width: 12, height: 12,
                                  decoration: BoxDecoration(
                                    color: Colors.green,
                                    border: Border.all(color: Colors.white, width: 2),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            // (removed) _RatingBadge overlay
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Main meta + price/rating
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // name + verified + flag
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontSize: titleFs,
                                    ),
                                  ),
                                ),
                                if (flag != null) ...[
                                  const SizedBox(width: 6),
                                  Text(flag, style: const TextStyle(fontSize: 16)),
                                ],
                                if (verified) ...[
                                  const SizedBox(width: 6),
                                  Icon(Icons.verified_rounded, size: 18, color: Colors.green.shade600),
                                ],
                              ],
                            ),

                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8, runSpacing: 6,
                              children: [
                                if (tagProfessional)
                                  const _TagChip(label: 'Professional', fg: Colors.white, bg: Color(0xFF2E7D32)),
                                if (tagTopTutor)
                                  const _TagChip(label: 'Super Tutor', bg: Color(0xFFF9E8F0)),
                              ],
                            ),

                            const SizedBox(height: 8),

                            // price left • rating right (kept)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_currencyPrefix(currency)}$priceMajor',
                                        style: text.titleLarge?.copyWith(fontWeight: FontWeight.w900, fontSize: priceFs),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$sessionMin-min lesson',
                                        style: text.bodyMedium?.copyWith(color: text.bodyMedium?.color?.withOpacity(.70)),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ratingSummary, // still shows rating/reviews (not on the image)
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // ================= TAGLINE / TITLE =================
                  finalTagline(subtitle, bio).isNotEmpty
                      ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      finalTagline(subtitle, bio),
                      maxLines: taglineLines,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  )
                      : const SizedBox(height: 8),

                  // ================= STATS ROW =================
                  const SizedBox(height: 8),
                  _DotText(
                    parts: [
                      if (students > 0) '${_shortNum(students)} students',
                      if (lessons  > 0) '${_shortNum(lessons)} lessons',
                      if (langs.isNotEmpty) _prettyLangs(langs),
                    ],
                    style: text.bodyMedium?.copyWith(color: text.bodyMedium?.color?.withOpacity(.80)),
                  ),

                  // ================= BIO =================
                  if (bio.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      bio,
                      maxLines: medium ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium,
                    ),
                  ],

                  // ================= “Students say …” =================
                  if ((quote ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.format_quote_rounded, size: 18, color: scheme.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Students say ${quote!.trim()}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(color: text.bodyMedium?.color?.withOpacity(.85)),
                          ),
                        ),
                      ],
                    ),
                  ],

                  // ================= SLOTS / AVAILABILITY =================
                  const SizedBox(height: 12),
                  if (slots.isNotEmpty)
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: slots.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final s = slots[i];
                          return ActionChip(
                            label: Text('${s.day} • ${s.time}'),
                            onPressed: () => onBookSlot != null ? onBookSlot!(s.day, s.time) : onBook(),
                          );
                        },
                      ),
                    )
                  else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: onBook,
                        icon: const Icon(Icons.event_available_rounded),
                        label: const Text('See availability'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------- tiny helpers ----------
  static String? _str(dynamic v) => (v is String && v.trim().isNotEmpty) ? v : null;
  static int? _asInt(dynamic v) { if (v is int) return v; if (v is num) return v.toInt(); if (v is String) return int.tryParse(v); return null; }
  static String _currencyPrefix(String cur) { switch (cur.toUpperCase()) { case 'USD': return '\$'; case 'EUR': return '€'; case 'GBP': return '£'; case 'PKR': return '₨ '; default: return ''; } }
  static String finalTagline(String subtitle, String bio) { final s = subtitle.trim(); if (s.isNotEmpty) return s; final b = bio.trim(); if (b.isEmpty) return ''; final dot = b.indexOf(RegExp(r'[.!?]')); return dot > 0 ? b.substring(0, dot + 1) : b; }
  static String _prettyLangs(List<String> langs) { if (langs.length <= 2) return langs.join(', '); return '${langs[0]}, ${langs[1]} +${langs.length - 2}'; }
  static List<_SlotView> _readSlots(Map<String, dynamic> m) { final raw = m['availableSlots']; final out = <_SlotView>[]; if (raw is List && raw.isNotEmpty) { for (final s in raw) { if (s is String) { final dt = DateTime.tryParse(s); if (dt != null) out.add(_SlotView(day: _prettyDay(dt), time: _prettyTime(dt))); } else if (s is Map) { final day = _str(s['day']) ?? ''; final time = _str(s['time']) ?? ''; if (day.isNotEmpty && time.isNotEmpty) out.add(_SlotView(day: day, time: time)); } } } return out; }
  static String _prettyDay(DateTime dt) { final now = DateTime.now(); final today = DateTime(now.year, now.month, now.day); final d = DateTime(dt.year, dt.month, dt.day); if (d == today) return 'Today'; if (d == today.add(const Duration(days: 1))) return 'Tomorrow'; const names = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun']; return names[(dt.weekday - 1) % 7]; }
  static String _prettyTime(DateTime dt) { final h = dt.hour; final m = dt.minute.toString().padLeft(2, '0'); final am = h < 12; final hh = (h % 12 == 0) ? 12 : (h % 12); return '$hh:$m ${am ? 'AM' : 'PM'}'; }
  static String _flagEmoji(String countryCode) { final cc = countryCode.toUpperCase(); if (cc.length != 2) return ''; const int base = 0x1F1E6; final int a = base + (cc.codeUnitAt(0) - 65); final int b = base + (cc.codeUnitAt(1) - 65); return String.fromCharCode(a) + String.fromCharCode(b); }
}

// Small corner badge: ★ 4.9 (62)
class _RatingBadge extends StatelessWidget {
  const _RatingBadge({required this.rating, required this.reviews});
  final double rating;
  final int reviews;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final String rText = rating.isFinite ? rating.toStringAsFixed(1) : '0.0';
    final base = t.labelSmall;

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Theme.of(context).dividerColor.withOpacity(0.6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000), // subtle shadow
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, size: 14, color: Colors.amber),
            const SizedBox(width: 4),
            Text(
              rText,
              style: t.labelMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 4),
            Text(
              '(${_shortReviews(reviews)})',
              style: base?.copyWith(color: base.color?.withOpacity(.75)),
            ),
          ],
        ),
      ),
    );
  }

  static String _shortReviews(int n) {
    if (n >= 1000000) {
      final v = (n / 1000000);
      return v == v.truncateToDouble() ? '${v.toInt()}M' : '${v.toStringAsFixed(1)}M';
    }
    if (n >= 1000) {
      final v = (n / 1000);
      return v == v.truncateToDouble() ? '${v.toInt()}k' : '${v.toStringAsFixed(1)}k';
    }
    return '$n';
  }
}

class _RatingSummary extends StatelessWidget {
  final double rating;
  final int reviews;
  final double starSize;
  const _RatingSummary({required this.rating, required this.reviews, required this.starSize});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: starSize, color: Colors.amber),
        const SizedBox(width: 4),
        Text(
          rating.isFinite ? rating.toStringAsFixed(1) : '0.0',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 6),
        Text(
          '${_shortNum(reviews)} reviews',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodyMedium?.copyWith(color: t.bodyMedium?.color?.withOpacity(.70)),
        ),
      ],
    );
  }
}

String _shortNum(int n) {
  if (n >= 1000000) {
    final v = n / 1000000;
    return v == v.truncateToDouble() ? '${v.toInt()}M' : '${v.toStringAsFixed(1)}M';
  }
  if (n >= 1000) {
    final v = n / 1000;
    return v == v.truncateToDouble() ? '${v.toInt()}k' : '${v.toStringAsFixed(1)}k';
  }
  return '$n';
}

// Small “•” separated text that gracefully wraps on narrow phones
class _DotText extends StatelessWidget {
  const _DotText({required this.parts, this.style});
  final List<String> parts;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final items = parts.where((e) => e.trim().isNotEmpty).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (int i = 0; i < items.length; i++) ...[
          Text(items[i], style: style),
          if (i != items.length - 1) Text('•', style: style),
        ],
      ],
    );
  }
}

// Soft tag chip (“Professional”, “Super Tutor”)
class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, this.bg, this.fg, this.icon});
  final String label;
  final Color? bg;        // background color (we keep your 0xFFE7EFFD)
  final Color? fg;        // text/icon color
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg ?? Theme.of(context).colorScheme.surfaceVariant.withOpacity(.65),
        borderRadius: BorderRadius.circular(999),
        // subtle separation on white without changing bg color
        border: Border.all(color: Colors.black.withOpacity(isLight ? 0.06 : 0.12)),
        boxShadow: isLight
            ? [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg ?? Colors.white),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: fg ?? Colors.white, // white text as requested
            ),
          ),
        ],
      ),
    );
  }
}

// Minimal slot view model (same as yours)
class _SlotView {
  final String day;
  final String time;
  const _SlotView({required this.day, required this.time});
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    final valueStyle = Theme.of(context)
        .textTheme
        .titleLarge
        ?.copyWith(fontWeight: FontWeight.w800);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icon, size: 28, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: labelStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Text(value, style: valueStyle),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile(this.r);
  final _ReviewRow r;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final filled = List.generate(
      r.rating.clamp(0, 5),
          (_) => const Icon(Icons.star_rounded, size: 18, color: Colors.amber),
    );
    final hollow = List.generate(
      (5 - r.rating.clamp(0, 5)),
          (_) => Icon(Icons.star_border_rounded, size: 18, color: scheme.onSurfaceVariant),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // header
            Row(
              children: [
                CircleAvatar(radius: 16, child: Text(_initials(r.authorName))),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    r.authorName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (r.createdAt != null)
                  Text(
                    _fmtDate(r.createdAt!),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [...filled, ...hollow, const SizedBox(width: 8), Text('${r.rating}/5')]),
            if (r.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(r.text),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.row});
  final _ActivityRow row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final Color iconColor = switch (row.icon) {
      Icons.star_rate_rounded => Colors.amber,
      Icons.cancel_rounded => Colors.redAccent,
      Icons.check_circle_rounded => Colors.green,
      Icons.schedule_rounded => Colors.blueGrey,
      Icons.notifications_rounded => scheme.primary,
      _ => scheme.primary,
    };

    return ListTile(
      leading: Icon(row.icon, color: iconColor),
      title: Text(row.label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: (row.meta != null || row.when != null)
          ? Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.meta != null)
            Text(row.meta!, style: Theme.of(context).textTheme.bodySmall),
          if (row.when != null)
            Text('Updated • ${_fmtDate(row.when!)}', style:Theme.of(context).textTheme.bodySmall),
        ],
      )
          : null,
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final border =
    BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text),
      ),
    );
  }
}

class _SectionCaption extends StatelessWidget {
  const _SectionCaption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: .2);
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(text, style: style),
    );
  }
}

/// Models for local rows
class _PatientRow {
  final String uid;
  final String name;
  final String email;
  final DateTime? lastInteraction;
  const _PatientRow({
    required this.uid,
    required this.name,
    required this.email,
    required this.lastInteraction,
  });
}

class _ReviewRow {
  final String authorName;
  final int rating;
  final String text;
  final DateTime? createdAt;
  const _ReviewRow({
    required this.authorName,
    required this.rating,
    required this.text,
    required this.createdAt,
  });
}

class _ActivityRow {
  final String label;
  final DateTime? when; // used for sorting (updated/created at)
  final IconData icon;
  final String? meta;   // NEW: human text like "Scheduled • 2025-08-16 • 3:00–3:30 PM"
  const _ActivityRow({
    required this.label,
    required this.when,
    required this.icon,
    this.meta,
  });
}

/// Helpers
String _initials(String name) {
  final parts =
  name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _fmtDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

String _fmtCurrency(num amount) {
  final v = amount.toStringAsFixed(amount.truncateToDouble() == amount ? 0 : 2);
  return '\$$v';
}

// Turn many possible shapes into a DateTime
DateTime? _asDateTime(dynamic v) {
  if (v == null) return null;
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is int) {
    // heuristics: seconds vs milliseconds
    return v > 1000000000000
        ? DateTime.fromMillisecondsSinceEpoch(v)
        : DateTime.fromMillisecondsSinceEpoch(v * 1000);
  }
  if (v is String) {
    // Try "YYYY-MM-DD HH:mm", ISO, etc.
    return DateTime.tryParse(v);
  }
  return null;
}

DateTime? _firstTsInMap(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final dt = _asDateTime(m[k]);
    if (dt != null) return dt;
  }
  return null;
}

DateTime? _combineDateAndTime(Map<String, dynamic> m, String dateKey, String timeKey) {
  final d = m[dateKey];
  final t = m[timeKey];
  if (d is String && t is String) {
    return DateTime.tryParse('$d $t') ?? DateTime.tryParse('${d}T$t');
  }
  return null;
}

// Pull a scheduled START from common booking/notification fields
DateTime? _scheduledStartFrom(Map<String, dynamic> m) {
  return _firstTsInMap(m, [
    'startAt','start','scheduledAt','appointmentAt','slotStart','startTime'
  ]) ??
      _combineDateAndTime(m, 'date', 'time') ??
      _combineDateAndTime(m, 'scheduledDate', 'scheduledTime') ??
      _combineDateAndTime(m, 'appointmentDate', 'appointmentTime');
}

// Pull a scheduled END; infer from duration if present
DateTime? _scheduledEndFrom(Map<String, dynamic> m) {
  final s = _scheduledStartFrom(m);
  final e = _firstTsInMap(m, ['endAt','end','slotEnd','endTime']) ??
      _combineDateAndTime(m, 'date', 'endTime');
  if (e != null) return e;

  if (s != null) {
    num? durMin;
    for (final k in const ['durationMinutes','durationMin','duration']) {
      final v = m[k];
      if (v is num) { durMin = v; break; }
    }
    if (durMin != null) return s.add(Duration(minutes: durMin.toInt()));
  }
  return null;
}

// Time formatting (no intl dependency)
String _fmtTime(DateTime d) {
  final h24 = d.hour;
  final m = d.minute.toString().padLeft(2, '0');
  final ampm = h24 >= 12 ? 'PM' : 'AM';
  final h12 = (h24 % 12 == 0) ? 12 : (h24 % 12);
  return '$h12:$m $ampm';
}

// "2025-08-16 • 3:00–3:30 PM" or spanning days
String _fmtDateTimeRange(DateTime start, [DateTime? end]) {
  if (end == null) return '${_fmtDate(start)} • ${_fmtTime(start)}';
  final sameDay = start.year == end.year && start.month == end.month && start.day == end.day;
  return sameDay
      ? '${_fmtDate(start)} • ${_fmtTime(start)}–${_fmtTime(end)}'
      : '${_fmtDate(start)} • ${_fmtTime(start)} → ${_fmtDate(end)} • ${_fmtTime(end)}';
}
