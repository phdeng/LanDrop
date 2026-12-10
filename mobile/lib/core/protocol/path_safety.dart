import 'dart:io';
import 'package:path/path.dart' as p;

/// Windows 保留设备名，跨平台统一净化，保证与桌面端规则一致。
final RegExp _winReservedPattern =
    RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)', caseSensitive: false);

/// 净化单个路径段：去除非法字符、控制字符、末尾点/空格及保留名。
String sanitizeSegment(String raw) {
  var seg = raw
      .replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')
      .replaceAll(RegExp(r'[\x00-\x1f]'), '_')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (seg.isEmpty || seg == '.' || seg == '..') return '_';
  if (_winReservedPattern.hasMatch(seg)) return '_$seg';
  return seg;
}

/// HTTP 侧路径解析：将可能含子目录的相对文件名安全解析到 baseDir 内，越界返回 null。
String? safeTarget(String baseDir, String rawName) {
  final parts = rawName
      .split('/')
      .map(sanitizeSegment)
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (parts.isEmpty) parts.add('file');
  final base = p.normalize(p.absolute(baseDir));
  final resolved = p.normalize(p.joinAll(<String>[base, ...parts]));
  if (resolved != base && !p.isWithin(base, resolved)) return null;
  return resolved;
}

/// LDX 侧严格路径解析：发现 `..`、绝对路径、盘符、NUL 时整批拒收（返回 null）。
String? resolveLdxTarget(String saveDir, String rawName) {
  if (rawName.isEmpty || rawName.contains('\x00')) return null;
  if (p.isAbsolute(rawName) ||
      RegExp(r'^[a-zA-Z]:').hasMatch(rawName) ||
      rawName.startsWith(r'\')) {
    return null;
  }
  final parts = <String>[];
  for (final seg in rawName.split(RegExp(r'[\\/]+'))) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') return null;
    parts.add(sanitizeSegment(seg));
  }
  if (parts.isEmpty) return null;
  final base = p.normalize(p.absolute(saveDir));
  final resolved = p.normalize(p.joinAll(<String>[base, ...parts]));
  if (!p.isWithin(base, resolved)) return null;
  return resolved;
}

/// 若目标文件已存在，追加 ` (1)`、` (2)`... 避免覆盖。
String uniqueFilePath(String filePath) {
  if (!File(filePath).existsSync()) return filePath;
  final dir = p.dirname(filePath);
  final ext = p.extension(filePath);
  final base = p.basenameWithoutExtension(filePath);
  var i = 1;
  while (true) {
    final candidate = p.join(dir, '$base ($i)$ext');
    if (!File(candidate).existsSync()) return candidate;
    i++;
  }
}

/// 格式化字节数为人类可读字符串。
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// 格式化传输速率（B/s · KB/s · MB/s）。
String formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '—';
  if (bytesPerSecond < 1024) return '${bytesPerSecond.round()} B/s';
  if (bytesPerSecond < 1024 * 1024) {
    return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
  }
  return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}

/// 格式化预计剩余时间。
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
