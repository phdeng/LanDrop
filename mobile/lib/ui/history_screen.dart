import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/landrop_controller.dart';
import 'app_theme.dart';

/// 分类历史页：胶囊分段切换器、列表/网格切换、一键转发、单条删除与多选批量删除。
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const List<String> _tabKeys = <String>['files', 'images', 'texts'];

  int _tabIndex = 1; // 默认展示视觉感最好的图片分页，或按用户随时切换
  late final PageController _pageController;
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _tabIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String get _currentTabKey => _tabKeys[_tabIndex];

  List<String> _currentTabAllIds(
    List<FileHistoryRecord> docs,
    List<FileHistoryRecord> images,
    List<TextMessageRecord> messages,
  ) {
    switch (_currentTabKey) {
      case 'files':
        return docs.map((e) => e.id).toList();
      case 'images':
        return images.map((e) => e.id).toList();
      case 'texts':
        return messages.map((e) => e.id).toList();
      default:
        return const <String>[];
    }
  }

  void _switchTab(int index, {bool animatePage = true}) {
    if (_tabIndex == index) return;
    setState(() {
      _tabIndex = index;
      _selectionMode = false;
      _selectedIds.clear();
    });
    if (animatePage && _pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _enterSelectionMode([String? initialId]) {
    setState(() {
      _selectionMode = true;
      if (initialId != null) _selectedIds.add(initialId);
    });
  }

  void _exitSelectionMode() {
    setState(() {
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

  void _toggleSelectAll(List<String> allIds) {
    setState(() {
      if (_selectedIds.length >= allIds.length && allIds.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(allIds);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final messages = controller.messages;
    final images = controller.imageHistory;
    final docs = controller.docHistory;

    final isGrid = controller.isHistoryGridMode(_currentTabKey);
    final currentIds = _currentTabAllIds(docs, images, messages);
    final allSelected =
        currentIds.isNotEmpty && _selectedIds.length >= currentIds.length;

    final s = context.s;
    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                tooltip: s.t('退出多选', '退出多選', 'Exit Selection'),
                icon: const Icon(Icons.close_rounded),
                onPressed: _exitSelectionMode,
              ),
              title: Text(
                s.t('已选 ${_selectedIds.length} 项', '已選 ${_selectedIds.length} 項', '${_selectedIds.length} Selected'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: currentIds.isEmpty
                      ? null
                      : () => _toggleSelectAll(currentIds),
                  child: Text(
                    allSelected
                        ? s.t('取消全选', '取消全選', 'Deselect All')
                        : s.t('全选', '全選', 'Select All'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            )
          : AppBar(
              title: Text(s.t('传输历史', '傳輸歷史', 'History')),
              actions: <Widget>[
                CircleActionButton(
                  icon: Icons.check_box_outlined,
                  tooltip: s.t('多选批量删除', '多選批次刪除', 'Batch Delete'),
                  onPressed:
                      currentIds.isEmpty ? null : () => _enterSelectionMode(),
                ),
                const SizedBox(width: 8),
                CircleActionButton(
                  icon: isGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  tooltip: isGrid
                      ? s.t('切换为列表视图', '切換為清單檢視', 'Switch to List')
                      : s.t('切换为网格视图', '切換為網格檢視', 'Switch to Grid'),
                  onPressed: () =>
                      controller.toggleHistoryViewMode(_currentTabKey),
                ),
                const SizedBox(width: 16),
              ],
            ),
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: _buildSegmentedTabs(context),
              ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  onPageChanged: (idx) => _switchTab(idx, animatePage: false),
                  children: <Widget>[
                    _buildFilesTab(
                      context,
                      docs,
                      controller.isHistoryGridMode('files'),
                    ),
                    _buildImagesTab(
                      context,
                      images,
                      controller.isHistoryGridMode('images'),
                    ),
                    _buildTextsTab(
                      context,
                      messages,
                      controller.isHistoryGridMode('texts'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_selectionMode)
            Positioned(
              left: 20,
              right: 20,
              bottom: 102,
              child: SafeArea(
                top: false,
                child: LiquidGlass(
                  borderRadius: 22,
                  blurSigma: 20,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Text(
                        s.t(
                          '已选 ${_selectedIds.length} / ${currentIds.length}',
                          '已選 ${_selectedIds.length} / ${currentIds.length}',
                          '${_selectedIds.length} / ${currentIds.length} selected',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor:
                              Theme.of(context).colorScheme.onError,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _selectedIds.isEmpty
                            ? null
                            : () => _confirmBatchDelete(context),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        label: Text(
                          s.t(
                            '删除所选 (${_selectedIds.length})',
                            '刪除所選 (${_selectedIds.length})',
                            'Delete (${_selectedIds.length})',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 液态滑块分段切换器（弹性胶囊滑块）。
  Widget _buildSegmentedTabs(BuildContext context) {
    final s = context.s;
    return LiquidSegmentedControl(
      labels: <String>[
        s.t('文件', '檔案', 'Files'),
        s.t('图片', '圖片', 'Images'),
        s.t('文本', '文字', 'Text'),
      ],
      selectedIndex: _tabIndex,
      onChanged: _switchTab,
    );
  }

  // ---- 文件分页 ----

  Widget _buildFilesTab(
    BuildContext context,
    List<FileHistoryRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        context,
        Icons.folder_open_rounded,
        context.s.t('暂无文件传输记录', '暫無檔案傳輸記錄', 'No files yet'),
      );
    }
    final bottomPad = _selectionMode ? 172.0 : 112.0;

    if (!isGrid) {
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        itemCount: items.length,
        itemBuilder: (ctx, idx) {
          final item = items[idx];
          final isSent = item.direction == 'sent';
          final selected = _selectedIds.contains(item.id);
          final fileStyle = _fileTypeStyle(item.fileName);

          return SurfaceCard(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            borderColor: _selectionMode && selected
                ? AppTheme.primaryBlue
                : null,
            borderWidth: _selectionMode && selected ? 2 : 1,
            onTap: _selectionMode
                ? () => _toggleSelected(item.id)
                : () => _showFileDetailSheet(ctx, item),
            onLongPress:
                _selectionMode ? null : () => _enterSelectionMode(item.id),
            child: Row(
              children: <Widget>[
                if (_selectionMode) ...<Widget>[
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? AppTheme.primaryBlue
                        : AppTheme.mutedText(ctx),
                  ),
                  const SizedBox(width: 10),
                ],
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: fileStyle.bg,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(fileStyle.icon, color: fileStyle.fg, size: 22),
                ),
                const SizedBox(width: 12),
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
                      const SizedBox(height: 3),
                      Text(
                        '${isSent ? ctx.s.t('发送至', '傳送至', 'To') : ctx.s.t('接收自', '接收自', 'From')} ${item.peerName} · ${formatBytes(item.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.mutedText(ctx),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_selectionMode) ...<Widget>[
                  IconButton(
                    tooltip: ctx.s.forward,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.forward_to_inbox_rounded, size: 20),
                    onPressed: () => _forwardFile(ctx, item),
                  ),
                  IconButton(
                    tooltip: ctx.s.t('分享', '分享', 'Share'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.ios_share_rounded, size: 20),
                    onPressed: () => _shareFile(ctx, item.filePath),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.05,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, idx) {
        final item = items[idx];
        final isSent = item.direction == 'sent';
        final selected = _selectedIds.contains(item.id);
        final fileStyle = _fileTypeStyle(item.fileName);

        return SurfaceCard(
          padding: const EdgeInsets.all(14),
          borderColor:
              _selectionMode && selected ? AppTheme.primaryBlue : null,
          borderWidth: _selectionMode && selected ? 2 : 1,
          onTap: _selectionMode
              ? () => _toggleSelected(item.id)
              : () => _showFileDetailSheet(ctx, item),
          onLongPress:
              _selectionMode ? null : () => _enterSelectionMode(item.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: fileStyle.bg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(fileStyle.icon, color: fileStyle.fg, size: 20),
                  ),
                  const Spacer(),
                  if (_selectionMode)
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected
                          ? AppTheme.primaryBlue
                          : AppTheme.mutedText(ctx),
                    )
                  else ...<Widget>[
                    IconButton(
                      tooltip: ctx.s.forward,
                      visualDensity: VisualDensity.compact,
                      icon:
                          const Icon(Icons.forward_to_inbox_rounded, size: 18),
                      onPressed: () => _forwardFile(ctx, item),
                    ),
                    IconButton(
                      tooltip: ctx.s.t('分享', '分享', 'Share'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      onPressed: () => _shareFile(ctx, item.filePath),
                    ),
                  ],
                ],
              ),
              const Spacer(),
              Text(
                item.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${isSent ? ctx.s.t('发给', '傳給', 'To') : ctx.s.t('来自', '來自', 'From')} ${item.peerName} · ${formatBytes(item.size)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.mutedText(ctx),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---- 图片分页 ----

  Widget _buildImagesTab(
    BuildContext context,
    List<FileHistoryRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        context,
        Icons.photo_library_outlined,
        context.s.t('暂无图片传输记录', '暫無圖片傳輸記錄', 'No images yet'),
      );
    }
    final bottomPad = _selectionMode ? 172.0 : 112.0;

    if (!isGrid) {
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        itemCount: items.length,
        itemBuilder: (ctx, idx) {
          final item = items[idx];
          final file = item.filePath.isNotEmpty ? File(item.filePath) : null;
          final isSent = item.direction == 'sent';
          final selected = _selectedIds.contains(item.id);

          return RepaintBoundary(
            child: SurfaceCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              borderColor:
                  _selectionMode && selected ? AppTheme.primaryBlue : null,
              borderWidth: _selectionMode && selected ? 2 : 1,
              onTap: _selectionMode
                  ? () => _toggleSelected(item.id)
                  : () => _openImagePreview(ctx, items, idx),
              onLongPress:
                  _selectionMode ? null : () => _enterSelectionMode(item.id),
              child: Row(
                children: <Widget>[
                  if (_selectionMode) ...<Widget>[
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected
                          ? AppTheme.primaryBlue
                          : AppTheme.mutedText(ctx),
                    ),
                    const SizedBox(width: 10),
                  ],
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: file != null
                          ? Image.file(
                              file,
                              fit: BoxFit.cover,
                              cacheWidth: 160,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                              errorBuilder: (_, __, ___) => Container(
                                color: AppTheme.borderColor(ctx),
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            )
                          : Container(
                              color: AppTheme.borderColor(ctx),
                              child: const Icon(Icons.broken_image_outlined),
                            ),
                    ),
                  ),
                const SizedBox(width: 12),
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
                      const SizedBox(height: 3),
                      Text(
                        '${isSent ? ctx.s.t('发送至', '傳送至', 'To') : ctx.s.t('接收自', '接收自', 'From')} ${item.peerName} · ${formatBytes(item.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.mutedText(ctx),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_selectionMode) ...<Widget>[
                  IconButton(
                    tooltip: ctx.s.forward,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.forward_to_inbox_rounded, size: 20),
                    onPressed: () => _forwardFile(ctx, item),
                  ),
                  IconButton(
                    tooltip: ctx.s.t('分享', '分享', 'Share'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.ios_share_rounded, size: 20),
                    onPressed: () => _shareFile(ctx, item.filePath),
                  ),
                ],
              ],
            ),
          ),
          );
        },
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      cacheExtent: 500,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, idx) {
        final item = items[idx];
        final file = item.filePath.isNotEmpty ? File(item.filePath) : null;
        final isSent = item.direction == 'sent';
        final selected = _selectedIds.contains(item.id);

        return RepaintBoundary(
          child: Container(
            key: ValueKey<String>(item.id),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: _selectionMode && selected
                  ? Border.all(color: AppTheme.primaryBlue, width: 3)
                  : null,
              boxShadow: AppTheme.isDark(ctx)
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Material(
                color: AppTheme.cardColor(ctx),
                child: InkWell(
                  onTap: _selectionMode
                      ? () => _toggleSelected(item.id)
                      : () => _openImagePreview(ctx, items, idx),
                  onLongPress:
                      _selectionMode ? null : () => _enterSelectionMode(item.id),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (file != null)
                        Hero(
                          tag: 'history_img_${item.id}',
                          child: Image.file(
                            file,
                            fit: BoxFit.cover,
                            cacheWidth: 320,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(Icons.broken_image_outlined, size: 30),
                            ),
                          ),
                        )
                      else
                        const Center(
                          child: Icon(Icons.broken_image_outlined, size: 30),
                        ),
                    if (_selectionMode)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected
                                ? AppTheme.primaryBlue
                                : Colors.black45,
                            shape: BoxShape.circle,
                          ),
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            selected
                                ? Icons.check_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      )
                    else
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Material(
                          color: Colors.black45,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _forwardFile(ctx, item),
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.send_rounded,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 5,
                        ),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[Colors.transparent, Colors.black87],
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              isSent
                                  ? Icons.arrow_forward_rounded
                                  : Icons.arrow_back_rounded,
                              size: 11,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                item.peerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  // ---- 文本分页 ----

  Widget _buildTextsTab(
    BuildContext context,
    List<TextMessageRecord> items,
    bool isGrid,
  ) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        context,
        Icons.chat_bubble_outline_rounded,
        context.s.t('暂无文本消息记录', '暫無文字訊息記錄', 'No text messages yet'),
      );
    }
    final bottomPad = _selectionMode ? 172.0 : 112.0;

    if (!isGrid) {
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        itemCount: items.length,
        itemBuilder: (ctx, idx) =>
            _buildTextCard(ctx, items[idx], compact: false),
      );
    }

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.95,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, idx) => _buildTextCard(ctx, items[idx], compact: true),
    );
  }

  Widget _buildTextCard(
    BuildContext context,
    TextMessageRecord msg, {
    required bool compact,
  }) {
    final isSent = msg.direction == 'sent';
    final selected = _selectedIds.contains(msg.id);

    return SurfaceCard(
      margin: compact ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      borderColor: _selectionMode && selected ? AppTheme.primaryBlue : null,
      borderWidth: _selectionMode && selected ? 2 : 1,
      onTap: _selectionMode ? () => _toggleSelected(msg.id) : null,
      onLongPress: _selectionMode ? null : () => _enterSelectionMode(msg.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isSent
                      ? AppTheme.primaryBlue.withValues(alpha: 0.12)
                      : AppTheme.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${isSent ? context.s.t('发给', '傳給', 'To') : context.s.t('来自', '來自', 'From')} ${msg.peerName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isSent ? AppTheme.primaryBlue : AppTheme.emerald,
                  ),
                ),
              ),
              const Spacer(),
              if (_selectionMode)
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: selected
                      ? AppTheme.primaryBlue
                      : AppTheme.mutedText(context),
                )
              else ...<Widget>[
                IconButton(
                  tooltip: context.s.forward,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.forward_to_inbox_rounded, size: 18),
                  onPressed: () => _forwardText(context, msg.text),
                ),
                IconButton(
                  tooltip: context.s.copy,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: msg.text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.s.t('已复制到剪贴板', '已複製到剪貼簿', 'Copied to clipboard'),
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: context.s.delete,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  onPressed: () =>
                      _confirmDeleteMessages(context, <String>{msg.id}),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (compact)
            Expanded(
              child: Text(
                msg.text,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, height: 1.45),
              ),
            )
          else if (_selectionMode)
            Text(msg.text, style: const TextStyle(fontSize: 14.5, height: 1.5))
          else
            SelectableText(
              msg.text,
              style: const TextStyle(fontSize: 14.5, height: 1.5),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyPlaceholder(
    BuildContext context,
    IconData icon,
    String text,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 90),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppTheme.cardColor(context),
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderColor(context)),
              ),
              child: Icon(icon, size: 28, color: AppTheme.mutedText(context)),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.mutedText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- 删除 / 转发 / 详情 / 预览逻辑 ----

  Future<void> _confirmBatchDelete(BuildContext context) async {
    final ids = Set<String>.from(_selectedIds);
    if (ids.isEmpty) return;
    if (_currentTabKey == 'texts') {
      final deleted = await _confirmDeleteMessages(context, ids);
      if (deleted && mounted) _exitSelectionMode();
    } else {
      final deleted = await _confirmDeleteFiles(context, ids);
      if (deleted && mounted) _exitSelectionMode();
    }
  }

  Future<bool> _confirmDeleteMessages(
    BuildContext context,
    Set<String> ids,
  ) async {
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ids.length == 1
              ? s.t('删除这条文本记录？', '刪除這條文字記錄？', 'Delete this text message?')
              : s.t('删除选中的 ${ids.length} 条文本？', '刪除選中的 ${ids.length} 條文字？', 'Delete ${ids.length} selected messages?'),
        ),
        content: Text(s.t('删除后无法恢复。', '刪除後無法復原。', 'This action cannot be undone.')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    await widget.controller.deleteMessages(ids);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('已删除 ${ids.length} 条文本记录', '已刪除 ${ids.length} 條文字記錄', 'Deleted ${ids.length} message(s)'),
          ),
        ),
      );
    }
    return true;
  }

  Future<bool> _confirmDeleteFiles(
    BuildContext context,
    Set<String> ids,
  ) async {
    final s = context.s;
    final result = await showDialog<({bool confirmed, bool deleteLocal})>(
      context: context,
      builder: (_) => _DeleteFileConfirmDialog(count: ids.length),
    );
    if (result == null || !result.confirmed) return false;
    await widget.controller.deleteFileHistory(
      ids,
      deleteLocalFiles: result.deleteLocal,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.deleteLocal
                ? s.t('已删除 ${ids.length} 条记录及对应本地文件', '已刪除 ${ids.length} 條記錄及對應本機檔案', 'Deleted ${ids.length} item(s) and local files')
                : s.t('已删除 ${ids.length} 条历史记录', '已刪除 ${ids.length} 條歷史記錄', 'Deleted ${ids.length} history item(s)'),
          ),
        ),
      );
    }
    return true;
  }

  Future<void> _openImagePreview(
    BuildContext context,
    List<FileHistoryRecord> items,
    int initialIndex,
  ) async {
    if (initialIndex < 0 || initialIndex >= items.length) return;
    final item = items[initialIndex];
    final exists =
        item.filePath.isNotEmpty && await File(item.filePath).exists();
    if (!context.mounted) return;
    if (!exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s.t('原图片已被移除或不存在', '原圖片已被移除或不存在', 'Original image no longer exists'),
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ImagePreviewPage(
          records: List<FileHistoryRecord>.from(items),
          initialIndex: initialIndex,
          onForward: (record) => _forwardFile(context, record),
          onDelete: (record) => _confirmDeleteFiles(context, <String>{record.id}),
        ),
      ),
    );
  }

  Future<PeerDevice?> _pickTargetPeer(
    BuildContext context,
    String title,
  ) async {
    final peers = widget.controller.peers;
    if (peers.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.s.t(
                '当前没有可用的局域网设备，请先在设备页扫描或添加',
                '目前沒有可用的區域網路裝置，請先在裝置頁掃描或新增',
                'No LAN devices available. Scan or add a device first.',
              ),
            ),
          ),
        );
      }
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
              const SizedBox(height: 4),
              Text(
                ctx.s.t('选择要转发的目标设备', '選擇要轉發的目標裝置', 'Select target device'),
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.mutedText(ctx),
                ),
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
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
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: style.bg,
                              borderRadius: BorderRadius.circular(12),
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
                          const Icon(Icons.chevron_right_rounded),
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

  Future<void> _forwardFile(
    BuildContext context,
    FileHistoryRecord item,
  ) async {
    final s = context.s;
    if (item.filePath.isEmpty || !File(item.filePath).existsSync()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.t('原文件不存在，无法转发', '原檔案不存在，無法轉發', 'Original file not found')),
          ),
        );
      }
      return;
    }
    final peer = await _pickTargetPeer(
      context,
      s.t('转发 ${item.fileName}', '轉發 ${item.fileName}', 'Forward ${item.fileName}'),
    );
    if (peer == null) return;
    final err =
        await widget.controller.sendFiles(peer, <String>[item.filePath]);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('已转发 ${item.fileName} 至 ${peer.name}', '已轉發 ${item.fileName} 至 ${peer.name}', 'Forwarded ${item.fileName} to ${peer.name}'),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('已转发文本至 ${peer.name}', '已轉發文字至 ${peer.name}', 'Text forwarded to ${peer.name}'),
        ),
      ),
    );
  }

  Future<void> _showFileDetailSheet(
    BuildContext context,
    FileHistoryRecord item,
  ) async {
    final s = context.s;
    final exists =
        item.filePath.isNotEmpty && File(item.filePath).existsSync();
    final locationHint = Platform.isIOS
        ? s.t('「文件」App → 我的 iPhone → LanDrop', '「檔案」App → 我的 iPhone → LanDrop', 'Files App → On My iPhone → LanDrop')
        : item.filePath;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                item.fileName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${item.direction == 'sent' ? s.t('发送至', '傳送至', 'To') : s.t('接收自', '接收自', 'From')} ${item.peerName} · ${formatBytes(item.size)}',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.mutedText(ctx),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.isDark(ctx)
                      ? const Color(0xFF0D1117)
                      : const Color(0xFFF4F6FA),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      exists
                          ? s.t('保存位置：$locationHint', '儲存位置：$locationHint', 'Saved at: $locationHint')
                          : s.t('状态：原文件已被移除或不存在', '狀態：原檔案已被移除或不存在', 'Status: Original file missing'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (exists && item.filePath.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      SelectableText(
                        item.filePath,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.mutedText(ctx),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  IconButton.outlined(
                    tooltip: s.t('删除记录', '刪除記錄', 'Delete Record'),
                    color: Theme.of(ctx).colorScheme.error,
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await _confirmDeleteFiles(context, <String>{item.id});
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: exists
                          ? () {
                              Navigator.of(ctx).pop();
                              _forwardFile(context, item);
                            }
                          : null,
                      icon: const Icon(Icons.forward_to_inbox_rounded, size: 18),
                      label: Text(s.forward),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primaryBlue,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: exists
                          ? () {
                              Navigator.of(ctx).pop();
                              _shareFile(context, item.filePath);
                            }
                          : null,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(s.t('打开 / 分享', '開啟 / 分享', 'Open / Share')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareFile(BuildContext context, String filePath) async {
    if (filePath.isEmpty || !File(filePath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s.t('文件已被移除或不存在', '檔案已被移除或不存在', 'File no longer exists'),
          ),
        ),
      );
      return;
    }
    await Share.shareXFiles(<XFile>[XFile(filePath)]);
  }

  static ({IconData icon, Color bg, Color fg}) _fileTypeStyle(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) {
      return (
        icon: Icons.picture_as_pdf_rounded,
        bg: const Color(0xFFFEE2E2),
        fg: const Color(0xFFDC2626),
      );
    }
    if (lower.endsWith('.zip') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.gz')) {
      return (
        icon: Icons.folder_zip_rounded,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFD97706),
      );
    }
    if (lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv')) {
      return (
        icon: Icons.movie_rounded,
        bg: const Color(0xFFF3E8FF),
        fg: const Color(0xFF7C3AED),
      );
    }
    if (lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a')) {
      return (
        icon: Icons.music_note_rounded,
        bg: const Color(0xFFCCFBF1),
        fg: const Color(0xFF0D9488),
      );
    }
    return (
      icon: Icons.insert_drive_file_rounded,
      bg: const Color(0xFFE0F2FE),
      fg: const Color(0xFF2563EB),
    );
  }
}

/// 删除文件/图片历史确认弹窗（支持勾选是否同时删除本地文件）。
class _DeleteFileConfirmDialog extends StatefulWidget {
  const _DeleteFileConfirmDialog({required this.count});

  final int count;

  @override
  State<_DeleteFileConfirmDialog> createState() =>
      _DeleteFileConfirmDialogState();
}

class _DeleteFileConfirmDialogState extends State<_DeleteFileConfirmDialog> {
  bool _deleteLocal = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final title = widget.count == 1
        ? s.t('删除这条历史记录？', '刪除這條歷史記錄？', 'Delete this history item?')
        : s.t('删除选中的 ${widget.count} 条记录？', '刪除選中的 ${widget.count} 條記錄？', 'Delete ${widget.count} selected items?');
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            s.t(
              '默认仅移除历史记录，保留已保存到手机上的原文件。',
              '預設僅移除歷史記錄，保留已儲存到手機上的原檔案。',
              'By default, only history entries are removed and local files are kept.',
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(s.t('同时删除本地文件', '同時刪除本機檔案', 'Also delete local files')),
            value: _deleteLocal,
            onChanged: (v) => setState(() => _deleteLocal = v ?? false),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            (confirmed: false, deleteLocal: false),
          ),
          child: Text(s.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(
            (confirmed: true, deleteLocal: _deleteLocal),
          ),
          child: Text(s.delete),
        ),
      ],
    );
  }
}

