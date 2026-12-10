import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';
import 'electron_migrator.dart';

/// 桌面端配置与历史持久化：
/// 直接原生读写与 Electron 100% 兼容的数据目录（`settings.json`、`messages.json`、`content-history.json`），
/// 彻底继承原 Electron 桌面端全部数据并支持在设置页一键定位数据存储位置。
class DesktopStorage {
  static const _keyThemeMode = 'landrop_desktop_theme_mode';
  static const _keyLanguage = 'landrop_desktop_language';
  static const _keyViewModes = 'landrop_desktop_view_modes';

  static const int _maxMessages = 200;
  static const int _maxFileHistory = 400;
  static const _uuid = Uuid();

  SharedPreferences? _prefs;
  String _dataDir = '';
  String _defaultDownloadDir = '';
  Map<String, dynamic> _settings = <String, dynamic>{};

  String get dataDir => _dataDir;

  Future<void> init({String? dataDirOverride}) async {
    _prefs = await SharedPreferences.getInstance();
    _defaultDownloadDir = await _resolveDefaultDownloadDir();
    _dataDir = dataDirOverride ?? await _resolveDataDir();
    Directory(_dataDir).createSync(recursive: true);

    _settings = _loadSettingsJson();
    var dirty = false;

    if ((_settings['deviceId']?.toString().trim() ?? '').isEmpty) {
      _settings['deviceId'] = _uuid.v4();
      dirty = true;
    }
    final rawName = _settings['deviceName']?.toString().trim() ?? '';
    if (rawName.isEmpty || rawName == 'LanDrop 桌面端') {
      final host = Platform.localHostname.replaceAll('.local', '').trim();
      _settings['deviceName'] = host.isNotEmpty ? host : 'LanDrop Desktop';
      dirty = true;
    }
    if ((_settings['downloadDir']?.toString().trim() ?? '').isEmpty) {
      _settings['downloadDir'] = _defaultDownloadDir;
      dirty = true;
    }

    if (dirty) {
      _saveSettingsJson();
    }
  }

  Future<String> _resolveDataDir() async {
    final candidates = ElectronMigrator.candidateUserDataDirs();
    for (final dir in candidates) {
      if (Directory(dir).existsSync()) {
        return dir;
      }
    }
    if (candidates.isNotEmpty) {
      return candidates.first;
    }
    final support = await getApplicationSupportDirectory();
    return p.join(support.path, 'landrop');
  }

