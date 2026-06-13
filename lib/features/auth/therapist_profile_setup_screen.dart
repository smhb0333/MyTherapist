// lib/features/auth/therapist_profile_setup_screen.dart
import 'dart:io' show File;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

// 📞 All-country phone input (selector + formatter + validator)
import 'package:phone_form_field/phone_form_field.dart';

import '../../repositories/user_repository.dart';

class TherapistProfileSetupScreen extends StatefulWidget {
  const TherapistProfileSetupScreen({super.key});

  @override
  State<TherapistProfileSetupScreen> createState() => _TherapistProfileSetupScreenState();
}

class _TherapistProfileSetupScreenState extends State<TherapistProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _title = TextEditingController(text: 'Licensed Therapist');
  final _bio = TextEditingController(
    text: 'Briefly describe your approach, training, and how you help clients.',
  );
  final _price = TextEditingController(text: '50');
  final _experienceYears = ValueNotifier<int>(3);

  // Media (stored download URLs)
  String? _photoUrl;
  String? _introVideoUrl;
  double? _photoProgress;
  double? _videoProgress;

  // Location / license
  final _cityCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _licenseNumberCtrl = TextEditingController();
  bool _licenseVerified = false;

  // Education – dynamic list of lines
  final List<TextEditingController> _educationCtrls = [];

  // 📞 phone controller
  final PhoneController _phoneCtrl = PhoneController();

  String _currency = 'USD';
  int _sessionMinutes = 50;
  bool _telehealth = true;

  // === New: tag/state stores ===
  final Set<String> _specialties = {'Anxiety', 'Stress'};
  final Set<String> _modalities = {'CBT'};

  // Languages with proficiency (store as Name -> Level)
  final Map<String, String> _languageLevels = {'English': 'Fluent'};

  // === Inputs for custom entries ===
  final _specInputCtrl = TextEditingController();
  final _langInputCtrl = TextEditingController();
  final _modInputCtrl = TextEditingController();

  // Suggestions
  final _allSpecs = const [
    'Anxiety', 'Stress', 'Depression', 'Couples', 'Teens', 'Addiction', 'Trauma', 'Sleep', 'Mindfulness'
  ];
  final _allLangs = const ['English', 'Urdu', 'Arabic', 'Hindi', 'Spanish'];
  final _allMods = const ['CBT', 'DBT', 'ACT', 'EFT', 'Mindfulness', 'Psychodynamic', 'Trauma-focused', 'EMDR'];

  // Proficiency options
  static const _langLevels = [
    'Basic',
    'Conversational',
    'Fluent',
    'Native or Bilingual',
  ];

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _bio.dispose();
    _price.dispose();
    _experienceYears.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _countryCtrl.dispose();
    _licenseNumberCtrl.dispose();
    _specInputCtrl.dispose();
    _langInputCtrl.dispose();
    _modInputCtrl.dispose();
    for (final c in _educationCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  IsoCode _guessIsoFromDevice() {
    final cc = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    if (cc == null) return IsoCode.US;
    final up = cc.toUpperCase();
    return IsoCode.values.firstWhere((e) => e.name == up, orElse: () => IsoCode.US);
  }

  void _ensureEducationRows(int n) {
    while (_educationCtrls.length < n) {
      _educationCtrls.add(TextEditingController());
    }
    while (_educationCtrls.length > n) {
      final removed = _educationCtrls.removeLast();
      removed.dispose();
    }
  }

  Future<void> _prefill() async {
    final u = await UserRepository.instance.currentUser;
    if (!mounted || u == null) return;

    _name.text = u.name;

    // seed phone with device country for nicer UX
    _phoneCtrl.value = PhoneNumber(isoCode: _guessIsoFromDevice(), nsn: '');

    try {
      // Prefer therapist doc if it exists, otherwise look at user doc
      final id = u.email.toLowerCase();
      final tDoc = await FirebaseFirestore.instance.collection('therapists').doc(id).get();
      final t = tDoc.data();

      Map<String, dynamic>? source = t;
      if (source == null) {
        final uDoc = await FirebaseFirestore.instance.collection('users').doc(id).get();
        source = uDoc.data();
      }

      if (source != null) {
        _title.text = (source['title'] as String?)?.trim().isNotEmpty == true
            ? source['title'] as String
            : _title.text;

        _bio.text = (source['bio'] as String?) ?? _bio.text;

        if (source['pricePerSession'] is int) _price.text = '${source['pricePerSession']}';
        if (source['currency'] is String) _currency = (source['currency'] as String).toUpperCase();
        if (source['sessionMinutes'] is int) _sessionMinutes = source['sessionMinutes'] as int;
        if (source['experienceYears'] is int) _experienceYears.value = source['experienceYears'] as int;

        // specialties
        if (source['specialties'] is List) {
          _specialties
            ..clear()
            ..addAll((source['specialties'] as List).whereType<String>());
        }

        // modalities
        if (source['modalities'] is List) {
          _modalities
            ..clear()
            ..addAll((source['modalities'] as List).whereType<String>());
        }

        // languages: parse "Name (Level)" / "Name: Level" / "Name - Level" / just "Name"
        _languageLevels.clear();
        final langs = (source['languages'] as List?)?.whereType<String>().toList() ?? const [];
        if (langs.isNotEmpty) {
          for (final raw in langs) {
            final parsed = _parseLanguage(raw);
            _languageLevels[parsed.$1] = parsed.$2 ?? 'Conversational';
          }
        } else {
          _languageLevels['English'] = 'Fluent';
        }

        if (source['telehealth'] is bool) _telehealth = source['telehealth'] as bool;

        // media (download URLs if already present)
        _photoUrl = (source['photoUrl'] as String?)?.trim();
        _introVideoUrl = ((source['introVideoUrl'] as String?) ?? (source['videoUrl'] as String?))?.trim();

        // location & license
        _cityCtrl.text = (source['city'] as String?) ?? '';
        _countryCtrl.text = (source['country'] as String?) ?? '';
        _licenseNumberCtrl.text = (source['licenseNumber'] as String?) ?? (source['license'] as String?) ?? '';
        _licenseVerified = source['licenseVerified'] == true;

        // 🎓 education list
        final edu = (source['education'] as List?)?.whereType<String>().toList() ?? const [];
        if (edu.isNotEmpty) {
          _ensureEducationRows(edu.length);
          for (var i = 0; i < edu.length; i++) {
            _educationCtrls[i].text = edu[i];
          }
        } else {
          _ensureEducationRows(1);
        }

        // 📞 phone prefill — try E.164 or split fields
        String? e164 = (source['phoneE164'] as String?)?.trim();
        e164 ??= (source['phone'] as String?)?.replaceAll(' ', '');

        final dial = (source['phoneCountryCode'] as String?)?.trim(); // like +1
        final local = (source['phoneLocal'] as String?)?.trim();       // like 4155551234

        if ((e164 == null || e164.isEmpty) && dial != null && dial.isNotEmpty && local != null && local.isNotEmpty) {
          e164 = '$dial$local';
        }
        if (e164 != null && e164.isNotEmpty) {
          try {
            _phoneCtrl.value = PhoneNumber.parse(e164);
          } catch (_) {/* ignore parse failure */}
        }
      } else {
        _ensureEducationRows(1);
      }
    } catch (_) {
      _ensureEducationRows(1);
    }
    if (mounted) setState(() {});
  }

  // ────────────────────────────────────────────────────────────────────────────
  // UPLOADS (Firebase Storage)
  // ────────────────────────────────────────────────────────────────────────────
  Future<String?> _pickAndUpload({
    required FileType type,
    required List<String> allowedExtensions,
    required String storagePrefix,
    required void Function(double p)? onProgress,
  }) async {
    final u = await UserRepository.instance.currentUser;
    if (u == null) return null;

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      withData: kIsWeb, // bytes for web
    );
    if (picked == null || picked.files.isEmpty) return null;

    final f = picked.files.single;
    final ext = (f.extension ?? '').toLowerCase();
    final path = 'therapists/${u.uid}/${storagePrefix}_${DateTime.now().millisecondsSinceEpoch}.$ext';

    final ref = FirebaseStorage.instance.ref(path);
    UploadTask task;

    final meta = SettableMetadata(
      contentType: type == FileType.image ? 'image/$ext' : 'video/$ext',
      cacheControl: 'public, max-age=604800', // 7 days
    );

    if (kIsWeb) {
      if (f.bytes == null) return null;
      task = ref.putData(f.bytes!, meta);
    } else {
      if (f.path == null) return null;
      task = ref.putFile(File(f.path!), meta);
    }

    task.snapshotEvents.listen((s) {
      if (onProgress != null && s.totalBytes > 0) {
        onProgress(s.bytesTransferred / s.totalBytes);
      }
    });

    final snap = await task.whenComplete(() {});
    return snap.ref.getDownloadURL();
  }

  Future<void> _uploadPhoto() async {
    setState(() => _photoProgress = 0);
    final url = await _pickAndUpload(
      type: FileType.image,
      allowedExtensions: const ['jpg','jpeg','png','webp'],
      storagePrefix: 'avatar',
      onProgress: (p) => setState(() => _photoProgress = p),
    );
    if (!mounted) return;
    if (url != null) _photoUrl = url;
    _photoProgress = null;
    setState(() {});
  }

  Future<void> _uploadVideo() async {
    setState(() => _videoProgress = 0);
    final url = await _pickAndUpload(
      type: FileType.video,
      allowedExtensions: const ['mp4','mov','m4v','webm','mkv'],
      storagePrefix: 'intro',
      onProgress: (p) => setState(() => _videoProgress = p),
    );
    if (!mounted) return;
    if (url != null) _introVideoUrl = url;
    _videoProgress = null;
    setState(() {});
  }

  String _avatarFromName(String n) {
    final parts = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'DR';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  String _currencyPrefix(String cur) {
    switch (cur.toUpperCase()) {
      case 'USD': return '\$';
      case 'PKR': return '₨ ';
      case 'EUR': return '€';
      case 'GBP': return '£';
      default:    return '';
    }
  }

  // ────────────────────────────────────────────────────────────────────────────
  // Tag helpers (custom add, casing, duplicates)
  // ────────────────────────────────────────────────────────────────────────────
  String _titleCase(String s) {
    final t = s.trim();
    if (t.isEmpty) return t;
    return t.split(RegExp(r'\s+')).map((w) {
      if (w.isEmpty) return w;
      final lower = w.toLowerCase();
      return '${lower[0].toUpperCase()}${lower.substring(1)}';
    }).join(' ');
  }

  bool _setContainsIgnoreCase(Set<String> set, String v) {
    final q = v.trim().toLowerCase();
    return set.any((e) => e.toLowerCase() == q);
  }

  void _addCustomSpecialty(String raw) {
    final v = _titleCase(raw);
    if (v.isEmpty) return;
    if (_setContainsIgnoreCase(_specialties, v)) return;
    setState(() => _specialties.add(v));
    _specInputCtrl.clear();
  }

  void _addCustomModality(String raw) {
    final v = _titleCase(raw);
    if (v.isEmpty) return;
    if (_setContainsIgnoreCase(_modalities, v)) return;
    setState(() => _modalities.add(v));
    _modInputCtrl.clear();
  }

  bool _languageExists(String name) {
    final q = name.trim().toLowerCase();
    return _languageLevels.keys.any((k) => k.toLowerCase() == q);
  }

  (String, String?) _parseLanguage(String s) {
    // Accepts "English (Fluent)" | "English: Fluent" | "English - Fluent" | "English"
    var t = s.trim();
    String? level;

    final paren = RegExp(r'^(.*?)[\s]*\((.+?)\)$').firstMatch(t);
    if (paren != null) {
      return (_titleCase(paren.group(1)!.trim()), paren.group(2)!.trim());
    }
    final sep = t.split(RegExp(r'\s*[:\-]\s*'));
    if (sep.length == 2) {
      return (_titleCase(sep[0]), sep[1].trim());
    }
    return (_titleCase(t), null);
  }

  Future<String?> _pickLanguageLevel({String? current}) async {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Text('Select proficiency', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final level in _langLevels)
                ListTile(
                  leading: Icon(
                    current == level ? Icons.radio_button_checked : Icons.radio_button_off,
                  ),
                  title: Text(level),
                  onTap: () => Navigator.pop(ctx, level),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addLanguageFlow(String raw) async {
    final name = _titleCase(raw);
    if (name.isEmpty) return;
    if (_languageExists(name)) {
      // if exists, allow editing level quickly
      final newLevel = await _pickLanguageLevel(current: _languageLevels[name]);
      if (newLevel != null) setState(() => _languageLevels[name] = newLevel);
      _langInputCtrl.clear();
      return;
    }
    final level = await _pickLanguageLevel(current: 'Conversational');
    if (level == null) return;
    setState(() => _languageLevels[name] = level);
    _langInputCtrl.clear();
  }

  void _removeLanguage(String name) {
    setState(() => _languageLevels.remove(name));
  }

  void _changeLanguageLevel(String name, String level) {
    setState(() => _languageLevels[name] = level);
  }

  void _addEducationRow() {
    setState(() => _educationCtrls.add(TextEditingController()));
  }

  void _removeEducationRow(int i) {
    if (i < 0 || i >= _educationCtrls.length) return;
    final c = _educationCtrls.removeAt(i);
    c.dispose();
    setState(() {});
  }

  Future<void> _finishSetup() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final u = await UserRepository.instance.currentUser;
      if (u == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You are signed out. Please log in.')),
          );
          Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
        }
        return;
      }
      if (u.email.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No email found on user.')),
          );
        }
        return;
      }

      final id = u.email.toLowerCase();
      final price = int.tryParse(_price.text.trim()) ?? 50;

      // 📞 normalize phone
      final pn = _phoneCtrl.value; // PhoneNumber?
      final String? phoneE164 = (pn == null) ? null : '+${pn.countryCode}${pn.nsn}';
      final String? phoneDial = (pn == null) ? null : '+${pn.countryCode}';
      final String? phoneLocal = pn?.nsn;
      final String? phoneIso2 = pn?.isoCode.name;

      // 🎓 gather education entries
      final education = _educationCtrls
          .map((c) => c.text.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      // Languages to persisted list (store as "Name (Level)" to align with consumer)
      final languages = _languageLevels.entries
          .map((e) => '${e.key} (${e.value})')
          .toList();

      final data = <String, dynamic>{
        'uid': u.uid,
        'name': _name.text.trim(),
        'nameLower': _name.text.trim().toLowerCase(),
        'title': _title.text.trim(),
        'bio': _bio.text.trim(),

        'pricePerSession': price,
        'currency': _currency.toUpperCase(),
        'sessionMinutes': _sessionMinutes,
        'experienceYears': _experienceYears.value,

        'specialties': _specialties.toList(),
        'languages': languages,
        'modalities': _modalities.toList(),

        'telehealth': _telehealth,
        // 🔥 In-person removed from product: delete any prior value
        'inPerson': FieldValue.delete(),

        // 📍 location
        'city': _cityCtrl.text.trim(),
        'country': _countryCtrl.text.trim(),

        // 🪪 license
        'licenseNumber': _licenseNumberCtrl.text.trim(),
        'licenseVerified': _licenseVerified,

        // 🎓 education
        'education': education,

        // 📞 phone fields
        'phone': phoneE164,
        'phoneE164': phoneE164,
        'phoneCountryCode': phoneDial,
        'phoneLocal': phoneLocal,
        'phoneIso2': phoneIso2,

        // convenient list/search fields
        'rating': 0.0,
        'reviews': 0,
        'avatar': _photoUrl != null ? null : _avatarFromName(_name.text),
        'updatedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      };

      // media fields — set or delete explicitly
      if (_photoUrl != null) {
        data['photoUrl'] = _photoUrl!;
      } else {
        data['photoUrl'] = FieldValue.delete();
      }
      if (_introVideoUrl != null) {
        data['introVideoUrl'] = _introVideoUrl!;
      } else {
        data['introVideoUrl'] = FieldValue.delete();
      }

      // therapists/{email}
      await FirebaseFirestore.instance.collection('therapists').doc(id).set(
        data,
        SetOptions(merge: true),
      );

      // Mirror essentials in users/{email}
      await FirebaseFirestore.instance.collection('users').doc(id).set({
        'uid': u.uid,
        'email': id,
        'name': _name.text.trim(),
        'role': 'therapist',
        'phone': phoneE164,
        'phoneE164': phoneE164,
        'phoneCountryCode': phoneDial,
        'phoneLocal': phoneLocal,
        'phoneIso2': phoneIso2,
        'city': _cityCtrl.text.trim(),
        'country': _countryCtrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Therapist profile saved!')),
      );

      Navigator.pushReplacementNamed(context, '/schedule-management');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 920;
    final isCompact = width < 360;
    final maxWidth = isWide ? 1000.0 : 760.0;

    Widget twoUp(Widget left, Widget right) {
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

    // 📞 phone field with selector
    final phoneField = PhoneFormField(
      controller: _phoneCtrl,
      countrySelectorNavigator: const CountrySelectorNavigator.bottomSheet(),
      countryButtonStyle: CountryButtonStyle(
        showDialCode: true,
        showFlag: !isCompact,
        showIsoCode: isWide, // ISO code on larger layouts
      ),
      decoration: const InputDecoration(
        labelText: 'Business phone',
        hintText: 'Enter your number',
      ),
      textInputAction: TextInputAction.next,
      validator: PhoneValidator.compose([
        PhoneValidator.required(context),
        PhoneValidator.validMobile(context),
      ]),
      autofillHints: const [AutofillHints.telephoneNumber],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Therapist profile setup')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceVariant.withOpacity(0.4),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Complete these details to help clients understand your expertise. '
                                    'You can edit this anytime in Settings → Edit Therapist Profile.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // ── Media section: Avatar + Intro video box
                      const _SectionTitle(title: 'Profile media'),
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 34,
                                    backgroundImage: _photoUrl != null ? NetworkImage(_photoUrl!) : null,
                                    child: _photoUrl == null
                                        ? Text(
                                      _avatarFromName(_name.text.isEmpty ? 'Doctor' : _name.text),
                                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                                    )
                                        : null,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        FilledButton.icon(
                                          onPressed: _photoProgress != null ? null : _uploadPhoto,
                                          icon: const Icon(Icons.photo_camera_rounded),
                                          label: Text(_photoUrl == null ? 'Upload photo' : 'Replace photo'),
                                        ),
                                        if (_photoProgress != null) ...[
                                          const SizedBox(height: 8),
                                          LinearProgressIndicator(value: _photoProgress),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 14),
                              const Divider(height: 1),
                              const SizedBox(height: 14),

                              _VideoBox(
                                url: _introVideoUrl,
                                uploadingProgress: _videoProgress,
                                onUpload: _uploadVideo,
                                title: 'Intro video (optional)',
                                subtitle:
                                'Add a short 30–60s clip introducing yourself and your approach. This helps clients connect with you.',
                                emptyCta: 'Upload intro video',
                                replaceCta: 'Replace intro video',
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Name + Title
                      twoUp(
                        TextFormField(
                          controller: _name,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'Full name'),
                          onChanged: (_) => setState(() {}),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                        TextFormField(
                          controller: _title,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(labelText: 'Professional title'),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 📞 Phone + Session length
                      twoUp(
                        phoneField,
                        DropdownButtonFormField<int>(
                          value: _sessionMinutes,
                          items: const [
                            DropdownMenuItem(value: 30, child: Text('30 minutes')),
                            DropdownMenuItem(value: 45, child: Text('45 minutes')),
                            DropdownMenuItem(value: 50, child: Text('50 minutes')),
                            DropdownMenuItem(value: 60, child: Text('60 minutes')),
                          ],
                          onChanged: (v) => setState(() => _sessionMinutes = v ?? _sessionMinutes),
                          decoration: const InputDecoration(labelText: 'Session length'),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Price + Currency
                      twoUp(
                        TextFormField(
                          controller: _price,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Price per session',
                            prefixText: _currencyPrefix(_currency),
                          ),
                          validator: (v) => (v == null || int.tryParse(v) == null) ? 'Enter a number' : null,
                        ),
                        DropdownButtonFormField<String>(
                          value: _currency,
                          items: const [
                            DropdownMenuItem(value: 'USD', child: Text('USD')),
                            DropdownMenuItem(value: 'PKR', child: Text('PKR')),
                            DropdownMenuItem(value: 'EUR', child: Text('EUR')),
                            DropdownMenuItem(value: 'GBP', child: Text('GBP')),
                          ],
                          onChanged: (v) => setState(() => _currency = (v ?? _currency).toUpperCase()),
                          decoration: const InputDecoration(labelText: 'Currency'),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Experience slider
                      ValueListenableBuilder<int>(
                        valueListenable: _experienceYears,
                        builder: (_, years, __) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Experience: $years years'),
                            Slider(
                              value: years.toDouble(),
                              min: 0,
                              max: 35,
                              divisions: 35,
                              onChanged: (v) => _experienceYears.value = v.round(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Bio
                      TextFormField(
                        controller: _bio,
                        minLines: 3,
                        maxLines: 6,
                        decoration: const InputDecoration(
                          labelText: 'Bio',
                          helperText: 'Share your approach, modalities, and what clients can expect.',
                        ),
                      ),
                      const SizedBox(height: 16),

                      // ──────────────────────────────────────────────────────────
                      // Specializations  (suggestions + custom add)
                      // ──────────────────────────────────────────────────────────
                      Text('Specializations',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: -6,
                        children: [
                          for (final s in _allSpecs)
                            FilterChip(
                              label: Text(s),
                              selected: _specialties.contains(s),
                              onSelected: (_) {
                                if (_specialties.contains(s)) {
                                  setState(() => _specialties.remove(s));
                                } else {
                                  setState(() => _specialties.add(s));
                                }
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _AddRow(
                        controller: _specInputCtrl,
                        hintText: 'Add your own specialization',
                        onAdd: () => _addCustomSpecialty(_specInputCtrl.text),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: -6,
                        children: _specialties
                            .map((e) => InputChip(
                          label: Text(e),
                          onDeleted: () => setState(() => _specialties.remove(e)),
                        ))
                            .toList(),
                      ),
                      const SizedBox(height: 20),

                      // ──────────────────────────────────────────────────────────
                      // Languages (suggestions + custom add + per-language level)
                      // ──────────────────────────────────────────────────────────
                      Text('Languages',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: -6,
                        children: [
                          for (final l in _allLangs)
                            ActionChip(
                              label: Text(l),
                              onPressed: () => _addLanguageFlow(l),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _AddRow(
                        controller: _langInputCtrl,
                        hintText: 'Type a language (e.g., French)',
                        onAdd: () => _addLanguageFlow(_langInputCtrl.text),
                      ),
                      const SizedBox(height: 10),
                      if (_languageLevels.isEmpty)
                        Text('No languages added yet.',
                            style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor))
                      else
                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: (
                                  _languageLevels.entries.toList()
                                    ..sort((a, b) => a.key.compareTo(b.key))
                              ).map((e) => _LanguageRow(
                                name: e.key,
                                level: e.value,
                                onLevelChanged: (lvl) => _changeLanguageLevel(e.key, lvl),
                                onRemove: () => _removeLanguage(e.key),
                              )).toList(),
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),

                      // ──────────────────────────────────────────────────────────
                      // Modalities (suggestions + custom add)
                      // ──────────────────────────────────────────────────────────
                      Text('Modalities',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: -6,
                        children: [
                          for (final m in _allMods)
                            FilterChip(
                              label: Text(m),
                              selected: _modalities.contains(m),
                              onSelected: (_) {
                                if (_modalities.contains(m)) {
                                  setState(() => _modalities.remove(m));
                                } else {
                                  setState(() => _modalities.add(m));
                                }
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _AddRow(
                        controller: _modInputCtrl,
                        hintText: 'Add your own modality',
                        onAdd: () => _addCustomModality(_modInputCtrl.text),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: -6,
                        children: _modalities
                            .map((e) => InputChip(
                          label: Text(e),
                          onDeleted: () => setState(() => _modalities.remove(e)),
                        ))
                            .toList(),
                      ),
                      const SizedBox(height: 20),

                      // Location
                      twoUp(
                        TextFormField(
                          controller: _cityCtrl,
                          decoration: const InputDecoration(labelText: 'City (optional)'),
                        ),
                        TextFormField(
                          controller: _countryCtrl,
                          decoration: const InputDecoration(labelText: 'Country (optional)'),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // License
                      twoUp(
                        TextFormField(
                          controller: _licenseNumberCtrl,
                          decoration: const InputDecoration(labelText: 'License number (optional)'),
                        ),
                        SwitchListTile(
                          value: _licenseVerified,
                          onChanged: (v) => setState(() => _licenseVerified = v),
                          title: const Text('License verified'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Education (dynamic)
                      Text('Education',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Column(
                        children: [
                          for (var i = 0; i < _educationCtrls.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _educationCtrls[i],
                                      decoration: InputDecoration(
                                        labelText: 'Entry ${i + 1}',
                                        hintText: 'e.g., MS Clinical Psychology — ABC University (2019)',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Remove',
                                    onPressed: _educationCtrls.length > 1 ? () => _removeEducationRow(i) : null,
                                    icon: const Icon(Icons.remove_circle_outline_rounded),
                                  ),
                                ],
                              ),
                            ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _addEducationRow,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add education'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Delivery mode
                      SwitchListTile(
                        value: _telehealth,
                        onChanged: (v) => setState(() => _telehealth = v),
                        title: const Text('Telehealth (video)'),
                        contentPadding: EdgeInsets.zero,
                      ),
                      const SizedBox(height: 20),

                      FilledButton.icon(
                        onPressed: _saving ? null : _finishSetup,
                        icon: _saving
                            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.check_circle_rounded),
                        label: const Text('Finish setup'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => Navigator.pushReplacementNamed(context, '/home'),
                        child: const Text('Skip for now'),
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

// ── helpers (shared look for section title + video box)

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) {
    final txt = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(title, style: txt),
    );
  }
}

class _VideoBox extends StatelessWidget {
  const _VideoBox({
    required this.url,
    required this.uploadingProgress,
    required this.onUpload,
    required this.title,
    required this.subtitle,
    required this.emptyCta,
    required this.replaceCta,
  });

  final String? url;
  final double? uploadingProgress;
  final VoidCallback onUpload;
  final String title;
  final String subtitle;
  final String emptyCta;
  final String replaceCta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withOpacity(0.5)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.videocam_rounded, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          Text(subtitle, style: theme.textTheme.bodySmall),

          const SizedBox(height: 12),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceVariant.withOpacity(0.35),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.dividerColor.withOpacity(0.5)),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            url == null ? Icons.play_circle_outline_rounded : Icons.check_circle_outline_rounded,
                            size: 48,
                            color: url == null ? theme.hintColor : Colors.green,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            url == null ? 'No video added' : 'Video ready',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.hintColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (uploadingProgress != null)
                    Positioned(
                      left: 0, right: 0, bottom: 0,
                      child: LinearProgressIndicator(value: uploadingProgress),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),
          Row(
            children: [
              if (url == null)
                FilledButton.icon(
                  onPressed: onUpload,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: Text(emptyCta),
                )
              else
                OutlinedButton.icon(
                  onPressed: onUpload,
                  icon: const Icon(Icons.change_circle_outlined),
                  label: Text(replaceCta),
                ),
              if (url != null) ...[
                const SizedBox(width: 8),
                const Icon(Icons.check_circle_rounded, color: Colors.green, size: 18),
                const SizedBox(width: 6),
                const Text('Uploaded'),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// Simple add-row used for custom tag inputs
class _AddRow extends StatelessWidget {
  const _AddRow({
    required this.controller,
    required this.hintText,
    required this.onAdd,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: hintText,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => onAdd(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add'),
        ),
      ],
    );
  }
}

// Per-language row with dropdown level + remove
class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.name,
    required this.level,
    required this.onLevelChanged,
    required this.onRemove,
  });

  final String name;
  final String level;
  final ValueChanged<String> onLevelChanged;
  final VoidCallback onRemove;

  static const _levels = [
    'Basic',
    'Conversational',
    'Fluent',
    'Native or Bilingual',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              value: _levels.contains(level) ? level : 'Conversational',
              items: _levels.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
              onChanged: (v) => v == null ? null : onLevelChanged(v),
              decoration: const InputDecoration(labelText: 'Proficiency'),
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
