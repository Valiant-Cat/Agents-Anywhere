import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';
import 'chat_controller.dart';
import 'session_composer.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.app, required this.session});

  final AppController app;
  final SessionSummary session;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatController _controller;
  final ScrollController _scrollController = ScrollController();
  Timer? _clock;
  int _lastVisibleCount = 0;

  @override
  void initState() {
    super.initState();
    _controller = ChatController(
      api: widget.app.api!,
      app: widget.app,
      sessionId: widget.session.id,
      initialSession: widget.session,
    )..addListener(_onControllerChanged);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _controller.status.isBusy) setState(() {});
    });
    unawaited(_controller.load());
  }

  void _onControllerChanged() {
    final visibleCount = _visibleEntries(_controller.items).length;
    final changed = visibleCount != _lastVisibleCount;
    _lastVisibleCount = visibleCount;
    if (changed && _isNearBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToBottom());
    }
  }

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels < 120;
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(LucideIcons.arrowLeft, size: 21),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleSpacing: 0,
        title: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final session = _controller.session ?? widget.session;
            final connected = _controller.socketConnected;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  session.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    StatusDot(
                      color: connected
                          ? palette.positive
                          : session.connectorStatus == RuntimePresence.online
                          ? palette.warning
                          : palette.tertiaryText,
                      size: 6,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${session.runtimeName ?? session.runtimeKind ?? 'Agent'} · ${session.statusLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        actions: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return IconButton(
                tooltip: _controller.status.isBusy ? '停止任务' : '刷新',
                onPressed: _controller.status.isBusy
                    ? () => _confirmInterrupt(context)
                    : _controller.refresh,
                icon: Icon(
                  _controller.status.isBusy
                      ? LucideIcons.square
                      : LucideIcons.refreshCw,
                  size: 19,
                ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (_controller.loading && _controller.items.isEmpty) {
            return const LoadingPane(label: '正在打开会话');
          }
          final visible = _visibleEntries(_controller.items);
          return Column(
            children: <Widget>[
              if (_controller.error != null)
                InlineError(
                  message: _controller.error!,
                  onRetry: _controller.load,
                ),
              Expanded(
                child: GestureDetector(
                  onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  child: ListView.builder(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    itemCount: visible.length + 2,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _buildTopPrompt(context);
                      }
                      if (index == visible.length + 1) {
                        return _buildLiveFooter(context);
                      }
                      return _buildEntry(context, visible[index - 1]);
                    },
                  ),
                ),
              ),
              SessionComposer(
                session: _controller.session ?? widget.session,
                commands: _controller.commands,
                sending: _controller.sending,
                switchingTakeover: _controller.switchingTakeover,
                canQueueWhileBusy: _controller.canQueueMessages,
                onSend: (text, command) =>
                    _controller.send(text, command: command),
                onTakeover: (value) => _requestTakeover(context, value),
                onInterrupt: () => _confirmInterrupt(context),
                onRefresh: _controller.refresh,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopPrompt(BuildContext context) {
    final session = _controller.session ?? widget.session;
    if (session.takeover) return const SizedBox(height: 2);
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: Material(
          color: palette.groupedFill,
          borderRadius: BorderRadius.circular(99),
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: () => _requestTakeover(context, true),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.lock,
                    size: 13,
                    color: palette.secondaryText,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '当前只读 · 点按接管',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveFooter(BuildContext context) {
    if (!_controller.status.isBusy) return const SizedBox(height: 18);
    final palette = context.palette;
    final startedAt = _controller.activeStartedAt;
    final elapsed = startedAt == null
        ? null
        : DateTime.now().difference(startedAt);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
          const SizedBox(width: 9),
          Text(
            _controller.status == SessionStatus.waitingApproval
                ? '等待你的授权'
                : _controller.status == SessionStatus.waiting
                ? '等待智能体响应'
                : '正在处理任务',
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (elapsed != null && !elapsed.isNegative) ...<Widget>[
            const SizedBox(width: 7),
            Text(
              _formatElapsed(elapsed),
              style: TextStyle(
                color: palette.tertiaryText,
                fontSize: 11.5,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntry(BuildContext context, TimelineEntry entry) {
    if (entry.type == 'marker' || entry.type == 'system') {
      final text = entry.displayText;
      if (text.isEmpty) return const SizedBox.shrink();
      return _MarkerRow(text: text);
    }
    if (entry.isTool) return _ToolRow(entry: entry);
    if (entry.isReasoning) return _ReasoningRow(entry: entry);
    if (entry.type == 'message' || entry.isLocal) {
      return TimelineMessageRow(
        entry: entry,
        api: widget.app.api!,
        onRetry: () => _showFailedMessage(context, entry),
      );
    }
    return const SizedBox.shrink();
  }

  List<TimelineEntry> _visibleEntries(List<TimelineEntry> source) {
    return source
        .where(
          (item) =>
              !item.isHidden &&
              !item.isTurnBoundary &&
              (item.displayText.trim().isNotEmpty ||
                  item.attachments.isNotEmpty ||
                  item.isLocal),
        )
        .toList(growable: false);
  }

  Future<void> _requestTakeover(BuildContext context, bool enabled) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(enabled ? '接管此会话？' : '取消接管？'),
          content: Text(
            enabled ? '接管后，你可以从这台手机继续向智能体发送消息。' : '取消接管后，此会话将恢复为只读。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(enabled ? '接管' : '取消接管'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) await _controller.setTakeover(enabled);
  }

  Future<void> _confirmInterrupt(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('停止当前任务？'),
          content: const Text('智能体将停止继续执行，已经产生的内容会保留。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('停止'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) await _controller.interrupt();
  }

  Future<void> _showFailedMessage(
    BuildContext context,
    TimelineEntry entry,
  ) async {
    if (entry.deliveryState != DeliveryState.failed) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('消息未发送'),
          content: Text(
            entry.localFailure?.trim().isNotEmpty == true
                ? entry.localFailure!
                : '这次发送没有得到服务器确认。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('关闭'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _controller.retry(entry);
              },
              child: const Text('重试'),
            ),
          ],
        );
      },
    );
  }

  String _formatElapsed(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}

class TimelineMessageRow extends StatelessWidget {
  const TimelineMessageRow({
    super.key,
    required this.entry,
    required this.api,
    required this.onRetry,
  });

  final TimelineEntry entry;
  final ApiClient api;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final user = entry.isUser || entry.isLocal;
    final attachments = entry.attachments;
    final content = <Widget>[
      if (attachments.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: user ? WrapAlignment.end : WrapAlignment.start,
            children: attachments
                .map(
                  (attachment) =>
                      _AttachmentView(attachment: attachment, api: api),
                )
                .toList(growable: false),
          ),
        ),
      if (entry.displayText.trim().isNotEmpty)
        user
            ? _UserText(text: entry.displayText)
            : _AssistantMarkdown(text: entry.displayText, api: api),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 22,
            child: Padding(
              padding: const EdgeInsets.only(top: 7),
              child: MessageDeliveryIndicator(entry: entry, onTap: onRetry),
            ),
          ),
          Expanded(
            child: Align(
              alignment: user ? Alignment.centerRight : Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth:
                      MediaQuery.sizeOf(context).width * (user ? 0.84 : 1),
                ),
                child: user
                    ? Container(
                        padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                        decoration: BoxDecoration(
                          color: palette.sidebarSelection,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(6),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: content,
                        ),
                      )
                    : SelectionArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: content,
                        ),
                      ),
              ),
            ),
          ),
          if (!user) const SizedBox(width: 14),
        ],
      ),
    );
  }
}

