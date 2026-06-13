import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart' as fa;
import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../repositories/user_repository.dart';

enum UserRole { patient, therapist }

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _obscure1 = true;
  bool _obscure2 = true;
  bool _acceptTerms = false;
  bool _loading = false;
  UserRole _role = UserRole.patient;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  AppUserRole _toAppRole(UserRole r) =>
      r == UserRole.therapist ? AppUserRole.therapist : AppUserRole.patient;

  Future<void> _signup() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_acceptTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please accept Terms & Privacy Policy')),
      );
      return;
    }
    setState(() => _loading = true);

    try {
      final emailLower = _emailCtrl.text.trim().toLowerCase();

      // Firebase-backed signup via repository
      final user = await UserRepository.instance.signUpWithEmail(
        name: _nameCtrl.text.trim(),
        email: emailLower,
        password: _passwordCtrl.text,
        role: _toAppRole(_role),
      );

      if (!mounted) return;

      // Route by role
      if (user.role == AppUserRole.therapist) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          '/therapist-profile-setup',
              (_) => false,
        );
      } else {
        Navigator.of(context).pushNamedAndRemoveUntil(
          '/profile-setup',
              (_) => false,
        );
      }
    } on fa.FirebaseAuthException catch (e) {
      final msg = _friendlyAuthError(e);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Signup failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlyAuthError(fa.FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'This email is already registered.';
      case 'invalid-email':
        return 'That email looks invalid.';
      case 'weak-password':
        return 'Please use a stronger password.';
      case 'operation-not-allowed':
        return 'Email/password sign-up is disabled.';
      default:
        return e.message ?? 'Authentication error';
    }
  }

  Future<void> _googleSignUp() async {
    // TODO: Implement Google sign-in/up and route based on role selection
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Google Sign-In not implemented.')),
    );
  }

  Future<void> _appleSignUp() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Apple Sign-In not implemented.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Sign up')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Create your account ✨',
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Join MyTherapist to book sessions and chat with professionals.',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 24),

                      // Role selection
                      SegmentedButton<UserRole>(
                        segments: const [
                          ButtonSegment(
                            value: UserRole.patient,
                            label: Text('Patient'),
                            icon: Icon(Icons.favorite_rounded),
                          ),
                          ButtonSegment(
                            value: UserRole.therapist,
                            label: Text('Therapist'),
                            icon: Icon(Icons.medical_services_rounded),
                          ),
                        ],
                        selected: {_role},
                        onSelectionChanged: (s) =>
                            setState(() => _role = s.first),
                      ),

                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _nameCtrl,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        decoration:
                        const InputDecoration(labelText: 'Full name'),
                        validator: (v) => (v == null || v.trim().length < 2)
                            ? 'Enter your name'
                            : null,
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _emailCtrl,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'Email is required';
                          }
                          final ok = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(v.trim());
                          return ok ? null : 'Enter a valid email';
                        },
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _passwordCtrl,
                        textInputAction: TextInputAction.next,
                        obscureText: _obscure1,
                        autofillHints: const [AutofillHints.newPassword],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: 'Min 6 chars. Use letters & numbers.',
                          suffixIcon: IconButton(
                            tooltip:
                            _obscure1 ? 'Show password' : 'Hide password',
                            onPressed: () =>
                                setState(() => _obscure1 = !_obscure1),
                            icon: Icon(_obscure1
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6)
                            ? 'At least 6 characters'
                            : null,
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _confirmCtrl,
                        textInputAction: TextInputAction.done,
                        obscureText: _obscure2,
                        onEditingComplete: _signup,
                        decoration: InputDecoration(
                          labelText: 'Confirm password',
                          suffixIcon: IconButton(
                            tooltip:
                            _obscure2 ? 'Show password' : 'Hide password',
                            onPressed: () =>
                                setState(() => _obscure2 = !_obscure2),
                            icon: Icon(_obscure2
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded),
                          ),
                        ),
                        validator: (v) =>
                        (v != _passwordCtrl.text) ? 'Passwords do not match' : null,
                      ),

                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Checkbox(
                            value: _acceptTerms,
                            onChanged: (v) =>
                                setState(() => _acceptTerms = v ?? false),
                          ),
                          Expanded(
                            child: Wrap(
                              children: [
                                const Text('I agree to the '),
                                InkWell(
                                  onTap: () => Navigator.pushNamed(
                                      context, '/settings',
                                      arguments: {'tab': 'privacy'}),
                                  child: Text(
                                    'Terms & Privacy Policy',
                                    style: TextStyle(
                                      color: theme.colorScheme.primary,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _loading ? null : _signup,
                        child: _loading
                            ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                            : const Text('Create account'),
                      ),

                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                              child: Divider(
                                  color:
                                  theme.dividerColor.withOpacity(0.4))),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Text('or'),
                          ),
                          Expanded(
                              child: Divider(
                                  color:
                                  theme.dividerColor.withOpacity(0.4))),
                        ],
                      ),
                      const SizedBox(height: 14),

                      OutlinedButton.icon(
                        icon: const Icon(Icons.g_mobiledata_rounded),
                        label: const Text('Sign up with Google'),
                        onPressed: _googleSignUp,
                      ),
                      if (Platform.isIOS) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.apple_rounded),
                          label: const Text('Sign up with Apple'),
                          onPressed: _appleSignUp,
                        ),
                      ],

                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('Already have an account?'),
                          TextButton(
                            onPressed: () => Navigator.pushReplacementNamed(
                                context, '/login'),
                            child: const Text('Log in'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
