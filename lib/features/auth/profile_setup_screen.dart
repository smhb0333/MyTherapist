// lib/features/auth/profile_setup_screen.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// 📞 All-country phone input (selector + formatter + validator)
import 'package:phone_form_field/phone_form_field.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';

enum Gender { female, male, nonbinary, preferNotSay }

class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();

  // controllers
  final _nameCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _customFocusCtrl = TextEditingController();

  // 📞 Phone controller – no positional args
  final PhoneController _phoneCtrl = PhoneController();

  DateTime? _dob;
  Gender? _gender = Gender.preferNotSay;
  final Set<String> _focusAreas = {};

  bool _loading = false;
  bool _dirty = false;

  // suggested tags
  static const List<String> _allFocusTags = [
    'Anxiety',
    'Stress',
    'Depression',
    'Relationships',
    'Sleep',
    'Work Burnout',
    'Addiction',
    'Self-esteem',
    'Trauma',
    'Mindfulness',
  ];

  @override
  void initState() {
    super.initState();
    _prefill();
    // mark dirty on any change
    for (final c in [_nameCtrl, _cityCtrl, _bioCtrl]) {
      c.addListener(() => _dirty = true);
    }
    _phoneCtrl.addListener(() => _dirty = true);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _cityCtrl.dispose();
    _bioCtrl.dispose();
    _customFocusCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  /// Try device locale to choose an initial country when there is no saved phone.
  IsoCode _guessIsoFromDevice() {
    final cc = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    if (cc == null) return IsoCode.US;
    final upper = cc.toUpperCase();
    return IsoCode.values.firstWhere(
          (e) => e.name == upper,
      orElse: () => IsoCode.US,
    );
  }

  Future<void> _prefill() async {
    final u = await UserRepository.instance.currentUser;
    if (!mounted || u == null) return;

    _nameCtrl.text = u.name;

    // fetch existing extended fields (users/{emailLower})
    try {
      final id = u.email.toLowerCase();
      final doc =
      await FirebaseFirestore.instance.collection('users').doc(id).get();
      final d = doc.data();
      if (d != null) {
        // bio / about
        if (d['about'] is String) _bioCtrl.text = d['about'] as String;

        // city (optional)
        if (d['city'] is String) _cityCtrl.text = d['city'] as String;

        // dob can be Timestamp or ISO String
        final rawDob = d['dob'];
        if (rawDob is Timestamp) {
          _dob = rawDob.toDate();
        } else if (rawDob is String) {
          _dob = DateTime.tryParse(rawDob);
        }

        // gender
        if (d['gender'] is String) {
          final g = d['gender'] as String;
          _gender = Gender.values.firstWhere(
                (x) => x.name == g,
            orElse: () => Gender.preferNotSay,
          );
        }

        // focus areas
        if (d['focusAreas'] is List) {
          _focusAreas
            ..clear()
            ..addAll((d['focusAreas'] as List).whereType<String>());
        }

        // 📞 Prefill phone from e164 or split fields
        String? e164 = (d['phoneE164'] as String?)?.trim();
        final dial = (d['phoneCountryCode'] as String?)?.trim(); // +92
        final local = (d['phoneLocal'] as String?)?.trim();

        e164 ??= (d['phone'] as String?)?.replaceAll(' ', '');

        if ((e164 == null || e164.isEmpty) &&
            dial != null &&
            dial.isNotEmpty &&
            local != null &&
            local.isNotEmpty) {
          e164 = '$dial$local';
        }

        if (e164 != null && e164.isNotEmpty) {
          try {
            _phoneCtrl.value = PhoneNumber.parse(e164);
          } catch (_) {
            // ignore parse failure
          }
        }
      }
    } catch (_) {
      // ignore – we still show the form
    }

    // If phone still empty, seed with guessed iso for better UX
    _phoneCtrl.value ??= PhoneNumber(isoCode: _guessIsoFromDevice(), nsn: '');

    if (mounted) setState(() {});
  }

  Future<void> _pickDOB() async {
    final now = DateTime.now();
    final first = DateTime(now.year - 100, now.month, now.day);
    final last = DateTime(now.year - 10, now.month, now.day); // minimum age 10

    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: first,
      lastDate: last,
      helpText: 'Select your birth date',
      builder: (context, child) =>
          Theme(data: Theme.of(context), child: child!),
    );
    if (picked != null) {
      setState(() {
        _dob = picked;
        _dirty = true;
      });
    }
  }

  void _toggleFocus(String tag) {
    setState(() {
      if (_focusAreas.contains(tag)) {
        _focusAreas.remove(tag);
      } else {
        _focusAreas.add(tag);
      }
      _dirty = true;
    });
  }

  void _addCustomFocus() {
    final v = _customFocusCtrl.text.trim();
    if (v.isEmpty) return;
    setState(() {
      _focusAreas.add(v);
      _customFocusCtrl.clear();
      _dirty = true;
    });
  }

  String _formatDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  Future<void> _completeSetup() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _loading = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (u == null || u.email.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You are signed out. Please log in.')),
        );
        Navigator.of(context)
            .pushNamedAndRemoveUntil('/login', (_) => false);
        return;
      }

      final id = u.email.toLowerCase();

      // 📞 Build normalized phone fields (E.164 + split parts)
      final phone = _phoneCtrl.value; // PhoneNumber?
      final String? phoneE164 =
      (phone == null) ? null : '+${phone.countryCode}${phone.nsn}';
      final String? phoneDial =
      (phone == null) ? null : '+${phone.countryCode}';
      final String? phoneLocal = phone?.nsn;
      final String? phoneIso2 = phone?.isoCode.name;

      // 1) update core fields
      final updated = AppUser(
        uid: u.uid,
        name: _nameCtrl.text.trim(),
        email: id,
        role: u.role,
        createdAt: u.createdAt,
        photoUrl: u.photoUrl,
        phone: (phoneE164 == null || phoneLocal?.isEmpty == true)
            ? null
            : phoneE164,
      );
      await UserRepository.instance.upsertUser(updated);

      // 2) extended fields
      await FirebaseFirestore.instance.collection('users').doc(id).set({
        'about': _bioCtrl.text.trim(),
        'city': _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
        'dob': _dob?.toIso8601String(),
        'gender': _gender?.name,
        'focusAreas': _focusAreas.toList(),
        // 📞 helpful split fields for queries/UI:
        'phone': phoneE164, // legacy/compat + E.164
        'phoneE164': phoneE164,
        'phoneCountryCode': phoneDial, // e.g. +92
        'phoneLocal': phoneLocal, // e.g. 3001234567
        'phoneIso2': phoneIso2, // e.g. PK
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      _dirty = false;
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not complete setup: $e')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_dirty || _loading) return true;
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text(
            'You have unsaved changes. Are you sure you want to leave this page?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;

    // Compact behavior: on very narrow screens hide flag/iso (dial code only)
    final bool isCompact = width < 360;
    final bool isWide = width >= 900;
    final double maxWidth = isWide ? 980.0 : 680.0;

    Widget buildTwoUp(Widget left, Widget right) {
      if (!isWide) {
        return Column(
          children: [
            left,
            const SizedBox(height: 12),
            right,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      );
    }

    final nameField = TextFormField(
      controller: _nameCtrl,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
      decoration: const InputDecoration(labelText: 'Full name'),
      validator: (v) =>
      (v == null || v.trim().length < 2) ? 'Enter your name' : null,
    );

    // 📞 All-country phone input (no defaultCountry param)
    final phoneField = PhoneFormField(
      controller: _phoneCtrl,
      countrySelectorNavigator: const CountrySelectorNavigator.bottomSheet(),
      countryButtonStyle: CountryButtonStyle(
        showDialCode: true,
        showFlag: !isCompact,   // hide flag on very small widths
        showIsoCode: isWide,    // show ISO code only on wide layouts
      ),
      decoration: const InputDecoration(
        labelText: 'Phone number',
        hintText: 'Enter your phone',
      ),
      textInputAction: TextInputAction.next,
      validator: PhoneValidator.compose([
        PhoneValidator.required(context),
        PhoneValidator.validMobile(context),
      ]),
      inputFormatters: const <TextInputFormatter>[],
      autofillHints: const [AutofillHints.telephoneNumber],
    );

    final cityField = TextFormField(
      controller: _cityCtrl,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(
        labelText: 'City / Location (optional)',
        hintText: 'e.g., Karachi, Lahore, Islamabad',
      ),
    );

    final aboutField = TextFormField(
      controller: _bioCtrl,
      textInputAction: TextInputAction.newline,
      minLines: 3,
      maxLines: 6,
      decoration: const InputDecoration(
        labelText: 'About you (optional)',
        helperText:
        'Share anything that helps match you with the right therapist.',
      ),
    );

    final dobField = InkWell(
      onTap: _pickDOB,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: const InputDecoration(labelText: 'Date of birth'),
        child: Text(
          _dob != null ? _formatDate(_dob!) : 'Select your birth date',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: _dob == null
                ? theme.textTheme.bodyMedium?.color?.withOpacity(0.6)
                : null,
          ),
        ),
      ),
    );

    final genderField = DropdownButtonFormField<Gender>(
      value: _gender,
      items: const [
        DropdownMenuItem(value: Gender.female, child: Text('Female')),
        DropdownMenuItem(value: Gender.male, child: Text('Male')),
        DropdownMenuItem(value: Gender.nonbinary, child: Text('Non-binary')),
        DropdownMenuItem(
            value: Gender.preferNotSay, child: Text('Prefer not to say')),
      ],
      onChanged: (g) {
        setState(() {
          _gender = g;
          _dirty = true;
        });
      },
      decoration: const InputDecoration(labelText: 'Gender'),
    );

    final focusChips = Wrap(
      spacing: 8,
      runSpacing: -6,
      children: [
        for (final tag in _allFocusTags)
          FilterChip(
            label: Text(tag),
            selected: _focusAreas.contains(tag),
            onSelected: (_) => _toggleFocus(tag),
          ),
        // custom add
        InputChip(
          avatar: const Icon(Icons.add_rounded, size: 18),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: TextField(
              controller: _customFocusCtrl,
              decoration:
              const InputDecoration.collapsed(hintText: 'Add custom'),
              onSubmitted: (_) => _addCustomFocus(),
            ),
          ),
          onPressed: () {},
        ),
        for (final tag in _focusAreas.where((t) => !_allFocusTags.contains(t)))
          InputChip(
            label: Text(tag),
            onDeleted: () => _toggleFocus(tag),
          ),
      ],
    );

    return WillPopScope(
      onWillPop: _confirmDiscardIfDirty,
      child: Scaffold(
        appBar: AppBar(title: const Text('Complete your profile')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                child: Form(
                  key: _formKey,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'A few details to personalize your experience.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),

                        // avatar + name/phone two-up
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 32,
                                      child: Text(
                                        _initials(_nameCtrl.text),
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                            fontWeight:
                                            FontWeight.w700),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Photo upload not implemented.'))),
                                      icon: const Icon(
                                          Icons.photo_camera_rounded),
                                      label: const Text('Add photo'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                buildTwoUp(nameField, phoneField),
                                const SizedBox(height: 12),
                                cityField,
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 12),

                        // demographics two-up
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: buildTwoUp(dobField, genderField),
                          ),
                        ),

                        const SizedBox(height: 12),

                        // about
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: aboutField,
                          ),
                        ),

                        const SizedBox(height: 12),

                        // focus areas
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.stretch,
                              children: [
                                Text('Focus areas',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 8),
                                focusChips,
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _loading ? null : _completeSetup,
                          icon: _loading
                              ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2),
                          )
                              : const Icon(Icons.check_rounded),
                          label: const Text('Finish setup'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () async {
                            final ok = await _confirmDiscardIfDirty();
                            if (!ok) return;
                            if (!mounted) return;
                            Navigator.pushNamedAndRemoveUntil(
                                context, '/home', (_) => false);
                          },
                          child: const Text('Skip for now'),
                        ),

                        const SizedBox(height: 8),
                        Card(
                          color: scheme.surface,
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.info_outline_rounded,
                                    color: scheme.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'You can edit these details anytime in Profile → Settings.',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    if (parts.isEmpty) return 'U';
    final list = parts.toList();
    if (list.length == 1) return list.first[0].toUpperCase();
    return (list.first[0] + list.last[0]).toUpperCase();
  }
}
