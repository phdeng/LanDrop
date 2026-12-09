import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:landrop_mobile/core/constants.dart';
import 'package:landrop_mobile/core/models/models.dart';
import 'package:landrop_mobile/core/protocol/ldx_client.dart';
import 'package:landrop_mobile/core/protocol/ldx_server.dart';
import 'package:landrop_mobile/core/protocol/transfer_client.dart';
import 'package:path/path.dart' as p;

/// Flutter(Dart) 移动端与 Electron(Node.js) 桌面端跨进程双向协议互通测试。
void main() {
  final desktopDir = p.normalize(p.join(Directory.current.path, '..', 'desktop'));
  final hasDesktop = Directory(p.join(desktopDir, 'src', 'main')).existsSync();

  test(
    '移动端(Dart) <-> 桌面端(Node.js) /whoami、/message 与 LDX/1 双向文件互通',
    () async {
      final tmp = Directory.systemTemp.createTempSync('landrop_interop_');
      final desktopSaveDir = Directory(p.join(tmp.path, 'desktop_recv'))
        ..createSync();
      final mobileSaveDir = Directory(p.join(tmp.path, 'mobile_recv'))
        ..createSync();

      // 准备移动端发给桌面端的 512 KiB 测试文件
      final mobileSrcBytes = Uint8List.fromList(
        List<int>.generate(512 * 1024, (i) => (i * 29 + 7) & 0xFF),
      );
      final mobileSrcFile = File(p.join(tmp.path, 'from_mobile.bin'))
        ..writeAsBytesSync(mobileSrcBytes);

      // 准备桌面端发给移动端的 512 KiB 测试文件
      final desktopSrcBytes = Uint8List.fromList(
        List<int>.generate(512 * 1024, (i) => (i * 53 + 13) & 0xFF),
      );
      final desktopSrcFile = File(p.join(tmp.path, 'from_desktop.bin'))
        ..writeAsBytesSync(desktopSrcBytes);

      // 启动移动端 Dart LdxServer，用于接收桌面端发来的文件
      String? mobileReceivedPath;
      final mobileDone = Completer<void>();
      final mobileLdxServer = LdxServer(
        getIdentity: () => const LocalIdentity(
          id: 'mobile-test-id',
          name: 'Flutter Test Phone',
          platform: 'ios',
          appVersion: '1.0.0',
        ),
        getSaveDir: () async => mobileSaveDir.path,
        onOffer: (_) async => true,
        onPeerDiscovered: (_) {},
        onProgress: (_, __, ___, ____, _____, ______, _______) {},
        onFileDone: (_, __, ___, path, ____) => mobileReceivedPath = path,
        onTransferDone: (_, __) {
          if (!mobileDone.isCompleted) mobileDone.complete();
        },
        onTransferPaused: (_) {},
        onTransferCanceled: (_, __) {},
        onTransferError: (_, code, msg) {
          if (!mobileDone.isCompleted) {
            mobileDone.completeError(StateError('$code: $msg'));
          }
        },
      );
      final mobileLdxPort = await mobileLdxServer.start();

      // 启动真实桌面端 Node.js TransferServer + LdxServer
      final nodeScript = '''
const { TransferServer } = require('./src/main/transferServer');
const { LdxServer } = require('./src/main/ldxServer');
const { LdxTransfer } = require('./src/main/ldxClient');

(async () => {
  const saveDir = process.env.DESKTOP_SAVE_DIR;
  let ldxPort = 0;
  let receivedMsg = null;
  let desktopSavedPath = null;

  const ldxServer = new LdxServer({
    getSaveDir: () => saveDir,
    getIdentity: () => ({ id: 'desktop-node-id', name: 'Desktop Node', platform: 'darwin' }),
    onOffer: async () => true,
  });
  ldxServer.on('file-done', (e) => {
    desktopSavedPath = e.path;
    console.log(JSON.stringify({ event: 'desktop_file_done', path: e.path }));
  });
  ldxPort = await ldxServer.start(0);

  const transferServer = new TransferServer({
    getSaveDir: () => saveDir,
    getIdentity: () => ({
      id: 'desktop-node-id',
      name: 'Desktop Node',
      platform: 'darwin',
      appVersion: '1.2.24',
      protocolVersion: 1,
      capabilities: ['message-dedupe-v1', 'idempotent-offer-v1', 'atomic-upload-v1', 'ldx-stream-v1'],
      ldxPort,
    }),
  });
  transferServer.on('message', (m) => {
    receivedMsg = m;
    console.log(JSON.stringify({ event: 'desktop_message', text: m.text, senderName: m.senderName }));
  });
  const httpPort = await transferServer.start();
  console.log(JSON.stringify({ event: 'ready', httpPort, ldxPort }));

  // 收到 stdin "send_to_mobile" 指令后，用桌面端 LdxTransfer 反向发文件给移动端 Dart LdxServer
  process.stdin.setEncoding('utf8');
  process.stdin.on('data', async (chunk) => {
    if (!chunk.includes('send_to_mobile')) return;
    const tx = new LdxTransfer({
      host: '127.0.0.1',
      port: Number(process.env.MOBILE_LDX_PORT),
      transferId: 'desktop-to-mobile-1',
      files: [{
        path: process.env.DESKTOP_SRC_FILE,
        name: 'from_desktop.bin',
        size: Number(process.env.DESKTOP_SRC_SIZE),
      }],
      identity: {
        deviceId: 'desktop-node-id',
        deviceName: 'Desktop Node',
        platform: 'darwin',
        appVersion: '1.2.24',
        port: httpPort,
      },
    });
    const res = await tx.start();
    console.log(JSON.stringify({ event: 'desktop_send_done', ok: res.accepted }));
    await ldxServer.stop();
    await transferServer.stop();
    process.exit(0);
  });
})();
''';

      final proc = await Process.start(
        'node',
        <String>['-e', nodeScript],
        workingDirectory: desktopDir,
        environment: <String, String>{
          ...Platform.environment,
          'DESKTOP_SAVE_DIR': desktopSaveDir.path,
          'MOBILE_LDX_PORT': mobileLdxPort.toString(),
          'DESKTOP_SRC_FILE': desktopSrcFile.path,
          'DESKTOP_SRC_SIZE': desktopSrcBytes.length.toString(),
        },
      );

      final readyCompleter = Completer<Map<String, dynamic>>();
      final desktopMsgCompleter = Completer<Map<String, dynamic>>();
      final desktopFileCompleter = Completer<Map<String, dynamic>>();
      final desktopSendCompleter = Completer<Map<String, dynamic>>();

      proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        final data = jsonDecode(line) as Map<String, dynamic>;
        switch (data['event']) {
          case 'ready':
            readyCompleter.complete(data);
          case 'desktop_message':
            desktopMsgCompleter.complete(data);
          case 'desktop_file_done':
            desktopFileCompleter.complete(data);
          case 'desktop_send_done':
            desktopSendCompleter.complete(data);
        }
      });

      try {
        final ready = await readyCompleter.future.timeout(
          const Duration(seconds: 10),
        );
        final desktopHttpPort = (ready['httpPort'] as num).toInt();
        final desktopLdxPort = (ready['ldxPort'] as num).toInt();

        // 1. 移动端 /whoami 探测桌面端
        final httpClient = TransferHttpClient(
          getIdentity: () => const LocalIdentity(
            id: 'mobile-test-id',
            name: 'Flutter Test Phone',
            platform: 'ios',
            appVersion: '1.0.0',
          ),
          getLocalTransferPort: () => LanDropConstants.transferPort,
        );
        final whoami = await httpClient.probeWhoami(
          '127.0.0.1',
          port: desktopHttpPort,
        );
        expect(whoami, isNotNull);
        expect(whoami!.id, 'desktop-node-id');
        expect(whoami.supportsLdx, isTrue);
        expect(whoami.ldxPort, desktopLdxPort);

        // 2. 移动端发文本消息给桌面端
        final peer = PeerDevice(
          id: whoami.id,
          name: whoami.name,
          host: '127.0.0.1',
          port: desktopHttpPort,
          platform: whoami.platform,
          ldxPort: desktopLdxPort,
          capabilities: whoami.capabilities,
        );
        await httpClient.sendMessage(peer: peer, text: '你好，桌面端！来自 Flutter');
        final msgEvent = await desktopMsgCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(msgEvent['text'], '你好，桌面端！来自 Flutter');
        expect(msgEvent['senderName'], 'Flutter Test Phone');

        // 3. 移动端 LDX/1 发 512 KiB 文件给桌面端
        final mobileSender = LdxTransferClient(
          host: '127.0.0.1',
          port: desktopLdxPort,
          transferId: 'mobile-to-desktop-1',
          files: <TransferFileMeta>[
            TransferFileMeta(
              name: 'from_mobile.bin',
              size: mobileSrcBytes.length,
              localPath: mobileSrcFile.path,
            ),
          ],
          identity: const LocalIdentity(
            id: 'mobile-test-id',
            name: 'Flutter Test Phone',
            platform: 'ios',
            appVersion: '1.0.0',
          ),
          localTransferPort: LanDropConstants.transferPort,
          onProgress: (_, __, ___, ____, _____, ______) {},
        );
        final sendRes = await mobileSender.run();
        expect(sendRes.accepted, isTrue);
        expect(sendRes.error, isNull);

        final desktopFileEvent = await desktopFileCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        final desktopSavedPath = desktopFileEvent['path'] as String;
        expect(File(desktopSavedPath).readAsBytesSync(), mobileSrcBytes);

        // 4. 桌面端 LDX/1 反向发 512 KiB 文件给移动端 Dart LdxServer
        proc.stdin.writeln('send_to_mobile');
        final desktopSendRes = await desktopSendCompleter.future.timeout(
          const Duration(seconds: 10),
        );
        expect(desktopSendRes['ok'], isTrue);
        await mobileDone.future.timeout(const Duration(seconds: 5));
        expect(mobileReceivedPath, isNotNull);
        expect(File(mobileReceivedPath!).readAsBytesSync(), desktopSrcBytes);
      } finally {
        proc.kill();
        await mobileLdxServer.stop();
        tmp.deleteSync(recursive: true);
      }
    },
    skip: !hasDesktop,
  );
}
