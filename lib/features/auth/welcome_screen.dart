// lib/features/auth/welcome_screen.dart
import 'dart:io' show Platform;
import 'package:flutter/material.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _goLogin(BuildContext context) =>
      Navigator.of(context).pushNamed('/login');

  void _goSignup(BuildContext context) =>
      Navigator.of(context).pushNamed('/signup');

  void _goHome(BuildContext context) =>
      Navigator.of(context).pushNamed('/home');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                scheme.surface,
                scheme.surfaceVariant.withOpacity(0.16),
              ]
                  : [
                scheme.surface,
                scheme.primary.withOpacity(0.05),
              ],
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Spacer(),
                    // Brand mark + wordmark
                    const _BrandMarkLarge(),
                    const SizedBox(height: 16),
                    Text(
                      'MyTherapist',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Care. Connect. Grow.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.textTheme.bodyLarge?.color?.withOpacity(0.75),
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Hero/illustration placeholder (can swap with an asset)
                    Flexible(
                      flex: 4,
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            gradient: RadialGradient(
                              radius: 1.2,
                              colors: [
                                scheme.primary.withOpacity(isDark ? 0.15 : 0.25),
                                scheme.primary.withOpacity(0.05),
                                scheme.surface,
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withOpacity(0.12),
                                blurRadius: 24,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: const _HeroArt(),
                        ),
                      ),
                    ),

                    const Spacer(),
                    // Primary actions
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _goLogin(context),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14.0),
                          child: Text('Log in'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => _goSignup(context),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14.0),
                          child: Text('Create an account'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => _goHome(context),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14.0),
                          child: Text('Guest Mode'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Optional federated buttons (hook up later)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.g_mobiledata_rounded),
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Google Sign-In not implemented.'),
                                ),
                              );
                            },
                            label: const Text('Google'),
                          ),
                        ),
                        if (Platform.isIOS) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.apple_rounded),
                              onPressed: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Apple Sign-In not implemented.'),
                                  ),
                                );
                              },
                              label: const Text('Apple'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Terms blurb
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'By continuing, you agree to our '),
                          WidgetSpan(
                            child: InkWell(
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/settings',
                                arguments: {'tab': 'privacy'},
                              ),
                              child: Text(
                                'Terms & Privacy Policy',
                                style: TextStyle(
                                  color: scheme.primary,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.textTheme.bodySmall?.color?.withOpacity(0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMarkLarge extends StatelessWidget {
  const _BrandMarkLarge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      width: 100,
      height: 100,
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
        child: Icon(Icons.favorite_rounded, size: 46, color: Colors.white),
      ),
    );
  }
}

class _HeroArt extends StatelessWidget {
  const _HeroArt();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _BubblesPainter(scheme.primary),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(18.0),
          child: Text(
            'Find the right therapist,\nbook in minutes.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _BubblesPainter extends CustomPainter {
  final Color color;
  _BubblesPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    paint.color = color.withOpacity(0.20);
    canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.35), 26, paint);
    canvas.drawCircle(Offset(size.width * 0.72, size.height * 0.25), 18, paint);
    paint.color = color.withOpacity(0.12);
    canvas.drawCircle(Offset(size.width * 0.55, size.height * 0.65), 34, paint);
    paint.color = color.withOpacity(0.08);
    canvas.drawCircle(Offset(size.width * 0.32, size.height * 0.72), 22, paint);
  }

  @override
  bool shouldRepaint(covariant _BubblesPainter oldDelegate) =>
      oldDelegate.color != color;
}
