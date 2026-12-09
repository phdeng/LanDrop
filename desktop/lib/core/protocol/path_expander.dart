import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/models.dart';

/// 将混合的文件与文件夹路径递归展开为带相对子目录路径的传输文件列表。
/// 与 Electron 桌面端 transferClient.js 中的 `expandPaths` 行为 1:1 对齐。
Future<List<TransferFileMeta>> expandPathsForTransfer(
  List<String> inputPaths,
) async {
  final results = <TransferFileMeta>[];

  Future<void> walkDir(Directory dir, String relPrefix) async {
    await for (final entity in dir.list(followLinks: false)) {
      final base = p.basename(entity.path);
      if (base == '.DS_Store' || base == 'Thumbs.db') continue;
      final rel = '$relPrefix/$base';
      if (entity is File) {
        final stat = await entity.stat();
        results.add(TransferFileMeta(
          name: rel,
          size: stat.size,
          localPath: entity.path,
        ));
      } else if (entity is Directory) {
        await walkDir(entity, rel);
      }
    }
  }

  for (final rawPath in inputPaths) {
    if (rawPath.isEmpty) continue;
    final type = FileSystemEntity.typeSync(rawPath, followLinks: false);
    if (type == FileSystemEntityType.file) {
      final file = File(rawPath);
      final stat = await file.stat();
      results.add(TransferFileMeta(
        name: p.basename(rawPath),
        size: stat.size,
        localPath: rawPath,
      ));
    } else if (type == FileSystemEntityType.directory) {
      final dir = Directory(rawPath);
      final rootName = p.basename(p.normalize(rawPath));
      await walkDir(dir, rootName);
    }
  }

  return results;
}

/// 判断路径列表是否为图片文件。
bool isImageFileName(String pathOrName) {
  final lower = pathOrName.toLowerCase();
  return lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.webp') ||
      lower.endsWith('.gif') ||
      lower.endsWith('.bmp') ||
      lower.endsWith('.heic');
}

/// 格式化传输速率与剩余时间。
String formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '—';
  if (bytesPerSecond < 1024) return '${bytesPerSecond.round()} B/s';
  if (bytesPerSecond < 1024 * 1024) {
    return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
  }
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}

String formatEta(int? seconds) {
  if (seconds == null || seconds < 0) return '—';
  if (seconds < 60) return '${seconds}s';
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  if (mins < 60) return '${mins}m ${secs}s';
  final hours = mins ~/ 60;
  final remMins = mins % 60;
  return '${hours}h ${remMins}m';
}
