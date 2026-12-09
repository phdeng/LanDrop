import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/desktop/desktop_integration.dart';
import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 右侧「历史记录」大工作区（消息 / 文件 / 截图三分类，支持视图切换、大图预览、复制图片、转发、打开、单删与批量删除）。
class HistoryWorkspace extends StatefulWidget {
  const HistoryWorkspace({
    super.key,
    required this.controller,
    required this.tabIndex,
    this.onSelectionModeChanged,
  });

  final DesktopController controller;
  final int tabIndex; // 0: 消息, 1: 文件, 2: 图片
  final ValueChanged<bool>? onSelectionModeChanged;

  @override
  State<HistoryWorkspace> createState() => HistoryWorkspaceState();
}

class HistoryWorkspaceState extends State<HistoryWorkspace> {
  static const List<String> _tabKeys = <String>['texts', 'files', 'images'];

  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  String get _tabKey => _tabKeys[widget.tabIndex.clamp(0, 2)];

  void enterSelectionMode() {
    if (_selectionMode) return;
    setState(() => _selectionMode = true);
    widget.onSelectionModeChanged?.call(true);
  }

  void exitSelectionMode() {
    if (!_selectionMode && _selectedIds.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
    widget.onSelectionModeChanged?.call(false);
  }

  void toggleSelectAll() {
    final ids = _currentTabIds();
    setState(() {
      if (_selectedIds.length >= ids.length && ids.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(ids);
      }
    });
  }

  Future<void> deleteSelected(BuildContext context) async {
    if (_selectedIds.isEmpty) return;
    await _deleteIds(context, Set<String>.from(_selectedIds));
  }

  List<String> _currentTabIds() {
    final c = widget.controller;
    return switch (_tabKey) {
      'texts' => c.messages.map((e) => e.id).toList(),
      'files' => c.fileHistory.where((f) => !f.isImage).map((e) => e.id).toList(),
      _ => c.fileHistory.where((f) => f.isImage).map((e) => e.id).toList(),
    };
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final messages = controller.messages;
    final allFiles = controller.fileHistory;
    final docs = allFiles.where((f) => !f.isImage).toList();
    final images = allFiles.where((f) => f.isImage).toList();
    final isGrid = controller.isHistoryGridMode(_tabKey);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
      child: switch (widget.tabIndex) {
        0 => _buildMessagesView(context, messages, isGrid),
        1 => _buildFilesView(context, docs, isGrid),
        _ => _buildImagesView(context, images, isGrid),
      },
    );
  }

