// lib/features/splash/splash_screen.dart
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart'; // for AppUser & AppUserRole

/// Named routes. Ensure these exist in lib/routes.dart.
const String kWelcomeRoute = '/welcome';
const String kLoginRoute = '/login';
const String kHomeRoute = '/home';
const String kProfileSetupRoute = '/profile-setup';
const String kTherapistSetupRoute = '/therapist-profile-setup';
const String kScheduleRoute = '/schedule-management';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _logoController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;

  late final AnimationController _subtitleController;
  late final Animation<double> _subtitleShimmer;

  static const int _minSplashMs = 1200; // keep the splash visible briefly
  String? _error;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();

    // Logo pop-in animation
    _logoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _logoScale = CurvedAnimation(parent: _logoController, curve: Curves.easeOutBack);
    _logoFade  = CurvedAnimation(parent: _logoController, curve: Curves.easeOut);
    _logoController.forward();

    // Subtle shimmer / pulse for the subtitle
    _subtitleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _subtitleShimmer = Tween<double>(begin: 0.35, end: 1.0).animate(
      CurvedAnimation(parent: _subtitleController, curve: Curves.easeInOut),
    );

    // Kick off bootstrap after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _logoController.dispose();
    _subtitleController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (_navigated) return; // guard against double-runs
    setState(() => _error = null);

    final started = DateTime.now();
    try {
      final u = await UserRepository.instance.currentUser;

      if (!mounted) return;

      // Not signed in → welcome (or login if you prefer)
      if (u == null || u.email.isEmpty) {
        await _respectMinDuration(started);
        _safeNavigate(kWelcomeRoute, fallback: const _FallbackNextScreen());
        return;
      }

      // Signed-in: route by role & setup completeness
      final emailId = u.email.toLowerCase();

      if (u.role == AppUserRole.therapist) {
        // Must have therapists/{email} with a title at minimum
        final tSnap = await FirebaseFirestore.instance
            .collection('therapists')
            .doc(emailId)
            .get();
        final t = tSnap.data();

        if (t == null || (t['title'] as String?)?.trim().isEmpty == true) {
          await _respectMinDuration(started);
          _safeNavigate(kTherapistSetupRoute, fallback: const _FallbackNextScreen());
          return;
        }

        // Optional: ensure schedule exists before sending home
        final sched = (t['scheduleV2'] as Map?)?.cast<String, dynamic>();
        final hasSchedule = sched != null && (sched['daySettings'] is Map);
        if (!hasSchedule) {
          await _respectMinDuration(started);
          _safeNavigate(kScheduleRoute, fallback: const _FallbackNextScreen());
          return;
        }

        await _respectMinDuration(started);
        _safeNavigate(kHomeRoute, fallback: const _FallbackNextScreen());
        return;
      } else {
        // Patient: ensure minimal profile (name + phone)
        final uSnap = await FirebaseFirestore.instance
            .collection('users')
            .doc(emailId)
            .get();
        final d = uSnap.data();

        final okName = (u.name.trim().length >= 2) ||
            ((d?['name'] as String?)?.trim().length ?? 0) >= 2;
        final hasPhone = ((d?['phoneE164'] ?? d?['phone']) as String?)
            ?.trim()
            .isNotEmpty ==
            true;

        if (!okName || !hasPhone) {
          await _respectMinDuration(started);
          _safeNavigate(kProfileSetupRoute, fallback: const _FallbackNextScreen());
          return;
        }

        await _respectMinDuration(started);
        _safeNavigate(kHomeRoute, fallback: const _FallbackNextScreen());
        return;
      }
    } catch (e) {
      // Show a friendly retry state if anything fails (offline, rules, etc.)
      setState(() => _error = 'Could not start the app. ${e.toString()}');
    }
  }

  Future<void> _respectMinDuration(DateTime started) async {
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    final wait = _minSplashMs - elapsed;
    if (wait > 0) {
      await Future<void>.delayed(Duration(milliseconds: wait));
    }
  }

  void _safeNavigate(String route, {required Widget fallback}) {
    if (!mounted || _navigated) return;
    _navigated = true;
    try {
      Navigator.of(context).pushReplacementNamed(route);
    } catch (_) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => fallback),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
        child: SafeArea(
          child: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                  theme.colorScheme.surface,
                  theme.colorScheme.surfaceVariant.withOpacity(0.2),
                ]
                    : [
                  theme.colorScheme.surface,
                  theme.colorScheme.primary.withOpacity(0.05),
                ],
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: _logoScale,
                  child: FadeTransition(
                    opacity: _logoFade,
                    child: _BrandMark(isDark: isDark),
                  ),
                ),
                const SizedBox(height: 20),
                FadeTransition(
                  opacity: _logoFade,
                  child: Text(
                    'MyTherapist',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedBuilder(
                  animation: _subtitleShimmer,
                  builder: (context, _) {
                    return Opacity(
                      opacity: _subtitleShimmer.value,
                      child: Text(
                        'Care. Connect. Grow.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.textTheme.bodyLarge?.color?.withOpacity(0.7),
                          letterSpacing: 0.3,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 28),
                if (_error == null) ...[
                  const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.6),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _bootstrap,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => _safeNavigate(kHomeRoute, fallback: const _FallbackNextScreen()),
                    child: const Text('Continue offline'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Simple brand mark: soft gradient circle with a heart icon.
/// Replace with your asset (e.g., Image.asset('assets/logo.png', height: 96))
class _BrandMark extends StatelessWidget {
  final bool isDark;
  const _BrandMark({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            theme.colorScheme.primary.withOpacity(isDark ? 0.35 : 0.55),
            theme.colorScheme.primary.withOpacity(0.9),
          ],
          radius: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withOpacity(0.25),
            blurRadius: 24,
            spreadRadius: 2,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: const Center(
        child: Icon(Icons.favorite_rounded, size: 44, color: Colors.white),
      ),
    );
  }
}

/// Fallback page in case a named route isn’t wired yet.
class _FallbackNextScreen extends StatelessWidget {
  const _FallbackNextScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Welcome')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Text(
            'Target route not found. Add it in lib/routes.dart so Splash can navigate correctly.',
            style: theme.textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