class MessageDeliveryIndicator extends StatelessWidget {
  const MessageDeliveryIndicator({
    super.key,
    required this.entry,
    required this.onTap,
  });

  final TimelineEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!entry.isUser) {
      return const SizedBox.shrink(
        key: ValueKey<String>('message-delivery-none'),
      );
    }
    final palette = context.palette;
    return switch (entry.deliveryState) {
      DeliveryState.sending => const SizedBox(
        key: ValueKey<String>('message-delivery-sending'),
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.6),
      ),
      DeliveryState.failed => GestureDetector(
        key: const ValueKey<String>('message-delivery-failed'),
        onTap: onTap,
        child: Tooltip(
          message: '消息发送失败',
          child: Icon(LucideIcons.circleAlert, size: 15, color: palette.danger),
        ),
      ),
      DeliveryState.sent || null => const SizedBox.shrink(
        key: ValueKey<String>('message-delivery-sent'),
      ),
    };
  }
}

class _UserText extends StatelessWidget {
  const _UserText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.left,
      style: const TextStyle(fontSize: 15.5, height: 1.43),
    );
  }
}

class _AssistantMarkdown extends StatelessWidget {
  const _AssistantMarkdown({required this.text, required this.api});

  final String text;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final theme = Theme.of(context);
    final style = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: const TextStyle(fontSize: 15.5, height: 1.55),
      h1: const TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      h2: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.3,
      ),
      h3: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      blockSpacing: 10,
      listIndent: 22,
      code: TextStyle(
        fontFamily: 'Menlo',
        fontSize: 13,
        backgroundColor: palette.groupedFill,
        color: palette.foreground,
      ),
      codeblockDecoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.stroke),
      ),
      codeblockPadding: const EdgeInsets.all(12),
      blockquoteDecoration: BoxDecoration(
        color: palette.groupedFill,
        border: Border(left: BorderSide(color: palette.stroke, width: 3)),
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.stroke)),
      ),
      a: TextStyle(
        color: palette.info,
        decoration: TextDecoration.underline,
        decorationColor: palette.info,
      ),
    );
    return MarkdownBody(
      data: text,
      styleSheet: style,
      onTapLink: (text, href, title) {
        if (href == null) return;
        final uri = Uri.tryParse(href);
        if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
      },
      imageBuilder: (uri, title, alt) {
        final target = _resolveUri(uri);
        if (target == null) {
          return _BrokenImage(label: alt ?? title ?? '图片');
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              target.toString(),
              headers: _authHeaders(target),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  _BrokenImage(label: alt ?? title ?? '图片'),
            ),
          ),
        );
      },
    );
  }

  Uri? _resolveUri(Uri uri) {
    if (uri.hasScheme) return uri;
    return Uri.tryParse(api.serverUrl)?.resolveUri(uri);
  }

  Map<String, String> _authHeaders(Uri target) {
    final base = Uri.parse(api.serverUrl);
    if (target.host != base.host || target.scheme != base.scheme) {
      return const <String, String>{};
    }
    final token = api.token;
    return token == null
        ? const <String, String>{}
        : <String, String>{'Authorization': 'Bearer $token'};
  }
}

