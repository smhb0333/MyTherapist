// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get settingsTitle => 'Einstellungen';

  @override
  String get settingsPush => 'Push-Benachrichtigungen';

  @override
  String get settingsPushSubtitle => 'Sitzungserinnerungen und Nachrichten';

  @override
  String get settingsEmail => 'E-Mail-Benachrichtigungen';

  @override
  String get settingsSms => 'SMS-Benachrichtigungen';

  @override
  String get settingsSystemNotif => 'Systembenachrichtigungseinstellungen';

  @override
  String get settingsSystemNotifSubtitle =>
      'Berechtigungen für Systembenachrichtigungen verwalten';

  @override
  String get settingsTheme => 'Design';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Hell';

  @override
  String get settingsThemeDark => 'Dunkel';

  @override
  String get settingsLanguage => 'Sprache';

  @override
  String get settingsEmailVerified => 'E-Mail verifiziert';

  @override
  String get settingsVerifyEmail => 'E-Mail verifizieren';

  @override
  String get settingsSendLink => 'Link senden';

  @override
  String get settingsRefreshVerificationStatus =>
      'Verifizierungsstatus aktualisieren';

  @override
  String get settingsPrivacyPolicy => 'Datenschutzrichtlinie';

  @override
  String get settingsTerms => 'Nutzungsbedingungen';

  @override
  String get settingsDeleteAccount => 'Konto löschen';

  @override
  String get settingsDeleteDialogTitle => 'Konto löschen?';

  @override
  String get settingsDeleteDialogContent =>
      'Dadurch werden Ihr Konto und die zugehörigen Daten dauerhaft gelöscht.';

  @override
  String get genericCancel => 'Abbrechen';

  @override
  String get genericDelete => 'Löschen';

  @override
  String get versionLabel => 'Version';
}
