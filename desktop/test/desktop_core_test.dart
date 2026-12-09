import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:landrop_desktop/core/models/models.dart';
import 'package:landrop_desktop/core/protocol/ldx_client.dart';
import 'package:landrop_desktop/core/protocol/ldx_server.dart';
import 'package:landrop_desktop/core/protocol/path_expander.dart';
import 'package:path/path.dart' as p;

void main() {
  test('expandPathsForTransfer 递归展开多级文件夹并跳过 .DS_Store', () async {
    final tmp = Directory.systemTemp.createTempSync('landrop_desktop_expand_');
    try {
      final root = Directory(p.join(tmp.path, 'docs'))..createSync();
      final sub = Directory(p.join(root.path, 'nested'))..createSync();
      File(p.join(root.path, 'a.txt')).writeAsStringSync('hello');
      File(p.join(root.path, '.DS_Store')).writeAsStringSync('junk');
      File(p.join(sub.path, 'b.bin')).writeAsBytesSync(<int>[1, 2, 3, 4]);

      final expanded = await expandPathsForTransfer(<String>[root.path]);
      final names = expanded.map((e) => e.name).toSet();
      expect(names, containsAll(<String>['docs/a.txt', 'docs/nested/b.bin']));
      expect(names.any((n) => n.contains('.DS_Store')), isFalse);
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  test('桌面端 LDX/1 文件夹多文件环回传输并完整还原目录结构', () async {
    final tmp = Directory.systemTemp.createTempSync('landrop_desktop_ldx_');
    final srcDir = Directory(p.join(tmp.path, 'src', 'album'))
      ..createSync(recursive: true);
    final dstDir = Directory(p.join(tmp.path, 'dst'))..createSync();

    try {
      final f1Bytes = Uint8List.fromList(List<int>.generate(128 * 1024, (i) => i & 0xFF));
      final f2Bytes = Uint8List.fromList(List<int>.generate(64 * 1024, (i) => (i * 7) & 0xFF));
      File(p.join(srcDir.path, 'one.bin')).writeAsBytesSync(f1Bytes);
      Directory(p.join(srcDir.path, 'sub')).createSync();
      File(p.join(srcDir.path, 'sub', 'two.bin')).writeAsBytesSync(f2Bytes);

      final files = await expandPathsForTransfer(<String>[srcDir.path]);
      expect(files.length, 2);

      final savedPaths = <String>[];
      final server = LdxServer(
        getIdentity: () => const LocalIdentity(
          id: 'desktop-recv',
          name: 'Mac Recv',
          platform: 'darwin',
          appVersion: '2.0.0',
        ),
        getSaveDir: () async => dstDir.path,
        onOffer: (_) async => true,
        onPeerDiscovered: (_) {},
        onProgress: (_, __, ___, ____, _____, ______, _______) {},
        onFileDone: (_, __, ___, savedPath, ____) => savedPaths.add(savedPath),
        onTransferDone: (_, __) {},
        onTransferPaused: (_) {},
        onTransferCanceled: (_, __) {},
        onTransferError: (_, __, ___) {},
      );
      final port = await server.start();

      final client = LdxTransferClient(
        host: '127.0.0.1',
        port: port,
        transferId: 'desktop-folder-1',
        files: files,
        identity: const LocalIdentity(
          id: 'desktop-send',
          name: 'Mac Send',
          platform: 'darwin',
          appVersion: '2.0.0',
        ),
        localTransferPort: 45672,
        onProgress: (_, __, ___, ____, _____, ______) {},
      );
      final res = await client.run();
      await server.stop();

      expect(res.accepted, isTrue);
      expect(res.error, isNull);
      expect(savedPaths.length, 2);
      expect(
        File(p.join(dstDir.path, 'album', 'one.bin')).readAsBytesSync(),
        f1Bytes,
      );
      expect(
        File(p.join(dstDir.path, 'album', 'sub', 'two.bin')).readAsBytesSync(),
        f2Bytes,
      );
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });
}
