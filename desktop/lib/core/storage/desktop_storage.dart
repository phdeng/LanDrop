import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';
import 'electron_migrator.dart';

/// 桌面端配置与历史持久化（1:1 覆盖 Electron Settings / MessageStore / ContentHistoryStore）。
class DesktopStorage {
  static const _keyDeviceId = 'landrop_desktop_device_id';
  static const _keyDeviceName = 'landrop_desktop_device_name';
  static const _keyDownloadDir = 'landrop_desktop_download_dir';
  static const _keyAutoAccept = 'landrop_desktop_auto_accept';
  static const _keyOpenAtLogin = 'landrop_desktop_open_at_login';
  static const _keyScreenshotShortcut = 'landrop_desktop_screenshot_shortcut';
  static const _keyMaxConcurrent = 'landrop_desktop_max_concurrent';
  static const _keyThemeMode = 'landrop_desktop_theme_mode';
  static const _keyLanguage = 'landrop_desktop_language';
  static const _keyViewModes = 'landrop_desktop_view_modes';
  static const _keyMessages = 'landrop_desktop_messages_v1';
  static const _keyFileHistory = 'landrop_desktop_file_history_v1';
  static const _keyElectronMigratedV1 = 'landrop_desktop_electron_migrated_v1';

  static const int _maxMessages = 200;
  static const int _maxFileHistory = 400;
  static const _uuid = Uuid();

  SharedPreferences? _prefs;
  String? _defaultDownloadDir;

  Future<void> init({String? electronSourceDirOverride}) async {
    _prefs = await SharedPreferences.getInstance();
    await _migrateFromElectronIfNeeded(overrideDir: electronSourceDirOverride);
    if (_prefs!.getString(_keyDeviceId) == null) {
      await _prefs!.setString(_keyDeviceId, _uuid.v4());
    }
    final savedName = _prefs!.getString(_keyDeviceName);
    if (savedName == null || savedName == 'LanDrop 桌面端') {
      final host = Platform.localHostname.replaceAll('.local', '').trim();
      await _prefs!.setString(
        _keyDeviceName,
        host.isNotEmpty ? host : 'LanDrop Desktop',
      );
    }
    _defaultDownloadDir = await _resolveDefaultDownloadDir();
  }

  /// 首次运行自动继承原 Electron 桌面端数据（只读无损、幂等合并）。
  Future<void> _migrateFromElectronIfNeeded({String? overrideDir}) async {
    final prefs = _prefs;
    if (prefs == null) return;
    if (prefs.getBool(_keyElectronMigratedV1) == true) return;

    final snapshot = ElectronMigrator.detectAndRead(overrideDir: overrideDir);
    if (snapshot == null) {
      await prefs.setBool(_keyElectronMigratedV1, true);
      return;
    }

    if (snapshot.deviceId != null) {
      await prefs.setString(_keyDeviceId, snapshot.deviceId!);
    }
    if (snapshot.deviceName != null) {
      await prefs.setString(_keyDeviceName, snapshot.deviceName!);
    }
    if (snapshot.downloadDir != null) {
      await prefs.setString(_keyDownloadDir, snapshot.downloadDir!);
    }
    if (snapshot.autoAccept != null && prefs.getBool(_keyAutoAccept) == null) {
      await prefs.setBool(_keyAutoAccept, snapshot.autoAccept!);
    }
    if (snapshot.openAtLogin != null && prefs.getBool(_keyOpenAtLogin) == null) {
      await prefs.setBool(_keyOpenAtLogin, snapshot.openAtLogin!);
    }
    if (snapshot.screenshotShortcutEnabled != null &&
        prefs.getBool(_keyScreenshotShortcut) == null) {
      await prefs.setBool(
        _keyScreenshotShortcut,
        snapshot.screenshotShortcutEnabled!,
      );
    }
    if (snapshot.maxConcurrentTransfers != null &&
        prefs.getInt(_keyMaxConcurrent) == null) {
      await prefs.setInt(_keyMaxConcurrent, snapshot.maxConcurrentTransfers!);
    }

    if (snapshot.messages.isNotEmpty) {
      final mergedMsgs = ElectronMigrator.mergeMessages(
        existing: loadMessages(),
        imported: snapshot.messages,
        cap: _maxMessages,
      );
      await prefs.setString(
        _keyMessages,
        jsonEncode(mergedMsgs.map((e) => e.toJson()).toList()),
      );
    }

    if (snapshot.fileHistory.isNotEmpty) {
      final mergedFiles = ElectronMigrator.mergeFileHistory(
        existing: loadFileHistory(),
        imported: snapshot.fileHistory,
        cap: _maxFileHistory,
      );
      await prefs.setString(
        _keyFileHistory,
        jsonEncode(mergedFiles.map((e) => e.toJson()).toList()),
      );
    }

    await prefs.setBool(_keyElectronMigratedV1, true);
  }

