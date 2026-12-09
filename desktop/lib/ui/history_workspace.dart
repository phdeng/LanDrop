import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/desktop/desktop_integration.dart';
import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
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
  static const List<({String key, String label})> _tabs =
      <({String key, String label})>[
    (key: 'texts', label: '消息'),
    (key: 'files', label: '文件'),
    (key: 'images', label: '截图 / 图片'),
  ];

  int _tabIndex = 2;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  String get _tabKey => _tabs[_tabIndex].key;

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
                    _selectionMode ? '已选 ${_selectedIds.length} 项' : '历史记录',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '消息 ${messages.length} · 文件 ${docs.length} · 图片 ${images.length}',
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
                        ? '取消全选'
                        : '全选',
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
                  label: Text('删除所选 (${_selectedIds.length})'),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _selectionMode = false;
                    _selectedIds.clear();
                  }),
                  child: const Text('完成'),
                ),
              ] else ...<Widget>[
                SizedBox(
                  width: 300,
                  child: LiquidSegmentedControl(
                    labels: _tabs.map((t) => t.label).toList(),
                    selectedIndex: _tabIndex,
                    onChanged: _switchTab,
                  ),
                ),
                const SizedBox(width: 10),
                CircleActionButton(
                  icon: Icons.check_box_outlined,
                  tooltip: '多选批量删除',
                  onPressed: currentIds.isEmpty
                      ? null
                      : () => setState(() => _selectionMode = true),
                ),
                const SizedBox(width: 6),
                CircleActionButton(
                  icon: isGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  tooltip: isGrid ? '切换列表视图' : '切换网格视图',
                  onPressed: () => controller.toggleHistoryViewMode(_tabKey),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: currentIds.isEmpty
                      ? null
                      : () => controller.clearCurrentHistory(_tabKey),
                  child: const Text('清空当前'),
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
      return const Center(child: Text('还没有文本消息记录'));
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
    final selected = _selectedIds.contains(msg.id);
    final dirLabel = msg.direction == 'self'
        ? '本机保存'
        : (msg.direction == 'sent' ? '发给 ${msg.peerName}' : '来自 ${msg.peerName}');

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
                  tooltip: '转发到其他设备',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.forward_to_inbox_rounded, size: 17),
                  onPressed: () => _forwardText(context, msg.text),
                ),
                IconButton(
                  tooltip: '复制',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: msg.text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制到剪贴板')),
                    );
                  },
                ),
                IconButton(
                  tooltip: '删除',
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
    if (items.isEmpty) return const Center(child: Text('还没有文件记录'));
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
    final selected = _selectedIds.contains(item.id);
    final dirLabel = item.direction == 'self'
        ? '本机'
        : (item.direction == 'sent' ? '发给 ${item.peerName}' : '来自 ${item.peerName}');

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
              tooltip: '打开文件',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              onPressed: () => DesktopIntegration.openPath(item.filePath),
            ),
            IconButton(
              tooltip: '转发',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.forward_to_inbox_rounded, size: 18),
              onPressed: () => _forwardFile(context, item),
            ),
            IconButton(
              tooltip: '删除',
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
    if (items.isEmpty) return const Center(child: Text('还没有图片或截图记录'));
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
                                tooltip: '转发',
                                onTap: () => _forwardFile(ctx, item),
                              ),
                              const SizedBox(width: 4),
                              _MiniOverlayBtn(
                                icon: Icons.delete_outline_rounded,
                                tooltip: '删除',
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
                              content: Text(ok ? '已复制图片到剪贴板' : '复制失败'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制图片'),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _forwardFile(context, item);
                      },
                      icon: const Icon(Icons.forward_to_inbox_rounded, size: 16),
                      label: const Text('转发'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          DesktopIntegration.openPath(item.filePath),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('系统打开'),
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
    final peers = widget.controller.remotePeers;
    if (peers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有其他局域网设备在线')),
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
    final peer = await _pickForwardPeer(context, '转发 ${item.fileName}');
    if (peer == null) return;
    final err = await widget.controller.sendPaths(peer, <String>[item.filePath]);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? '已转发至 ${peer.name}')),
    );
  }

  Future<void> _forwardText(BuildContext context, String text) async {
    final peer = await _pickForwardPeer(context, '转发文本');
    if (peer == null) return;
    final err = await widget.controller.sendText(peer, text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? '已转发文本至 ${peer.name}')),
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
