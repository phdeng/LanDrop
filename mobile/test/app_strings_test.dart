import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:landrop_mobile/l10n/app_strings.dart';

void main() {
  test('AppLanguage storage round-trip and locale mapping', () {
    for (final lang in AppLanguage.values) {
      expect(AppLanguage.fromStorage(lang.storageKey), lang);
    }
    expect(AppLanguage.fromStorage('invalid'), AppLanguage.system);
    expect(AppLanguage.zhHans.locale?.scriptCode, 'Hans');
    expect(AppLanguage.zhHant.locale?.scriptCode, 'Hant');
    expect(AppLanguage.en.locale?.languageCode, 'en');
    expect(AppLanguage.system.locale, isNull);
  });

  test('AppStrings resolves zh-Hans, zh-Hant (TW/HK/MO), and en correctly', () {
    expect(
      AppStrings.resolveLocale(const Locale('zh', 'CN')),
      AppLangCode.zhHans,
    );
    expect(
      AppStrings.resolveLocale(const Locale('zh', 'TW')),
      AppLangCode.zhHant,
    );
    expect(
      AppStrings.resolveLocale(const Locale('zh', 'MO')),
      AppLangCode.zhHant,
    );
    expect(
      AppStrings.resolveLocale(const Locale('en')),
      AppLangCode.en,
    );

    expect(const AppStrings(AppLangCode.zhHans).language, '界面语言');
    expect(const AppStrings(AppLangCode.zhHant).language, '介面語言');
    expect(const AppStrings(AppLangCode.en).language, 'Language');
  });
}
