// lib/features/home/therapist_detail_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../models/review_model.dart';
import '../../repositories/review_repository.dart';
import '../../repositories/booking_repository.dart';

class TherapistDetailScreen extends StatefulWidget {
  const TherapistDetailScreen({super.key});

  @override
  State<TherapistDetailScreen> createState() => _TherapistDetailScreenState();
}

class _TherapistDetailScreenState extends State<TherapistDetailScreen> {
  bool _loading = true;
  String? _error;
  bool _didBootstrap = false;

  Map<String, dynamic> _t = {};
  String? _docId; // therapists/{docId}
  String? _uid;   // therapists.uid

  // media for view
  String? _photoUrlView;
  String? _videoUrlView;

  // aggregates
  double _avgRating = 0;
  int _reviewsCount = 0;
  List<ReviewModel> _recentReviews = [];

  // pricing + slots
  int _price = 50;
  String _currency = 'USD';
  int _sessionMinutes = 50;
  List<_Slot> _slots = const [];

  // review form
  final TextEditingController _reviewCtrl = TextEditingController();
  int _myRating = 0;
  bool _submitting = false;

  // gating
  bool _hasBooked = false;  // has any past or upcoming booking with this therapist
  bool _isSelf = false;     // viewing own profile
  bool get _canViewPrivate => _isSelf || _hasBooked;
  bool get _canWriteReview => !_isSelf && _hasBooked;

