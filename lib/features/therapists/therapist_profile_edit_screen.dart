// lib/features/therapists/therapist_profile_edit_screen.dart
import 'dart:io' show File;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phone_form_field/phone_form_field.dart';

import '../../repositories/user_repository.dart';
import '../../models/user_model.dart';

class TherapistProfileEditScreen extends StatefulWidget {
  const TherapistProfileEditScreen({super.key});

  @override
  State<TherapistProfileEditScreen> createState() => _TherapistProfileEditScreenState();
}

class _TherapistProfileEditScreenState extends State<TherapistProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();

  // Core
  final _name = TextEditingController();
  final _title = TextEditingController(text: 'Licensed Therapist');
  final _bio = TextEditingController();
  final _price = TextEditingController(text: '50');
  final _experienceYears = ValueNotifier<int>(3);
  final PhoneController _phoneCtrl = PhoneController();

  // Money / session
  String _currency = 'USD';
  int _sessionMinutes = 50;

  // Delivery (only telehealth now)
  bool _telehealth = true;

  // Lists
  final Set<String> _specialties = {'Anxiety', 'Stress'};
  final Set<String> _modalities = <String>{};

  // Languages with proficiency: Name -> Level
  final Map<String, String> _languageLevels = {'English': 'Fluent'};

  // Education
  final List<String> _education = <String>[];

  // Media (download URLs) — upload replaces these values
  String? _photoUrl;
  String? _introVideoUrl;
  double? _photoProgress;
  double? _videoProgress;

  // Remaining fields
  final _licenseNumber = TextEditingController();
  bool _licenseVerified = false;

  // Location
  final _city = TextEditingController();
  final _country = TextEditingController();
  final _address = TextEditingController(); // office address (free text)

  // Suggestions / choices
  static const _allSpecs = <String>[
    'Anxiety','Stress','Depression','Couples','Teens','Addiction','Trauma','Sleep','Mindfulness'
  ];
  static const _allLangs = <String>['English','Urdu','Arabic','Hindi','Spanish'];
  static const _allModalities = <String>[
    'CBT','ACT','DBT','EMDR','Mindfulness','Psychodynamic','EFT','IFS','Solution-Focused','Humanistic'
  ];
  static const _langLevels = <String>[
    'Basic','Conversational','Fluent','Native or Bilingual'
  ];

  // Inputs for custom entries
  final _specInputCtrl = TextEditingController();
  final _langInputCtrl = TextEditingController();
  final _modInputCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    for (final c in [
      _name, _title, _bio, _price, _licenseNumber, _city, _country, _address,
      _specInputCtrl, _langInputCtrl, _modInputCtrl,
    ]) {
      c.addListener(() => _dirty = true);
    }
    _phoneCtrl.addListener(() => _dirty = true);
    _experienceYears.addListener(() => _dirty = true);
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _bio.dispose();
    _price.dispose();
    _experienceYears.dispose();
    _phoneCtrl.dispose();
    _licenseNumber.dispose();
    _city.dispose();
    _country.dispose();
    _address.dispose();
    _specInputCtrl.dispose();
    _langInputCtrl.dispose();
    _modInputCtrl.dispose();
    super.dispose();
  }

  IsoCode _guessIsoFromDevice() {
    final cc = WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    if (cc == null) return IsoCode.US;
    final up = cc.toUpperCase();
    return IsoCode.values.firstWhere((e) => e.name == up, orElse: () => IsoCode.US);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (!mounted) return;
      if (u == null || u.email.isEmpty || u.role != AppUserRole.therapist) {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
        return;
      }

      _name.text = u.name;
      _phoneCtrl.value = PhoneNumber(isoCode: _guessIsoFromDevice(), nsn: '');

      final id = u.email.toLowerCase();
      final tSnap = await FirebaseFirestore.instance.collection('therapists').doc(id).get();
      final t = tSnap.data();

      if (t != null) {
        if ((t['title'] as String?)?.trim().isNotEmpty == true) _title.text = t['title'] as String;
        if (t['bio'] is String) _bio.text = t['bio'] as String;

        if (t['pricePerSession'] is num) _price.text = (t['pricePerSession'] as num).toInt().toString();
        if (t['currency'] is String) _currency = (t['currency'] as String).toUpperCase();
        if (t['sessionMinutes'] is num) _sessionMinutes = (t['sessionMinutes'] as num).toInt();
        if (t['experienceYears'] is num) _experienceYears.value = (t['experienceYears'] as num).toInt();

        if (t['specialties'] is List) {
          _specialties
            ..clear()
            ..addAll((t['specialties'] as List).whereType<String>());
        }
        if (t['modalities'] is List) {
          _modalities
            ..clear()
            ..addAll((t['modalities'] as List).whereType<String>());
        }

        // languages: parse "Name (Level)" / "Name: Level" / "Name - Level" / just "Name"
        _languageLevels.clear();
        final langs = (t['languages'] as List?)?.whereType<String>().toList() ?? const [];
        if (langs.isNotEmpty) {
          for (final raw in langs) {
            final parsed = _parseLanguage(raw);
            _languageLevels[parsed.$1] = parsed.$2 ?? 'Conversational';
          }
        } else {
          _languageLevels['English'] = 'Fluent';
        }

        if (t['telehealth'] is bool) _telehealth = t['telehealth'] as bool;
        // ignore any legacy inPerson

        // phone
        String? e164 = (t['phoneE164'] as String?)?.trim()
            ?? (t['phone'] as String?)?.replaceAll(' ', '');
        final dial = (t['phoneCountryCode'] as String?)?.trim();
        final local = (t['phoneLocal'] as String?)?.trim();
        if ((e164 == null || e164.isEmpty) && dial != null && local != null && dial.isNotEmpty && local.isNotEmpty) {
          e164 = '$dial$local';
        }
        if (e164 != null && e164.isNotEmpty) {
          try { _phoneCtrl.value = PhoneNumber.parse(e164); } catch (_) {}
        }

        // media
        _photoUrl = (t['photoUrl'] as String?)?.trim();
        final intro = ((t['introVideoUrl'] as String?) ?? (t['videoUrl'] as String?) ?? '').trim();
        _introVideoUrl = intro.isEmpty ? null : intro;

        // license
        _licenseNumber.text = ((t['licenseNumber'] as String?) ?? (t['license'] as String?) ?? '').trim();
        _licenseVerified = t['licenseVerified'] == true;

        // location
        _city.text = (t['city'] as String?)?.trim() ?? '';
        _country.text = (t['country'] as String?)?.trim() ?? '';
        _address.text = ((t['address'] as String?) ?? (t['officeAddress'] as String?) ?? '').trim();

        // education
        if (t['education'] is List) {
          _education
            ..clear()
            ..addAll((t['education'] as List).whereType<String>());
        }
      } else {
        // fallback to users/{email} for phone only
        final uSnap = await FirebaseFirestore.instance.collection('users').doc(id).get();
        final du = uSnap.data();
        if (du != null) {
          String? e164 = (du['phoneE164'] as String?)?.trim()
              ?? (du['phone'] as String?)?.replaceAll(' ', '');
          if (e164 != null && e164.isNotEmpty) {
            try { _phoneCtrl.value = PhoneNumber.parse(e164); } catch (_) {}
          }
        }
      }
    } catch (_) {
      // ignore and show what we have
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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

  // ────────────────────────────────────────────────────────────────────────────
  // Upload helpers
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
      withData: kIsWeb,
    );
    if (picked == null || picked.files.isEmpty) return null;

    final f = picked.files.single;
    final ext = (f.extension ?? '').toLowerCase();
    final path = 'therapists/${u.uid}/${storagePrefix}_${DateTime.now().millisecondsSinceEpoch}.$ext';

    final ref = FirebaseStorage.instance.ref(path);

    final meta = SettableMetadata(
      contentType: type == FileType.image ? 'image/$ext' : 'video/$ext',
      cacheControl: 'public, max-age=604800',
    );

    UploadTask task;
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
    if (url != null) { _photoUrl = url; _dirty = true; }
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
    if (url != null) { _introVideoUrl = url; _dirty = true; }
    _videoProgress = null;
    setState(() {});
  }

  // ────────────────────────────────────────────────────────────────────────────
  // Tag & language helpers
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
    setState(() { _specialties.add(v); _specInputCtrl.clear(); _dirty = true; });
  }

  void _addCustomModality(String raw) {
    final v = _titleCase(raw);
    if (v.isEmpty) return;
    if (_setContainsIgnoreCase(_modalities, v)) return;
    setState(() { _modalities.add(v); _modInputCtrl.clear(); _dirty = true; });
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
                  leading: Icon(current == level ? Icons.radio_button_checked : Icons.radio_button_off),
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
      final newLevel = await _pickLanguageLevel(current: _languageLevels[name]);
      if (newLevel != null) setState(() { _languageLevels[name] = newLevel; _dirty = true; });
      _langInputCtrl.clear();
      return;
    }
    final level = await _pickLanguageLevel(current: 'Conversational');
    if (level == null) return;
    setState(() { _languageLevels[name] = level; _langInputCtrl.clear(); _dirty = true; });
  }

  void _removeLanguage(String name) {
    setState(() { _languageLevels.remove(name); _dirty = true; });
  }

  void _changeLanguageLevel(String name, String level) {
    setState(() { _languageLevels[name] = level; _dirty = true; });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      final u = await UserRepository.instance.currentUser;
      if (u == null || u.email.isEmpty || u.role != AppUserRole.therapist) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You are signed out. Please log in.')),
        );
        Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
        return;
      }

      final id = u.email.toLowerCase();
      final price = int.tryParse(_price.text.trim()) ?? 50;

      // normalize phone
      final pn = _phoneCtrl.value;
      final String? phoneE164 = (pn == null) ? null : '+${pn.countryCode}${pn.nsn}';
      final String? phoneDial = (pn == null) ? null : '+${pn.countryCode}';
      final String? phoneLocal = pn?.nsn;
      final String? phoneIso2  = pn?.isoCode.name;

      // Languages saved as "Name (Level)"
      final languages = _languageLevels.entries.map((e) => '${e.key} (${e.value})').toList();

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
        'education': _education,

        'telehealth': _telehealth,
        // product change: remove inPerson from profile
        'inPerson': FieldValue.delete(),

        // phone fields
        'phone': phoneE164,
        'phoneE164': phoneE164,
        'phoneCountryCode': phoneDial,
        'phoneLocal': phoneLocal,
        'phoneIso2': phoneIso2,

        // license & location
        'licenseNumber': _licenseNumber.text.trim(),
        'licenseVerified': _licenseVerified,
        'city': _city.text.trim(),
        'country': _country.text.trim(),
        'address': _address.text.trim(),

        // list avatar
        'avatar': _photoUrl != null ? null : _avatarFromName(_name.text),

        'updatedAt': FieldValue.serverTimestamp(),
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

      await FirebaseFirestore.instance.collection('therapists').doc(id).set(
        data,
        SetOptions(merge: true),
      );

      // mirror essentials in users/{email}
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

  Future<void> _addEducationItem() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Add education'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g., MS Clinical Psychology — ABC University (2019)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      setState(() {
        _education.add(ctrl.text.trim());
        _dirty = true;
      });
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
      if (!isWide) return Column(children: [left, const SizedBox(height: 12), right]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      );
    }

    final phoneField = PhoneFormField(
      controller: _phoneCtrl,
      countrySelectorNavigator: const CountrySelectorNavigator.bottomSheet(),
      countryButtonStyle: CountryButtonStyle(
        showDialCode: true,
        showFlag: !isCompact,
        showIsoCode: isWide,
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
      inputFormatters: const <TextInputFormatter>[],
      autofillHints: const [AutofillHints.telephoneNumber],
    );

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit therapist profile')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return WillPopScope(
      onWillPop: _confirmDiscardIfDirty,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit therapist profile'),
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
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Form(
                  key: _formKey,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                                      foregroundImage: (_photoUrl != null && _photoUrl!.isNotEmpty)
                                          ? NetworkImage(_photoUrl!)
                                          : null,
                                      child: Text(
                                        _avatarFromName(_name.text.isEmpty ? 'Doctor' : _name.text),
                                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                                      ),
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
                                  'Add a concise introduction to build trust with clients. Keep it short and friendly.',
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

                        // Phone + Session length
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
                            onChanged: (v) => setState(() { _sessionMinutes = v ?? _sessionMinutes; _dirty = true; }),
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
                            onChanged: (v) => setState(() { _currency = (v ?? _currency).toUpperCase(); _dirty = true; }),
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
                                onChanged: (v) { _experienceYears.value = v.round(); _dirty = true; },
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

                        // ──────────────────────────────────────────────────────
                        // Specializations (suggestions + custom add)
                        // ──────────────────────────────────────────────────────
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
                                  _specialties.contains(s) ? _specialties.remove(s) : _specialties.add(s);
                                  setState(() => _dirty = true);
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
                            onDeleted: () => setState(() { _specialties.remove(e); _dirty = true; }),
                          ))
                              .toList(),
                        ),
                        const SizedBox(height: 20),

                        // ──────────────────────────────────────────────────────
                        // Languages (suggestions + custom add + per-language level)
                        // ──────────────────────────────────────────────────────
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

                        // ──────────────────────────────────────────────────────
                        // Modalities (suggestions + custom add)
                        // ──────────────────────────────────────────────────────
                        Text('Modalities',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: -6,
                          children: [
                            for (final m in _allModalities)
                              FilterChip(
                                label: Text(m),
                                selected: _modalities.contains(m),
                                onSelected: (_) {
                                  _modalities.contains(m) ? _modalities.remove(m) : _modalities.add(m);
                                  setState(() => _dirty = true);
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
                            onDeleted: () => setState(() { _modalities.remove(e); _dirty = true; }),
                          ))
                              .toList(),
                        ),
                        const SizedBox(height: 20),

                        // Education list + Add button
                        Row(
                          children: [
                            Text('Education',
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: _addEducationItem,
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add'),
                            ),
                          ],
                        ),
                        if (_education.isEmpty)
                          Text('No education added.',
                              style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor))
                        else
                          Column(
                            children: [
                              const SizedBox(height: 6),
                              for (int i = 0; i < _education.length; i++)
                                Card(
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.5)),
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    title: Text(_education[i]),
                                    trailing: IconButton(
                                      tooltip: 'Remove',
                                      icon: const Icon(Icons.delete_outline_rounded),
                                      onPressed: () => setState(() { _education.removeAt(i); _dirty = true; }),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        const SizedBox(height: 16),

                        // Delivery mode (only Telehealth)
                        SwitchListTile(
                          value: _telehealth,
                          onChanged: (v) => setState(() { _telehealth = v; _dirty = true; }),
                          title: const Text('Telehealth (video)'),
                          contentPadding: EdgeInsets.zero,
                        ),
                        const SizedBox(height: 16),

                        // Location
                        Text('Location',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        twoUp(
                          TextFormField(
                            controller: _city,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'City'),
                          ),
                          TextFormField(
                            controller: _country,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(labelText: 'Country'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _address,
                          minLines: 1,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Office address (optional)',
                            hintText: 'Street, building, area',
                          ),
                        ),
                        const SizedBox(height: 16),

                        // License
                        Text('License & Verification',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        twoUp(
                          TextFormField(
                            controller: _licenseNumber,
                            decoration: const InputDecoration(
                              labelText: 'License number (optional)',
                              hintText: 'e.g., ABC-123456',
                            ),
                          ),
                          SwitchListTile(
                            value: _licenseVerified,
                            onChanged: (v) => setState(() { _licenseVerified = v; _dirty = true; }),
                            title: const Text('Verified'),
                          ),
                        ),
                        const SizedBox(height: 24),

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
}

// ── helpers (consistent look)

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

  static const _levels = <String>[
    'Basic','Conversational','Fluent','Native or Bilingual',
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
