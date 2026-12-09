import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/desktop/desktop_integration.dart';
import '../core/protocol/path_expander.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 右侧「发送」大工作区（1:1 覆蓋 Electron 图片/截图、文本、文件/文件夹发送 + 拖拽 + Cmd/Ctrl+V 粘贴截图）。
class SendWorkspace extends StatefulWidget {
  const SendWorkspace({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<SendWorkspace> createState() => SendWorkspaceState();
}

class SendWorkspaceState extends State<SendWorkspace> {
  int _modeIndex = 0; // 0: 图片/截图, 1: 文本, 2: 文件/文件夹
  bool _dragging = false;

  final List<String> _imagePaths = <String>[];
  int _activeImageIdx = 0;
  final List<String> _filePaths = <String>[];
  final TextEditingController _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// 供外部 Cmd/Ctrl+V 快捷键触发：尝试读取剪贴板图片并切到图片发送区。
  Future<void> handleClipboardPasteShortcut() async {
    if (_modeIndex == 1) return; // 文本模式让输入框原生处理粘贴
    final imgPath = await DesktopIntegration.readClipboardImageToTemp();
    if (imgPath != null && mounted) {
      setState(() {
        _modeIndex = 0;
        _imagePaths.add(imgPath);
        _activeImageIdx = _imagePaths.length - 1;
      });
    }
  }

  Future<void> _pasteScreenshot() async {
    final imgPath = await DesktopIntegration.readClipboardImageToTemp();
    if (!mounted) return;
    if (imgPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s.t(
              '剪贴板里没有检测到图片或截图',
              '剪貼簿裡沒有偵測到圖片或截圖',
              'No image or screenshot found in clipboard',
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      _imagePaths.add(imgPath);
      _activeImageIdx = _imagePaths.length - 1;
    });
  }

  Future<void> _pickImages() async {
    final res = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.image,
    );
    if (res == null || !mounted) return;
    final picked = res.paths.whereType<String>().toList();
    if (picked.isEmpty) return;
    setState(() {
      _imagePaths.addAll(picked);
      _activeImageIdx = _imagePaths.length - 1;
    });
  }

  Future<void> _pickFiles() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null || !mounted) return;
    final picked = res.paths.whereType<String>().toList();
    if (picked.isEmpty) return;
    setState(() => _filePaths.addAll(picked));
  }

  Future<void> _pickFolder() async {
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null || dir.isEmpty || !mounted) return;
    setState(() => _filePaths.add(dir));
  }

  Future<void> _sendImages() async {
    if (_imagePaths.isEmpty) return;
    final peer = widget.controller.selectedPeer;
    final paths = List<String>.from(_imagePaths);
    setState(() {
      _imagePaths.clear();
      _activeImageIdx = 0;
    });
    final err = await widget.controller.sendPaths(peer, paths);
    if (!mounted) return;
    final s = context.s;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ??
              (peer.isLocal
                  ? s.t('图片已保存到本机接收目录', '圖片已儲存到本機接收目錄', 'Images saved to local folder')
                  : s.t('已发送至 ${peer.name}', '已傳送至 ${peer.name}', 'Sent to ${peer.name}')),
        ),
      ),
    );
  }

  Future<void> _sendFiles() async {
    if (_filePaths.isEmpty) return;
    final peer = widget.controller.selectedPeer;
    final paths = List<String>.from(_filePaths);
    setState(() => _filePaths.clear());
    final err = await widget.controller.sendPaths(peer, paths);
    if (!mounted) return;
    final s = context.s;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ??
              (peer.isLocal
                  ? s.t('文件已保存到本机接收目录', '檔案已儲存到本機接收目錄', 'Files saved to local folder')
                  : s.t('已发送至 ${peer.name}', '已傳送至 ${peer.name}', 'Sent to ${peer.name}')),
        ),
      ),
    );
  }

  Future<void> _sendText() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final peer = widget.controller.selectedPeer;
    final err = await widget.controller.sendText(peer, text);
    if (!mounted) return;
    if (err == null) {
      _textController.clear();
      setState(() {});
    }
    final s = context.s;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ??
              (peer.isLocal
                  ? s.t('文本已保存到本机历史', '文字已儲存到本機歷史', 'Text saved to local history')
                  : s.t('文本已发送至 ${peer.name}', '文字已傳送至 ${peer.name}', 'Text sent to ${peer.name}')),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final peer = widget.controller.selectedPeer;

    return LiquidGlass(
      borderRadius: 24,
      blurSigma: 20,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      peer.isLocal
                          ? s.t('保存到本机', '儲存到本機', 'Save to This Device')
                          : s.t('发送到 ${peer.name}', '傳送到 ${peer.name}', 'Send to ${peer.name}'),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      peer.isLocal
                          ? s.t('直接保存到本机接收目录，不经过网络', '直接儲存到本機接收目錄，不經過網路', 'Save directly to local folder without network transfer')
                          : '${peer.host}:${peer.port}'
                              '${peer.supportsLdx ? s.t(' · LDX 极速通道', ' · LDX 極速通道', ' · LDX Fast Stream') : s.t(' · HTTP 通道', ' · HTTP 通道', ' · HTTP')}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 280,
                child: LiquidSegmentedControl(
                  labels: <String>[
                    s.t('图片 / 截图', '圖片 / 截圖', 'Images'),
                    s.t('文本', '文字', 'Text'),
                    s.t('文件', '檔案', 'Files'),
                  ],
                  selectedIndex: _modeIndex,
                  onChanged: (i) => setState(() => _modeIndex = i),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: switch (_modeIndex) {
              0 => _buildImagePane(context),
              1 => _buildTextPane(context),
              _ => _buildFilePane(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildImagePane(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final activePath = _imagePaths.isNotEmpty
        ? _imagePaths[_activeImageIdx.clamp(0, _imagePaths.length - 1)]
        : null;

    return Column(
      children: <Widget>[
        Expanded(
          child: DropTarget(
            onDragEntered: (_) => setState(() => _dragging = true),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (detail) {
              setState(() => _dragging = false);
              final dropped = detail.files
                  .map((e) => e.path)
                  .where(isImageFileName)
                  .toList();
              if (dropped.isNotEmpty) {
                setState(() {
                  _imagePaths.addAll(dropped);
                  _activeImageIdx = _imagePaths.length - 1;
                });
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: double.infinity,
              decoration: BoxDecoration(
                color: _dragging
                    ? AppTheme.primaryBlue.withValues(alpha: 0.12)
                    : (isDark
                        ? const Color(0xFF0F172A).withValues(alpha: 0.55)
                        : const Color(0xFFF1F5F9).withValues(alpha: 0.65)),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _dragging
                      ? AppTheme.primaryBlue
                      : AppTheme.borderColor(context),
                  width: _dragging ? 2 : 1.2,
                ),
              ),
              child: activePath != null && File(activePath).existsSync()
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.file(
                          File(activePath),
                          fit: BoxFit.contain,
                        ),
                      ),
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.add_photo_alternate_rounded,
                              size: 28,
                              color: AppTheme.primaryBlue,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.s.t('粘贴截图或拖入图片', '貼上截圖或拖入圖片', 'Paste Screenshot or Drop Images'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.s.t(
                              '支持 Cmd/Ctrl+V 粘贴剪贴板截图，发送前可大图预览确认',
                              '支援 Cmd/Ctrl+V 貼上剪貼簿截圖，傳送前可大圖預覽確認',
                              'Press Cmd/Ctrl+V to paste from clipboard and preview before sending',
                            ),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.mutedText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
        if (_imagePaths.length > 1) ...<Widget>[
          const SizedBox(height: 10),
          SizedBox(
            height: 60,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _imagePaths.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final selected = i == _activeImageIdx;
                return GestureDetector(
                  onTap: () => setState(() => _activeImageIdx = i),
                  child: Container(
                    width: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? AppTheme.primaryBlue
                            : AppTheme.borderColor(context),
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(_imagePaths[i]),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Text(
              _imagePaths.isEmpty
                  ? context.s.t('未选择图片', '未選擇圖片', 'No images selected')
                  : context.s.t(
                      '已选择 ${_imagePaths.length} 张图片',
                      '已選擇 ${_imagePaths.length} 張圖片',
                      '${_imagePaths.length} image(s) selected',
                    ),
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.mutedText(context),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _imagePaths.isEmpty
                  ? null
                  : () => setState(() {
                        _imagePaths.clear();
                        _activeImageIdx = 0;
                      }),
              child: Text(context.s.clear),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => widget.controller.captureScreenshotToLocal(),
              icon: const Icon(Icons.crop_rounded, size: 17),
              label: Text(context.s.t('区域截图', '區域截圖', 'Capture')),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: _pasteScreenshot,
              child: Text(context.s.t('粘贴截图', '貼上截圖', 'Paste')),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: _pickImages,
              child: Text(context.s.t('选择图片', '選擇圖片', 'Choose')),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _imagePaths.isEmpty ? null : _sendImages,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(context.s.t('发送图片', '傳送圖片', 'Send Images')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTextPane(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Column(
      children: <Widget>[
        Expanded(
          child: TextField(
            controller: _textController,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: context.s.t(
                '输入或粘贴要发送的文本 / 代码片段 / 链接...',
                '輸入或貼上要傳送的文字 / 程式碼片段 / 連結...',
                'Type or paste text, code snippets, or links...',
              ),
              filled: true,
              fillColor: isDark
                  ? const Color(0xFF0F172A).withValues(alpha: 0.55)
                  : const Color(0xFFF1F5F9).withValues(alpha: 0.65),
              contentPadding: const EdgeInsets.all(16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: AppTheme.borderColor(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: AppTheme.borderColor(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide:
                    const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Text(
              context.s.t(
                '${_textController.text.length} 个字符',
                '${_textController.text.length} 個字元',
                '${_textController.text.length} chars',
              ),
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.mutedText(context),
              ),
            ),
            const Spacer(),
            OutlinedButton(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final text = data?.text;
                if (text != null && text.isNotEmpty) {
                  _textController.text = text;
                  setState(() {});
                }
              },
              child: Text(context.s.t('粘贴剪贴板', '貼上剪貼簿', 'Paste Clipboard')),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _textController.text.trim().isEmpty ? null : _sendText,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(context.s.t('发送文本', '傳送文字', 'Send Text')),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilePane(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Column(
      children: <Widget>[
        Expanded(
          child: DropTarget(
            onDragEntered: (_) => setState(() => _dragging = true),
            onDragExited: (_) => setState(() => _dragging = false),
            onDragDone: (detail) {
              setState(() => _dragging = false);
              final dropped = detail.files.map((e) => e.path).toList();
              if (dropped.isNotEmpty) {
                setState(() => _filePaths.addAll(dropped));
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _dragging
                    ? AppTheme.primaryBlue.withValues(alpha: 0.12)
                    : (isDark
                        ? const Color(0xFF0F172A).withValues(alpha: 0.55)
                        : const Color(0xFFF1F5F9).withValues(alpha: 0.65)),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _dragging
                      ? AppTheme.primaryBlue
                      : AppTheme.borderColor(context),
                  width: _dragging ? 2 : 1.2,
                ),
              ),
              child: _filePaths.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.drive_folder_upload_rounded,
                              size: 28,
                              color: AppTheme.primaryBlue,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.s.t('拖入任意文件或整个文件夹', '拖入任意檔案或整個資料夾', 'Drop Files or Folders Here'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.s.t(
                              '文件夹将自动递归传输并在对端完整还原目录结构',
                              '資料夾將自動遞迴傳輸並在對端完整還原目錄結構',
                              'Folders are transferred recursively with full directory structure preserved',
                            ),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.mutedText(context),
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      itemCount: _filePaths.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final path = _filePaths[idx];
                        final isDir = FileSystemEntity.isDirectorySync(path);
                        final sizeText = isDir
                            ? context.s.t('文件夹', '資料夾', 'Folder')
                            : (File(path).existsSync()
                                ? formatBytes(File(path).lengthSync())
                                : '—');
                        return SurfaceCard(
                          borderRadius: 14,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                isDir
                                    ? Icons.folder_rounded
                                    : Icons.insert_drive_file_rounded,
                                color: isDir
                                    ? const Color(0xFFF59E0B)
                                    : AppTheme.primaryBlue,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  p.basename(path),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Text(
                                sizeText,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.mutedText(context),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () =>
                                    setState(() => _filePaths.removeAt(idx)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Text(
              _filePaths.isEmpty
                  ? context.s.t('未选择文件', '未選擇檔案', 'No files selected')
                  : context.s.t(
                      '已选择 ${_filePaths.length} 个项目',
                      '已選擇 ${_filePaths.length} 個項目',
                      '${_filePaths.length} item(s) selected',
                    ),
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.mutedText(context),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _filePaths.isEmpty
                  ? null
                  : () => setState(() => _filePaths.clear()),
              child: Text(context.s.clear),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _pickFolder,
              icon: const Icon(Icons.create_new_folder_outlined, size: 17),
              label: Text(context.s.t('选择文件夹', '選擇資料夾', 'Folder')),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: _pickFiles,
              child: Text(context.s.t('选择文件', '選擇檔案', 'Files')),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _filePaths.isEmpty ? null : _sendFiles,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(context.s.t('发送文件', '傳送檔案', 'Send Files')),
            ),
          ],
        ),
      ],
    );
  }
}
