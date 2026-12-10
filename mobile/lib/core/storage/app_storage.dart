import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';

/// 本地配置与收发历史持久化（对标桌面端 Settings / MessageStore / ContentHistoryStore）。
class AppStorage {
  static const _keyDeviceId = 'landrop_device_id';
  static const _keyDeviceName = 'landrop_device_name';
  static const _keyAutoAccept = 'landrop_auto_accept';
  static const _keyAutoSwitchOnIncoming = 'landrop_auto_switch_on_incoming';
  static const _keyInboxLastReadAtMs = 'landrop_inbox_last_read_at_ms';
  static const _keyThemeMode = 'landrop_theme_mode';
  static const _keyLanguage = 'landrop_language';
  static const _keyViewModes = 'landrop_history_view_modes';
  static const _keyMessages = 'landrop_messages_v1';
  static const _keyFileHistory = 'landrop_file_history_v1';

  static const int _maxMessages = 200;
  static const int _maxFileHistory = 400;
  static const _uuid = Uuid();

  SharedPreferences? _prefs;
  String? _saveDir;
  String? _historyMediaDir;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    if (_prefs!.getString(_keyDeviceId) == null) {
      await _prefs!.setString(_keyDeviceId, _uuid.v4());
    }
    final savedName = _prefs!.getString(_keyDeviceName);
    if (savedName == null || savedName == 'Android 设备' || savedName == 'LanDrop 移动端') {
      final defaultName = Platform.isIOS
          ? 'iPhone / iPad'
          : (Platform.isAndroid ? 'Android' : Platform.localHostname);
      await _prefs!.setString(_keyDeviceName, defaultName);
    }
    _saveDir = await _resolveDefaultSaveDir();
    _historyMediaDir = p.join(_saveDir!, '.history-media');
    Directory(_historyMediaDir!).createSync(recursive: true);
  }

  Future<String> _resolveDefaultSaveDir() async {
    if (Platform.isAndroid) {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        final dir = Directory(p.join(ext.path, 'LanDrop'));
        if (!dir.existsSync()) dir.createSync(recursive: true);
        return dir.path;
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'LanDrop'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  LocalIdentity getIdentity() {
    final id = _prefs?.getString(_keyDeviceId) ?? _uuid.v4();
    final name = _prefs?.getString(_keyDeviceName) ?? 'LanDrop Mobile';
    final platform = Platform.isIOS
        ? 'ios'
        : (Platform.isAndroid ? 'android' : Platform.operatingSystem);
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

  bool getAutoAccept() => _prefs?.getBool(_keyAutoAccept) ?? false;

  Future<void> setAutoAccept(bool value) async {
    await _prefs?.setBool(_keyAutoAccept, value);
  }

  bool getAutoSwitchOnIncoming() =>
      _prefs?.getBool(_keyAutoSwitchOnIncoming) ?? true;

  Future<void> setAutoSwitchOnIncoming(bool value) async {
    await _prefs?.setBool(_keyAutoSwitchOnIncoming, value);
  }

  int getInboxLastReadAtMs() => _prefs?.getInt(_keyInboxLastReadAtMs) ?? 0;

  Future<void> setInboxLastReadAtMs(int tsMs) async {
    await _prefs?.setInt(_keyInboxLastReadAtMs, tsMs);
  }

  String getThemeMode() => _prefs?.getString(_keyThemeMode) ?? 'system';

  Future<void> setThemeMode(String mode) async {
    await _prefs?.setString(_keyThemeMode, mode);
  }

  String getLanguage() => _prefs?.getString(_keyLanguage) ?? 'system';

  Future<void> setLanguage(String code) async {
    await _prefs?.setString(_keyLanguage, code);
  }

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

  Future<void> setHistoryGridModes(Map<String, bool> modes) async {
    await _prefs?.setString(_keyViewModes, jsonEncode(modes));
  }

  Future<String> getSaveDir() async {
    _saveDir ??= await _resolveDefaultSaveDir();
    return _saveDir!;
  }

  /// 将文件存入历史前做路径持久化：
  /// 1. 若文件位于系统临时目录（如 iOS image_picker / file_picker 缓存），拷贝至
  ///    `<saveDir>/.history-media/`，避免 App 重启后被系统清理；
  /// 2. 位于 `<saveDir>` 内的文件一律转为相对路径存储，避免 iOS 每次覆盖安装
  ///    沙盒容器 UUID 变化导致旧绝对路径全部失效。
  Future<String> persistHistoryFilePath(String rawPath) async {
    if (rawPath.isEmpty) return '';
    final saveDir = await getSaveDir();
    final mediaDir = _historyMediaDir ?? p.join(saveDir, '.history-media');

    final normalizedSave = p.normalize(p.absolute(saveDir));
    final normalizedRaw = p.normalize(p.absolute(rawPath));

    // 已在接收目录内：直接存相对路径
    if (p.isWithin(normalizedSave, normalizedRaw)) {
      return p.relative(normalizedRaw, from: normalizedSave);
    }

    // 外部临时文件（相册挑选/文件选择器缓存等）：中小文件拷贝到持久化目录
    final file = File(normalizedRaw);
    if (file.existsSync()) {
      try {
        final size = file.lengthSync();
        if (size <= 50 * 1024 * 1024) {
          Directory(mediaDir).createSync(recursive: true);
          final safeName = p.basename(normalizedRaw);
          final target = p.join(mediaDir, '${_uuid.v4().substring(0, 8)}_$safeName');
          await file.copy(target);
          return p.relative(target, from: normalizedSave);
        }
      } catch (_) {
        // 拷贝失败保留原路径
      }
    }
    return normalizedRaw;
  }

  /// 将历史记录里存储的路径解析为当前有效的绝对路径。
  /// 兼容相对路径、当前绝对路径，以及 iOS 容器 UUID 变化前的旧绝对路径。
  static String resolveStoredPath(String storedPath, String currentSaveDir) {
    if (storedPath.isEmpty) return '';
    if (!p.isAbsolute(storedPath)) {
      return p.normalize(p.join(currentSaveDir, storedPath));
    }
    if (File(storedPath).existsSync()) {
      return storedPath;
    }
    // 兼容旧版绝对路径：提取 `/LanDrop/` 后的相对片段重新拼接到当前 saveDir
    const marker = '/LanDrop/';
    final idx = storedPath.lastIndexOf(marker);
    if (idx != -1) {
      final rel = storedPath.substring(idx + marker.length);
      final recovered = p.normalize(p.join(currentSaveDir, rel));
      if (File(recovered).existsSync()) return recovered;
    }
    // 兜底：按文件名在当前 saveDir 下查找
    final byBase = p.normalize(p.join(currentSaveDir, p.basename(storedPath)));
    if (File(byBase).existsSync()) return byBase;
    return storedPath;
  }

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

  List<FileHistoryRecord> loadFileHistory() {
    final raw = _prefs?.getString(_keyFileHistory);
    if (raw == null || raw.isEmpty) return <FileHistoryRecord>[];
    final currentSaveDir = _saveDir ?? '';
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(FileHistoryRecord.fromJson)
          .map((item) {
            if (currentSaveDir.isEmpty || item.filePath.isEmpty) return item;
            final resolved = resolveStoredPath(item.filePath, currentSaveDir);
            if (resolved == item.filePath) return item;
            return FileHistoryRecord(
              id: item.id,
              direction: item.direction,
              peerName: item.peerName,
              fileName: item.fileName,
              filePath: resolved,
              size: item.size,
              timestampMs: item.timestampMs,
            );
          })
          .toList();
    } catch (_) {
      return <FileHistoryRecord>[];
    }
  }

  Future<List<FileHistoryRecord>> addFileHistory(
    FileHistoryRecord record,
  ) async {
    final storedPath = await persistHistoryFilePath(record.filePath);
    final persisted = FileHistoryRecord(
      id: record.id,
      direction: record.direction,
      peerName: record.peerName,
      fileName: record.fileName,
      filePath: storedPath,
      size: record.size,
      timestampMs: record.timestampMs,
    );
    final raw = _prefs?.getString(_keyFileHistory);
    final rawList = <FileHistoryRecord>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        rawList.addAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(FileHistoryRecord.fromJson),
        );
      } catch (_) {}
    }
    rawList.insert(0, persisted);
    if (rawList.length > _maxFileHistory) {
      rawList.removeRange(_maxFileHistory, rawList.length);
    }
    await _prefs?.setString(
      _keyFileHistory,
      jsonEncode(rawList.map((e) => e.toJson()).toList()),
    );
    return loadFileHistory();
  }

  Future<List<TextMessageRecord>> deleteMessagesByIds(Set<String> ids) async {
    if (ids.isEmpty) return loadMessages();
    final remaining = loadMessages().where((m) => !ids.contains(m.id)).toList();
    await _prefs?.setString(
      _keyMessages,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return remaining;
  }

  Future<List<FileHistoryRecord>> deleteFileHistoryByIds(
    Set<String> ids, {
    bool deleteLocalFiles = false,
  }) async {
    if (ids.isEmpty) return loadFileHistory();
    final currentSaveDir = await getSaveDir();
    final mediaDir = p.normalize(p.join(currentSaveDir, '.history-media'));

    final raw = _prefs?.getString(_keyFileHistory);
    final rawList = <FileHistoryRecord>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        rawList.addAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(FileHistoryRecord.fromJson),
        );
      } catch (_) {}
    }

    final remaining = <FileHistoryRecord>[];
    for (final item in rawList) {
      if (!ids.contains(item.id)) {
        remaining.add(item);
        continue;
      }
      final resolved = resolveStoredPath(item.filePath, currentSaveDir);
      if (resolved.isNotEmpty) {
        final isHistoryCache = p.isWithin(mediaDir, resolved);
        if (isHistoryCache || deleteLocalFiles) {
          try {
            final f = File(resolved);
            if (f.existsSync()) f.deleteSync();
          } catch (_) {
            // 删本地文件失败不影响移除历史记录
          }
        }
      }
    }

    await _prefs?.setString(
      _keyFileHistory,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return loadFileHistory();
  }

  Future<void> clearHistory() async {
    await _prefs?.remove(_keyMessages);
    await _prefs?.remove(_keyFileHistory);
  }
}
