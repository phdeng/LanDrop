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
  const HistoryWorkspace({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<HistoryWorkspace> createState() => _HistoryWorkspaceState();
}

class _HistoryWorkspaceState extends State<HistoryWorkspace> {
  static const List<String> _tabKeys = <String>['texts', 'files', 'images'];

  int _tabIndex = 2;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  String get _tabKey => _tabKeys[_tabIndex];

  void _switchTab(int index) {
    if (_tabIndex == index) return;
    setState(() {
      _tabIndex = index;
      _selectionMode = false;
      _selectedIds.clear();
    });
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
    final s = context.s;
    final controller = widget.controller;
    final messages = controller.messages;
    final allFiles = controller.fileHistory;
    final docs = allFiles.where((f) => !f.isImage).toList();
    final images = allFiles.where((f) => f.isImage).toList();
    final isGrid = controller.isHistoryGridMode(_tabKey);

    final currentIds = switch (_tabKey) {
      'texts' => messages.map((e) => e.id).toList(),
      'files' => docs.map((e) => e.id).toList(),
      _ => images.map((e) => e.id).toList(),
    };

    return LiquidGlass(
      borderRadius: 24,
      blurSigma: 20,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _selectionMode
                        ? s.t('已选 ${_selectedIds.length} 项', '已選 ${_selectedIds.length} 項', '${_selectedIds.length} Selected')
                        : s.t('历史记录', '歷史記錄', 'History'),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    s.t(
                      '消息 ${messages.length} · 文件 ${docs.length} · 图片 ${images.length}',
                      '訊息 ${messages.length} · 檔案 ${docs.length} · 圖片 ${images.length}',
                      'Messages ${messages.length} · Files ${docs.length} · Images ${images.length}',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              if (_selectionMode) ...<Widget>[
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length >= currentIds.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                          ..clear()
                          ..addAll(currentIds);
                      }
                    });
                  },
                  child: Text(
                    _selectedIds.length >= currentIds.length &&
                            currentIds.isNotEmpty
                        ? s.t('取消全选', '取消全選', 'Deselect All')
                        : s.t('全选', '全選', 'Select All'),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  onPressed: _selectedIds.isEmpty
                      ? null
                      : () => _deleteIds(context, Set<String>.from(_selectedIds)),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(
                    s.t('删除所选 (${_selectedIds.length})', '刪除所選 (${_selectedIds.length})', 'Delete (${_selectedIds.length})'),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _selectionMode = false;
                    _selectedIds.clear();
                  }),
                  child: Text(s.t('完成', '完成', 'Done')),
                ),
              ] else ...<Widget>[
                SizedBox(
                  width: 300,
                  child: LiquidSegmentedControl(
                    labels: <String>[
                      s.t('消息', '訊息', 'Text'),
                      s.t('文件', '檔案', 'Files'),
                      s.t('截图 / 图片', '截圖 / 圖片', 'Images'),
                    ],
                    selectedIndex: _tabIndex,
                    onChanged: _switchTab,
                  ),
                ),
                const SizedBox(width: 10),
                CircleActionButton(
                  icon: Icons.check_box_outlined,
                  tooltip: s.t('多选批量删除', '多選批次刪除', 'Batch Delete'),
                  onPressed: currentIds.isEmpty
                      ? null
                      : () => setState(() => _selectionMode = true),
                ),
                const SizedBox(width: 6),
                CircleActionButton(
                  icon: isGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  tooltip: isGrid
                      ? s.t('切换列表视图', '切換清單檢視', 'Switch to List')
                      : s.t('切换网格视图', '切換網格檢視', 'Switch to Grid'),
                  onPressed: () => controller.toggleHistoryViewMode(_tabKey),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: currentIds.isEmpty
                      ? null
                      : () => controller.clearCurrentHistory(_tabKey),
                  child: Text(s.t('清空当前', '清空目前', 'Clear Tab')),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: switch (_tabIndex) {
              0 => _buildMessagesView(context, messages, isGrid),
              1 => _buildFilesView(context, docs, isGrid),
              _ => _buildImagesView(context, images, isGrid),
            },
          ),
        ],
      ),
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

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: _selectionMode && selected
                ? Border.all(color: AppTheme.primaryBlue, width: 3)
                : Border.all(color: AppTheme.borderColor(ctx)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: _selectionMode
                  ? () => _toggleSelected(item.id)
                  : () => _showImagePreviewDialog(ctx, item, exists),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (exists)
                    Image.file(file, fit: BoxFit.cover, cacheWidth: 420)
                  else
                    const Center(
                      child: Icon(Icons.broken_image_outlined, size: 32),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: _selectionMode
                        ? Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: selected ? AppTheme.primaryBlue : Colors.white,
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _MiniOverlayBtn(
                                icon: Icons.forward_to_inbox_rounded,
                                tooltip: ctx.s.forward,
                                onTap: () => _forwardFile(ctx, item),
                              ),
                              const SizedBox(width: 4),
                              _MiniOverlayBtn(
                                icon: Icons.delete_outline_rounded,
                                tooltip: ctx.s.delete,
                                onTap: () =>
                                    _deleteIds(ctx, <String>{item.id}),
                              ),
                            ],
                          ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Colors.transparent, Colors.black87],
                        ),
                      ),
                      child: Text(
                        item.peerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
        if (_selectedIds.isEmpty) _selectionMode = false;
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
