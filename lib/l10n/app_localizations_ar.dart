// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get settingsTitle => 'الإعدادات';

  @override
  String get settingsPush => 'إشعارات الدفع';

  @override
  String get settingsPushSubtitle => 'تذكيرات الجلسات والرسائل';

  @override
  String get settingsEmail => 'إشعارات البريد الإلكتروني';

  @override
  String get settingsSms => 'إشعارات الرسائل القصيرة';

  @override
  String get settingsSystemNotif => 'إعدادات إشعارات النظام';

  @override
  String get settingsSystemNotifSubtitle =>
      'إدارة أذونات الإشعارات على مستوى النظام';

  @override
  String get settingsTheme => 'المظهر';

  @override
  String get settingsThemeSystem => 'النظام';

  @override
  String get settingsThemeLight => 'فاتح';

  @override
  String get settingsThemeDark => 'داكن';

  @override
  String get settingsLanguage => 'اللغة';

  @override
  String get settingsEmailVerified => 'البريد الإلكتروني مُوثَّق';

  @override
  String get settingsVerifyEmail => 'تحقق من البريد الإلكتروني';

  @override
  String get settingsSendLink => 'إرسال الرابط';

  @override
  String get settingsRefreshVerificationStatus => 'تحديث حالة التحقق';

  @override
  String get settingsPrivacyPolicy => 'سياسة الخصوصية';

  @override
  String get settingsTerms => 'شروط الخدمة';

  @override
  String get settingsDeleteAccount => 'حذف الحساب';

  @override
  String get settingsDeleteDialogTitle => 'هل تريد حذف الحساب؟';

  @override
  String get settingsDeleteDialogContent =>
      'سيؤدي هذا إلى حذف حسابك وبياناتك المرتبطة نهائيًا.';

  @override
  String get genericCancel => 'إلغاء';

  @override
  String get genericDelete => 'حذف';

  @override
  String get versionLabel => 'الإصدار';
}
