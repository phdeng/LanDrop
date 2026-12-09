import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:landrop_mobile/core/constants.dart';
import 'package:landrop_mobile/core/models/models.dart';
import 'package:landrop_mobile/core/protocol/ldx_client.dart';
import 'package:landrop_mobile/core/protocol/ldx_frame.dart';
import 'package:landrop_mobile/core/protocol/ldx_part_store.dart';
import 'package:landrop_mobile/core/protocol/ldx_server.dart';
import 'package:landrop_mobile/core/protocol/path_safety.dart';
import 'package:landrop_mobile/core/storage/app_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  group('LdxFrame 编解码与增量解析', () {
    test('控制帧与 DATA 帧正常编解码，支持逐字节拆包和粘包', () {
      final f1 = LdxCodec.encode(
        LdxFrameType.hello,
        jsonPayload: <String, dynamic>{'proto': LanDropConstants.protocol},
      );
      final rawData = Uint8List.fromList(List<int>.generate(128, (i) => i));
      final f2 = LdxCodec.encode(LdxFrameType.data, binaryPayload: rawData);
      final combined = Uint8List.fromList(<int>[...f1, ...f2]);

      final parser = LdxFrameParser();
      final decoded = <LdxFrame>[];
      for (final byte in combined) {
        decoded.addAll(parser.push(Uint8List.fromList(<int>[byte])));
      }
      expect(decoded.length, 2);
      expect(decoded[0].type, LdxFrameType.hello);
      expect(decoded[0].jsonPayload?['proto'], LanDropConstants.protocol);
      expect(decoded[1].type, LdxFrameType.data);
      expect(decoded[1].binaryPayload, rawData);
      expect(parser.pendingBytes, 0);
    });

    test('非法魔数立即抛 ELDXMAGIC', () {
      final parser = LdxFrameParser();
      final bad = Uint8List.fromList(List<int>.filled(16, 0x41));
      expect(
        () => parser.push(bad),
        throwsA(isA<LdxFrameException>().having((e) => e.code, 'code', 'ELDXMAGIC')),
      );
    });
  });

  group('路径安全校验', () {
    test('LDX 严格拒收路径穿越与绝对路径', () {
      expect(resolveLdxTarget('/tmp/save', '../evil.txt'), isNull);
      expect(resolveLdxTarget('/tmp/save', '/etc/passwd'), isNull);
      expect(resolveLdxTarget('/tmp/save', r'C:\Windows\a.txt'), isNull);
      expect(resolveLdxTarget('/tmp/save', 'dir/sub/photo.jpg'), isNotNull);
    });

    test('Windows 保留设备名会被净化', () {
      expect(sanitizeSegment('nul.txt'), '_nul.txt');
      expect(sanitizeSegment('hello... '), 'hello');
    });

    test('iOS 沙盒容器 UUID 变化后仍能自动恢复历史文件路径', () {
      final tmp = Directory.systemTemp.createTempSync('landrop_path_recover_');
      try {
        final saveDir = Directory(p.join(tmp.path, 'NEW_UUID', 'Documents', 'LanDrop'))
          ..createSync(recursive: true);
        final realFile = File(p.join(saveDir.path, 'photo.jpg'))
          ..writeAsBytesSync(<int>[1, 2, 3]);

        // 1. 相对路径直接解析到当前 saveDir
        expect(
          AppStorage.resolveStoredPath('photo.jpg', saveDir.path),
          realFile.path,
        );
        // 2. 旧容器绝对路径（UUID 已失效）自动恢复到新容器内的同名文件
        final staleOldPath =
            '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/LanDrop/photo.jpg';
        expect(
          AppStorage.resolveStoredPath(staleOldPath, saveDir.path),
          realFile.path,
        );
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  });

  group('LdxPartStore 与 LDX/1 端到端环回传输', () {
    test('PartStore 断点偏移与 64 KiB overlapDigest 校验一致', () {
      final tmp = Directory.systemTemp.createTempSync('landrop_part_test_');
      try {
        final store = LdxPartStore(tmp.path);
        final handle = store.open(
          transferId: 'tx-resume-1',
          index: 0,
          name: 'big.bin',
          size: 128 * 1024,
          offset: 0,
        );
        final firstHalf = Uint8List.fromList(
          List<int>.generate(80 * 1024, (i) => (i * 17) & 0xFF),
        );
        handle.write(firstHalf);
        handle.close(syncFirst: true);

        expect(store.resumeOffset('tx-resume-1', 0), firstHalf.length);
        final partDigest = store.overlapDigest('tx-resume-1', 0, firstHalf.length);
        expect(partDigest, isNotNull);

        final srcFile = File(p.join(tmp.path, 'src.bin'))
          ..writeAsBytesSync(firstHalf);
        final srcDigest = LdxPartStore.computeFileOverlapDigest(
          srcFile,
          firstHalf.length,
        );
        expect(partDigest, srcDigest);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('大文件环回传输并逐字节一致', () async {
      final tmp = Directory.systemTemp.createTempSync('landrop_mobile_test_');
      final srcDir = Directory(p.join(tmp.path, 'src'))..createSync();
      final dstDir = Directory(p.join(tmp.path, 'dst'))..createSync();

      try {
        final srcFile = File(p.join(srcDir.path, 'sample.bin'));
        final payload = Uint8List.fromList(
          List<int>.generate(256 * 1024, (i) => (i * 31) & 0xFF),
        );
        srcFile.writeAsBytesSync(payload);

        String? savedFilePath;
        final server = LdxServer(
          getIdentity: () => const LocalIdentity(
            id: 'receiver-id',
            name: 'Receiver',
            platform: 'ios',
            appVersion: '1.0.0',
          ),
          getSaveDir: () async => dstDir.path,
          onOffer: (_) async => true,
          onPeerDiscovered: (_) {},
          onProgress: (_, __, ___, ____, _____, ______, _______) {},
          onFileDone: (_, __, ___, path, ____) => savedFilePath = path,
          onTransferDone: (_, __) {},
          onTransferPaused: (_) {},
          onTransferCanceled: (_, __) {},
          onTransferError: (_, __, ___) {},
        );
        final port = await server.start();

        final client = LdxTransferClient(
          host: '127.0.0.1',
          port: port,
          transferId: 'tx-unit-1',
          files: <TransferFileMeta>[
            TransferFileMeta(
              name: 'sample.bin',
              size: payload.length,
              localPath: srcFile.path,
            ),
          ],
          identity: const LocalIdentity(
            id: 'sender-id',
            name: 'Sender',
            platform: 'android',
            appVersion: '1.0.0',
          ),
          localTransferPort: 45672,
          onProgress: (_, __, ___, ____, _____, ______) {},
        );

        final res = await client.run();
        await server.stop();

        expect(res.accepted, isTrue);
        expect(res.canceled, isFalse);
        expect(res.error, isNull);
        expect(savedFilePath, isNotNull);
        expect(File(savedFilePath!).readAsBytesSync(), payload);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  });
}
