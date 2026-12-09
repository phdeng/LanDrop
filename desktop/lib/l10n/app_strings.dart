import 'dart:ui';

import 'package:flutter/widgets.dart';

/// 用户可选的界面语言配置。
enum AppLanguage {
  system,
  zhHans,
  zhHant,
  en;

  String get storageKey => switch (this) {
        AppLanguage.system => 'system',
        AppLanguage.zhHans => 'zh_Hans',
        AppLanguage.zhHant => 'zh_Hant',
        AppLanguage.en => 'en',
      };

  Locale? get locale => switch (this) {
        AppLanguage.system => null,
        AppLanguage.zhHans =>
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        AppLanguage.zhHant =>
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        AppLanguage.en => const Locale('en'),
      };

  static AppLanguage fromStorage(String? raw) => switch (raw) {
        'zh_Hans' => AppLanguage.zhHans,
        'zh_Hant' => AppLanguage.zhHant,
        'en' => AppLanguage.en,
        _ => AppLanguage.system,
      };
}

/// 实际生效的三语代码。
enum AppLangCode { zhHans, zhHant, en }

/// 轻量级多语言文案访问器（简体中文 / 繁體中文 / English）。
class AppStrings {
  const AppStrings(this.code);

  final AppLangCode code;

  static const List<Locale> supportedLocales = <Locale>[
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    Locale('en'),
  ];

  /// 根据 Locale 解析最终生效语言（繁体地区 TW/HK/MO 识别为 zhHant，其他中文为 zhHans，其余为 en）。
  static AppLangCode resolveLocale(Locale? locale) {
    if (locale == null) return AppLangCode.zhHans;
    final lang = locale.languageCode.toLowerCase();
    if (lang == 'zh') {
      final script = locale.scriptCode?.toLowerCase();
      if (script == 'hant') return AppLangCode.zhHant;
      if (script == 'hans') return AppLangCode.zhHans;
      final country = locale.countryCode?.toUpperCase();
      if (country == 'TW' || country == 'HK' || country == 'MO') {
        return AppLangCode.zhHant;
      }
      return AppLangCode.zhHans;
    }
    return AppLangCode.en;
  }

  static AppStrings fromLanguage(AppLanguage language) {
    final target = language.locale ?? PlatformDispatcher.instance.locale;
    return AppStrings(resolveLocale(target));
  }

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context) ??
        PlatformDispatcher.instance.locale;
    return AppStrings(resolveLocale(locale));
  }

  /// 三语文案直出辅助方法（简体、繁体、英文）。
  String t(String zhHans, String zhHant, String en) => switch (code) {
        AppLangCode.zhHans => zhHans,
        AppLangCode.zhHant => zhHant,
        AppLangCode.en => en,
      };

  // ---- 常用公共词条 ----
  String get localDevice => t('本机', '本機', 'This Device');
  String get save => t('保存', '儲存', 'Save');
  String get cancel => t('取消', '取消', 'Cancel');
  String get close => t('关闭', '關閉', 'Close');
  String get open => t('打开', '開啟', 'Open');
  String get change => t('更改', '變更', 'Change');
  String get delete => t('删除', '刪除', 'Delete');
  String get copy => t('复制', '複製', 'Copy');
  String get forward => t('转发', '轉發', 'Forward');
  String get clear => t('清空', '清空', 'Clear');
  String get settings => t('设置', '設定', 'Settings');
  String get followSystem => t('跟随系统', '跟隨系統', 'System');
  String get themeLight => t('浅色', '淺色', 'Light');
  String get themeDark => t('深色', '深色', 'Dark');
  String get language => t('界面语言', '介面語言', 'Language');
  String get trayShow => t('显示 LanDrop', '顯示 LanDrop', 'Show LanDrop');
  String get trayScreenshot =>
      t('快捷截图到本机', '快速截圖到本機', 'Quick Screenshot');
  String get trayQuit => t('退出 LanDrop', '退出 LanDrop', 'Quit LanDrop');
}

extension AppStringsContextX on BuildContext {
  AppStrings get s => AppStrings.of(this);
}
