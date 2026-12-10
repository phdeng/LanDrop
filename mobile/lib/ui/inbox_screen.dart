import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/landrop_controller.dart';
import 'app_theme.dart';

/// 移动端「新消息（Inbox）」页面：
/// 收到局域网对端发来的文本、图片、文件后自动切入展示：
/// - 文本：直接展示完整正文 + 一键复制 / 转发；
/// - 图片：直接展示圆角预览图 + 全屏缩放预览 / 分享存相册 / 转发；
/// - 文件：仅展示文件名、大小与本地保存路径 + 复制路径 / 系统分享打开。
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  State<InboxScreen> createState() => InboxScreenState();
}

class InboxScreenState extends State<InboxScreen> {
  final ScrollController _scrollController = ScrollController();
  int _filterIndex = 0; // 0: 全部, 1: 文本, 2: 图片, 3: 文件

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 新消息到达自动切入时回到全部筛选并平滑滚至顶部。
  void resetAndScrollToTop() {
    if (!mounted) return;
    if (_filterIndex != 0) {
      setState(() => _filterIndex = 0);
    }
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
    return switch (_filterIndex) {
      1 => all.where((e) => e.type == IncomingItemType.text).toList(),
      2 => all.where((e) => e.type == IncomingItemType.image).toList(),
      3 => all.where((e) => e.type == IncomingItemType.file).toList(),
      _ => all,
    };
  }

