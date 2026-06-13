// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get settingsTitle => 'Configuración';

  @override
  String get settingsPush => 'Notificaciones push';

  @override
  String get settingsPushSubtitle => 'Recordatorios de sesiones y mensajes';

  @override
  String get settingsEmail => 'Notificaciones por correo electrónico';

  @override
  String get settingsSms => 'Notificaciones por SMS';

  @override
  String get settingsSystemNotif => 'Ajustes de notificaciones del sistema';

  @override
  String get settingsSystemNotifSubtitle =>
      'Gestiona los permisos de notificación del sistema';

  @override
  String get settingsTheme => 'Tema';

  @override
  String get settingsThemeSystem => 'Sistema';

  @override
  String get settingsThemeLight => 'Claro';

  @override
  String get settingsThemeDark => 'Oscuro';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsEmailVerified => 'Correo electrónico verificado';

  @override
  String get settingsVerifyEmail => 'Verificar correo';

  @override
  String get settingsSendLink => 'Enviar enlace';

  @override
  String get settingsRefreshVerificationStatus =>
      'Actualizar estado de verificación';

  @override
  String get settingsPrivacyPolicy => 'Política de privacidad';

  @override
  String get settingsTerms => 'Términos de servicio';

  @override
  String get settingsDeleteAccount => 'Eliminar cuenta';

  @override
  String get settingsDeleteDialogTitle => '¿Eliminar la cuenta?';

  @override
  String get settingsDeleteDialogContent =>
      'Esto eliminará permanentemente tu cuenta y los datos relacionados.';

  @override
  String get genericCancel => 'Cancelar';

  @override
  String get genericDelete => 'Eliminar';

  @override
  String get versionLabel => 'Versión';
}
