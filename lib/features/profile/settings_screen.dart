import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:mytherapist/l10n/app_localizations.dart';
import 'package:mytherapist/l10n/l10n_ext.dart';

import '../../services/app_prefs.dart';
import '../../services/theme_controller.dart';
import '../../services/locale_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // UI state
  bool _busy = true;
  bool _saving = false;

  // toggles
  bool _push = true;
  bool _email = true;
  bool _sms = false;

  // app settings
  ThemeMode _themeMode = ThemeMode.system;

  /// ISO language code: 'en','ur','ar','es','fr','de'
  String _languageCode = 'en';

  // account
  User? _user;
  bool _emailVerified = true;
  String _appVersion = '';

  // keys for prefs & firestore
  static const _kPush = 'settings.push';
  static const _kEmail = 'settings.email';
  static const _kSms = 'settings.sms';
  static const _kLang = 'settings.language'; // store ISO code

  /// Legacy names -> ISO codes (for compatibility)
  static const Map<String, String> _nameToCode = {
    'english': 'en',
    'urdu': 'ur',
    'arabic': 'ar',
    'spanish': 'es',
    'french': 'fr',
    'german': 'de',
  };

  static const Set<String> _supportedCodes = {'en','ur','ar','es','fr','de'};

  String _displayName(String code) {
    switch (code) {
      case 'ur': return 'اردو';
      case 'ar': return 'العربية';
      case 'es': return 'Español';
      case 'fr': return 'Français';
      case 'de': return 'Deutsch';
      default:   return 'English';
    }
  }

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    setState(() => _busy = true);
    try {
      // app version
      final info = await PackageInfo.fromPlatform();
      _appVersion = '${info.version}+${info.buildNumber}';

      // auth
      _user = FirebaseAuth.instance.currentUser;
      _emailVerified = _user?.emailVerified ?? true;

      // prefs (local)
      _push = await AppPrefs.getBool(_kPush, fallback: true);
      _email = await AppPrefs.getBool(_kEmail, fallback: true);
      _sms = await AppPrefs.getBool(_kSms, fallback: false);
      _languageCode = _normalizeLang(await AppPrefs.getString(_kLang, fallback: 'en'));

      // theme (from ThemeController)
      _themeMode = ThemeController.instance.mode;

      // server merge (if any)
      if (_user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(_user!.uid)
            .get();
        final data = doc.data();
        if (data != null && data['settings'] is Map) {
          final s = Map<String, dynamic>.from(data['settings'] as Map);
          _push = _toBool(s['push'], _push);
          _email = _toBool(s['email'], _email);
          _sms = _toBool(s['sms'], _sms);

          final serverLangRaw = (s['language'] as String?)?.trim();
          if (serverLangRaw != null && serverLangRaw.isNotEmpty) {
            _languageCode = _normalizeLang(serverLangRaw);
          }

          final theme = (s['theme'] as String?)?.toLowerCase();
          if (theme == 'light') _themeMode = ThemeMode.light;
          if (theme == 'dark') _themeMode = ThemeMode.dark;
          if (theme == 'system') _themeMode = ThemeMode.system;
        }
      }

      // apply locale now so screen mirrors saved choice
      await LocaleController.instance.set(_languageCode);
    } catch (_) {
      _snack('Settings loaded with local defaults.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _normalizeLang(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return 'en';
    final lower = v.toLowerCase();
    if (_supportedCodes.contains(lower)) return lower;
    return _nameToCode[lower] ?? 'en';
  }

  bool _toBool(dynamic v, bool fallback) {
    if (v is bool) return v;
    if (v is String) {
      final t = v.toLowerCase();
      if (t == 'true') return true;
      if (t == 'false') return false;
    }
    if (v is num) return v != 0;
    return fallback;
  }

  Future<void> _persist({bool server = true}) async {
    setState(() => _saving = true);
    try {
      // local
      await Future.wait([
        AppPrefs.setBool(_kPush, _push),
        AppPrefs.setBool(_kEmail, _email),
        AppPrefs.setBool(_kSms, _sms),
        AppPrefs.setString(_kLang, _languageCode),
      ]);

      // server
      if (server && _user != null) {
        final themeStr = _themeMode == ThemeMode.light
            ? 'light'
            : _themeMode == ThemeMode.dark
            ? 'dark'
            : 'system';

        await FirebaseFirestore.instance
            .collection('users')
            .doc(_user!.uid)
            .set(
          {
            'settings': {
              'push': _push,
              'email': _email,
              'sms': _sms,
              'language': _languageCode,
              'theme': themeStr,
              'updatedAt': FieldValue.serverTimestamp(),
            }
          },
          SetOptions(merge: true),
        );
      }
    } catch (e) {
      _snack('Could not save settings: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _onChangePush(bool v) async {
    if (v) {
      var status = await Permission.notification.status;
      if (!status.isGranted) {
        status = await Permission.notification.request();
      }
      final perm = await FirebaseMessaging.instance.requestPermission(
        alert: true, announcement: false, badge: true, sound: true,
      );
      final granted = status.isGranted &&
          (perm.authorizationStatus == AuthorizationStatus.authorized ||
              perm.authorizationStatus == AuthorizationStatus.provisional);
      if (!granted) {
        _snack('Notifications are disabled at OS level.');
        return;
      }
    }
    setState(() => _push = v);
    await _persist();
  }

  Future<void> _onChangeEmail(bool v) async {
    setState(() => _email = v);
    await _persist();
  }

  Future<void> _onChangeSms(bool v) async {
    setState(() => _sms = v);
    await _persist();
  }

  Future<void> _onThemeChange(ThemeMode m) async {
    setState(() => _themeMode = m);
    await ThemeController.instance.set(m); // live app-wide
    await _persist();
  }

  Future<void> _onLanguageChange(String code) async {
    setState(() => _languageCode = code);   // UI state
    await LocaleController.instance.set(code); // live app-wide
    await _persist();
  }

  Future<void> _openSystemNotificationSettings() async {
    await openAppSettings();
  }

  Future<void> _sendVerifyEmail() async {
    if (_user == null) {
      _snack('You’re not signed in.');
      return;
    }
    try {
      await _user!.sendEmailVerification();
      _snack('Verification email sent to ${_user!.email ?? ''}.');
    } catch (e) {
      _snack('Failed to send verification email: $e');
    }
  }

  Future<void> _refreshEmailVerified() async {
    try {
      await _user?.reload();
      _user = FirebaseAuth.instance.currentUser;
      setState(() => _emailVerified = _user?.emailVerified ?? false);
    } catch (_) {}
  }

  Future<void> _deleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(context.l10n.settingsDeleteDialogTitle),
        content: Text(context.l10n.settingsDeleteDialogContent),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.l10n.genericCancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(context.l10n.genericDelete)),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _saving = true);
    try {
      final uid = _user?.uid;
      if (uid != null) {
        final fs = FirebaseFirestore.instance;
        final batch = fs.batch();
        batch.delete(fs.collection('users').doc(uid));
        batch.delete(fs.collection('therapists').doc(uid)); // best-effort
        await batch.commit().catchError((_) {});
      }
      await _user?.delete();
      _snack('Account deleted.');
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/welcome', (_) => false);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        _snack('Please re-authenticate and try again.');
      } else {
        _snack('Could not delete account: ${e.code}');
      }
    } catch (e) {
      _snack('Could not delete account: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg) {
    final sm = ScaffoldMessenger.of(context);
    sm.clearSnackBars();
    sm.showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return Scaffold(
        appBar: AppBar(title: Text(context.l10n.settingsTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.settingsTitle), // was settingsTheme
        bottom: _saving ? const PreferredSize(
          preferredSize: Size.fromHeight(2),
          child: LinearProgressIndicator(minHeight: 2),
        ) : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          // Notifications
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  value: _push,
                  onChanged: _onChangePush,
                  title: Text(context.l10n.settingsPush),
                  subtitle: Text(context.l10n.settingsPushSubtitle),
                ),
                const Divider(height: 0),
                SwitchListTile(
                  value: _email,
                  onChanged: _onChangeEmail,
                  title: Text(context.l10n.settingsEmail),
                ),
                const Divider(height: 0),
                SwitchListTile(
                  value: _sms,
                  onChanged: _onChangeSms,
                  title: Text(context.l10n.settingsSms),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.notifications_active_rounded),
                  title: Text(context.l10n.settingsSystemNotif),
                  subtitle: Text(context.l10n.settingsSystemNotifSubtitle),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: _openSystemNotificationSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Appearance & Language
          Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(context.l10n.settingsTheme),
                  subtitle: Text(
                    _themeMode == ThemeMode.system
                        ? context.l10n.settingsThemeSystem
                        : _themeMode == ThemeMode.light
                        ? context.l10n.settingsThemeLight
                        : context.l10n.settingsThemeDark,
                  ),
                  trailing: DropdownButton<ThemeMode>(
                    value: _themeMode,
                    onChanged: (m) => _onThemeChange(m ?? _themeMode),
                    items: [
                      DropdownMenuItem(value: ThemeMode.system, child: Text(context.l10n.settingsThemeSystem)),
                      DropdownMenuItem(value: ThemeMode.light,  child: Text(context.l10n.settingsThemeLight)),
                      DropdownMenuItem(value: ThemeMode.dark,   child: Text(context.l10n.settingsThemeDark)),
                    ],
                  ),
                ),
                const Divider(height: 0),
                ListTile(
                  title: Text(context.l10n.settingsLanguage),
                  subtitle: Text(_displayName(_languageCode)),
                  trailing: DropdownButton<String>(
                    value: _languageCode,
                    onChanged: (v) => _onLanguageChange(v ?? _languageCode),
                    items: const [
                      DropdownMenuItem(value: 'en', child: Text('English')),
                      DropdownMenuItem(value: 'ur', child: Text('اردو')),
                      DropdownMenuItem(value: 'ar', child: Text('العربية')),
                      DropdownMenuItem(value: 'es', child: Text('Español')),
                      DropdownMenuItem(value: 'fr', child: Text('Français')),
                      DropdownMenuItem(value: 'de', child: Text('Deutsch')),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Account
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    _emailVerified ? Icons.verified_rounded : Icons.verified_outlined,
                    color: _emailVerified ? Colors.green : scheme.onSurfaceVariant,
                  ),
                  title: Text(_emailVerified
                      ? context.l10n.settingsEmailVerified
                      : context.l10n.settingsVerifyEmail),
                  subtitle: Text(_user?.email ?? ''),
                  trailing: _emailVerified ? null : FilledButton(
                    onPressed: _sendVerifyEmail,
                    child: Text(context.l10n.settingsSendLink),
                  ),
                  onTap: _emailVerified ? null : _sendVerifyEmail,
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: Text(context.l10n.settingsRefreshVerificationStatus),
                  onTap: _refreshEmailVerified,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Legal
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.privacy_tip_rounded),
                  title: Text(context.l10n.settingsPrivacyPolicy),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: () => _openLink('https://example.com/privacy'),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.description_rounded),
                  title: Text(context.l10n.settingsTerms),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: () => _openLink('https://example.com/terms'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Danger zone
          Card(
            color: scheme.errorContainer.withOpacity(0.12),
            child: ListTile(
              leading: Icon(Icons.delete_forever_rounded, color: scheme.error),
              title: Text(
                context.l10n.settingsDeleteAccount,
                style: TextStyle(color: scheme.error, fontWeight: FontWeight.w700),
              ),
              onTap: _deleteAccount,
            ),
          ),
          const SizedBox(height: 18),

          // Build info
          Center(
            child: Text(
              '${context.l10n.versionLabel}: $_appVersion',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _snack('Could not open: $url');
    }
  }
}