  Widget _buildMessagesView(
    BuildContext context,
    List<TextMessageRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(context.s.t('还没有文本消息记录', '還沒有文字訊息記錄', 'No text messages yet')),
      );
    }
    if (isGrid) {
      return GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.25,
        ),
        itemCount: items.length,
        itemBuilder: (ctx, i) => _buildMessageCard(ctx, items[i], compact: true),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (ctx, i) => _buildMessageCard(ctx, items[i], compact: false),
    );
  }

  Widget _buildMessageCard(
    BuildContext context,
    TextMessageRecord msg, {
    required bool compact,
  }) {
    final s = context.s;
    final selected = _selectedIds.contains(msg.id);
    final dirLabel = msg.direction == 'self'
        ? s.t('本机保存', '本機儲存', 'Saved Locally')
        : (msg.direction == 'sent'
            ? s.t('发给 ${msg.peerName}', '傳給 ${msg.peerName}', 'To ${msg.peerName}')
            : s.t('来自 ${msg.peerName}', '來自 ${msg.peerName}', 'From ${msg.peerName}'));

    return SurfaceCard(
      margin: compact ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      borderColor: _selectionMode && selected ? AppTheme.primaryBlue : null,
      borderWidth: _selectionMode && selected ? 2 : 1,
      onTap: _selectionMode ? () => _toggleSelected(msg.id) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                dirLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryBlue,
                ),
              ),
              const Spacer(),
              if (_selectionMode)
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: selected
                      ? AppTheme.primaryBlue
                      : AppTheme.mutedText(context),
                )
              else ...<Widget>[
                IconButton(
                  tooltip: s.t('转发到其他设备', '轉發到其他裝置', 'Forward to Device'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.forward_to_inbox_rounded, size: 17),
                  onPressed: () => _forwardText(context, msg.text),
                ),
                IconButton(
                  tooltip: s.copy,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: msg.text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t('已复制到剪贴板', '已複製到剪貼簿', 'Copied to clipboard'),
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: s.delete,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  onPressed: () => _deleteIds(context, <String>{msg.id}),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (compact)
            Expanded(
              child: Text(
                msg.text,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
            )
          else
            SelectableText(
              msg.text,
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
        ],
      ),
    );
  }

  Widget _buildFilesView(
    BuildContext context,
    List<FileHistoryRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(context.s.t('还没有文件记录', '還沒有檔案記錄', 'No files yet')),
      );
    }
    if (isGrid) {
      return GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.4,
        ),
        itemCount: items.length,
        itemBuilder: (ctx, i) => _buildFileCard(ctx, items[i], compact: true),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (ctx, i) => _buildFileCard(ctx, items[i], compact: false),
    );
  }

  Widget _buildFileCard(
    BuildContext context,
    FileHistoryRecord item, {
    required bool compact,
  }) {
    final s = context.s;
    final selected = _selectedIds.contains(item.id);
    final dirLabel = item.direction == 'self'
        ? s.localDevice
        : (item.direction == 'sent'
            ? s.t('发给 ${item.peerName}', '傳給 ${item.peerName}', 'To ${item.peerName}')
            : s.t('来自 ${item.peerName}', '來自 ${item.peerName}', 'From ${item.peerName}'));

    return SurfaceCard(
      margin: compact ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 16,
      borderColor: _selectionMode && selected ? AppTheme.primaryBlue : null,
      borderWidth: _selectionMode && selected ? 2 : 1,
      onTap: _selectionMode
          ? () => _toggleSelected(item.id)
          : () => DesktopIntegration.openPath(item.filePath),
      child: Row(
        children: <Widget>[
          if (_selectionMode) ...<Widget>[
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected
                  ? AppTheme.primaryBlue
                  : AppTheme.mutedText(context),
            ),
            const SizedBox(width: 10),
          ],
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.primaryBlue.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.insert_drive_file_rounded,
              color: AppTheme.primaryBlue,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$dirLabel · ${formatBytes(item.size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
          if (!_selectionMode) ...<Widget>[
            IconButton(
              tooltip: s.t('打开文件', '開啟檔案', 'Open File'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              onPressed: () => DesktopIntegration.openPath(item.filePath),
            ),
            IconButton(
              tooltip: s.forward,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.forward_to_inbox_rounded, size: 18),
              onPressed: () => _forwardFile(context, item),
            ),
            IconButton(
              tooltip: s.delete,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              onPressed: () => _deleteIds(context, <String>{item.id}),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildImagesView(
    BuildContext context,
    List<FileHistoryRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return Center(
        child: Text(context.s.t('还没有图片或截图记录', '還沒有圖片或截圖記錄', 'No images or screenshots yet')),
      );
    }
    if (!isGrid) {
      return ListView.builder(
        itemCount: items.length,
        itemBuilder: (ctx, i) => _buildFileCard(ctx, items[i], compact: false),
      );
    }

    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final item = items[i];
        final file = item.filePath.isNotEmpty ? File(item.filePath) : null;
        final exists = file != null && file.existsSync();
        final selected = _selectedIds.contains(item.id);
        return _PhotosImageTile(
          item: item,
          file: file,
          exists: exists,
          selectionMode: _selectionMode,
          selected: selected,
          onTap: _selectionMode
              ? () => _toggleSelected(item.id)
              : () => _showImagePreviewDialog(ctx, item, exists),
          onForward: () => _forwardFile(ctx, item),
          onDelete: () => _deleteIds(ctx, <String>{item.id}),
        );
      },
    );
  }

  Future<void> _showImagePreviewDialog(
    BuildContext context,
    FileHistoryRecord item,
    bool exists,
  ) async {
    if (!exists) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        child: SizedBox(
          width: 780,
          height: 580,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${item.fileName} · ${formatBytes(item.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final ok =
                            await DesktopIntegration.copyImageFileToClipboard(
                          item.filePath,
                        );
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? ctx.s.t('已复制图片到剪贴板', '已複製圖片到剪貼簿', 'Image copied to clipboard')
                                    : ctx.s.t('复制失败', '複製失敗', 'Copy failed'),
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(ctx.s.t('复制图片', '複製圖片', 'Copy Image')),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _forwardFile(context, item);
                      },
                      icon: const Icon(Icons.forward_to_inbox_rounded, size: 16),
                      label: Text(ctx.s.forward),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          DesktopIntegration.openPath(item.filePath),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(ctx.s.t('系统打开', '系統開啟', 'Open in OS')),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 5,
                  child: Center(
                    child: Image.file(File(item.filePath), fit: BoxFit.contain),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteIds(BuildContext context, Set<String> ids) async {
    if (_tabKey == 'texts') {
      await widget.controller.deleteMessages(ids);
    } else {
      await widget.controller.deleteFileHistory(ids);
    }
    if (mounted) {
      setState(() {
        _selectedIds.removeAll(ids);
        if (_selectedIds.isEmpty) {
          _selectionMode = false;
          widget.onSelectionModeChanged?.call(false);
        }
      });
    }
  }

  Future<PeerDevice?> _pickForwardPeer(BuildContext context, String title) async {
    final s = context.s;
    final peers = widget.controller.remotePeers;
    if (peers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('当前没有其他局域网设备在线', '目前沒有其他區域網路裝置在線', 'No other LAN devices online'),
          ),
        ),
      );
      return null;
    }
    return showDialog<PeerDevice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 340,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: peers.length,
            itemBuilder: (_, i) {
              final peer = peers[i];
              return ListTile(
                title: Text(peer.name),
                subtitle: Text('${peer.platformLabel} · ${peer.host}'),
                onTap: () => Navigator.of(ctx).pop(peer),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _forwardFile(BuildContext context, FileHistoryRecord item) async {
    final s = context.s;
    final peer = await _pickForwardPeer(
      context,
      s.t('转发 ${item.fileName}', '轉發 ${item.fileName}', 'Forward ${item.fileName}'),
    );
    if (peer == null) return;
    final err = await widget.controller.sendPaths(peer, <String>[item.filePath]);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('已转发至 ${peer.name}', '已轉發至 ${peer.name}', 'Forwarded to ${peer.name}'),
        ),
      ),
    );
  }

  Future<void> _forwardText(BuildContext context, String text) async {
    final s = context.s;
    final peer = await _pickForwardPeer(
      context,
      s.t('转发文本', '轉發文字', 'Forward Text'),
    );
    if (peer == null) return;
    final err = await widget.controller.sendText(peer, text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('已转发文本至 ${peer.name}', '已轉發文字至 ${peer.name}', 'Text forwarded to ${peer.name}'),
        ),
      ),
    );
  }
}

class _PhotosImageTile extends StatefulWidget {
  const _PhotosImageTile({
    required this.item,
    required this.file,
    required this.exists,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onForward,
    required this.onDelete,
  });

  final FileHistoryRecord item;
  final File? file;
  final bool exists;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onForward;
  final VoidCallback onDelete;

  @override
  State<_PhotosImageTile> createState() => _PhotosImageTileState();
}

class _PhotosImageTileState extends State<_PhotosImageTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accent(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.recessedBg(context),
            borderRadius: BorderRadius.circular(10),
            border: widget.selectionMode && widget.selected
                ? Border.all(color: accent, width: 2.5)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(
              widget.selectionMode && widget.selected ? 7.5 : 10,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (widget.exists && widget.file != null)
                  Image.file(widget.file!, fit: BoxFit.cover, cacheWidth: 420)
                else
                  Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: 28,
                      color: AppTheme.tertiaryText(context),
                    ),
                  ),
                if (widget.selectionMode)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Icon(
                      widget.selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: widget.selected ? accent : Colors.white,
                    ),
                  )
                else if (_hovering) ...<Widget>[
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _MiniOverlayBtn(
                          icon: Icons.forward_to_inbox_rounded,
                          tooltip: context.s.forward,
                          onTap: widget.onForward,
                        ),
                        const SizedBox(width: 5),
                        _MiniOverlayBtn(
                          icon: Icons.delete_outline_rounded,
                          tooltip: context.s.delete,
                          onTap: widget.onDelete,
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          widget.item.peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniOverlayBtn extends StatelessWidget {
  const _MiniOverlayBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 14, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
