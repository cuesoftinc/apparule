import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The interface languages, in the order Settings lists them.
const List<String> appLanguageCodes = <String>['en', 'fr', 'pt', 'sw', 'ar'];

/// Each language written in itself, as every language picker shows it.
const Map<String, String> languageEndonyms = <String, String>{
  'en': 'English', // l10n-ok
  'fr': 'Français', // l10n-ok
  'pt': 'Português', // l10n-ok
  'sw': 'Kiswahili', // l10n-ok
  'ar': 'العربية', // l10n-ok
};

/// The device's language when the app has it, else English.
String deviceLanguageCode() {
  final device = PlatformDispatcher.instance.locale.languageCode;
  return appLanguageCodes.contains(device) ? device : 'en';
}

/// Whether [code] reads right to left.
bool isRtlLanguage(String code) => code == 'ar';

/// The language picked in Settings; null follows the device. Hydrates from
/// [PersistenceService] on boot and stores every pick.
final NotifierProvider<LocaleController, Locale?> localeControllerProvider =
    NotifierProvider<LocaleController, Locale?>(LocaleController.new);

class LocaleController extends Notifier<Locale?> {
  @override
  Locale? build() {
    unawaited(_hydrate());
    return null;
  }

  Future<void> _hydrate() async {
    final stored = await ref.read(persistenceServiceProvider).readLanguage();
    if (!ref.mounted) return;
    state = stored != null && appLanguageCodes.contains(stored)
        ? Locale(stored)
        : null;
  }

  /// Picks [code]; null goes back to the device language.
  Future<void> set(String? code) async {
    state = code == null ? null : Locale(code);
    await ref.read(persistenceServiceProvider).writeLanguage(code);
  }
}
