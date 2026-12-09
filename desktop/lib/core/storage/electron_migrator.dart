import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';

/// 从原 Electron 桌面端 `userData` 目录读取出的配置与历史快照。
class ElectronSnapshot {
  const ElectronSnapshot({
    required this.sourceDir,
    this.deviceId,
    this.deviceName,
    this.downloadDir,
    this.autoAccept,
    this.openAtLogin,
    this.screenshotShortcutEnabled,
    this.maxConcurrentTransfers,
    this.messages = const <TextMessageRecord>[],
    this.fileHistory = const <FileHistoryRecord>[],
  });

  final String sourceDir;
  final String? deviceId;
  final String? deviceName;
  final String? downloadDir;
  final bool? autoAccept;
  final bool? openAtLogin;
  final bool? screenshotShortcutEnabled;
  final int? maxConcurrentTransfers;
  final List<TextMessageRecord> messages;
  final List<FileHistoryRecord> fileHistory;

  bool get hasAnyData =>
      deviceId != null ||
      deviceName != null ||
      downloadDir != null ||
      messages.isNotEmpty ||
      fileHistory.isNotEmpty;
}

/// 原 Electron 桌面端数据只读迁移器（跨 macOS / Windows / Linux）。
///
/// 仅读取原 `<userData>/settings.json`、`messages.json`、`content-history.json`，
/// 绝不修改或删除原 Electron 数据与 `history-media/` 目录。
class ElectronMigrator {
  ElectronMigrator._();

  static const _uuid = Uuid();

  /// 返回当前操作系统下可能存在的 Electron `userData` 候选目录。
  static List<String> candidateUserDataDirs({Map<String, String>? env}) {
    final e = env ?? Platform.environment;
    final candidates = <String>[];
    if (Platform.isMacOS) {
      final home = e['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(p.join(home, 'Library', 'Application Support', 'landrop'));
        candidates.add(p.join(home, 'Library', 'Application Support', 'LanDrop'));
      }
    } else if (Platform.isWindows) {
      final appData = e['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        candidates.add(p.join(appData, 'landrop'));
        candidates.add(p.join(appData, 'LanDrop'));
      }
    } else if (Platform.isLinux) {
      final xdg = e['XDG_CONFIG_HOME'];
      final home = e['HOME'];
      final base = (xdg != null && xdg.isNotEmpty)
          ? xdg
          : (home != null && home.isNotEmpty ? p.join(home, '.config') : null);
      if (base != null) {
        candidates.add(p.join(base, 'landrop'));
        candidates.add(p.join(base, 'LanDrop'));
      }
    }
    return candidates;
  }

  /// 自动探测第一个包含有效 Electron 数据文件的目录并读取快照。
  static ElectronSnapshot? detectAndRead({String? overrideDir}) {
    final dirs = overrideDir != null
        ? <String>[overrideDir]
        : candidateUserDataDirs();
    for (final dir in dirs) {
      final snapshot = readFromDir(dir);
      if (snapshot != null && snapshot.hasAnyData) {
        return snapshot;
      }
    }
    return null;
  }

