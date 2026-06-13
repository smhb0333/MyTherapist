// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get settingsTitle => 'Paramètres';

  @override
  String get settingsPush => 'Notifications push';

  @override
  String get settingsPushSubtitle => 'Rappels de séance et messages';

  @override
  String get settingsEmail => 'Notifications par e-mail';

  @override
  String get settingsSms => 'Notifications SMS';

  @override
  String get settingsSystemNotif => 'Paramètres de notification du système';

  @override
  String get settingsSystemNotifSubtitle =>
      'Gérer les autorisations de notification au niveau du système';

  @override
  String get settingsTheme => 'Thème';

  @override
  String get settingsThemeSystem => 'Système';

  @override
  String get settingsThemeLight => 'Clair';

  @override
  String get settingsThemeDark => 'Sombre';

  @override
  String get settingsLanguage => 'Langue';

  @override
  String get settingsEmailVerified => 'E-mail vérifié';

  @override
  String get settingsVerifyEmail => 'Vérifier l’e-mail';

  @override
  String get settingsSendLink => 'Envoyer le lien';

  @override
  String get settingsRefreshVerificationStatus =>
      'Actualiser le statut de vérification';

  @override
  String get settingsPrivacyPolicy => 'Politique de confidentialité';

  @override
  String get settingsTerms => 'Conditions d’utilisation';

  @override
  String get settingsDeleteAccount => 'Supprimer le compte';

  @override
  String get settingsDeleteDialogTitle => 'Supprimer le compte ?';

  @override
  String get settingsDeleteDialogContent =>
      'Cela supprimera définitivement votre compte et les données associées.';

  @override
  String get genericCancel => 'Annuler';

  @override
  String get genericDelete => 'Supprimer';

  @override
  String get versionLabel => 'Version';
}
