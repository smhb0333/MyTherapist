// lib/features/profile/user_profile_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../models/user_model.dart';           // AppUser, AppUserRole
import '../../repositories/user_repository.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  bool _loading = true;
  String? _error;

  AppUser? _appUser;                // from UserRepository
  Map<String, dynamic>? _userDoc;   // users/{email}
  Map<String, dynamic>? _therapist; // therapists/{email}
  int _completedSessions = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;

      if (u == null || u.email.isEmpty) {
        Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
        return;
      }

      _appUser = u;
      final emailId = u.email.toLowerCase();

      // Pull core docs
      final futures = await Future.wait([
        FirebaseFirestore.instance.collection('users').doc(emailId).get(),
        if (u.role.isTherapist)
          FirebaseFirestore.instance.collection('therapists').doc(emailId).get()
        else
          Future.value(null),
      ]);

      final userSnap = futures[0] as DocumentSnapshot<Map<String, dynamic>>;
      _userDoc = userSnap.data();

      if (u.role.isTherapist) {
        final tSnap = futures[1] as DocumentSnapshot<Map<String, dynamic>>?;
        _therapist = tSnap?.data();
      }

      // Sessions count (best-effort)
      _completedSessions = 0;
      try {
        final coll = FirebaseFirestore.instance.collection('bookings');
        if (u.role.isTherapist) {
          final agg = await coll
              .where('therapistId', isEqualTo: u.uid)
              .where('status', isEqualTo: 'completed')
              .count()
              .get();
          _completedSessions = agg.count ?? 0;
        } else {
          final agg = await coll
              .where('userId', isEqualTo: u.uid)
              .where('status', isEqualTo: 'completed')
              .count()
              .get();
          _completedSessions = agg.count ?? 0;
        }
      } catch (_) {
        _completedSessions = 0;
      }
    } catch (e) {
      _error = 'Could not load profile: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async {
    try {
      await UserRepository.instance.signOut();
    } catch (_) {}
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
  }

  String _initials(String name, {String fallback = 'U'}) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return fallback;
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  String _memberSince() {
    final ts = _userDoc?['createdAt'];
    if (ts is Timestamp) {
      return ts.toDate().year.toString();
    }
    final created = _appUser?.createdAt;
    if (created != null) return created.year.toString();
    return DateTime.now().year.toString();
  }

  String _currencyPrefix(String cur) {
    switch ((cur).toUpperCase()) {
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('My profile')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('My profile')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!),
          ),
        ),
      );
    }

    final u = _appUser!;
    final isTherapist = u.role.isTherapist;

    // ————— Common
    final name = u.name.isNotEmpty ? u.name : (_userDoc?['name'] as String? ?? 'User');
    final email = u.email;
    final phone = (_userDoc?['phoneE164'] as String?) ??
        (_userDoc?['phone'] as String?) ??
        (_therapist?['phoneE164'] as String?) ??
        '';
    final about = (_userDoc?['about'] as String?) ??
        (_therapist?['bio'] as String?) ??
        'No bio added yet.';

    // Prefer real photo if present; fallback to initials/avatar letters
    final photoUrl = (_therapist?['photoUrl'] as String?)?.trim();
    final avatarLetters = ((_therapist?['avatar'] as String?)?.trim().isNotEmpty == true)
        ? (_therapist!['avatar'] as String)
        : _initials(name, fallback: isTherapist ? 'DR' : 'U');

    // ————— Therapist-only fields
    final title = (_therapist?['title'] as String?) ?? 'Therapist';
    final price = (_therapist?['pricePerSession'] as num?)?.toInt();
    final currency = (_therapist?['currency'] as String?) ?? 'USD';
    final experienceYears = (_therapist?['experienceYears'] as num?)?.toInt() ?? 0;
    final sessionMinutes = (_therapist?['sessionMinutes'] as num?)?.toInt() ?? 50;
    final rating = (_therapist?['rating'] as num?)?.toDouble() ?? 0.0;
    final reviews = (_therapist?['reviews'] as num?)?.toInt() ?? 0;

    final specialties = (_therapist?['specialties'] as List?)?.whereType<String>().toList() ?? const [];
    final languages = (_therapist?['languages'] as List?)?.whereType<String>().toList() ?? const [];
    final modalities = (_therapist?['modalities'] as List?)?.whereType<String>().toList() ?? const [];
    final education = (_therapist?['education'] as List?)?.whereType<String>().toList() ?? const [];

    final telehealth = (_therapist?['telehealth'] as bool?) ?? false;
    final inPerson = (_therapist?['inPerson'] as bool?) ?? false;

    final city = (_therapist?['city'] as String?) ?? '';
    final country = (_therapist?['country'] as String?) ?? '';

    final licenseNumber = (_therapist?['licenseNumber'] as String?) ?? (_therapist?['license'] as String?) ?? '';
    final licenseVerified = _therapist?['licenseVerified'] == true;

    final website = (_therapist?['website'] as String?) ?? '';
    final introVideoUrl = (_therapist?['introVideoUrl'] as String?) ??
        (_therapist?['videoUrl'] as String?) ??
        '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('My profile'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.settings_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: scheme.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // Header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _Header(
                  name: name,
                  email: email,
                  phone: phone,
                  subtitle: isTherapist ? title : null,
                  initials: avatarLetters,
                  photoUrl: photoUrl,
                  onEdit: () => Navigator.pushNamed(
                    context,
                    isTherapist ? '/therapist-profile-edit' : '/edit-profile',
                  ),
                ),
              ),
            ),

            // About
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionTitle('About'),
                      const SizedBox(height: 6),
                      Text(about, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              ),
            ),

            // Stats
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: _Card(
                        child: ListTile(
                          leading: Icon(Icons.event_available_rounded, color: scheme.primary),
                          title: const Text('Session'),
                          subtitle: Text('$_completedSessions complete'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Card(
                        child: ListTile(
                          leading: Icon(Icons.calendar_month_rounded, color: scheme.secondary),
                          title: const Text('Member since'),
                          subtitle: Text(_memberSince()),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Therapist-only: Professional
            if (isTherapist)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('Professional'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 16,
                          runSpacing: 8,
                          children: [
                            _InfoPill(icon: Icons.timer_rounded, label: 'Session', value: '$sessionMinutes min'),
                            _InfoPill(
                              icon: Icons.attach_money_rounded,
                              label: 'Price',
                              value: price != null ? '${_currencyPrefix(currency)}$price' : '—',
                            ),
                            _InfoPill(icon: Icons.workspace_premium_rounded, label: 'Experience', value: '$experienceYears yrs'),
                            _InfoPill(
                              icon: Icons.star_rounded,
                              label: 'Rating',
                              value: reviews > 0 ? '${rating.toStringAsFixed(1)} ($reviews)' : '—',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (specialties.isNotEmpty) ...[
                          Text('Specializations', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          _ChipGroup(values: specialties),
                          const SizedBox(height: 12),
                        ],
                        if (languages.isNotEmpty) ...[
                          Text('Languages', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          _ChipGroup(values: languages),
                          const SizedBox(height: 12),
                        ],
                        if (modalities.isNotEmpty) ...[
                          Text('Modalities', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          _ChipGroup(values: modalities),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

            // Therapist-only: Delivery Modes
            if (isTherapist)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('Delivery Modes'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            Chip(
                              label: Text('Telehealth'),
                              avatar: Icon(
                                telehealth ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
                                size: 18,
                                color: telehealth ? Colors.green : Colors.grey,
                              ),
                            ),
                            Chip(
                              label: Text('In-person'),
                              avatar: Icon(
                                inPerson ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
                                size: 18,
                                color: inPerson ? Colors.green : Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Therapist-only: Location
            if (isTherapist && (city.isNotEmpty || country.isNotEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('Location'),
                        const SizedBox(height: 8),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.location_on_rounded),
                          title: Text(
                            [city, country].where((e) => e.trim().isNotEmpty).join(', '),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Therapist-only: License
            if (isTherapist && (licenseNumber.isNotEmpty || licenseVerified))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('License & Verification'),
                        const SizedBox(height: 8),
                        if (licenseNumber.isNotEmpty)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.badge_rounded),
                            title: Text('License'),
                            subtitle: Text(licenseNumber),
                          ),
                        Row(
                          children: [
                            Icon(
                              licenseVerified ? Icons.verified_rounded : Icons.verified_outlined,
                              color: licenseVerified ? Colors.green : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Text(licenseVerified ? 'Verified' : 'Not verified'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Therapist-only: Links & Media
            if (isTherapist && (website.isNotEmpty || introVideoUrl.isNotEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('Links & Media'),
                        const SizedBox(height: 8),
                        if (website.isNotEmpty)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.link_rounded),
                            title: const Text('Website'),
                            subtitle: Text(website),
                            trailing: OutlinedButton.icon(
                              onPressed: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Website: $website')),
                                );
                              },
                              icon: const Icon(Icons.open_in_new_rounded, size: 18),
                              label: const Text('Open'),
                            ),
                          ),
                        if (introVideoUrl.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.play_circle_rounded),
                            title: const Text('Intro video'),
                            subtitle: Text(introVideoUrl),
                            trailing: OutlinedButton.icon(
                              onPressed: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Video: $introVideoUrl')),
                                );
                              },
                              icon: const Icon(Icons.open_in_new_rounded, size: 18),
                              label: const Text('Open'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

            // Therapist-only: Education
            if (isTherapist && education.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle('Education'),
                        const SizedBox(height: 8),
                        for (final line in education)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('•  '),
                                Expanded(child: Text(line)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

            // Actions (role-aware)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _Card(
                  child: Column(
                    children: [
                      if (!isTherapist) ...[
                        _ActionTile(
                          icon: Icons.payment_rounded,
                          title: 'Payment methods',
                          onTap: () => Navigator.pushNamed(context, '/payment-methods'),
                        ),
                        const Divider(height: 0),
                        _ActionTile(
                          icon: Icons.history_rounded,
                          title: 'Booking history',
                          onTap: () => Navigator.pushNamed(context, '/booking-history'),
                        ),
                        const Divider(height: 0),
                        _ActionTile(
                          icon: Icons.chat_bubble_rounded,
                          title: 'Chats',
                          onTap: () => Navigator.pushNamed(context, '/chats'),
                        ),
                      ] else ...[
                        _ActionTile(
                          icon: Icons.schedule_rounded,
                          title: 'Manage schedule',
                          onTap: () => Navigator.pushNamed(context, '/schedule-management'),
                        ),
                        const Divider(height: 0),
                        _ActionTile(
                          icon: Icons.group_rounded,
                          title: 'My clients',
                          onTap: () => Navigator.pushNamed(context, '/my-clients'),
                        ),
                        const Divider(height: 0),
                        _ActionTile(
                          icon: Icons.payments_rounded,
                          title: 'Earnings',
                          onTap: () => Navigator.pushNamed(context, '/earnings'),
                        ),
                        const Divider(height: 0),
                        _ActionTile(
                          icon: Icons.chat_bubble_rounded,
                          title: 'Chats',
                          onTap: () => Navigator.pushNamed(context, '/chats'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Logout
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: TextButton.icon(
                  onPressed: _signOut,
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Log out'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Header with avatar/photo + name/email/phone and quick edit
class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.email,
    required this.phone,
    required this.initials,
    required this.onEdit,
    this.subtitle,
    this.photoUrl,
  });

  final String name;
  final String email;
  final String phone;
  final String initials;
  final String? subtitle;
  final String? photoUrl;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;

    return Row(
      children: [
        CircleAvatar(
          radius: 36,
          backgroundColor: scheme.primary.withOpacity(0.12),
          backgroundImage: hasPhoto ? NetworkImage(photoUrl!) : null,
          child: hasPhoto
              ? null
              : Text(
            initials,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w800, color: scheme.primary),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w900)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
              const SizedBox(height: 6),
              if (email.isNotEmpty) Text(email),
              if (phone.isNotEmpty) Text(phone),
            ],
          ),
        ),
        FilledButton.icon(
          onPressed: onEdit,
          icon: const Icon(Icons.edit_rounded, size: 18),
          label: const Text('Edit'),
        ),
      ],
    );
  }
}

/// Simple card shell (consistent radius & border)
class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final border = BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5));
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border,
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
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

class _ChipGroup extends StatelessWidget {
  const _ChipGroup({required this.values});
  final List<String> values;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: -6,
      children: [for (final v in values) Chip(label: Text(v))],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

extension on AppUserRole {
  bool get isTherapist => this == AppUserRole.therapist;
}
