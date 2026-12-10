import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/desktop/desktop_integration.dart';
import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 桌面端「新消息（Inbox）」工作区：
/// 收到局域网对端发来的文本、图片或文件时自动切换展示：
/// - 文本：直接展示完整正文内容 + 复制 / 转发；
/// - 图片：直接展示缩略预览内容 + 复制图片 / 查看大图 / 转发；
/// - 文件：仅展示文件名、大小与本地保存路径 + 打开文件 / 定位目录 / 复制路径。
class InboxWorkspace extends StatefulWidget {
  const InboxWorkspace({
    super.key,
    required this.controller,
    required this.filterIndex,
  });

  final DesktopController controller;
  final int filterIndex; // 0: 全部, 1: 文本, 2: 图片, 3: 文件

  @override
  State<InboxWorkspace> createState() => InboxWorkspaceState();
}

class InboxWorkspaceState extends State<InboxWorkspace> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 新消息到达自动切入时平滑滚回顶部展示最新一条。
  void scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<IncomingFeedItem> _filteredItems() {
    final all = widget.controller.incomingFeed;
    return switch (widget.filterIndex) {
      1 => all.where((e) => e.type == IncomingItemType.text).toList(),
      2 => all.where((e) => e.type == IncomingItemType.image).toList(),
      3 => all.where((e) => e.type == IncomingItemType.file).toList(),
      _ => all,
    };
  }

  String _formatRelativeTime(BuildContext context, int tsMs) {
    final s = context.s;
    final diff = DateTime.now().millisecondsSinceEpoch - tsMs;
    if (diff < 60 * 1000) {
      return s.t('刚刚', '剛剛', 'Just now');
    }
    if (diff < 60 * 60 * 1000) {
      final mins = diff ~/ (60 * 1000);
      return s.t('$mins 分钟前', '$mins 分鐘前', '${mins}m ago');
    }
    if (diff < 24 * 60 * 60 * 1000) {
      final hours = diff ~/ (60 * 60 * 1000);
      return s.t('$hours 小时前', '$hours 小時前', '${hours}h ago');
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(tsMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  void _showSnack(BuildContext context, String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<PeerDevice?> _pickForwardPeer(
    BuildContext context,
    String title,
  ) async {
    final s = context.s;
    final peers = widget.controller.remotePeers;
    if (peers.isEmpty) {
      _showSnack(
        context,
        s.t('当前没有其他局域网设备在线', '目前沒有其他區域網路裝置在線', 'No other LAN devices online'),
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

  Future<void> _forwardText(BuildContext context, String text) async {
    final s = context.s;
    final peer = await _pickForwardPeer(
      context,
      s.t('转发文本', '轉發文字', 'Forward Text'),
    );
    if (peer == null) return;
    final err = await widget.controller.sendText(peer, text);
    if (!context.mounted) return;
    _showSnack(
      context,
      err ?? s.t('已转发文本至 ${peer.name}', '已轉發文字至 ${peer.name}', 'Text forwarded to ${peer.name}'),
    );
  }

  Future<void> _forwardFile(
    BuildContext context,
    IncomingFeedItem item,
  ) async {
    final s = context.s;
    if (item.filePath.isEmpty || !await File(item.filePath).exists()) {
      if (context.mounted) {
        _showSnack(
          context,
          s.t('本地原文件不存在，无法转发', '本機原檔不存在，無法轉發', 'Original local file not found'),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final peer = await _pickForwardPeer(
      context,
      s.t('转发 ${item.fileName}', '轉發 ${item.fileName}', 'Forward ${item.fileName}'),
    );
    if (peer == null) return;
    final err = await widget.controller.sendPaths(peer, <String>[item.filePath]);
    if (!context.mounted) return;
    _showSnack(
      context,
      err ?? s.t('已转发至 ${peer.name}', '已轉發至 ${peer.name}', 'Forwarded to ${peer.name}'),
    );
  }

  Future<void> _copyImage(BuildContext context, IncomingFeedItem item) async {
    final ok = await DesktopIntegration.copyImageFileToClipboard(item.filePath);
    if (!context.mounted) return;
    final s = context.s;
    _showSnack(
      context,
      ok
          ? s.t('已复制图片到剪贴板', '已複製圖片到剪貼簿', 'Image copied to clipboard')
          : s.t('复制失败（本地原文件不存在）', '複製失敗（本機原檔不存在）', 'Copy failed (file not found)'),
    );
  }

  Future<void> _showImagePreview(
    BuildContext context,
    IncomingFeedItem item,
  ) async {
    if (item.filePath.isEmpty || !await File(item.filePath).exists()) {
      if (context.mounted) {
        _showSnack(
          context,
          context.s.t('本地原图片不存在', '本機原圖片不存在', 'Original image not found'),
        );
      }
      return;
    }
    if (!context.mounted) return;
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
                      onPressed: () => _copyImage(ctx, item),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(ctx.s.t('复制图片', '複製圖片', 'Copy Image')),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          DesktopIntegration.revealInFolder(item.filePath),
                      icon: const Icon(Icons.folder_open_rounded, size: 16),
                      label: Text(ctx.s.t('定位目录', '定位目錄', 'Reveal')),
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
                    child: Image.file(
                      File(item.filePath),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredItems();
    final s = context.s;

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.inbox_outlined,
              size: 40,
              color: AppTheme.tertiaryText(context),
            ),
            const SizedBox(height: 10),
            Text(
              s.t('暂无收到的新消息', '暫無收到的新訊息', 'No Incoming Messages Yet'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              s.t(
                '其他设备发来的文本、图片和文件将自动展示在这里。',
                '其他裝置傳來的文字、圖片和檔案將自動顯示在這裡。',
                'Incoming texts, images, and files from LAN devices appear here automatically.',
              ),
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.mutedText(context),
              ),
            ),
          ],
        ),
      );
    }

    return SelectionArea(
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (ctx, idx) {
          final item = items[idx];
          final unread = widget.controller.isIncomingUnread(item);
          return RepaintBoundary(
            child: _buildItemCard(ctx, item, unread: unread),
          );
        },
      ),
    );
  }

  Widget _buildItemCard(
    BuildContext context,
    IncomingFeedItem item, {
    required bool unread,
  }) {
    final s = context.s;
    final accent = AppTheme.accent(context);
    final relTime = _formatRelativeTime(context, item.timestampMs);

    final Widget headerActions = switch (item.type) {
      IncomingItemType.text => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _CompactActionBtn(
              label: s.copy,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: item.text));
                _showSnack(
                  context,
                  s.t('已复制到剪贴板', '已複製到剪貼簿', 'Copied to clipboard'),
                );
              },
            ),
            const SizedBox(width: 6),
            _CompactActionBtn(
              label: s.forward,
              onPressed: () => _forwardText(context, item.text),
            ),
          ],
        ),
      IncomingItemType.image => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _CompactActionBtn(
              label: s.t('复制图片', '複製圖片', 'Copy Image'),
              onPressed: () => _copyImage(context, item),
            ),
            const SizedBox(width: 6),
            _CompactActionBtn(
              label: s.t('查看大图', '檢視大圖', 'Preview'),
              onPressed: () => _showImagePreview(context, item),
            ),
            const SizedBox(width: 6),
            _CompactActionBtn(
              label: s.forward,
              onPressed: () => _forwardFile(context, item),
            ),
          ],
        ),
      IncomingItemType.file => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _CompactActionBtn(
              label: s.t('打开文件', '開啟檔案', 'Open'),
              onPressed: () => DesktopIntegration.openPath(item.filePath),
            ),
            const SizedBox(width: 6),
            _CompactActionBtn(
              label: s.t('定位目录', '定位目錄', 'Reveal'),
              onPressed: () => DesktopIntegration.revealInFolder(item.filePath),
            ),
            const SizedBox(width: 6),
            _CompactActionBtn(
              label: s.t('复制路径', '複製路徑', 'Copy Path'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: item.filePath));
                _showSnack(
                  context,
                  s.t('已复制文件路径', '已複製檔案路徑', 'File path copied'),
                );
              },
            ),
          ],
        ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.recessedBg(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: unread
              ? accent.withValues(alpha: 0.45)
              : AppTheme.subtleHairline(context),
          width: unread ? 1.2 : 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (unread) ...<Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  s.t(
                    '来自 ${item.peerName} · $relTime',
                    '來自 ${item.peerName} · $relTime',
                    'From ${item.peerName} · $relTime',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.w500,
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              headerActions,
            ],
          ),
          const SizedBox(height: 10),
          switch (item.type) {
            IncomingItemType.text => Text(
                item.text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.55,
                  color: AppTheme.primaryText(context),
                ),
              ),
            IncomingItemType.image => _buildImageBody(context, item),
            IncomingItemType.file => _buildFileBody(context, item),
          },
        ],
      ),
    );
  }

  Widget _buildImageBody(BuildContext context, IncomingFeedItem item) {
    final file = item.filePath.isNotEmpty ? File(item.filePath) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => _showImagePreview(context, item),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 360,
                  maxHeight: 220,
                ),
                child: file != null
                    ? Image.file(
                        file,
                        fit: BoxFit.cover,
                        cacheWidth: 480,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => Container(
                          width: 180,
                          height: 110,
                          color: AppTheme.canvasBg(context),
                          child: Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 28,
                              color: AppTheme.tertiaryText(context),
                            ),
                          ),
                        ),
                      )
                    : Container(
                        width: 180,
                        height: 110,
                        color: AppTheme.canvasBg(context),
                        child: Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            size: 28,
                            color: AppTheme.tertiaryText(context),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${item.fileName} · ${formatBytes(item.size)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.mutedText(context),
          ),
        ),
      ],
    );
  }

  Widget _buildFileBody(BuildContext context, IncomingFeedItem item) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppTheme.accent(context).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.insert_drive_file_rounded,
            size: 20,
            color: AppTheme.accent(context),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      item.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatBytes(item.size),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.canvasBg(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppTheme.subtleHairline(context),
                    width: 0.7,
                  ),
                ),
                child: Text(
                  item.filePath,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: Platform.isMacOS ? 'Menlo' : 'Consolas',
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CompactActionBtn extends StatelessWidget {
  const _CompactActionBtn({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        minimumSize: const Size(0, 26),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
