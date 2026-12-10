import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../protocol/path_expander.dart';
import '../protocol/path_safety.dart';

/// 跨 macOS / Windows / Linux 桌面系统集成服务：
/// 负责打开文件/目录、剪贴板图片读写、原生区域截图、开机自启、全局快捷键与系统托盘。
class DesktopIntegration {
  DesktopIntegration._();

  static HotKey? _registeredScreenshotHotKey;

  /// 使用系统默认方式打开文件或文件夹。
  static Future<void> openPath(String targetPath) async {
    if (targetPath.isEmpty) return;
    try {
      if (Platform.isMacOS) {
        await Process.start('open', <String>[targetPath]);
      } else if (Platform.isWindows) {
        await Process.start('explorer', <String>[targetPath]);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', <String>[targetPath]);
      }
    } catch (_) {}
  }

  /// 在系统文件管理器中定位并高亮选中目标文件（跨 macOS / Windows / Ubuntu & Linux）。
  static Future<void> revealInFolder(String filePath) async {
    if (filePath.isEmpty) return;
    try {
      final exists = File(filePath).existsSync();
      if (Platform.isMacOS) {
        if (exists) {
          await Process.start('open', <String>['-R', filePath]);
        } else {
          await openPath(p.dirname(filePath));
        }
      } else if (Platform.isWindows) {
        if (exists) {
          await Process.start('explorer', <String>['/select,$filePath']);
        } else {
          await openPath(p.dirname(filePath));
        }
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', <String>[p.dirname(filePath)]);
      }
    } catch (_) {}
  }

  /// 查询主窗口当前是否处于可见状态（非托盘隐藏且非最小化）。
  static Future<bool> isWindowVisible() async {
    try {
      final visible = await windowManager.isVisible();
      final minimized = await windowManager.isMinimized();
      return visible && !minimized;
    } catch (_) {
      return true;
    }
  }

  /// 读取系统剪贴板中的图片（兼容原生位图、第三方截图工具 PNG/TIFF、及复制的图片文件）并保存为临时文件。
  static Future<String?> readClipboardImageToTemp() async {
    final dir = Directory(
      p.join(Directory.systemTemp.path, 'LanDrop', 'clipboard'),
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final targetPath = uniqueFilePath(
      p.join(dir.path, makeScreenshotFileName(prefix: 'clipboard')),
    );

    // 1) 优先通过 Pasteboard 直接读取位图字节
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null && bytes.isNotEmpty) {
        final file = File(targetPath);
        await file.writeAsBytes(bytes, flush: true);
        return file.path;
      }
    } catch (_) {}

    // 2) 兜底检查剪贴板中复制的本地图片文件（如访达/资源管理器复制图片）
    try {
      final files = await Pasteboard.files();
      for (final rawPath in files) {
        if (rawPath.isEmpty) continue;
        final file = File(rawPath);
        if (file.existsSync() && isImageFileName(rawPath)) {
          return file.path;
        }
      }
    } catch (_) {}

    // 3) macOS 原生 NSPasteboard JXA 兜底（完整兼容 Snipaste / PixPin / 微信截图 / TIFF / 系统截图）
    if (Platform.isMacOS) {
      final ok = await _readMacOsPasteboardImageToFile(targetPath);
      if (ok) return targetPath;
    }