class _AttachmentView extends StatelessWidget {
  const _AttachmentView({required this.attachment, required this.api});

  final TimelineAttachment attachment;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final url = attachment.url;
    if (attachment.isImage && url != null) {
      final parsed = Uri.tryParse(url);
      final base = Uri.parse(api.serverUrl);
      final target = parsed == null
          ? null
          : parsed.hasScheme
          ? parsed
          : base.resolveUri(parsed);
      if (target == null) return _BrokenImage(label: attachment.name);
      final token = api.token;
      final headers =
          token != null &&
              target.host == base.host &&
              target.scheme == base.scheme
          ? <String, String>{'Authorization': 'Bearer $token'}
          : const <String, String>{};
      return ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240, maxHeight: 220),
          child: Image.network(
            target.toString(),
            headers: headers,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _BrokenImage(label: attachment.name),
          ),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(maxWidth: 230),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.file, size: 17, color: palette.secondaryText),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              attachment.name.isEmpty ? '附件' : attachment.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrokenImage extends StatelessWidget {
  const _BrokenImage({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.imageOff, size: 16, color: palette.tertiaryText),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(color: palette.secondaryText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ToolRow extends StatefulWidget {
  const _ToolRow({required this.entry});

  final TimelineEntry entry;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = widget.entry.displayText.trim().isEmpty
        ? '工具调用'
        : widget.entry.displayText;
    return Padding(
      padding: const EdgeInsets.only(left: 22, bottom: 9),
      child: Material(
        color: palette.groupedFill,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      widget.entry.type == 'file_change'
                          ? LucideIcons.filePenLine
                          : LucideIcons.terminal,
                      size: 14,
                      color: palette.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(
                      _expanded
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronRight,
                      size: 14,
                      color: palette.tertiaryText,
                    ),
                  ],
                ),
                if (_expanded) ...<Widget>[
                  const SizedBox(height: 9),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        widget.entry.raw.toString(),
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          color: palette.secondaryText,
                          fontSize: 11.5,
                          height: 1.45,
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

class _ReasoningRow extends StatefulWidget {
  const _ReasoningRow({required this.entry});

  final TimelineEntry entry;

  @override
  State<_ReasoningRow> createState() => _ReasoningRowState();
}

class _ReasoningRowState extends State<_ReasoningRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = widget.entry.displayText.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 22, bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(LucideIcons.sparkles, size: 14, color: palette.tertiaryText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _expanded ? text : '思考过程',
                  maxLines: _expanded ? 20 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.tertiaryText,
                    fontSize: 12,
                    height: 1.5,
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

class _MarkerRow extends StatelessWidget {
  const _MarkerRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 5, 12, 12),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.info, size: 13, color: palette.tertiaryText),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: palette.tertiaryText, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
