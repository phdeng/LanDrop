import 'package:flutter/material.dart';

import '../core/models/models.dart';
import '../core/protocol/path_expander.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 右侧「传输」队列大工作区（1:1 覆蓋 Electron 队列：实时速度、ETA、单条与全部暂停/继续/取消/清除已完成）。
class QueueWorkspace extends StatelessWidget {
  const QueueWorkspace({super.key, required this.controller});

  final DesktopController controller;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final tasks = controller.transfers;
    final activeCount = controller.activeTransferCount;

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
                    s.t('传输队列', '傳輸佇列', 'Transfer Queue'),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tasks.isEmpty
                        ? s.t('暂无传输任务', '暫無傳輸任務', 'No transfers yet')
                        : s.t(
                            '进行中 $activeCount 项 · 共 ${tasks.length} 项（并发上限 ${controller.maxConcurrent}）',
                            '進行中 $activeCount 項 · 共 ${tasks.length} 項（並發上限 ${controller.maxConcurrent}）',
                            '$activeCount active · ${tasks.length} total (max ${controller.maxConcurrent})',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: activeCount == 0 ? null : controller.pauseAll,
                icon: const Icon(Icons.pause_rounded, size: 16),
                label: Text(s.t('全部暂停', '全部暫停', 'Pause All')),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: activeCount == 0 ? null : controller.resumeAll,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: Text(s.t('全部继续', '全部繼續', 'Resume All')),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: tasks.any((t) => !t.isActive)
                    ? controller.clearCompletedTransfers
                    : null,
                child: Text(s.t('清除已完成', '清除已完成', 'Clear Finished')),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: tasks.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.swap_horiz_rounded,
                          size: 42,
                          color: AppTheme.mutedText(context),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          s.t('队列为空', '佇列為空', 'Queue is Empty'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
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
                            fontSize: 13,
                            color: AppTheme.mutedText(context),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    itemCount: tasks.length,
                    itemBuilder: (ctx, idx) =>
                        _buildTaskRow(ctx, tasks[idx]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskRow(BuildContext context, ActiveTransfer task) {
    final s = context.s;
    final isSend = task.direction == TransferDirection.send;
    final percent = (task.progress * 100).round();
    final statusLabel = switch (task.status) {
      TransferStatus.queued => s.t('排队中', '排隊中', 'Queued'),
      TransferStatus.waiting => s.t('等待对方确认', '等待對方確認', 'Waiting'),
      TransferStatus.transferring => s.t('传输中', '傳輸中', 'Transferring'),
      TransferStatus.paused => s.t('已暂停', '已暫停', 'Paused'),
      TransferStatus.completed => s.t('已完成', '已完成', 'Completed'),
      TransferStatus.canceled => s.t('已取消', '已取消', 'Canceled'),
      TransferStatus.failed => task.errorMessage ?? s.t('失败', '失敗', 'Failed'),
    };

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: (isSend ? AppTheme.primaryBlue : AppTheme.emerald)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isSend ? Icons.upload_rounded : Icons.download_rounded,
              color: isSend ? AppTheme.primaryBlue : AppTheme.emerald,
            ),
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
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: task.status == TransferStatus.failed
                            ? Theme.of(context).colorScheme.error
                            : (task.status == TransferStatus.completed
                                ? AppTheme.emerald
                                : AppTheme.primaryBlue),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: task.status == TransferStatus.waiting ||
                            task.status == TransferStatus.queued
                        ? null
                        : task.progress,
                    backgroundColor: AppTheme.borderColor(context),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppTheme.primaryBlue,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Text(
                      '$percent% · ${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '${s.t('速度', '速度', 'Speed')}: ${formatSpeed(task.bytesPerSecond)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '${s.t('剩余', '剩餘', 'ETA')}: ${formatEta(task.etaSeconds)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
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
            const SizedBox(width: 8),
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
