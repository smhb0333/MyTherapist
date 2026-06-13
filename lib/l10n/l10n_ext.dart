// lib/l10n/l10n_ext.dart
import 'package:flutter/widgets.dart';
import 'package:mytherapist/l10n/app_localizations.dart';

extension X on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this)!;
}
