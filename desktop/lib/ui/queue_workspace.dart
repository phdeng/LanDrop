import 'package:flutter/material.dart';

import '../core/models/models.dart';
import '../core/protocol/path_expander.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 右侧「传输队列」大工作区（Apple Safari / Finder 下载清单风格：通栏无卡片、3px 细进度条、inset 发丝线）。
class QueueWorkspace extends StatelessWidget {
  const QueueWorkspace({
    super.key,
    required this.controller,
    required this.filterIndex,
  });

  final DesktopController controller;
  final int filterIndex; // 0: 进行中, 1: 已完成

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final all = controller.transfers;
    final tasks = filterIndex == 0
        ? all.where((t) => t.isActive).toList()
        : all.where((t) => !t.isActive).toList();

    if (tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.swap_vert_rounded,
              size: 38,
              color: AppTheme.tertiaryText(context),
            ),
            const SizedBox(height: 10),
            Text(
              filterIndex == 0
                  ? s.t('暂无进行中的传输', '暫無進行中的傳輸', 'No Active Transfers')
                  : s.t('暂无已完成的传输', '暫無已完成的傳輸', 'No Completed Transfers'),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              s.t(
                '发送或接收的任务会排在这里，支持随时暂停、继续或取消。',
                '傳送或接收的任務會排在這裡，支援隨時暫停、繼續或取消。',
                'Outgoing and incoming tasks appear here with pause, resume, and cancel controls.',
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

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      itemCount: tasks.length,
      separatorBuilder: (ctx, _) => Divider(
        height: 1,
        thickness: 0.5,
        indent: 52,
        color: AppTheme.subtleHairline(ctx),
      ),
      itemBuilder: (ctx, idx) => _buildTaskRow(ctx, tasks[idx]),
    );
  }

  Widget _buildTaskRow(BuildContext context, ActiveTransfer task) {
    final s = context.s;
    final isSend = task.direction == TransferDirection.send;
    final percent = (task.progress * 100).round();
    final accent = AppTheme.accent(context);
    final statusLabel = switch (task.status) {
      TransferStatus.queued => s.t('排队中', '排隊中', 'Queued'),
      TransferStatus.waiting => s.t('等待对方确认', '等待對方確認', 'Waiting'),
      TransferStatus.transferring => '$percent%',
      TransferStatus.paused => s.t('已暂停', '已暫停', 'Paused'),
      TransferStatus.completed => s.t('已完成', '已完成', 'Completed'),
      TransferStatus.canceled => s.t('已取消', '已取消', 'Canceled'),
      TransferStatus.failed => task.errorMessage ?? s.t('失败', '失敗', 'Failed'),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.recessedBg(context),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.insert_drive_file_outlined,
                  size: 20,
                  color: AppTheme.primaryText(context),
                ),
              ),
              Positioned(
                right: -3,
                bottom: -3,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: isSend ? accent : AppTheme.emerald,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.canvasBg(context),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    isSend
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 10,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${task.currentFileName}  ${isSend ? '→' : '←'}  ${task.peerName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.primaryText(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: task.status == TransferStatus.failed
                            ? Theme.of(context).colorScheme.error
                            : (task.status == TransferStatus.completed
                                ? AppTheme.emerald
                                : AppTheme.mutedText(context)),
                      ),
                    ),
                  ],
                ),
                if (task.isActive) ...<Widget>[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 3.5,
                      value: task.status == TransferStatus.waiting ||
                              task.status == TransferStatus.queued
                          ? null
                          : task.progress,
                      backgroundColor: AppTheme.subtleHairline(context),
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                Text(
                  task.isActive
                      ? '${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)} · ${formatSpeed(task.bytesPerSecond)} · ${s.t('剩余', '剩餘', 'ETA')} ${formatEta(task.etaSeconds)}'
                      : formatBytes(task.totalSize),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isSend &&
              task.viaLdx &&
              task.status == TransferStatus.transferring)
            CircleActionButton(
              icon: Icons.pause_rounded,
              tooltip: s.t('暂停', '暫停', 'Pause'),
              onPressed: () => controller.pauseTransfer(task.transferId),
            ),
          if (isSend && task.viaLdx && task.status == TransferStatus.paused)
            CircleActionButton(
              icon: Icons.play_arrow_rounded,
              tooltip: s.t('继续', '繼續', 'Resume'),
              onPressed: () => controller.resumeTransfer(task.transferId),
            ),
          if (task.isActive) ...<Widget>[
            const SizedBox(width: 4),
            CircleActionButton(
              icon: Icons.close_rounded,
              tooltip: s.cancel,
              onPressed: () => controller.cancelTransfer(task.transferId),
            ),
          ],
        ],
      ),
    );
  }
}