  // location reveal (eye button)
  bool _locationRevealed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didBootstrap) {
      _didBootstrap = true;
      _load();
    }
  }

  @override
  void dispose() {
    _reviewCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

      // ---- Robust arg intake ----
      final String? argDocId   = _firstNonEmptyString(args, ['__docId', 'docId', 'email']);
      final String? idOrDocId  = _firstNonEmptyString(args, ['therapistId', 'id']);
      final String? argUid     = _firstNonEmptyString(args, ['uid', 'therapistUid', 'userId']);

      // hints (safe fallbacks)
      final String? hintName      = args?['name'] as String?;
      final String? hintAvatar    = args?['avatar'] as String?;
      final int?    hintPrice     = (args?['price'] as num?)?.toInt();
      final double? hintRating    = (args?['rating'] as num?)?.toDouble();
      final int?    hintReviews   = (args?['reviews'] as num?)?.toInt();
      final String? hintSpecialty = args?['specialty'] as String?;
      final String? hintPhotoUrl  = (args?['photoUrl'] as String?)?.trim();
      final String? hintIntroUrl  = ((args?['introVideoUrl'] as String?) ??
          (args?['videoUrl'] as String?))?.trim();

      // ---- Resolve therapist doc ----
      final coll = FirebaseFirestore.instance.collection('therapists');
      DocumentSnapshot<Map<String, dynamic>>? doc;

      if (argDocId != null && argDocId.isNotEmpty) {
        final tryDoc = await coll.doc(argDocId).get();
        if (tryDoc.exists) doc = tryDoc;
      }
      if (doc == null && idOrDocId != null && idOrDocId.isNotEmpty) {
        final tryDoc = await coll.doc(idOrDocId).get();
        if (tryDoc.exists) doc = tryDoc;
      }
      if (doc == null && argUid != null && argUid.isNotEmpty) {
        final q = await coll.where('uid', isEqualTo: argUid.trim()).limit(1).get();
        if (q.docs.isNotEmpty) doc = q.docs.first;
      }
      if (doc == null && idOrDocId != null && idOrDocId.isNotEmpty) {
        final q = await coll.where('uid', isEqualTo: idOrDocId.trim()).limit(1).get();
        if (q.docs.isNotEmpty) doc = q.docs.first;
      }

      Map<String, dynamic> m;
      if (doc != null && doc.exists) {
        m = doc.data() ?? {};
        _docId = doc.id;
      } else {
        // Hints-only fallback keeps the page functional
        m = {
          'name': hintName ?? 'Therapist',
          'title': hintSpecialty ?? 'Therapist',
          'avatar': hintAvatar ?? _initials(hintName ?? 'Therapist'),
          'pricePerSession': hintPrice ?? 50,
          'rating': hintRating ?? 0.0,
          'reviews': hintReviews ?? 0,
          if (hintPhotoUrl != null) 'photoUrl': hintPhotoUrl,
          if (hintIntroUrl != null) 'introVideoUrl': hintIntroUrl,
        };
      }

      _t = m;
      _uid = (_t['uid'] as String?)?.trim() ?? argUid ?? idOrDocId;

      // Pricing/session
      _price = (_t['pricePerSession'] as num?)?.toInt() ?? hintPrice ?? 50;
      _currency = ((_t['currency'] as String?) ?? 'USD').toUpperCase();
      _sessionMinutes = (_t['sessionMinutes'] as num?)?.toInt() ?? 50;

      // Media (prefer doc, fall back to hints)
      _photoUrlView = ((_t['photoUrl'] as String?) ?? hintPhotoUrl)?.trim();
      _videoUrlView = ((_t['introVideoUrl'] as String?) ??
          (_t['videoUrl'] as String?) ??
          hintIntroUrl)?.trim();

      // Reviews
      await _loadReviewsViaRepo();

      // Access gating (needs _uid)
      await _computeAccess();

      // Slots
      _slots = await _loadSlots();

      if (mounted) setState(() {});
    } catch (e) {
      _error = 'Could not load therapist: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _computeAccess() async {
    _hasBooked = false;
    _isSelf = false;

    final me = FirebaseAuth.instance.currentUser;
    if (me == null || _uid == null || _uid!.isEmpty) {
      setState(() {});
      return;
    }
    _isSelf = me.uid == _uid;

    try {
      final up = await BookingRepository.instance
          .listUpcoming(uid: me.uid, isTherapist: false, limit: 200);
      final past = await BookingRepository.instance
          .listPast(uid: me.uid, isTherapist: false, limit: 200);
      _hasBooked = [...up, ...past].any((b) => (b.therapistId ?? '').trim() == _uid);
    } catch (_) {
      _hasBooked = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _submitReview() async {
    if (!_canWriteReview) {
      _showBookConfirmDialog(); // no auto-redirect
      return;
    }

    if (_uid == null || _uid!.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Therapist not resolved yet.')),
      );
      return;
    }
    if (_myRating < 1 || _myRating > 5) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a rating (1–5 stars).')),
      );
      return;
    }
    final text = _reviewCtrl.text.trim();
    if (text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please write a short review.')),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      // sign-in gate
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sign in required'),
          content: const Text('You need to sign in to post a review.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign in')),
          ],
        ),
      );
      if (go == true && mounted) Navigator.pushNamed(context, '/login');
      return;
    }

    setState(() => _submitting = true);
    try {
      await ReviewRepository.instance.addReview(
        therapistUid: _uid!,
        therapistDocId: _docId,
        userId: user.uid,
        userEmail: user.email,
        userName: user.displayName ??
            (user.email != null ? user.email!.split('@').first : 'Patient'),
        rating: _myRating,
        text: text,
      );

      _reviewCtrl.clear();
      setState(() => _myRating = 0);

      await _loadReviewsViaRepo();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Thanks! Your review has been posted.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not post review: $e')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _loadReviewsViaRepo() async {
    _avgRating = 0;
    _reviewsCount = 0;
    _recentReviews = [];
    if (_uid == null || _uid!.isEmpty) return;

    final repo = ReviewRepository.instance;
    final recent = await repo.fetchRecentReviews(therapistUid: _uid!, limit: 200);
    _recentReviews = recent;

    final docRating = (_t['rating'] is num) ? (_t['rating'] as num).toDouble() : null;
    final docReviews = (_t['reviews'] is num) ? (_t['reviews'] as num).toInt() : null;

    if (docRating != null && docReviews != null && docReviews >= 0) {
      _avgRating = docRating;
      _reviewsCount = docReviews;
    } else if (recent.isNotEmpty) {
      final sum = recent.fold<double>(0, (p, e) => p + e.rating);
      _avgRating = sum / recent.length;
      _reviewsCount = recent.length;
    } else {
      _avgRating = 0;
      _reviewsCount = 0;
    }
  }

  Future<List<_Slot>> _loadSlots() async {
    final raw = _t['availableSlots'];
    if (raw is List && raw.isNotEmpty) {
      final out = <_Slot>[];
      for (final s in raw) {
        if (s is String) {
          final dt = DateTime.tryParse(s);
          if (dt != null) out.add(_Slot(day: _prettyDay(dt), time: _prettyTime(dt)));
        } else if (s is Map) {
          out.add(_Slot(day: (s['day'] as String?) ?? '', time: (s['time'] as String?) ?? ''));
        }
      }
      if (out.isNotEmpty) return out.take(10).toList();
    }

    final now = DateTime.now();
    return <_Slot>[
      _Slot(day: 'Today', time: '4:00 PM'),
      _Slot(day: 'Today', time: '7:30 PM'),
      _Slot(day: _weekday(now.add(const Duration(days: 1))), time: '10:00 AM'),
      _Slot(day: _weekday(now.add(const Duration(days: 1))), time: '1:30 PM'),
      _Slot(day: _weekday(now.add(const Duration(days: 2))), time: '3:00 PM'),
    ];
  }

  // ————— Booking flow helpers —————
  Future<void> _goToBooking() async {
    final name = (_t['name'] as String?) ?? 'Therapist';
    final idArg = _uid ?? _docId ?? (_t['id']?.toString() ?? '');
    Navigator.pushNamed(
      context,
      '/booking',
      arguments: {'therapistId': idArg, 'therapistName': name, 'price': _price},
    );
  }

  Future<void> _bookNow(_Slot slot) async {
    // ask first — no direct redirect
    final confirmed = await _showBookConfirmDialog();
    if (confirmed != true) return;

    final name = (_t['name'] as String?) ?? 'Therapist';
    final idArg = _uid ?? _docId ?? (_t['id']?.toString() ?? '');
    Navigator.pushNamed(
      context,
      '/booking',
      arguments: {
        'therapistId': idArg,
        'therapistName': name,
        'price': _price,
        'slot': {'day': slot.day, 'time': slot.time},
      },
    );
  }

  Future<bool?> _showBookConfirmDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Book a Session?'),
        content: const Text(
          'You need a booking to access private details and leave a review.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not Now')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Book a Session'),
          ),
        ],
      ),
    );
  }

  // ————— Location gating —————
  Future<void> _onViewLocationPressed() async {
    if (_canViewPrivate) {
      setState(() => _locationRevealed = true);
      return;
    }
    final go = await _showBookConfirmDialog();
    if (go == true) {
      await _goToBooking();
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (_t['name'] as String?) ?? 'Therapist';
    final title = (_t['title'] as String?) ?? (_t['specialty'] as String?) ?? 'Therapist';
    final initials = _initials(name);

    final bool licenseVerified = (_t['licenseVerified'] == true);
    final String licenseText = (_t['licenseNumber'] as String?) ??
        (_t['license'] as String?) ??
        (licenseVerified ? 'Verified License' : 'License');

    final rating = (_t['rating'] is num) ? (_t['rating'] as num).toDouble() : _avgRating;
    final reviewsCount = (_t['reviews'] is num) ? (_t['reviews'] as num).toInt() : _reviewsCount;

    final bio = (_t['bio'] as String?) ?? '';
    final about = bio.trim().isEmpty ? '—' : bio.trim();

    final telehealth = (_t['telehealth'] as bool?) ?? false;
    final inPerson = (_t['inPerson'] as bool?) ?? false;

    final specialties = ((_t['specialties'] as List?)?.whereType<String>().toList() ?? const []);
    final modalities = ((_t['modalities'] as List?)?.whereType<String>().toList() ?? const []);

    // Private details (never display actual address; reveal only status)
    final locationText = ((_t['location'] as String?) ??
        (_t['address'] as String?) ??
        (_t['officeAddress'] as String?) ??
        '').trim();
    final locationStatusText = locationText.isNotEmpty ? 'Location Available' : 'No Location Provided';

    final mediaQuery = MediaQuery.of(context);
    final isWide = mediaQuery.size.width >= 720;
    final maxWidth = isWide ? 920.0 : mediaQuery.size.width;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _ErrorState(error: _error!, onRetry: _load)
          : CustomScrollView(
        slivers: [
          _FancySliverAppBar(
            name: name,
            title: title,
            photoUrl: _photoUrlView,
            initials: initials,
            licenseVerified: licenseVerified,
            licenseText: licenseText,
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [_StatsStrip(
                      items: [
                        _StatData(icon: Icons.star_rounded, value: rating.toStringAsFixed(1), caption: 'rating', tint: Colors.amber),
                        _StatData(icon: Icons.attach_money_rounded, value: '${_currencyPrefix(_currency)}$_price', caption: 'per session'),
                        _StatData(icon: Icons.rate_review_rounded, value: '$reviewsCount', caption: 'reviews'),
                      ],
                    ),

                      const SizedBox(height: 16),
// === High demand banner (optional) ===
// To show: pass a real 48h count via _t['recentBookings48h'] (int).
                      if (((_t['recentBookings48h'] as num?)?.toInt() ?? 0) > 0)
                        _HighDemandBanner(
                          count48h: (_t['recentBookings48h'] as num).toInt(),
                        ),

                      const SizedBox(height: 24),


                      // Intro Video
                      _SectionHeader(title: 'Intro Video'),
                      const SizedBox(height: 10),
                      _BodyCard(const SizedBox.shrink(), childPadding: EdgeInsets.zero, childBuilder: (_) {
                        return _InlineVideoBox(url: _videoUrlView);
                      }),

                      const SizedBox(height: 24),

                      // About
                      _SectionHeader(title: 'About'),
                      const SizedBox(height: 10),
                      _BodyCard(Text(about)),

                      const SizedBox(height: 24),

                      _SectionHeader(title: 'I speak'),
                      const SizedBox(height: 12),
                      _BodyCard(
                        Builder(
                          builder: (_) {
                            final tags = _languagesToTags(_t['languages']);
                            return tags.isEmpty
                                ? const _EmptyCard(text: 'No languages provided.')
                                : _TagGroup(values: tags, icon: Icons.language_rounded);
                          },
                        ),
                      ),
                      const SizedBox(height: 24),


                      // Professional details
                      _SectionHeader(title: 'Professional Information'),
                      const SizedBox(height: 10),
                      _BodyCard(
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _InfoPill(icon: Icons.timer_rounded, label: 'Session', value: '$_sessionMinutes min'),
                            _InfoPill(icon: Icons.attach_money_rounded, label: 'Price', value: '${_currencyPrefix(_currency)}$_price'),
                            _InfoPill(icon: Icons.lan_rounded, label: 'Telehealth', value: telehealth ? 'Yes' : 'No'),
                            _InfoPill(icon: Icons.location_on_rounded, label: 'In-person', value: inPerson ? 'Yes' : 'No'),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Specializations
                      _SectionHeader(title: 'Specializations', subtitle: 'Areas of focus'),
                      const SizedBox(height: 12),
                      _BodyCard(
                        specialties.isEmpty
                            ? const _EmptyCard(text: 'No specialties provided.')
                            : _TagGroup(values: specialties, icon: Icons.local_offer_rounded),
                      ),

                      const SizedBox(height: 24),

                      // Modalities
                      _SectionHeader(title: 'Modalities', subtitle: 'Therapeutic approaches'),
                      const SizedBox(height: 12),
                      _BodyCard(
                        modalities.isEmpty
                            ? const _EmptyCard(text: 'No modalities listed.')
                            : _TagGroup(values: modalities, icon: Icons.spa_rounded),
                      ),


                      const SizedBox(height: 24),

                      // Education
                      _SectionHeader(title: 'Education'),
                      const SizedBox(height: 12),
                      _BodyCard(
                        Builder(
                          builder: (context) {
                            final items = _parseEducation(_t['education']);
                            if (items.isEmpty) return const _EmptyCard(text: 'No education provided.');
                            return Column(
                              children: [
                                for (final e in items)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.school_rounded, size: 20),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                e.title,
                                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                              ),
                                              if ((e.org ?? '').isNotEmpty)
                                                Text(e.org!, style: Theme.of(context).textTheme.bodySmall),
                                            ],
                                          ),
                                        ),
                                        if ((e.years ?? '').isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(left: 8, top: 2),
                                            child: _TagPill(text: e.years!), // reuse your pill style
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Location – gated by "view" (eye) button and booking
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const _SectionHeader(title: 'Location'),
                          IconButton(
                            tooltip: 'View',
                            icon: const Icon(Icons.visibility_rounded),
                            onPressed: _onViewLocationPressed,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _BodyCard(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_locationRevealed && _canViewPrivate)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.place_rounded),
                                title: Text(locationStatusText,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  'Location details are private and shown only to clients.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              )
                            else
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.lock_rounded),
                                title: const Text('Private • Tap the eye to request'),
                                subtitle: const Text('Booking required to view status.'),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Available slots
                      _SectionHeader(title: 'Available Slots'),
                      const SizedBox(height: 10),
                      _BodyCard(
                        _slots.isEmpty
                            ? const _EmptyCard(text: 'No slots available.')
                            : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in _slots)
                              ActionChip(
                                label: Text('${s.day} • ${s.time}'),
                                onPressed: () => _bookNow(s),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Reviews
                      _ReviewsSection(
                        avgRating: _avgRating,
                        count: _reviewsCount,
                        recent: _recentReviews,
                        reviewCtrl: _reviewCtrl,
                        myRating: _myRating,
                        onStarTap: (v) {
                          if (!_canWriteReview) {
                            _showBookConfirmDialog();
                            return;
                          }
                          setState(() => _myRating = v);
                        },
                        submitting: _submitting,
                        onSubmit: _submitReview,
                        isCompact: mediaQuery.size.width < 380,
                        canReview: _canWriteReview,
                        onRequireBooking: () => _showBookConfirmDialog(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: (!_loading && _slots.isNotEmpty)
          ? FloatingActionButton.extended(
        onPressed: () async {
          final confirmed = await _showBookConfirmDialog();
          if (confirmed == true) await _goToBooking();
        },
        icon: const Icon(Icons.event_available_rounded),
        label: const Text('Book now'),
      )
          : null,
    );
  }

  String? _firstNonEmptyString(Map<String, dynamic>? m, List<String> keys) {
    if (m == null) return null;
    for (final k in keys) {
      final v = m[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }
}

// ---------- small models ----------
class _Slot {
  final String day;
  final String time;
  const _Slot({required this.day, required this.time});
}

// ---------- UI atoms (redesigned) ----------
class _FancySliverAppBar extends StatelessWidget {
  const _FancySliverAppBar({
    required this.name,
    required this.title,
    required this.photoUrl,
    required this.initials,
    required this.licenseVerified,
    required this.licenseText,
  });

  final String name;
  final String title;
  final String? photoUrl;
  final String initials;
  final bool licenseVerified;
  final String licenseText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliverAppBar(
      pinned: true,
      expandedHeight: 220,
      elevation: 0,
      backgroundColor: scheme.surface,
      foregroundColor: Theme.of(context).textTheme.bodyLarge?.color,
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    scheme.primary.withOpacity(.12),
                    scheme.secondary.withOpacity(.08),
                    scheme.surfaceVariant.withOpacity(.4),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    CircleAvatar(
                      radius: 38,
                      foregroundImage:
                      (photoUrl != null && photoUrl!.isNotEmpty) ? NetworkImage(photoUrl!) : null,
                      child: (photoUrl == null || photoUrl!.isEmpty) ? Text(initials) : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  title,
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.color
                                        ?.withOpacity(0.75),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    licenseVerified
                                        ? Icons.check_circle_rounded
                                        : Icons.check_circle_outline_rounded,
                                    size: 20,
                                    color: licenseVerified ? Colors.green : Colors.grey,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(licenseText,
                                      style: Theme.of(context).textTheme.labelMedium),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _BodyCard extends StatelessWidget {
  const _BodyCard(this.child, {this.childPadding = const EdgeInsets.all(16), this.childBuilder});
  final Widget child;
  final EdgeInsets childPadding;
  final Widget Function(BuildContext context)? childBuilder;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: _borderedShape(context),
      child: Padding(
        padding: childPadding,
        child: childBuilder != null ? childBuilder!(context) : child,
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context)
        .textTheme
        .titleMedium
        ?.copyWith(fontWeight: FontWeight.w700);
    final subStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Theme.of(context).hintColor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: titleStyle),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: subStyle),
        ]
      ],
    );
  }
}


class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceVariant.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(value, style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    );
  }
}

/// Inline video box using `video_player` (plays inside the app).
class _InlineVideoBox extends StatefulWidget {
  const _InlineVideoBox({required this.url});
  final String? url;

  @override
  State<_InlineVideoBox> createState() => _InlineVideoBoxState();
}

class _InlineVideoBoxState extends State<_InlineVideoBox> {
  VideoPlayerController? _controller;
  Future<void>? _initFuture;
  bool _badUrl = false;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(covariant _InlineVideoBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _setup();
    }
  }

  void _setup() {
    final old = _controller;
    _controller = null;
    _initFuture = null;
    _badUrl = false;
    old?.dispose();

    final u = widget.url?.trim();
    if (u == null || u.isEmpty) {
      setState(() {}); // show "No video"
      return;
    }
    final uri = Uri.tryParse(u);
    if (uri == null) {
      _badUrl = true;
      setState(() {});
      return;
    }

    final ctrl = VideoPlayerController.networkUrl(uri);
    _controller = ctrl;
    _initFuture = ctrl.initialize().then((_) {
      ctrl.setLooping(true);
      setState(() {}); // ready
    }).catchError((_) {
      _badUrl = true;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_controller == null) return;
    setState(() {
      _controller!.value.isPlaying ? _controller!.pause() : _controller!.play();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasUrl = (widget.url?.trim().isNotEmpty ?? false);

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.dividerColor.withOpacity(0.5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: !hasUrl || _badUrl
            ? _PlaceholderVideo(hasUrl: hasUrl, theme: theme)
            : FutureBuilder<void>(
          future: _initFuture,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_controller == null || !_controller!.value.isInitialized) {
              return _PlaceholderVideo(hasUrl: true, theme: theme);
            }
            return Stack(
              alignment: Alignment.center,
              children: [
                GestureDetector(
                  onTap: _toggle,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _controller!.value.size.width,
                      height: _controller!.value.size.height,
                      child: VideoPlayer(_controller!),
                    ),
                  ),
                ),
                if (!_controller!.value.isPlaying)
                  Container(
                    color: Colors.black26,
                    child: const Icon(Icons.play_circle_fill, size: 72, color: Colors.white),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: Colors.black38,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _toggle,
                          icon: Icon(
                            _controller!.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                          ),
                          tooltip: _controller!.value.isPlaying ? 'Pause' : 'Play',
                        ),
                        Expanded(
                          child: VideoProgressIndicator(
                            _controller!,
                            allowScrubbing: true,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                        Text(
                          _formatPos(_controller!.value.position, _controller!.value.duration),
                          style: const TextStyle(color: Colors.white, fontFeatures: []),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatPos(Duration p, Duration d) {
    String mmss(Duration x) {
      final m = x.inMinutes.remainder(60).toString().padLeft(2, '0');
      final s = x.inSeconds.remainder(60).toString().padLeft(2, '0');
      final h = x.inHours;
      return h > 0 ? '$h:$m:$s' : '$m:$s';
    }

    return '${mmss(p)} / ${mmss(d)}';
  }
}

class _PlaceholderVideo extends StatelessWidget {
  const _PlaceholderVideo({required this.hasUrl, required this.theme});
  final bool hasUrl;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: theme.colorScheme.surfaceVariant.withOpacity(0.2),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasUrl ? Icons.error_outline_rounded : Icons.videocam_off_rounded,
              size: 48,
              color: hasUrl ? Colors.redAccent : theme.hintColor,
            ),
            const SizedBox(height: 6),
            Text(
              hasUrl ? 'Video unavailable' : 'No video added',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewsSection extends StatelessWidget {
  const _ReviewsSection({
    required this.avgRating,
    required this.count,
    required this.recent,
    required this.reviewCtrl,
    required this.myRating,
    required this.onStarTap,
    required this.submitting,
    required this.onSubmit,
    required this.isCompact,
    required this.canReview,
    required this.onRequireBooking,
  });

  final double avgRating;
  final int count;
  final List<ReviewModel> recent;
  final TextEditingController reviewCtrl;
  final int myRating;
  final ValueChanged<int> onStarTap;
  final bool submitting;
  final VoidCallback onSubmit;
  final bool isCompact;
  final bool canReview;
  final VoidCallback onRequireBooking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: 'Reviews'),
        const SizedBox(height: 10),

        // Summary
        _BodyCard(
          Row(
            children: [
              Text(
                avgRating.toStringAsFixed(1),
                style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.star_rounded, color: Colors.amber),
              const SizedBox(width: 8),
              Text('$count review${count == 1 ? '' : 's'}'),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Write a review
        _BodyCard(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Write a review', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (!canReview) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceVariant.withOpacity(.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_rounded),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('Book a session to leave a review.')),
                      TextButton.icon(
                        onPressed: onRequireBooking,
                        icon: const Icon(Icons.event_available_rounded),
                        label: const Text('Book now'),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: List.generate(
                    5,
                        (i) {
                      final star = i + 1;
                      final filled = star <= myRating;
                      return IconButton(
                        visualDensity: isCompact ? VisualDensity.compact : VisualDensity.standard,
                        padding: EdgeInsets.zero,
                        onPressed: () => onStarTap(star),
                        icon: Icon(
                          filled ? Icons.star_rounded : Icons.star_border_rounded,
                          size: isCompact ? 22 : 28,
                          color: Colors.amber,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reviewCtrl,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    hintText: 'Share your experience…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: submitting ? null : onSubmit,
                    icon: submitting
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Post review'),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Past reviews
        if (recent.isEmpty)
          const _EmptyCard(text: 'No reviews yet.')
        else
          _BodyCard(
            SizedBox(
              height: (recent.length >= 5 ? 5 : recent.length) * 96.0,
              child: ListView.separated(
                primary: false,
                shrinkWrap: true,
                itemCount: recent.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) => _ReviewTile(model: recent[i]),
              ),
            ),
          ),
      ],
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.model});
  final ReviewModel model;

  @override
  Widget build(BuildContext context) {
    final stars = List.generate(
      model.rating.clamp(0, 5),
          (i) => const Icon(Icons.star_rounded, size: 16, color: Colors.amber),
    );
    return Card(
      elevation: 0,
      shape: _borderedShape(context),
      child: ListTile(
        leading: CircleAvatar(child: Text(_initials(model.authorName))),
        title: Row(
          children: [
            Expanded(
              child: Text(
                model.authorName,
                style: const TextStyle(fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            ...stars,
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (model.text.trim().isNotEmpty) Text(model.text),
            if (model.createdAt != null)
              Text(_fmtDate(model.createdAt!), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});
  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

// ---------- pure helpers ----------
List<String> _languagesToTags(dynamic raw) {
  final langs = _parseLanguages(raw); // uses your existing parser
  return langs.map((l) {
    final lvl = (l.level ?? '').trim();
    if (lvl.isEmpty) return l.name;
    return '${l.name} · ${_shortLevel(lvl)}';
  }).toList();
}

String _shortLevel(String s) {
  final t = s.trim();
  final ceMatch = RegExp(r'\b([ABC][12])\b', caseSensitive: false).firstMatch(t);
  if (ceMatch != null) return ceMatch.group(1)!.toUpperCase();
  if (RegExp(r'native', caseSensitive: false).hasMatch(t)) return 'Native';
  if (RegExp(r'fluent', caseSensitive: false).hasMatch(t)) return 'Fluent';
  if (RegExp(r'proficient|advanced|c1|c2', caseSensitive: false).hasMatch(t)) return 'Proficient';
  if (RegExp(r'intermediate|b1|b2', caseSensitive: false).hasMatch(t)) return 'Intermediate';
  if (RegExp(r'elementary|a2', caseSensitive: false).hasMatch(t)) return 'Elementary';
  if (RegExp(r'beginner|a1', caseSensitive: false).hasMatch(t)) return 'Beginner';
  // fallback: Title Case whatever was provided
  return t.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}').join(' ');
}


RoundedRectangleBorder _borderedShape(BuildContext context) {
  return RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
    side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
  );
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return 'TH';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

String _fmtDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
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

String _weekday(DateTime d) {
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return names[(d.weekday - 1) % 7];
}

String _prettyDay(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final theDay = DateTime(dt.year, dt.month, dt.day);
  if (theDay == today) return 'Today';
  if (theDay == today.add(const Duration(days: 1))) return 'Tomorrow';
  return _weekday(dt);
}

String _prettyTime(DateTime dt) {
  final h = dt.hour;
  final m = dt.minute.toString().padLeft(2, '0');
  final am = h < 12;
  final hh = (h % 12 == 0) ? 12 : (h % 12);
  return '$hh:$m ${am ? 'AM' : 'PM'}';
}
class _TagGroup extends StatelessWidget {
  const _TagGroup({required this.values, this.icon});
  final List<String> values;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final v in values)
          _TagPill(text: v, icon: icon),
      ],
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.text, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = Theme.of(context).dividerColor.withOpacity(.6);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceVariant.withOpacity(.45),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: scheme.primary),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
// ---------- Stats strip ----------
class _StatData {
  final IconData icon;
  final String value;
  final String caption;
  final Color? tint;
  final bool emphasizeValue;
  _StatData({
    required this.icon,
    required this.value,
    required this.caption,
    this.tint,
    this.emphasizeValue = true,
  });
}

// --- Compact, responsive stats strip ---
class _StatsStrip extends StatelessWidget {
  const _StatsStrip({required this.items});
  final List<_StatData> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = theme.dividerColor.withOpacity(.5);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTight = constraints.maxWidth < 360; // phone-width fallback

        if (isTight) {
          // 2×2 grid when space is tight
          final itemWidth = (constraints.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items
                .map((e) => SizedBox(width: itemWidth, child: _MiniStat(item: e)))
                .toList(),
          );
        }

        // Single row with slim separators on normal/wide screens
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            children: List.generate(items.length * 2 - 1, (i) {
              if (i.isOdd) {
                return Container(
                  width: 1,
                  height: 28,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: border,
                );
              }
              final idx = i ~/ 2;
              return Expanded(child: _MiniStat(item: items[idx]));
            }),
          ),
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.item});
  final _StatData item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = item.tint ?? theme.colorScheme.primary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(item.icon, size: 16, color: tint),
        const SizedBox(width: 6),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Smaller, denser value
              Text(
                item.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (item.emphasizeValue
                    ? theme.textTheme.titleMedium
                    : theme.textTheme.titleSmall)
                    ?.copyWith(fontWeight: FontWeight.w800, height: 1.0),
              ),
              // Tiny caption
              Text(
                item.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.hintColor,
                  letterSpacing: .2,
                  fontWeight: FontWeight.w600,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------- High demand banner ----------
class _HighDemandBanner extends StatelessWidget {
  const _HighDemandBanner({required this.count48h});
  final int count48h;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.colorScheme.primary.withOpacity(.06);
    final border = theme.dividerColor.withOpacity(.5);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          const Icon(Icons.trending_up_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: theme.textTheme.bodyMedium,
                children: [
                  TextSpan(
                    text: 'High demand  ',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(
                    text: '$count48h sessions booked in the last 48 hours',
                    style: theme.textTheme.bodyMedium,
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

// ---------- Languages helpers ----------
class _LangItem {
  final String name;
  final String? level;
  const _LangItem(this.name, [this.level]);
}

/// Accepts:
List<_LangItem> _parseLanguages(dynamic raw) {
  if (raw is! List) return const [];
  final out = <_LangItem>[];

  for (final e in raw) {
    if (e is Map) {
      final name = ('${e['name'] ?? ''}').trim();
      final level = ('${e['level'] ?? ''}').trim();
      if (name.isNotEmpty) out.add(_LangItem(name, level.isEmpty ? null : level));
    } else {
      final s = ('$e').trim();
      if (s.isEmpty) continue;

      // Try "(Level)" pattern
      final paren = RegExp(r'^(.*?)[\s]*\((.+?)\)$').firstMatch(s);
      if (paren != null) {
        final name = paren.group(1)!.trim();
        final lvl  = paren.group(2)!.trim();
        out.add(_LangItem(name, lvl));
        continue;
      }
      // Try "Name: Level" or "Name - Level"
      final colon = s.split(RegExp(r'\s*[:\-]\s*'));
      if (colon.length == 2) {
        out.add(_LangItem(colon[0].trim(), colon[1].trim()));
        continue;
      }
      // Name only
      out.add(_LangItem(s));
    }
  }
  return out;
}

class _EduItem {
  final String title;
  final String? org;
  final String? years;
  const _EduItem({required this.title, this.org, this.years});
}

List<_EduItem> _parseEducation(dynamic raw) {
  final out = <_EduItem>[];
  if (raw is! List) return out;

  for (final e in raw) {
    if (e is Map) {
      final title = ('${e['title'] ?? e['degree'] ?? e['program'] ?? ''}').trim();
      final org = ('${e['school'] ?? e['university'] ?? e['institution'] ?? ''}').trim();
      final year = ('${e['year'] ?? ''}').trim();
      final from = ('${e['from'] ?? ''}').trim();
      final to = ('${e['to'] ?? ''}').trim();
      final years = year.isNotEmpty
          ? year
          : (from.isNotEmpty || to.isNotEmpty)
          ? [from, to].where((s) => s.isNotEmpty).join('–')
          : null;

      final hasAny = title.isNotEmpty || org.isNotEmpty || (years ?? '').isNotEmpty;
      if (!hasAny) continue;

      out.add(_EduItem(
        title: title.isNotEmpty ? title : (org.isNotEmpty ? org : 'Education'),
        org: title.isNotEmpty ? (org.isNotEmpty ? org : null) : null,
        years: (years ?? '').isEmpty ? null : years,
      ));
    } else {
      // String: try to pull years and split title/org
      var s = ('$e').trim();
      if (s.isEmpty) continue;

      String? years;
      final range = RegExp(r'((?:19|20)\d{2})\s*[–-]\s*((?:19|20)?\d{2})').firstMatch(s);
      if (range != null) {
        years = '${range.group(1)}–${range.group(2)}';
        s = s.replaceFirst(range.group(0)!, '').trim();
      } else {
        final single = RegExp(r'\b(19|20)\d{2}\b').firstMatch(s);
        if (single != null) {
          years = single.group(0);
          s = s.replaceFirst(single.group(0)!, '').trim();
        }
      }

      String title = s;
      String? org;
      final split = s.split(RegExp(r'\s[-–]\s|\s\|\s|,\s'));
      if (split.length >= 2) {
        title = split[0].trim();
        org = split.sublist(1).join(', ').trim();
      }

      out.add(_EduItem(title: title.isEmpty ? 'Education' : title, org: org?.isEmpty == true ? null : org, years: years));
    }
  }
  return out;
}
