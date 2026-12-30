import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'chat_controller.dart';

/// Messages persisted on the server and waiting for this session.
class SessionMessageQueuePanel extends StatefulWidget {
  const SessionMessageQueuePanel({super.key, required this.controller});

  final ChatController controller;

  @override
  State<SessionMessageQueuePanel> createState() =>
      _SessionMessageQueuePanelState();
}

class _SessionMessageQueuePanelState extends State<SessionMessageQueuePanel> {
  static const int _collapsedCount = 2;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final queue = widget.controller.queue;
    if (queue == null || queue.items.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    final items = queue.items;
    final pause = queue.pause(widget.controller.status);
    final canControl = widget.controller.canManageQueue;
    final visible = _expanded ? items : items.take(_collapsedCount).toList();
    return Opacity(
      opacity: widget.controller.queueBusy ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const AppSymbol('tray.full', size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${items.length} 条消息排队中',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (pause == SessionQueuePause.error && canControl)
                  _QueueTextButton(
                    title: '继续发送',
                    onPressed: widget.controller.queueBusy
                        ? null
                        : () => unawaited(widget.controller.resumeQueue()),
                  ),
                if (canControl && items.length > 1)
                  _QueueTextButton(
                    title: '全部清空',
                    onPressed: widget.controller.queueBusy
                        ? null
                        : () => unawaited(widget.controller.clearQueue()),
                  ),
              ],
            ),
            if (pause == SessionQueuePause.error)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  '上一个任务出错，排队消息已暂停',
                  style: TextStyle(color: palette.secondaryText, fontSize: 13),
                ),
              ),
            if (pause == SessionQueuePause.failed)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  '第一条消息发送失败，后面的消息不会发出',
                  style: TextStyle(color: palette.danger, fontSize: 13),
                ),
              ),
            for (final item in visible)
              _QueueRow(
                item: item,
                controller: widget.controller,
                canControl: canControl,
                onEdit: () => _edit(item),
              ),
            if (items.length > _collapsedCount)
              _QueueTextButton(
                title: _expanded ? '收起' : '显示全部 ${items.length} 条',
                onPressed: () => setState(() => _expanded = !_expanded),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(SessionQueueItem item) async {
    final text = TextEditingController(text: item.content);
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('编辑排队消息'),
          content: SizedBox(
            width: 420,
            child: TextField(
              controller: text,
              autofocus: true,
              minLines: 2,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: '编辑排队消息',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: text,
              builder: (context, value, _) => FilledButton(
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(dialogContext).pop(value.text.trim()),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
      );
      if (value == null || !mounted) return;
      await widget.controller.editQueueItem(item.id, value);
    } finally {
      text.dispose();
    }
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.item,
    required this.controller,
    required this.canControl,
    required this.onEdit,
  });

  final SessionQueueItem item;
  final ChatController controller;
  final bool canControl;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final failed = item.status == SessionQueueItemStatus.failed;
    final sending =
        item.status == SessionQueueItemStatus.sending ||
        controller.queueBusyId == item.id;
    final foreground = failed ? palette.danger : palette.foreground;
    final secondary = failed ? palette.danger : palette.secondaryText;
    final content = item.content.isEmpty
        ? '${item.attachments.length} 个附件'
        : item.content;
    return Tooltip(
      message: failed
          ? item.errorMessage?.isNotEmpty == true
                ? item.errorMessage!
                : content
          : content,
      child: SizedBox(
        height: 38,
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 26,
              child: sending
                  ? const Center(
                      child: SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 1.6),
                      ),
                    )
                  : failed
                  ? Center(
                      child: AppSymbol(
                        'exclamationmark.circle',
                        size: 15,
                        color: palette.danger,
                      ),
                    )
                  : Text(
                      '#${item.position}',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                content,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: foreground, fontSize: 15),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _statusText(item),
              style: TextStyle(color: secondary, fontSize: 13),
            ),
            if (canControl && item.isEditable)
              PopupMenuButton<String>(
                tooltip: '排队消息操作',
                enabled: !controller.queueBusy,
                padding: EdgeInsets.zero,
                icon: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(child: AppSymbol('ellipsis', size: 17)),
                ),
                onSelected: (action) {
                  switch (action) {
                    case 'retry':
                      unawaited(controller.retryQueueItem(item.id));
                    case 'sendNow':
                      unawaited(controller.sendQueueItemNow(item.id));
                    case 'edit':
                      onEdit();
                    case 'delete':
                      unawaited(controller.deleteQueueItem(item.id));
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  if (failed)
                    const PopupMenuItem<String>(
                      value: 'retry',
                      child: _QueueMenuRow(
                        symbol: 'arrow.clockwise',
                        title: '重试',
                      ),
                    )
                  else if (controller.canInterrupt && !item.interruptRequested)
                    const PopupMenuItem<String>(
                      value: 'sendNow',
                      child: _QueueMenuRow(
                        symbol: 'paperplane',
                        title: '立即发送（打断当前任务）',
                      ),
                    ),
                  const PopupMenuItem<String>(
                    value: 'edit',
                    child: _QueueMenuRow(symbol: 'pencil', title: '编辑'),
                  ),
                  PopupMenuItem<String>(
                    value: 'delete',
                    child: _QueueMenuRow(
                      symbol: 'trash',
                      title: '删除',
                      color: palette.danger,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _statusText(SessionQueueItem item) {
    return switch (item.status) {
      SessionQueueItemStatus.sending => '发送中',
      SessionQueueItemStatus.failed => '发送失败',
      SessionQueueItemStatus.queued || SessionQueueItemStatus.unknown =>
        item.interruptRequested ? '等待打断' : '排队中',
    };
  }
}

class _QueueMenuRow extends StatelessWidget {
  const _QueueMenuRow({required this.symbol, required this.title, this.color});

  final String symbol;
  final String title;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? context.palette.foreground;
    return Row(
      children: <Widget>[
        AppSymbol(symbol, size: 16, color: resolved),
        const SizedBox(width: 10),
        Expanded(
          child: Text(title, style: TextStyle(color: resolved)),
        ),
      ],
    );
  }
}

class _QueueTextButton extends StatelessWidget {
  const _QueueTextButton({required this.title, required this.onPressed});

  final String title;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        foregroundColor: context.palette.secondaryText,
        textStyle: const TextStyle(fontSize: 13),
      ),
      child: Text(title),
    );
  }
}
