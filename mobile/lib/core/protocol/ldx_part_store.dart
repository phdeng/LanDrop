import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../constants.dart';
import 'path_safety.dart';

/// LDX/1 未完成传输的落盘句柄，封装定位写入与 fsync 推进 durableOffset。
class LdxPartHandle {
  LdxPartHandle({
    required this.raf,
    required this.partPath,
    required this.metaPath,
    required this.meta,
  }) : written = (meta['durableOffset'] as num?)?.toInt() ?? 0;

  static const int syncInterval = 32 * 1024 * 1024;

  final RandomAccessFile raf;
  final String partPath;
  final String metaPath;
  final Map<String, dynamic> meta;

  int written;
  int _sinceSync = 0;
  bool closed = false;

  /// 定位写入，避免重复数据追加导致文件变长。
  void write(Uint8List data) {
    if (closed) throw StateError('part 已关闭');
    if (data.isEmpty) return;
    raf.setPositionSync(written);
    raf.writeFromSync(data);
    written += data.length;
    _sinceSync += data.length;
    if (_sinceSync >= syncInterval) {
      sync();
    }
  }

  /// 先刷盘再落 sidecar，保证 durableOffset 永远不超过真实落盘位置。
  int sync() {
    if (closed) return written;
    try {
      raf.flushSync();
    } catch (_) {
      // 某些文件系统不支持刷盘，不中断传输。
      _sinceSync = 0;
      return written;
    }
    meta['durableOffset'] = written;
    meta['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    LdxPartStore.writeMetaQuietly(metaPath, meta);
    _sinceSync = 0;
    return written;
  }

  void close({bool syncFirst = true}) {
    if (closed) return;
    try {
      if (syncFirst) sync();
    } finally {
      closed = true;
      try {
        raf.closeSync();
      } catch (_) {
        // ignore
      }
    }
  }
}

/// LDX/1 断点存储，与 desktop/src/main/ldxPartStore.js 规则对齐：
/// - 统一使用 sha1("$transferId|$index").substring(0, 16) 作为短文件名；
/// - 续传偏移取 min(fileSize, durableOffset)；
/// - 衔接校验取 [max(0, offset - 64KiB), offset) 的 SHA-256 hex。
class LdxPartStore {
  LdxPartStore(this.saveDir);

  static const String incompleteDirName = '.landrop-incomplete';

  final String saveDir;

  String get incompleteDir => p.join(p.absolute(saveDir), incompleteDirName);

  static String partKey(String transferId, int index) {
    final digest = sha1.convert(utf8.encode('$transferId|$index')).toString();
    return digest.substring(0, 16);
  }

  ({String dir, String part, String meta}) partPaths(
    String transferId,
    int index,
  ) {
    final dir = incompleteDir;
    final key = partKey(transferId, index);
    return (
      dir: dir,
      part: p.join(dir, '$key.part'),
      meta: p.join(dir, '$key.json'),
    );
  }