  Future<String> _resolveDefaultDownloadDir() async {
    final downloads = await getDownloadsDirectory();
    final base = downloads?.path ??
        (await getApplicationDocumentsDirectory()).path;
    final dir = Directory(p.join(base, 'LanDrop'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir.path;
  }

  File get _settingsFile => File(p.join(_dataDir, 'settings.json'));
  File get _messagesFile => File(p.join(_dataDir, 'messages.json'));
  File get _historyFile => File(p.join(_dataDir, 'content-history.json'));

  Map<String, dynamic> _loadSettingsJson() {
    if (!_settingsFile.existsSync()) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(_settingsFile.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  void _saveSettingsJson() {
    try {
      Directory(_dataDir).createSync(recursive: true);
      const encoder = JsonEncoder.withIndent('  ');
      _settingsFile.writeAsStringSync(encoder.convert(_settings));
    } catch (_) {}
  }

  LocalIdentity getIdentity() {
    final id = (_settings['deviceId']?.toString().trim() ?? '');
    final name = (_settings['deviceName']?.toString().trim() ?? '');
    final platform = Platform.isMacOS
        ? 'darwin'
        : (Platform.isWindows ? 'win32' : 'linux');
    return LocalIdentity(
      id: id.isNotEmpty ? id : _uuid.v4(),
      name: name.isNotEmpty ? name : 'LanDrop Desktop',
      platform: platform,
      appVersion: LanDropConstants.appVersion,
    );
  }

  Future<void> setDeviceName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _settings['deviceName'] = trimmed;
    _saveSettingsJson();
  }

  String getDownloadDir() {
    final custom = _settings['downloadDir']?.toString().trim() ?? '';
    if (custom.isNotEmpty) return custom;
    return _defaultDownloadDir;
  }

  Future<void> setDownloadDir(String dirPath) async {
    if (dirPath.trim().isEmpty) return;
    Directory(dirPath).createSync(recursive: true);
    _settings['downloadDir'] = dirPath;
    _saveSettingsJson();
  }

  bool getAutoAccept() => _settings['autoAccept'] == true;
  Future<void> setAutoAccept(bool v) async {
    _settings['autoAccept'] = v;
    _saveSettingsJson();
  }

  bool getOpenAtLogin() => _settings['openAtLogin'] == true;
  Future<void> setOpenAtLogin(bool v) async {
    _settings['openAtLogin'] = v;
    _saveSettingsJson();
  }

  bool getScreenshotShortcutEnabled() {
    final v = _settings['screenshotShortcutEnabled'];
    return v is bool ? v : true;
  }

  Future<void> setScreenshotShortcutEnabled(bool v) async {
    _settings['screenshotShortcutEnabled'] = v;
    _saveSettingsJson();
  }

  int getMaxConcurrent() {
    final raw = _settings['maxConcurrentTransfers'];
    final v = raw is num
        ? raw.toInt()
        : LanDropConstants.defaultConcurrentTransfers;
    return v.clamp(1, LanDropConstants.maxConcurrentTransfers);
  }

  Future<void> setMaxConcurrent(int v) async {
    _settings['maxConcurrentTransfers'] =
        v.clamp(1, LanDropConstants.maxConcurrentTransfers);
    _saveSettingsJson();
  }

  String getThemeMode() =>
      _settings['themeMode']?.toString() ??
      _prefs?.getString(_keyThemeMode) ??
      'system';

  Future<void> setThemeMode(String mode) async {
    _settings['themeMode'] = mode;
    _saveSettingsJson();
    await _prefs?.setString(_keyThemeMode, mode);
  }

  String getLanguage() =>
      _settings['language']?.toString() ??
      _prefs?.getString(_keyLanguage) ??
      'system';

  Future<void> setLanguage(String code) async {
    _settings['language'] = code;
    _saveSettingsJson();
    await _prefs?.setString(_keyLanguage, code);
  }

  Map<String, bool> getHistoryGridModes() {
    final defaults = <String, bool>{
      'files': false,
      'images': true,
      'texts': false,
    };
    final fromSettings = _settings['historyGridModes'];
    if (fromSettings is Map<String, dynamic>) {
      for (final key in defaults.keys) {
        if (fromSettings[key] is bool) {
          defaults[key] = fromSettings[key] as bool;
        }
      }
      return defaults;
    }
    final raw = _prefs?.getString(_keyViewModes);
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
    _settings['historyGridModes'] = modes;
    _saveSettingsJson();
    await _prefs?.setString(_keyViewModes, jsonEncode(modes));
  }

  bool getAutoSwitchOnIncoming() {
    final v = _settings['autoSwitchOnIncoming'];
    return v is bool ? v : true;
  }

  Future<void> setAutoSwitchOnIncoming(bool value) async {
    _settings['autoSwitchOnIncoming'] = value;
    _saveSettingsJson();
  }

  bool getBringWindowToFrontOnIncoming() {
    final v = _settings['bringWindowToFrontOnIncoming'];
    return v is bool ? v : false;
  }

  Future<void> setBringWindowToFrontOnIncoming(bool value) async {
    _settings['bringWindowToFrontOnIncoming'] = value;
    _saveSettingsJson();
  }

  int getInboxLastReadAtMs() {
    final v = _settings['inboxLastReadAtMs'];
    return v is num ? v.toInt() : 0;
  }

  Future<void> setInboxLastReadAtMs(int tsMs) async {
    _settings['inboxLastReadAtMs'] = tsMs;
    _saveSettingsJson();
  }

  // ---- 直接读写 Electron 兼容 messages.json ----

  List<TextMessageRecord> loadMessages() {
    if (!_messagesFile.existsSync()) return <TextMessageRecord>[];
    try {
      final decoded = jsonDecode(_messagesFile.readAsStringSync());
      if (decoded is! List<dynamic>) return <TextMessageRecord>[];
      final items = <TextMessageRecord>[];
      for (var i = 0; i < decoded.length; i++) {
        final entry = decoded[i];
        if (entry is! Map<String, dynamic>) continue;
        final text = (entry['text'] ?? '').toString();
        if (text.isEmpty) continue;
        final rawDir = (entry['dir'] ?? entry['direction'] ?? 'recv').toString();
        final direction = switch (rawDir) {
          'sent' => 'sent',
          'self' => 'self',
          _ => 'received',
        };
        final peerName =
            (entry['name'] ?? entry['peerName'] ?? 'Unknown Device').toString();
        final ts = (entry['at'] ?? entry['timestampMs']);
        final timestampMs =
            ts is num ? ts.toInt() : DateTime.now().millisecondsSinceEpoch;
        final id = (entry['id']?.toString().trim() ?? '');
        items.add(
          TextMessageRecord(
            id: id.isNotEmpty ? id : 'msg-$timestampMs-$i',
            direction: direction,
            peerName: peerName.isEmpty ? 'Unknown Device' : peerName,
            text: text,
            timestampMs: timestampMs,
          ),
        );
      }
      items.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      return items;
    } catch (_) {
      return <TextMessageRecord>[];
    }
  }

  void _saveMessages(List<TextMessageRecord> descendingItems) {
    try {
      Directory(_dataDir).createSync(recursive: true);
      // 保持与 Electron 相同的正序（旧 -> 新）落盘，并兼容 dir/name/text/at 字段
      final ascending = descendingItems.reversed.toList();
      final payload = ascending
          .map(
            (m) => <String, dynamic>{
              'id': m.id,
              'dir': m.direction == 'received' ? 'recv' : m.direction,
              'name': m.peerName,
              'text': m.text,
              'at': m.timestampMs,
            },
          )
          .toList();
      _messagesFile.writeAsStringSync(jsonEncode(payload));
    } catch (_) {}
  }

  Future<List<TextMessageRecord>> addMessage(TextMessageRecord record) async {
    final list = loadMessages();
    list.insert(0, record);
    if (list.length > _maxMessages) {
      list.removeRange(_maxMessages, list.length);
    }
    _saveMessages(list);
    return list;
  }

  Future<List<TextMessageRecord>> deleteMessagesByIds(Set<String> ids) async {
    final remaining = loadMessages().where((m) => !ids.contains(m.id)).toList();
    _saveMessages(remaining);
    return remaining;
  }

  Future<void> clearMessages() async => _saveMessages(const <TextMessageRecord>[]);

  // ---- 直接读写 Electron 兼容 content-history.json ----

  List<FileHistoryRecord> loadFileHistory() {
    if (!_historyFile.existsSync()) return <FileHistoryRecord>[];
    try {
      final decoded = jsonDecode(_historyFile.readAsStringSync());
      if (decoded is! List<dynamic>) return <FileHistoryRecord>[];
      final items = <FileHistoryRecord>[];
      for (var i = 0; i < decoded.length; i++) {
        final entry = decoded[i];
        if (entry is! Map<String, dynamic>) continue;
        final filePath = (entry['path'] ?? entry['filePath'] ?? '').toString();
        final rawName = (entry['name'] ?? entry['fileName'] ?? '').toString();
        final fileName = rawName.isNotEmpty ? rawName : p.basename(filePath);
        if (fileName.isEmpty) continue;
        final rawDir = (entry['direction'] ?? 'recv').toString();
        final direction = switch (rawDir) {
          'sent' => 'sent',
          'self' => 'self',
          _ => 'received',
        };
        final peerName = (entry['peerName'] ?? 'Unknown Device').toString();
        final size = (entry['size'] is num) ? (entry['size'] as num).toInt() : 0;
        final ts = entry['at'] ?? entry['timestampMs'];
        final timestampMs =
            ts is num ? ts.toInt() : DateTime.now().millisecondsSinceEpoch;
        final id = (entry['id']?.toString().trim() ?? '');
        items.add(
          FileHistoryRecord(
            id: id.isNotEmpty ? id : 'file-$timestampMs-$i',
            direction: direction,
            peerName: peerName.isEmpty ? 'Unknown Device' : peerName,
            fileName: fileName,
            filePath: filePath,
            size: size,
            timestampMs: timestampMs,
          ),
        );
      }
      items.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
      return items;
    } catch (_) {
      return <FileHistoryRecord>[];
    }
  }

  void _saveFileHistory(List<FileHistoryRecord> descendingItems) {
    try {
      Directory(_dataDir).createSync(recursive: true);
      final ascending = descendingItems.reversed.toList();
      final payload = ascending
          .map(
            (f) => <String, dynamic>{
              'id': f.id,
              'direction': f.direction == 'received' ? 'recv' : f.direction,
              'peerName': f.peerName,
              'name': f.fileName,
              'path': f.filePath,
              'size': f.size,
              'kind': f.isImage ? 'screenshot' : 'file',
              'at': f.timestampMs,
            },
          )
          .toList();
      _historyFile.writeAsStringSync(jsonEncode(payload));
    } catch (_) {}
  }

  Future<List<FileHistoryRecord>> addFileHistory(
    FileHistoryRecord record,
  ) async {
    final list = loadFileHistory();
    list.insert(0, record);
    if (list.length > _maxFileHistory) {
      list.removeRange(_maxFileHistory, list.length);
    }
    _saveFileHistory(list);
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
    _saveFileHistory(remaining);
    return remaining;
  }

  Future<List<FileHistoryRecord>> clearFileHistoryByType({
    required bool imagesOnly,
  }) async {
    final remaining = loadFileHistory()
        .where((item) => item.isImage != imagesOnly)
        .toList();
    _saveFileHistory(remaining);
    return remaining;
  }

  Future<void> clearAllHistory() async {
    _saveMessages(const <TextMessageRecord>[]);
    _saveFileHistory(const <FileHistoryRecord>[]);
  }
}