    return null;
  }

  static Future<bool> _readMacOsPasteboardImageToFile(String targetPath) async {
    const script = r'''
function run(argv) {
  ObjC.import("AppKit");
  ObjC.import("Foundation");
  var outPath = argv[0];
  var pb = $.NSPasteboard.generalPasteboard;
  var data = pb.dataForType($("public.png"));
  if (!data || data.isNil()) {
    var img = $.NSImage.alloc.initWithPasteboard(pb);
    if (img && !img.isNil()) {
      var tiff = img.TIFFRepresentation;
      if (tiff && !tiff.isNil()) {
        var rep = $.NSBitmapImageRep.imageRepWithData(tiff);
        if (rep && !rep.isNil()) {
          data = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $({}));
        }
      }
    }
  }
  if (data && !data.isNil() && data.length > 0) {
    return data.writeToFileAtomically($(outPath), true) ? "OK" : "FAIL";
  }
  return "EMPTY";
}
''';
    try {
      final res = await Process.run(
        'osascript',
        <String>['-l', 'JavaScript', '-e', script, targetPath],
      );
      if (res.exitCode == 0 &&
          (res.stdout?.toString().trim() == 'OK') &&
          File(targetPath).existsSync() &&
          File(targetPath).lengthSync() > 0) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// 将图片文件写入系统剪贴板（兼容 macOS / Windows / Linux；macOS 同时写入位图与文件引用）。
  static Future<bool> copyImageFileToClipboard(String filePath) async {
    if (filePath.isEmpty || !File(filePath).existsSync()) return false;
    if (Platform.isMacOS) {
      const script = r'''
function run(argv) {
  ObjC.import("AppKit");
  ObjC.import("Foundation");
  var imgPath = argv[0];
  var img = $.NSImage.alloc.initWithContentsOfFile($(imgPath));
  if (!img || img.isNil()) return "FAIL";
  var pb = $.NSPasteboard.generalPasteboard;
  pb.clearContents;
  var ok = pb.writeObjects($.NSArray.arrayWithObject(img));
  return ok ? "OK" : "FAIL";
}
''';
      try {
        final res = await Process.run(
          'osascript',
          <String>['-l', 'JavaScript', '-e', script, filePath],
        );
        if (res.exitCode == 0 && res.stdout?.toString().trim() == 'OK') {
          return true;
        }
      } catch (_) {}
    }
    if (Platform.isWindows) {
      try {
        final escaped = filePath.replaceAll("'", "''");
        final res = await Process.run(
          'powershell',
          <String>[
            '-NoProfile',
            '-STA',
            '-Command',
            "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; \$img=[System.Drawing.Image]::FromFile('$escaped'); [System.Windows.Forms.Clipboard]::SetImage(\$img); \$img.Dispose()",
          ],
        );
        if (res.exitCode == 0) return true;
      } catch (_) {}
    }
    try {
      await Pasteboard.writeFiles(<String>[filePath]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 跨平台原生区域截图并保存到指定目录。
  static Future<String?> captureInteractiveScreenshot(String saveDir) async {
    Directory(saveDir).createSync(recursive: true);
    final target = uniqueFilePath(p.join(saveDir, makeScreenshotFileName()));
    try {
      if (Platform.isMacOS) {
        final res = await Process.run('screencapture', <String>['-i', '-r', target]);
        if (res.exitCode == 0 && File(target).existsSync() && File(target).lengthSync() > 0) {
          return target;
        }
        return null;
      }
      if (Platform.isLinux) {
        // 依次尝试常见 Linux 截图工具
        for (final cmd in <List<String>>[
          <String>['gnome-screenshot', '-a', '-f', target],
          <String>['xfce4-screenshooter', '-r', '-s', target],
          <String>['scrot', '-s', target],
        ]) {
          try {
            final res = await Process.run(cmd.first, cmd.sublist(1));
            if (res.exitCode == 0 && File(target).existsSync()) return target;
          } catch (_) {}
        }
        return null;
      }
      if (Platform.isWindows) {
        // Windows 调起系统截图工具后读取剪贴板图片落盘
        await Process.run('explorer', <String>['ms-screenclip:']);
        await Future<void>.delayed(const Duration(seconds: 3));
        final bytes = await Pasteboard.image;
        if (bytes != null && bytes.isNotEmpty) {
          await File(target).writeAsBytes(bytes, flush: true);
          return target;
        }
        return null;
      }
    } catch (_) {}
    return null;
  }

  static String makeScreenshotFileName({String prefix = 'screenshot'}) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '$prefix-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}.png';
  }

  /// 初始化并同步开机自启状态（macOS / Windows / Linux 通用）。
  static Future<void> setupLaunchAtStartup({required bool enabled}) async {
    try {
      launchAtStartup.setup(
        appName: 'LanDrop',
        appPath: Platform.resolvedExecutable,
      );
      if (enabled) {
        await launchAtStartup.enable();
      } else {
        await launchAtStartup.disable();
      }
    } catch (_) {
      // 开发态或无权限环境下忽略异常，不阻塞应用启动
    }
  }

  /// 注册/更新全局截图快捷键（默认 Cmd/Ctrl + Shift + X）。
  static Future<void> configureScreenshotHotKey({
    required bool enabled,
    required VoidCallback onTriggered,
  }) async {
    try {
      if (_registeredScreenshotHotKey != null) {
        await hotKeyManager.unregister(_registeredScreenshotHotKey!);
        _registeredScreenshotHotKey = null;
      }
      if (!enabled) return;

      final hotKey = HotKey(
        key: PhysicalKeyboardKey.keyX,
        modifiers: <HotKeyModifier>[
          Platform.isMacOS ? HotKeyModifier.meta : HotKeyModifier.control,
          HotKeyModifier.shift,
        ],
        scope: HotKeyScope.system,
      );
      await hotKeyManager.register(
        hotKey,
        keyDownHandler: (_) => onTriggered(),
      );
      _registeredScreenshotHotKey = hotKey;
    } catch (_) {}
  }

  /// 初始化窗口管理器（最小尺寸 920x620，macOS 采用透明一体化标题栏保留红黄绿按钮）。
  static Future<void> initWindow() async {
    await windowManager.ensureInitialized();
    final options = WindowOptions(
      size: const Size(1120, 760),
      minimumSize: const Size(920, 620),
      center: true,
      title: 'LanDrop',
      titleBarStyle:
          Platform.isMacOS ? TitleBarStyle.hidden : TitleBarStyle.normal,
      windowButtonVisibility: true,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setPreventClose(true);
      await windowManager.show();
      await windowManager.focus();
    });
  }

  /// 同步原生窗口外观亮度（让窗口标题栏/控制按钮与 App 内浅色/深色主题保持一致）。
  static Future<void> syncWindowBrightness(Brightness brightness) async {
    try {
      await windowManager.setBrightness(brightness);
    } catch (_) {}
  }

  /// 初始化系统托盘图标与右键菜单（macOS / Windows / Linux 通用）。
  /// 注意：Windows 原生 Win32 托盘必须使用 .ico 格式，传入 .png 会静默加载失败。
  static Future<void> initTray() async {
    try {
      final iconPath = Platform.isWindows
          ? 'assets/tray.ico'
          : (Platform.isMacOS ? 'assets/trayTemplate.png' : 'assets/tray.png');
      await trayManager.setIcon(iconPath, isTemplate: Platform.isMacOS);
      if (Platform.isWindows) {
        await trayManager.setToolTip('LanDrop');
      }
      await updateTrayMenu(
        showLabel: '显示 LanDrop',
        screenshotLabel: '快捷截图到本机',
        quitLabel: '退出 LanDrop',
      );
    } catch (_) {}
  }

  /// 动态刷新系统托盘右键菜单文案（用于实时切换语言）。
  static Future<void> updateTrayMenu({
    required String showLabel,
    required String screenshotLabel,
    required String quitLabel,
  }) async {
    try {
      await trayManager.setContextMenu(
        Menu(
          items: <MenuItem>[
            MenuItem(key: 'show', label: showLabel),
            MenuItem(key: 'screenshot', label: screenshotLabel),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: quitLabel),
          ],
        ),
      );
    } catch (_) {}
  }

  static Future<void> showAndFocusWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  static Future<void> hideWindow() async {
    await windowManager.hide();
  }

  static Future<void> quitApp() async {
    try {
      await hotKeyManager.unregisterAll();
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.close();
    exit(0);
  }
}