  Future<String> _resolveDefaultDownloadDir() async {
    final downloads = await getDownloadsDirectory();
    final base = downloads?.path ??
        (await getApplicationDocumentsDirectory()).path;
    final dir = Directory(p.join(base, 'LanDrop'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  LocalIdentity getIdentity() {
    final id = _prefs?.getString(_keyDeviceId) ?? _uuid.v4();
    final name = _prefs?.getString(_keyDeviceName) ?? 'LanDrop Desktop';
    // 平台标识与 Electron Node process.platform 保持 1:1 一致（darwin/win32/linux）
    final platform = Platform.isMacOS
        ? 'darwin'
        : (Platform.isWindows ? 'win32' : 'linux');
    return LocalIdentity(
      id: id,
      name: name,
      platform: platform,
      appVersion: LanDropConstants.appVersion,
    );
  }

  Future<void> setDeviceName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _prefs?.setString(_keyDeviceName, trimmed);
  }

  String getDownloadDir() {
    final custom = _prefs?.getString(_keyDownloadDir);
    if (custom != null && custom.trim().isNotEmpty) return custom;
    return _defaultDownloadDir ?? '';
  }

  Future<void> setDownloadDir(String dirPath) async {
    if (dirPath.trim().isEmpty) return;
    Directory(dirPath).createSync(recursive: true);
    await _prefs?.setString(_keyDownloadDir, dirPath);
  }

  bool getAutoAccept() => _prefs?.getBool(_keyAutoAccept) ?? false;
  Future<void> setAutoAccept(bool v) async =>
      _prefs?.setBool(_keyAutoAccept, v);

  bool getOpenAtLogin() => _prefs?.getBool(_keyOpenAtLogin) ?? false;
  Future<void> setOpenAtLogin(bool v) async =>
      _prefs?.setBool(_keyOpenAtLogin, v);

  bool getScreenshotShortcutEnabled() =>
      _prefs?.getBool(_keyScreenshotShortcut) ?? true;
  Future<void> setScreenshotShortcutEnabled(bool v) async =>
      _prefs?.setBool(_keyScreenshotShortcut, v);

  int getMaxConcurrent() {
    final v = _prefs?.getInt(_keyMaxConcurrent) ??
        LanDropConstants.defaultConcurrentTransfers;
    return v.clamp(1, LanDropConstants.maxConcurrentTransfers);
  }

  Future<void> setMaxConcurrent(int v) async => _prefs?.setInt(
        _keyMaxConcurrent,
        v.clamp(1, LanDropConstants.maxConcurrentTransfers),
      );

  String getThemeMode() => _prefs?.getString(_keyThemeMode) ?? 'system';
  Future<void> setThemeMode(String mode) async =>
      _prefs?.setString(_keyThemeMode, mode);

  String getLanguage() => _prefs?.getString(_keyLanguage) ?? 'system';
  Future<void> setLanguage(String code) async =>
      _prefs?.setString(_keyLanguage, code);

  Map<String, bool> getHistoryGridModes() {
    final raw = _prefs?.getString(_keyViewModes);
    final defaults = <String, bool>{
      'files': false,
      'images': true,
      'texts': false,
    };
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        for (final key in defaults.keys) {
          if (decoded[key] is bool) defaults[key] = decoded[key] as bool;
        }
      }
    } catch (_) {}
    return defaults;
  }

  Future<void> setHistoryGridModes(Map<String, bool> modes) async =>
      _prefs?.setString(_keyViewModes, jsonEncode(modes));

  List<TextMessageRecord> loadMessages() {
    final raw = _prefs?.getString(_keyMessages);
    if (raw == null || raw.isEmpty) return <TextMessageRecord>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(TextMessageRecord.fromJson)
          .toList();
    } catch (_) {
      return <TextMessageRecord>[];
    }
  }

  Future<List<TextMessageRecord>> addMessage(TextMessageRecord record) async {
    final list = loadMessages();
    list.insert(0, record);
    if (list.length > _maxMessages) {
      list.removeRange(_maxMessages, list.length);
    }
    await _prefs?.setString(
      _keyMessages,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    return list;
  }

  Future<List<TextMessageRecord>> deleteMessagesByIds(Set<String> ids) async {
    final remaining = loadMessages().where((m) => !ids.contains(m.id)).toList();
    await _prefs?.setString(
      _keyMessages,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return remaining;
  }

  Future<void> clearMessages() async => _prefs?.remove(_keyMessages);

  List<FileHistoryRecord> loadFileHistory() {
    final raw = _prefs?.getString(_keyFileHistory);
    if (raw == null || raw.isEmpty) return <FileHistoryRecord>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(FileHistoryRecord.fromJson)
          .toList();
    } catch (_) {
      return <FileHistoryRecord>[];
    }
  }

  Future<List<FileHistoryRecord>> addFileHistory(
    FileHistoryRecord record,
  ) async {
    final list = loadFileHistory();
    list.insert(0, record);
    if (list.length > _maxFileHistory) {
      list.removeRange(_maxFileHistory, list.length);
    }
    await _prefs?.setString(
      _keyFileHistory,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    return list;
  }

  Future<List<FileHistoryRecord>> deleteFileHistoryByIds(
    Set<String> ids, {
    bool deleteLocalFiles = false,
  }) async {
    final list = loadFileHistory();
    final remaining = <FileHistoryRecord>[];
    for (final item in list) {
      if (!ids.contains(item.id)) {
        remaining.add(item);
        continue;
      }
      if (deleteLocalFiles && item.filePath.isNotEmpty) {
        try {
          final f = File(item.filePath);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    await _prefs?.setString(
      _keyFileHistory,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return remaining;
  }

  Future<List<FileHistoryRecord>> clearFileHistoryByType({
    required bool imagesOnly,
  }) async {
    final remaining = loadFileHistory()
        .where((item) => item.isImage != imagesOnly)
        .toList();
    await _prefs?.setString(
      _keyFileHistory,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return remaining;
  }

  Future<void> clearAllHistory() async {
    await _prefs?.remove(_keyMessages);
    await _prefs?.remove(_keyFileHistory);
  }
}