  /// 从指定目录只读解析 Electron 数据文件。
  static ElectronSnapshot? readFromDir(String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;

    String? deviceId;
    String? deviceName;
    String? downloadDir;
    bool? autoAccept;
    bool? openAtLogin;
    bool? screenshotShortcutEnabled;
    int? maxConcurrent;

    // 1. 解析 settings.json
    final settingsFile = File(p.join(dirPath, 'settings.json'));
    if (settingsFile.existsSync()) {
      try {
        final decoded = jsonDecode(settingsFile.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          final rawId = decoded['deviceId']?.toString().trim();
          if (rawId != null && rawId.isNotEmpty) deviceId = rawId;

          final rawName = decoded['deviceName']?.toString().trim();
          if (rawName != null && rawName.isNotEmpty) deviceName = rawName;

          final rawDir = decoded['downloadDir']?.toString().trim();
          if (rawDir != null && rawDir.isNotEmpty) downloadDir = rawDir;

          if (decoded['autoAccept'] is bool) {
            autoAccept = decoded['autoAccept'] as bool;
          }
          if (decoded['openAtLogin'] is bool) {
            openAtLogin = decoded['openAtLogin'] as bool;
          }
          if (decoded['screenshotShortcutEnabled'] is bool) {
            screenshotShortcutEnabled =
                decoded['screenshotShortcutEnabled'] as bool;
          }
          if (decoded['maxConcurrentTransfers'] is num) {
            maxConcurrent = (decoded['maxConcurrentTransfers'] as num)
                .toInt()
                .clamp(1, LanDropConstants.maxConcurrentTransfers);
          }
        }
      } catch (_) {}
    }

    // 2. 解析 messages.json（Electron 按时间正序存储，转为 Flutter 倒序）
    final messages = <TextMessageRecord>[];
    final messagesFile = File(p.join(dirPath, 'messages.json'));
    if (messagesFile.existsSync()) {
      try {
        final decoded = jsonDecode(messagesFile.readAsStringSync());
        if (decoded is List<dynamic>) {
          for (final entry in decoded.whereType<Map<String, dynamic>>()) {
            final text = (entry['text'] ?? '').toString();
            if (text.isEmpty) continue;
            final rawDir = (entry['dir'] ?? 'recv').toString();
            final direction = switch (rawDir) {
              'sent' => 'sent',
              'self' => 'self',
              _ => 'received',
            };
            final peerName = (entry['name'] ?? 'Unknown Device').toString();
            final ts = (entry['at'] is num)
                ? (entry['at'] as num).toInt()
                : DateTime.now().millisecondsSinceEpoch;
            messages.add(
              TextMessageRecord(
                id: 'elec-msg-$ts-${messages.length}',
                direction: direction,
                peerName: peerName.isEmpty ? 'Unknown Device' : peerName,
                text: text,
                timestampMs: ts,
              ),
            );
          }
          messages.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
        }
      } catch (_) {}
    }

    // 3. 解析 content-history.json（Electron 按时间正序存储，转为 Flutter 倒序）
    final fileHistory = <FileHistoryRecord>[];
    final historyFile = File(p.join(dirPath, 'content-history.json'));
    if (historyFile.existsSync()) {
      try {
        final decoded = jsonDecode(historyFile.readAsStringSync());
        if (decoded is List<dynamic>) {
          for (final entry in decoded.whereType<Map<String, dynamic>>()) {
            final filePath = (entry['path'] ?? '').toString();
            final rawName = (entry['name'] ?? '').toString();
            final fileName =
                rawName.isNotEmpty ? rawName : p.basename(filePath);
            if (fileName.isEmpty) continue;
            final rawDir = (entry['direction'] ?? 'recv').toString();
            final direction = switch (rawDir) {
              'sent' => 'sent',
              'self' => 'self',
              _ => 'received',
            };
            final peerName = (entry['peerName'] ?? 'Unknown Device').toString();
            final size =
                (entry['size'] is num) ? (entry['size'] as num).toInt() : 0;
            final ts = (entry['at'] is num)
                ? (entry['at'] as num).toInt()
                : DateTime.now().millisecondsSinceEpoch;
            final rawId = (entry['id'] ?? '').toString().trim();
            fileHistory.add(
              FileHistoryRecord(
                id: rawId.isNotEmpty ? rawId : _uuid.v4(),
                direction: direction,
                peerName: peerName.isEmpty ? 'Unknown Device' : peerName,
                fileName: fileName,
                filePath: filePath,
                size: size,
                timestampMs: ts,
              ),
            );
          }
          fileHistory.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
        }
      } catch (_) {}
    }

    return ElectronSnapshot(
      sourceDir: dirPath,
      deviceId: deviceId,
      deviceName: deviceName,
      downloadDir: downloadDir,
      autoAccept: autoAccept,
      openAtLogin: openAtLogin,
      screenshotShortcutEnabled: screenshotShortcutEnabled,
      maxConcurrentTransfers: maxConcurrent,
      messages: messages,
      fileHistory: fileHistory,
    );
  }

  /// 将导入的文本历史与现有记录按内容+时间戳去重合并，按时间倒序截断至 [cap]。
  static List<TextMessageRecord> mergeMessages({
    required List<TextMessageRecord> existing,
    required List<TextMessageRecord> imported,
    int cap = 200,
  }) {
    final seen = <String>{};
    final merged = <TextMessageRecord>[];
    for (final item in <TextMessageRecord>[...existing, ...imported]) {
      final key =
          '${item.direction}|${item.peerName}|${item.timestampMs}|${item.text}';
      if (seen.add(key)) {
        merged.add(item);
      }
    }
    merged.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    if (merged.length > cap) {
      return merged.sublist(0, cap);
    }
    return merged;
  }

  /// 将导入的文件/图片历史与现有记录按 ID 或路径+时间戳去重合并，按时间倒序截断至 [cap]。
  static List<FileHistoryRecord> mergeFileHistory({
    required List<FileHistoryRecord> existing,
    required List<FileHistoryRecord> imported,
    int cap = 400,
  }) {
    final seenIds = <String>{};
    final seenFp = <String>{};
    final merged = <FileHistoryRecord>[];
    for (final item in <FileHistoryRecord>[...existing, ...imported]) {
      final fp =
          '${item.direction}|${item.fileName}|${item.filePath}|${item.timestampMs}';
      if (seenIds.contains(item.id) || seenFp.contains(fp)) continue;
      seenIds.add(item.id);
      seenFp.add(fp);
      merged.add(item);
    }
    merged.sort((a, b) => b.timestampMs.compareTo(a.timestampMs));
    if (merged.length > cap) {
      return merged.sublist(0, cap);
    }
    return merged;
  }
}
