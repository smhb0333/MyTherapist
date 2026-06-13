// lib/features/auth/verify_email_screen.dart
import 'package:flutter/material.dart';

class VerifyEmailScreen extends StatefulWidget {
  final String? email; // Pass the user’s email if you have it
  const VerifyEmailScreen({super.key, this.email});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _sending = false;
  bool _checking = false;
  bool _resent = false;

  Future<void> _resend() async {
    setState(() {
      _sending = true;
      _resent = false;
    });
    try {
      // TODO: Call your backend to resend email verification
      await Future.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      setState(() => _resent = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Verification email sent again.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not resend email: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _checkStatus() async {
    setState(() => _checking = true);
    try {
      // TODO: Refresh the current user and check if email is verified
      // Example with Firebase:
      // await FirebaseAuth.instance.currentUser?.reload();
      // final verified = FirebaseAuth.instance.currentUser?.emailVerified ?? false;

      await Future.delayed(const Duration(milliseconds: 800));
      final verified = false; // TODO: replace with real value

      if (!mounted) return;
      if (verified) {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Still not verified. Please check your email.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not check status: $e')),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = widget.email;

    return Scaffold(
      appBar: AppBar(title: const Text('Verify your email')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Confirm your email', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(
                    email != null
                        ? 'We sent a verification link to $email.\nOpen it to activate your account.'
                        : 'We sent a verification link to your email.\nOpen it to activate your account.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14.0),
                      child: Row(
                        children: [
                          const Icon(Icons.mark_email_unread_rounded),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Didn’t get it? Check Spam/Promotions, or resend below.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _checking ? null : _checkStatus,
                    icon: _checking
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.verified_rounded),
                    label: const Text('I’ve verified, continue'),
                  ),

                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _sending ? null : _resend,
                    icon: _sending
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded),
                    label: Text(_resent ? 'Resent!' : 'Resend verification email'),
                  ),

                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false),
                    child: const Text('Log out'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