  static Map<String, dynamic>? readMeta(String metaPath) {
    try {
      final file = File(metaPath);
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static void writeMetaQuietly(String metaPath, Map<String, dynamic> meta) {
    final body = jsonEncode(meta);
    final tmpPath = '$metaPath.tmp';
    try {
      File(tmpPath).writeAsStringSync(body, flush: true);
      File(tmpPath).renameSync(metaPath);
    } catch (_) {
      try {
        File(metaPath).writeAsStringSync(body);
      } catch (_) {
        // sidecar 写失败不中断传输，最坏从 0 重传。
      }
    }
  }

  /// 查询已安全落盘的续传起点。
  int resumeOffset(String transferId, int index) {
    final paths = partPaths(transferId, index);
    final partFile = File(paths.part);
    if (!partFile.existsSync()) return 0;
    final statSize = partFile.lengthSync();
    final meta = readMeta(paths.meta);
    final durable = (meta?['durableOffset'] as num?)?.toInt();
    if (durable == null || durable < 0) return 0;
    return min(statSize, durable);
  }

  /// 打开或新建 part 文件并截断至 offset。
  LdxPartHandle open({
    required String transferId,
    required int index,
    required String name,
    required int size,
    required int offset,
    String? fingerprint,
  }) {
    final paths = partPaths(transferId, index);
    Directory(paths.dir).createSync(recursive: true);

    final partFile = File(paths.part);
    if (!partFile.existsSync()) {
      partFile.createSync(recursive: true);
    }
    // Dart 的 FileMode.append 以读写模式打开且不截断（不设 O_APPEND），
    // 随后通过 truncateSync(offset) + setPositionSync(offset) 实现精确定位写。
    final raf = partFile.openSync(mode: FileMode.append);

    try {
      raf.truncateSync(offset);
      raf.setPositionSync(offset);
      final meta = <String, dynamic>{
        'transferId': transferId,
        'index': index,
        'name': name,
        'size': size,
        'fingerprint': fingerprint,
        'durableOffset': offset,
        'state': 'active',
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      };
      writeMetaQuietly(paths.meta, meta);
      return LdxPartHandle(
        raf: raf,
        partPath: paths.part,
        metaPath: paths.meta,
        meta: meta,
      );
    } catch (_) {
      try {
        raf.closeSync();
      } catch (_) {}
      rethrow;
    }
  }

  /// 计算 [max(0, offset - 64KiB), offset) 的 SHA-256 十六进制摘要。
  String? overlapDigest(
    String transferId,
    int index,
    int offset, {
    int window = LanDropConstants.ldxOverlapWindow,
  }) {
    if (offset <= 0) return null;
    final paths = partPaths(transferId, index);
    final partFile = File(paths.part);
    if (!partFile.existsSync()) return null;
    return computeFileOverlapDigest(partFile, offset, window: window);
  }

  /// 通用工具：计算任意文件 [max(0, offset - window), offset) 的 SHA-256 hex。
  static String? computeFileOverlapDigest(
    File file,
    int offset, {
    int window = LanDropConstants.ldxOverlapWindow,
  }) {
    if (offset <= 0 || !file.existsSync()) return null;
    final start = max(0, offset - window);
    final length = offset - start;
    final raf = file.openSync(mode: FileMode.read);
    try {
      raf.setPositionSync(start);
      final bytes = raf.readSync(length);
      if (bytes.length != length) return null;
      return sha256.convert(bytes).toString();
    } finally {
      raf.closeSync();
    }
  }

  /// 标记该分片为暂停态。
  void markPaused(String transferId, int index) {
    final paths = partPaths(transferId, index);
    final meta = readMeta(paths.meta);
    if (meta == null) return;
    meta['state'] = 'paused';
    meta['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    writeMetaQuietly(paths.meta, meta);
  }

  /// 校验大小并将 part 原子落盘至目标位置（冲突时自动追加 (1)(2)...）。
  String finalize({
    required String transferId,
    required int index,
    required String targetPath,
    required int expectedSize,
  }) {
    final paths = partPaths(transferId, index);
    final partFile = File(paths.part);
    final actualSize = partFile.lengthSync();
    if (actualSize != expectedSize) {
      throw StateError('长度不符：期望 $expectedSize，实际 $actualSize');
    }
    Directory(p.dirname(targetPath)).createSync(recursive: true);
    final finalPath = uniqueFilePath(targetPath);
    try {
      partFile.renameSync(finalPath);
    } on FileSystemException {
      // 跨文件系统回退拷贝后删除。
      partFile.copySync(finalPath);
      _deleteQuietly(paths.part);
    }
    _deleteQuietly(paths.meta);
    return finalPath;
  }

  void discard(String transferId, int index) {
    final paths = partPaths(transferId, index);
    _deleteQuietly(paths.part);
    _deleteQuietly(paths.meta);
  }

  static void _deleteQuietly(String filePath) {
    try {
      final f = File(filePath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {
      // ignore
    }
  }
}