/// 全屏图片预览页，支持左右滑动连续浏览全部历史图片、双指缩放、一键转发、删除与分享/保存到相册。
class _ImagePreviewPage extends StatefulWidget {
  const _ImagePreviewPage({
    required this.records,
    required this.initialIndex,
    required this.onForward,
    required this.onDelete,
  });

  final List<FileHistoryRecord> records;
  final int initialIndex;
  final Future<void> Function(FileHistoryRecord record) onForward;
  final Future<bool> Function(FileHistoryRecord record) onDelete;

  @override
  State<_ImagePreviewPage> createState() => _ImagePreviewPageState();
}

class _ImagePreviewPageState extends State<_ImagePreviewPage> {
  late final List<FileHistoryRecord> _records;
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _records = List<FileHistoryRecord>.from(widget.records);
    _currentIndex = widget.initialIndex.clamp(0, _records.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_records.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    final record = _records[_currentIndex.clamp(0, _records.length - 1)];
    final s = context.s;
    final isSent = record.direction == 'sent';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              record.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            Text(
              '${_currentIndex + 1} / ${_records.length} · ${isSent ? s.t('发送至', '傳送至', 'To') : s.t('接收自', '接收自', 'From')} ${record.peerName} · ${formatBytes(record.size)}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: s.t('转发到其他设备', '轉發到其他裝置', 'Forward to Device'),
            icon: const Icon(Icons.forward_to_inbox_rounded),
            onPressed: () async {
              Navigator.of(context).pop();
              await widget.onForward(record);
            },
          ),
          IconButton(
            tooltip: s.t('删除记录', '刪除記錄', 'Delete Record'),
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              final nav = Navigator.of(context);
              final deleted = await widget.onDelete(record);
              if (!deleted || !mounted) return;
              if (_records.length <= 1) {
                nav.pop();
                return;
              }
              setState(() {
                _records.removeAt(_currentIndex);
                if (_currentIndex >= _records.length) {
                  _currentIndex = _records.length - 1;
                }
              });
            },
          ),
          IconButton(
            tooltip: s.t('分享或保存到相册', '分享或儲存到相簿', 'Share or Save to Photos'),
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () async {
              final f = File(record.filePath);
              if (!await f.exists()) return;
              await Share.shareXFiles(<XFile>[XFile(record.filePath)]);
            },
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: _records.length,
        onPageChanged: (idx) => setState(() => _currentIndex = idx),
        itemBuilder: (_, idx) {
          final item = _records[idx];
          return Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5.0,
              child: Hero(
                tag: 'history_img_${item.id}',
                child: Image.file(
                  File(item.filePath),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 64,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
