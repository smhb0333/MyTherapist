// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsPush => 'Push notifications';

  @override
  String get settingsPushSubtitle => 'Session reminders and messages';

  @override
  String get settingsEmail => 'Email notifications';

  @override
  String get settingsSms => 'SMS notifications';

  @override
  String get settingsSystemNotif => 'System notification settings';

  @override
  String get settingsSystemNotifSubtitle =>
      'Manage OS-level notification permissions';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsEmailVerified => 'Email verified';

  @override
  String get settingsVerifyEmail => 'Verify email';

  @override
  String get settingsSendLink => 'Send link';

  @override
  String get settingsRefreshVerificationStatus => 'Refresh verification status';

  @override
  String get settingsPrivacyPolicy => 'Privacy policy';

  @override
  String get settingsTerms => 'Terms of service';

  @override
  String get settingsDeleteAccount => 'Delete account';

  @override
  String get settingsDeleteDialogTitle => 'Delete account?';

  @override
  String get settingsDeleteDialogContent =>
      'This will permanently delete your account and related data.';

  @override
  String get genericCancel => 'Cancel';

  @override
  String get genericDelete => 'Delete';

  @override
  String get versionLabel => 'Version';
}