  String _formatRelativeTime(BuildContext context, int tsMs) {
    final s = context.s;
    final diff = DateTime.now().millisecondsSinceEpoch - tsMs;
    if (diff < 60 * 1000) return s.t('刚刚', '剛剛', 'Just now');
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

  String _displayFilePath(BuildContext context, IncomingFeedItem item) {
    if (Platform.isIOS) {
      return context.s.t(
        '文件 App → 我的 iPhone → LanDrop/${item.fileName}',
        '檔案 App → 我的 iPhone → LanDrop/${item.fileName}',
        'Files App → On My iPhone → LanDrop/${item.fileName}',
      );
    }
    return item.filePath.isNotEmpty ? item.filePath : item.fileName;
  }

  void _showSnack(BuildContext context, String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<PeerDevice?> _pickTargetPeer(
    BuildContext context,
    String title,
  ) async {
    final peers = widget.controller.peers;
    if (peers.isEmpty) {
      _showSnack(
        context,
        context.s.t('当前没有其他局域网设备在线', '目前沒有其他區域網路裝置在線', 'No other LAN devices online'),
      );
      return null;
    }
    return showModalBottomSheet<PeerDevice>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: peers.length,
                  itemBuilder: (_, idx) {
                    final peer = peers[idx];
                    final style = AppTheme.platformStyle(peer.platform);
                    return SurfaceCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      onTap: () => Navigator.of(ctx).pop(peer),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: style.bg,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(style.icon, color: style.fg, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  peer.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${peer.platformLabel} · ${peer.host}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.mutedText(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _forwardText(BuildContext context, String text) async {
    final s = context.s;
    final peer = await _pickTargetPeer(
      context,
      s.t('转发文本内容', '轉發文字內容', 'Forward Text'),
    );
    if (peer == null) return;
    final err = await widget.controller.sendText(peer, text);
    if (!context.mounted) return;
    _showSnack(
      context,
      err ?? s.t('已转发文本至 ${peer.name}', '已轉發文字至 ${peer.name}', 'Text forwarded to ${peer.name}'),
    );
  }

  Future<void> _forwardFile(BuildContext context, IncomingFeedItem item) async {
    final s = context.s;
    if (item.filePath.isEmpty || !await File(item.filePath).exists()) {
      if (context.mounted) {
        _showSnack(
          context,
          s.t('原文件不存在，无法转发', '原檔案不存在，無法轉發', 'Original file not found'),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final peer = await _pickTargetPeer(
      context,
      s.t('转发 ${item.fileName}', '轉發 ${item.fileName}', 'Forward ${item.fileName}'),
    );
    if (peer == null) return;
    final err =
        await widget.controller.sendFiles(peer, <String>[item.filePath]);
    if (!context.mounted) return;
    _showSnack(
      context,
      err ?? s.t('已转发至 ${peer.name}', '已轉發至 ${peer.name}', 'Forwarded to ${peer.name}'),
    );
  }

  Future<void> _shareFile(BuildContext context, String filePath) async {
    if (filePath.isEmpty || !await File(filePath).exists()) {
      if (context.mounted) {
        _showSnack(
          context,
          context.s.t('文件已被移除或不存在', '檔案已被移除或不存在', 'File no longer exists'),
        );
      }
      return;
    }
    await Share.shareXFiles(<XFile>[XFile(filePath)]);
  }

  Future<void> _openImagePreview(
    BuildContext context,
    IncomingFeedItem item,
  ) async {
    if (item.filePath.isEmpty || !await File(item.filePath).exists()) {
      if (context.mounted) {
        _showSnack(
          context,
          context.s.t('原图片已被移除或不存在', '原圖片已被移除或不存在', 'Original image no longer exists'),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
            title: Text(
              item.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            actions: <Widget>[
              IconButton(
                tooltip: ctx.s.forward,
                icon: const Icon(Icons.forward_to_inbox_rounded),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await _forwardFile(context, item);
                },
              ),
              IconButton(
                tooltip: ctx.s.t('分享或保存到相册', '分享或儲存到相簿', 'Share or Save'),
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => _shareFile(ctx, item.filePath),
              ),
            ],
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Image.file(
                File(item.filePath),
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = context.s;
    final items = _filteredItems();
    final unreadCount = c.unreadInboxCount;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(s.t('新消息', '新訊息', 'Inbox')),
            Text(
              unreadCount > 0
                  ? s.t('刚刚收到 $unreadCount 条新内容', '剛剛收到 $unreadCount 筆新內容', '$unreadCount new item(s)')
                  : s.t('实时接收局域网内容', '即時接收區域網路內容', 'Live LAN incoming feed'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: unreadCount > 0
                    ? AppTheme.primaryBlue
                    : AppTheme.mutedText(context),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          CircleActionButton(
            icon: Icons.done_all_rounded,
            tooltip: s.t('全部标为已读', '全部標為已讀', 'Mark All Read'),
            onPressed: unreadCount == 0 ? null : () => c.markAllInboxRead(),
          ),
          const SizedBox(width: 8),
          CircleActionButton(
            icon: c.autoSwitchOnIncoming
                ? Icons.bolt_rounded
                : Icons.bolt_outlined,
            tooltip: c.autoSwitchOnIncoming
                ? s.t('已开启自动跳转（点击关闭）', '已開啟自動跳轉（點擊關閉）', 'Auto-switch ON')
                : s.t('已关闭自动跳转（点击开启）', '已關閉自動跳轉（點擊開啟）', 'Auto-switch OFF'),
            onPressed: () {
              final next = !c.autoSwitchOnIncoming;
              c.setAutoSwitchOnIncoming(next);
              _showSnack(
                context,
                next
                    ? s.t('已开启收到新消息自动跳转', '已開啟收到新訊息自動跳轉', 'Auto-switch enabled')
                    : s.t('已关闭收到新消息自动跳转', '已關閉收到新訊息自動跳轉', 'Auto-switch disabled'),
              );
            },
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: LiquidSegmentedControl(
              labels: <String>[
                s.t('全部', '全部', 'All'),
                s.t('文本', '文字', 'Text'),
                s.t('图片', '圖片', 'Images'),
                s.t('文件', '檔案', 'Files'),
              ],
              selectedIndex: _filterIndex,
              onChanged: (i) => setState(() => _filterIndex = i),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.inbox_outlined,
                            size: 46,
                            color: AppTheme.mutedText(context),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.t('暂无收到的新消息', '暫無收到的新訊息', 'No Incoming Messages Yet'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.t(
                              '电脑或其他手机发来的文本、图片和文件将自动展示在这里',
                              '電腦或其他手機傳來的文字、圖片和檔案將自動顯示在這裡',
                              'Texts, images, and files from LAN devices appear here automatically',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.mutedText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 112),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (ctx, idx) {
                      final item = items[idx];
                      final unread = c.isIncomingUnread(item);
                      return RepaintBoundary(
                        child: _buildCard(ctx, item, unread: unread),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    IncomingFeedItem item, {
    required bool unread,
  }) {
    final s = context.s;
    final isDark = AppTheme.isDark(context);
    final relTime = _formatRelativeTime(context, item.timestampMs);

    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      borderColor:
          unread ? AppTheme.primaryBlue.withValues(alpha: 0.55) : null,
      borderWidth: unread ? 1.4 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (unread) ...<Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppTheme.primaryBlue,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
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
                    fontSize: 12.5,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.w500,
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          switch (item.type) {
            IncomingItemType.text => _buildTextContent(context, item, isDark),
            IncomingItemType.image => _buildImageContent(context, item, isDark),
            IncomingItemType.file => _buildFileContent(context, item, isDark),
          },
        ],
      ),
    );
  }

  Widget _buildTextContent(
    BuildContext context,
    IncomingFeedItem item,
    bool isDark,
  ) {
    final s = context.s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SelectionArea(
          child: Text(
            item.text,
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: _PillActionButton(
                icon: Icons.copy_rounded,
                label: s.t('一键复制', '一鍵複製', 'Copy'),
                highlighted: true,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: item.text));
                  _showSnack(
                    context,
                    s.t('已复制到剪贴板', '已複製到剪貼簿', 'Copied to clipboard'),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PillActionButton(
                icon: Icons.forward_to_inbox_rounded,
                label: s.forward,
                onTap: () => _forwardText(context, item.text),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildImageContent(
    BuildContext context,
    IncomingFeedItem item,
    bool isDark,
  ) {
    final s = context.s;
    final file = item.filePath.isNotEmpty ? File(item.filePath) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GestureDetector(
          onTap: () => _openImagePreview(context, item),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (file != null)
                    Image.file(
                      file,
                      fit: BoxFit.cover,
                      cacheWidth: 640,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => Container(
                        color: isDark
                            ? const Color(0xFF0D1117)
                            : const Color(0xFFF1F5F9),
                        child: const Center(
                          child: Icon(Icons.broken_image_outlined, size: 32),
                        ),
                      ),
                    )
                  else
                    Container(
                      color: isDark
                          ? const Color(0xFF0D1117)
                          : const Color(0xFFF1F5F9),
                      child: const Center(
                        child: Icon(Icons.broken_image_outlined, size: 32),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 7),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Colors.transparent, Colors.black54],
                        ),
                      ),
                      child: Text(
                        '${item.fileName} · ${formatBytes(item.size)}',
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
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: _PillActionButton(
                icon: Icons.ios_share_rounded,
                label: s.t('分享 / 存相册', '分享 / 存相簿', 'Share / Save'),
                highlighted: true,
                onTap: () => _shareFile(context, item.filePath),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PillActionButton(
                icon: Icons.forward_to_inbox_rounded,
                label: s.forward,
                onTap: () => _forwardFile(context, item),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFileContent(
    BuildContext context,
    IncomingFeedItem item,
    bool isDark,
  ) {
    final s = context.s;
    final pathDisplay = _displayFilePath(context, item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.insert_drive_file_rounded,
                size: 20,
                color: AppTheme.primaryBlue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    formatBytes(item.size),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF0D1117)
                : const Color(0xFFF4F6FA),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            pathDisplay,
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.mutedText(context),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: _PillActionButton(
                icon: Icons.copy_rounded,
                label: s.t('复制路径', '複製路徑', 'Copy Path'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: pathDisplay));
                  _showSnack(
                    context,
                    s.t('已复制文件路径', '已複製檔案路徑', 'File path copied'),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PillActionButton(
                icon: Icons.ios_share_rounded,
                label: s.t('打开 / 分享', '開啟 / 分享', 'Open / Share'),
                highlighted: true,
                onTap: () => _shareFile(context, item.filePath),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PillActionButton extends StatelessWidget {
  const _PillActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final bg = highlighted
        ? AppTheme.primaryBlue.withValues(alpha: isDark ? 0.24 : 0.12)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFF1F5F9));
    final fg = highlighted
        ? (isDark ? const Color(0xFF60A5FA) : AppTheme.primaryBlue)
        : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155));

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
