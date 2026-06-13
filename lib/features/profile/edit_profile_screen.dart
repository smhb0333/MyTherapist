// lib/features/profile/edit_profile_screen.dart (PATIENT / USER)
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phone_form_field/phone_form_field.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';

enum Gender { female, male, nonbinary, preferNotSay }

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  // controllers
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _aboutCtrl = TextEditingController();
  final _customFocusCtrl = TextEditingController();

  // phone
  final PhoneController _phoneCtrl = PhoneController();

  DateTime? _dob;
  Gender? _gender = Gender.preferNotSay;
  final Set<String> _focusAreas = {};

  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;

  static const List<String> _allFocusTags = [
    'Anxiety','Stress','Depression','Relationships','Sleep',
    'Work Burnout','Addiction','Self-esteem','Trauma','Mindfulness',
  ];

  @override
  void initState() {
    super.initState();
    for (final c in [_nameCtrl, _cityCtrl, _aboutCtrl, _customFocusCtrl]) {
      c.addListener(() => _dirty = true);
    }
    _phoneCtrl.addListener(() => _dirty = true);
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _cityCtrl.dispose();
    _aboutCtrl.dispose();
    _customFocusCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  IsoCode _guessIsoFromDevice() {
    final cc = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    if (cc == null) return IsoCode.US;
    final upper = cc.toUpperCase();
    return IsoCode.values.firstWhere((e) => e.name == upper, orElse: () => IsoCode.US);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;
      if (u == null || u.email.isEmpty || u.role != AppUserRole.patient) {
        // force to login or home if not patient
        Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
        return;
      }

      _nameCtrl.text = u.name;
      _emailCtrl.text = u.email;

      final id = u.email.toLowerCase();
      final snap = await FirebaseFirestore.instance.collection('users').doc(id).get();
      final d = snap.data();

      if (d != null) {
        if (d['about'] is String) _aboutCtrl.text = d['about'] as String;
        if (d['city'] is String)  _cityCtrl.text  = d['city'] as String;

        final rawDob = d['dob'];
        if (rawDob is Timestamp) _dob = rawDob.toDate();
        if (rawDob is String)    _dob = DateTime.tryParse(rawDob);

        if (d['gender'] is String) {
          final g = (d['gender'] as String).trim();
          _gender = Gender.values.firstWhere(
                (x) => x.name == g, orElse: () => Gender.preferNotSay,
          );
        }

        if (d['focusAreas'] is List) {
          _focusAreas
            ..clear()
            ..addAll((d['focusAreas'] as List).whereType<String>());
        }

        // phone
        String? e164 = (d['phoneE164'] as String?)?.trim();
        e164 ??= (d['phone'] as String?)?.replaceAll(' ', '');

        final dial = (d['phoneCountryCode'] as String?)?.trim();
        final local = (d['phoneLocal'] as String?)?.trim();
        if ((e164 == null || e164.isEmpty) &&
            dial != null && dial.isNotEmpty &&
            local != null && local.isNotEmpty) {
          e164 = '$dial$local';
        }
        if (e164 != null && e164.isNotEmpty) {
          try { _phoneCtrl.value = PhoneNumber.parse(e164); } catch (_) {}
        }
      }

      _phoneCtrl.value ??= PhoneNumber(isoCode: _guessIsoFromDevice(), nsn: '');
    } catch (_) {
      // show the form anyway
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDOB() async {
    final now = DateTime.now();
    final first = DateTime(now.year - 100, now.month, now.day);
    final last  = DateTime(now.year - 10,  now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: first,
      lastDate: last,
      helpText: 'Select your birth date',
      builder: (context, child) => Theme(data: Theme.of(context), child: child!),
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
      _focusAreas.contains(tag) ? _focusAreas.remove(tag) : _focusAreas.add(tag);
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

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_dirty || _saving) return true;
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('You have unsaved changes. Leave without saving?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    return res ?? false;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (u == null || u.email.isEmpty || u.role != AppUserRole.patient) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You are signed out. Please log in.')),
        );
        Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
        return;
      }

      final id = u.email.toLowerCase();

      // normalize phone
      final pn = _phoneCtrl.value;
      final String? phoneE164 = (pn == null) ? null : '+${pn.countryCode}${pn.nsn}';
      final String? phoneDial = (pn == null) ? null : '+${pn.countryCode}';
      final String? phoneLocal = pn?.nsn;
      final String? phoneIso2  = pn?.isoCode.name;

      // update AppUser
      final updated = AppUser(
        uid: u.uid,
        name: _nameCtrl.text.trim(),
        email: id,
        role: u.role,
        createdAt: u.createdAt,
        photoUrl: u.photoUrl,
        phone: (phoneE164 == null || (phoneLocal?.isEmpty ?? true)) ? null : phoneE164,
      );
      await UserRepository.instance.upsertUser(updated);

      // users/{email}
      await FirebaseFirestore.instance.collection('users').doc(id).set({
        'uid': u.uid,
        'email': id,
        'name': _nameCtrl.text.trim(),
        'about': _aboutCtrl.text.trim(),
        'city': _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
        'dob': _dob?.toIso8601String(),
        'gender': _gender?.name,
        'focusAreas': _focusAreas.toList(),

        'phone': phoneE164,
        'phoneE164': phoneE164,
        'phoneCountryCode': phoneDial,
        'phoneLocal': phoneLocal,
        'phoneIso2': phoneIso2,

        'role': 'patient',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      _dirty = false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile saved')),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 900;
    final isCompact = width < 360;
    final maxWidth = isWide ? 980.0 : 680.0;

    Widget twoUp(Widget left, Widget right) {
      if (!isWide) {
        return Column(children: [left, const SizedBox(height: 12), right]);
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

    // fields
    final nameField = TextFormField(
      controller: _nameCtrl,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
      decoration: const InputDecoration(labelText: 'Full name'),
      validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your name' : null,
      onChanged: (_) => setState(() {}),
    );

    final emailField = TextFormField(
      controller: _emailCtrl,
      readOnly: true,
      decoration: const InputDecoration(labelText: 'Email'),
    );

    final phoneField = PhoneFormField(
      controller: _phoneCtrl,
      countrySelectorNavigator: const CountrySelectorNavigator.bottomSheet(),
      countryButtonStyle: CountryButtonStyle(
        showDialCode: true,
        showFlag: !isCompact,
        showIsoCode: isWide,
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
      controller: _aboutCtrl,
      textInputAction: TextInputAction.newline,
      minLines: 3,
      maxLines: 6,
      decoration: const InputDecoration(
        labelText: 'About you (optional)',
        helperText: 'Share anything that helps match you with the right therapist.',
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
            color: _dob == null ? theme.textTheme.bodyMedium?.color?.withOpacity(0.6) : null,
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
        DropdownMenuItem(value: Gender.preferNotSay, child: Text('Prefer not to say')),
      ],
      onChanged: (g) { setState(() { _gender = g; _dirty = true; }); },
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
        InputChip(
          avatar: const Icon(Icons.add_rounded, size: 18),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: TextField(
              controller: _customFocusCtrl,
              decoration: const InputDecoration.collapsed(hintText: 'Add custom'),
              onSubmitted: (_) => _addCustomFocus(),
            ),
          ),
          onPressed: () {},
        ),
        for (final tag in _focusAreas.where((t) => !_allFocusTags.contains(t)))
          InputChip(label: Text(tag), onDeleted: () => _toggleFocus(tag)),
      ],
    );

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit profile')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return WillPopScope(
      onWillPop: _confirmDiscardIfDirty,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit profile'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save'),
            ),
          ],
        ),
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
                        // avatar + name/email
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 32,
                                      child: Text(
                                        _initials(_nameCtrl.text),
                                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    OutlinedButton.icon(
                                      onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Photo upload not implemented.')),
                                      ),
                                      icon: const Icon(Icons.photo_camera_rounded),
                                      label: const Text('Change photo'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                twoUp(nameField, emailField),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // phone + city
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                phoneField,
                                const SizedBox(height: 12),
                                cityField,
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // demographics
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: twoUp(dobField, genderField),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // about
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: aboutField,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // focus areas
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('Focus areas',
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 8),
                                focusChips,
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.check_rounded),
                          label: const Text('Save changes'),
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
