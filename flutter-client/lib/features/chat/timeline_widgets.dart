import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'timeline_presentation.dart';

typedef TimelineMarkdownBuilder = Widget Function(String text, bool compact);

class TimelineGroupView extends StatelessWidget {
  const TimelineGroupView({
    super.key,
    required this.group,
    required this.expanded,
    required this.onToggle,
    required this.builder,
  });

  final TimelineGroup group;
  final bool expanded;
  final VoidCallback onToggle;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    if (group.kind == TimelineGroupKind.single) return builder(context);
    final symbol = switch (group.kind) {
      TimelineGroupKind.agents => 'person.2',
      TimelineGroupKind.reconnect => 'wifi.slash',
      TimelineGroupKind.tools => 'hammer',
      TimelineGroupKind.single => 'hammer',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        TimelineFoldHeader(
          title: group.title,
          symbol: symbol,
          status: group.status,
          expanded: expanded,
          onTap: onToggle,
        ),
        if (expanded) Builder(builder: builder),
      ],
    );
  }
}

class TimelineEventView extends StatelessWidget {
  const TimelineEventView({
    super.key,
    required this.entry,
    required this.cwd,
    required this.expanded,
    required this.onToggle,
    required this.onOpenFile,
    required this.buildMarkdown,
  });

  final TimelineEntry entry;
  final String? cwd;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<String> onOpenFile;
  final TimelineMarkdownBuilder buildMarkdown;

  @override
  Widget build(BuildContext context) {
    final value = TimelinePresentation(
      content: entry.content,
      entry: entry,
      cwd: cwd,
    );
    switch (value.kind) {
      case TimelinePresentationKind.reasoning:
        final text = timelineReasoningText(entry.content);
        if (text.isEmpty || timelineInlineSummary(text) != null) {
          return TimelineMarkerRow(
            title: value.title,
            symbol: value.symbol,
            status: entry.status,
          );
        }
        return TimelineFold(
          title: value.title,
          symbol: value.symbol,
          status: entry.status,
          expanded: expanded,
          onToggle: onToggle,
          child: Padding(
            padding: const EdgeInsets.only(left: 24, top: 4),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: context.palette.secondaryText,
                fontSize: 12.5,
              ),
              child: buildMarkdown(text, true),
            ),
          ),
        );
      case TimelinePresentationKind.compact:
        return TimelineCompactRow(
          title: value.title,
          failure: timelineStatusIsFailure(entry.status),
        );
      case TimelinePresentationKind.tool:
        if (value.hasToolDetails) {
          return TimelineFold(
            title: value.title,
            symbol: value.symbol,
            status: entry.status,
            expanded: expanded,
            onToggle: onToggle,
            child: TimelineToolDetails(value: value, onOpenFile: onOpenFile),
          );
        }
        return TimelineMarkerRow(
          title: value.title,
          symbol: value.symbol,
          status: entry.status,
        );
      case TimelinePresentationKind.artifact:
        final path = value.filePath;
        final external = value.externalURL;
        return TimelineMarkerRow(
          title: value.title,
          symbol: value.symbol,
          status: entry.status,
          accessory: path != null || external != null ? 'arrow.up.right' : null,
          onTap: path != null
              ? () => onOpenFile(path)
              : external != null
              ? () => unawaited(
                  launchUrl(external, mode: LaunchMode.externalApplication),
                )
              : null,
        );
      case TimelinePresentationKind.marker:
        if (stringValue(entry.content['kind']) == 'goal') {
          final goal = asJsonMap(entry.content['goal']);
          final goalStatus = stringValue(goal['status']);
          if (goalStatus == 'complete') {
            final seconds = goal['timeUsedSeconds'] == null
                ? null
                : intValue(goal['timeUsedSeconds']);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                seconds == null ? '目标已完成' : '目标已完成，用时 $seconds 秒',
                style: TextStyle(
                  color: context.palette.secondaryText,
                  fontSize: 12.5,
                ),
              ),
            );
          }
          if (goalStatus == 'failed') {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '目标未完成',
                style: TextStyle(
                  color: context.palette.secondaryText,
                  fontSize: 12.5,
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        }
        final detail = value.detailText;
        if (detail != null) {
          return TimelineFold(
            title: value.title,
            symbol: value.symbol,
            status: entry.status,
            expanded: expanded,
            onToggle: onToggle,
            child: TimelineCodePanel(label: 'Details', code: detail),
          );
        }
        return TimelineMarkerRow(
          title: value.title,
          symbol: value.symbol,
          status: entry.status,
          wrapsText:
              stringValue(entry.content['code']) == 'model_request_retry',
        );
    }
  }
}

class TimelineCompactRow extends StatelessWidget {
  const TimelineCompactRow({
    super.key,
    required this.title,
    required this.failure,
  });

  final String title;
  final bool failure;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Expanded(child: Divider(height: 1, color: palette.stroke)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              title,
              style: TextStyle(
                color: failure ? palette.danger : palette.secondaryText,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Divider(height: 1, color: palette.stroke)),
        ],
      ),
    );
  }
}

class TimelineFold extends StatelessWidget {
  const TimelineFold({
    super.key,
    required this.title,
    required this.symbol,
    required this.status,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final String symbol;
  final String status;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        TimelineFoldHeader(
          title: title,
          symbol: symbol,
          status: status,
          expanded: expanded,
          onTap: onToggle,
        ),
        if (expanded) child,
      ],
    );
  }
}

class TimelineFoldHeader extends StatelessWidget {
  const TimelineFoldHeader({
    super.key,
    required this.title,
    required this.symbol,
    required this.status,
    required this.expanded,
    required this.onTap,
  });

  final String title;
  final String symbol;
  final String status;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      value: expanded ? '已展开' : '已折叠',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: TimelineMarkerRow(
          title: title,
          symbol: symbol,
          status: status,
          expanded: expanded,
        ),
      ),
    );
  }
}

class TimelineMarkerRow extends StatelessWidget {
  const TimelineMarkerRow({
    super.key,
    required this.title,
    required this.symbol,
    required this.status,
    this.expanded,
    this.accessory,
    this.wrapsText = false,
    this.onTap,
  });

  final String title;
  final String symbol;
  final String status;
  final bool? expanded;
  final String? accessory;
  final bool wrapsText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final failure = timelineStatusIsFailure(status);
    final active = timelineStatusIsActive(status) && !failure;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        crossAxisAlignment: wrapsText
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: <Widget>[
          if (expanded != null)
            SizedBox(
              width: 14,
              height: wrapsText ? 32 : null,
              child: Center(
                child: AppSymbol(
                  expanded! ? 'chevron.down' : 'chevron.right',
                  size: 10,
                  color: failure ? palette.danger : palette.foreground,
                ),
              ),
            ),
          SizedBox(
            width: 22,
            height: wrapsText ? 32 : null,
            child: Center(
              child: AppSymbol(
                symbol,
                size: 15,
                color: failure ? palette.danger : palette.foreground,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TimelineMarkerShimmer(
              active: active,
              child: Text(
                title,
                maxLines: wrapsText ? null : 1,
                overflow: wrapsText ? null : TextOverflow.ellipsis,
                style: TextStyle(
                  color: failure ? palette.danger : palette.foreground,
                  fontFamily: 'Menlo',
                  fontSize: 13.5,
                  height: 1.35,
                ),
              ),
            ),
          ),
          if (accessory != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: AppSymbol(
                accessory!,
                size: 14,
                color: failure ? palette.danger : palette.foreground,
              ),
            ),
        ],
      ),
    );
    return Semantics(
      value: timelineStatusLabel(status),
      child: onTap == null
          ? row
          : InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: row,
            ),
    );
  }
}

class TimelineMarkerShimmer extends StatefulWidget {
  const TimelineMarkerShimmer({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<TimelineMarkerShimmer> createState() => _TimelineMarkerShimmerState();
}

class _TimelineMarkerShimmerState extends State<TimelineMarkerShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant TimelineMarkerShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (widget.active && !MediaQuery.disableAnimationsOf(context)) {
        _controller.repeat();
      } else {
        _controller
          ..stop()
          ..value = 0;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final color = context.palette.foreground;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final position = _controller.value * 2 - 1;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(position - 0.7, 0),
              end: Alignment(position + 0.7, 0),
              colors: <Color>[
                color.withValues(alpha: 0.52),
                color,
                color.withValues(alpha: 0.52),
              ],
              stops: const <double>[0, 0.5, 1],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

class TimelineToolDetails extends StatelessWidget {
  const TimelineToolDetails({
    super.key,
    required this.value,
    required this.onOpenFile,
  });

  final TimelinePresentation value;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final changes = value.changes;
    final children = <Widget>[
      if (value.command != null)
        TimelineCodePanel(label: 'Command', code: value.command!),
      if (value.inputText != null)
        TimelineCodePanel(label: 'Input', code: value.inputText!),
      for (final change in changes)
        TimelineFileChangeView(change: change, onOpenFile: onOpenFile),
      if (value.output != null)
        TimelineCodePanel(label: 'Output', code: value.output!),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 24, top: 4, bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

class TimelineFileChangeView extends StatelessWidget {
  const TimelineFileChangeView({
    super.key,
    required this.change,
    required this.onOpenFile,
  });

  final TimelineFileChange change;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final code = change.diff ?? change.code;
    return ColoredBox(
      color: palette.groupedFill.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            onTap: change.path == null ? null : () => onOpenFile(change.path!),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: <Widget>[
                    AppSymbol(
                      'doc.text',
                      size: 15,
                      color: palette.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: palette.groupedFill,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        change.actionLabel,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        change.displayPath.isEmpty
                            ? '未知文件'
                            : change.displayPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 12,
                          color: palette.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppSymbol(
                      'arrow.up.right',
                      size: 12,
                      color: palette.secondaryText,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (code != null)
            TimelineCodePanel(
              label: change.diff == null ? 'code' : 'diff',
              code: code,
              isDiff: change.diff != null,
            ),
        ],
      ),
    );
  }
}

class TimelineCodePanel extends StatefulWidget {
  const TimelineCodePanel({
    super.key,
    required this.label,
    required this.code,
    this.isDiff = false,
  });

  final String label;
  final String code;
  final bool isDiff;

  @override
  State<TimelineCodePanel> createState() => _TimelineCodePanelState();
}

class _TimelineCodePanelState extends State<TimelineCodePanel> {
  static const int _maximumDisplayCharacters = 200000;
  static const double _rowHeight = 19;
  bool _copied = false;
  Timer? _copiedTimer;
  List<TimelineDiffLine> _diffLines = const <TimelineDiffLine>[];
  String? _memoizedCode;
  String _displayCode = '';
  int _lineCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant TimelineCodePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code || oldWidget.isDiff != widget.isDiff) {
      _prepare();
    }
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _prepare() {
    if (_memoizedCode == widget.code) return;
    _memoizedCode = widget.code;
    _displayCode = widget.code.length > _maximumDisplayCharacters
        ? widget.code.substring(0, _maximumDisplayCharacters)
        : widget.code;
    _lineCount = '\n'.allMatches(_displayCode).length + 1;
    _diffLines = widget.isDiff
        ? TimelineDiff(_displayCode).lines
        : const <TimelineDiffLine>[];
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Color _diffColor(TimelineDiffKind kind) {
    final palette = context.palette;
    return switch (kind) {
      TimelineDiffKind.add => palette.positive,
      TimelineDiffKind.delete => palette.danger,
      TimelineDiffKind.hunk ||
      TimelineDiffKind.file ||
      TimelineDiffKind.annotation => palette.secondaryText,
      TimelineDiffKind.context => palette.foreground,
    };
  }

  @override
  Widget build(BuildContext context) {
    _prepare();
    final palette = context.palette;
    final height = math.min(
      320.0,
      math.max(76.0, _lineCount * _rowHeight + 24),
    );
    return ColoredBox(
      color: palette.groupedFill.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ColoredBox(
            color: palette.groupedFill.withValues(alpha: 0.3),
            child: SizedBox(
              height: 38,
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontFamily: 'Menlo',
                        fontSize: 12,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: Tooltip(
                      message: _copied ? '已复制' : '复制 ${widget.label}',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => unawaited(_copy()),
                        child: Center(
                          child: AppSymbol(
                            _copied ? 'checkmark' : 'doc.on.doc',
                            size: 15,
                            color: palette.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 0.7, color: palette.stroke),
          SizedBox(
            height: height,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: widget.isDiff
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (final line in _diffLines)
                            Container(
                              constraints: const BoxConstraints(
                                minHeight: _rowHeight,
                              ),
                              color:
                                  line.kind == TimelineDiffKind.add ||
                                      line.kind == TimelineDiffKind.delete
                                  ? _diffColor(
                                      line.kind,
                                    ).withValues(alpha: 0.09)
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  SizedBox(
                                    width: 10,
                                    child: Text(
                                      line.sign,
                                      style: TextStyle(
                                        color: _diffColor(line.kind),
                                        fontFamily: 'Menlo',
                                        fontSize: 12,
                                        height: _rowHeight / 12,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 34,
                                    child: Text(
                                      line.oldLine?.toString() ?? '',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: _diffColor(line.kind),
                                        fontFamily: 'Menlo',
                                        fontSize: 12,
                                        height: _rowHeight / 12,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 34,
                                    child: Text(
                                      line.newLine?.toString() ?? '',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: _diffColor(line.kind),
                                        fontFamily: 'Menlo',
                                        fontSize: 12,
                                        height: _rowHeight / 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SelectableText(
                                    line.text.isEmpty ? ' ' : line.text,
                                    style: TextStyle(
                                      color: _diffColor(line.kind),
                                      fontFamily: 'Menlo',
                                      fontSize: 12,
                                      height: _rowHeight / 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      )
                    : Padding(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText(
                          _displayCode,
                          style: const TextStyle(
                            fontFamily: 'Menlo',
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          if (_displayCode.length < widget.code.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                '预览已截断，复制可获取完整内容',
                style: TextStyle(color: palette.secondaryText, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class TimelineTurnReviewFooter extends StatelessWidget {
  const TimelineTurnReviewFooter({
    super.key,
    required this.action,
    required this.root,
    required this.hasOlderItems,
    required this.onOpenFile,
  });

  final TimelineTurnAction action;
  final String? root;
  final bool hasOlderItems;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    if (action.changes.isEmpty) return const SizedBox.shrink();
    final review = TimelineTurnReview.build(action.changes, root: root);
    if (review.files.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Semantics(
      button: true,
      hint: '查看本轮文件和 diff',
      child: InkWell(
        key: const ValueKey<String>('chat.turn.review'),
        onTap: () => unawaited(_showReview(context, review: review)),
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppSymbol('doc.text', size: 14, color: palette.secondaryText),
              const SizedBox(width: 6),
              Text(
                '${review.files.length} 个文件',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
              const SizedBox(width: 5),
              Text(
                '·',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
              const SizedBox(width: 5),
              Text(
                '+${review.additions}',
                style: TextStyle(
                  color: palette.positive,
                  fontSize: 12.5,
                  fontFamily: 'Menlo',
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '−${review.deletions}',
                style: TextStyle(
                  color: palette.danger,
                  fontSize: 12.5,
                  fontFamily: 'Menlo',
                ),
              ),
              const SizedBox(width: 5),
              AppSymbol(
                'chevron.right',
                size: 10,
                color: palette.secondaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showReview(
    BuildContext context, {
    required TimelineTurnReview review,
  }) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.88,
          child: _TimelineTurnReviewSheet(
            review: review,
            isPartial: hasOlderItems && action.startsMidTurn,
          ),
        );
      },
    );
    if (selected != null) onOpenFile(selected);
  }
}

class _TimelineTurnReviewSheet extends StatefulWidget {
  const _TimelineTurnReviewSheet({
    required this.review,
    required this.isPartial,
  });

  final TimelineTurnReview review;
  final bool isPartial;

  @override
  State<_TimelineTurnReviewSheet> createState() =>
      _TimelineTurnReviewSheetState();
}

class _TimelineTurnReviewSheetState extends State<_TimelineTurnReviewSheet> {
  final Set<String> _expanded = <String>{};

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.elevatedFill,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 52,
            child: Row(
              children: <Widget>[
                const SizedBox(width: 52),
                const Expanded(
                  child: Text(
                    '本轮文件变更',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Tooltip(
                    message: '关闭',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).pop(),
                      child: const Center(child: AppSymbol('xmark', size: 19)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 0.7, color: palette.stroke),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (widget.isPartial) ...<Widget>[
                  Text(
                    '此轮较早的记录尚未载入，当前显示已加载的文件变更。',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  '统计来自本轮记录的 diff；同一文件的多次修改按顺序保留。',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 12),
                for (final file in widget.review.files) ...<Widget>[
                  _reviewFile(context, file),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewFile(BuildContext context, TimelineTurnReviewFile file) {
    final palette = context.palette;
    final expanded = _expanded.contains(file.id);
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(
        color: palette.groupedFill.withValues(alpha: 0.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            InkWell(
              onTap: () {
                setState(() {
                  if (!_expanded.add(file.id)) _expanded.remove(file.id);
                });
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: <Widget>[
                      AppSymbol(
                        expanded ? 'chevron.down' : 'chevron.right',
                        size: 10,
                        color: palette.secondaryText,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          file.displayPath,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Menlo',
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '+${file.additions}',
                        style: TextStyle(
                          color: palette.positive,
                          fontFamily: 'Menlo',
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '−${file.deletions}',
                        style: TextStyle(
                          color: palette.danger,
                          fontFamily: 'Menlo',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (expanded) ...<Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      Text(
                        file.actionLabel,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed:
                            file.action == TimelineFileChangeAction.delete
                            ? null
                            : () => Navigator.of(context).pop(file.path),
                        icon: const AppSymbol('arrow.up.right', size: 13),
                        label: const Text('打开文件预览'),
                      ),
                    ],
                  ),
                ),
              ),
              if (file.patches.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '这条文件变更记录未提供 diff。',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              for (final patch in file.patches)
                TimelineCodePanel(
                  label: patch.isDiff ? 'diff' : 'code',
                  code: patch.text,
                  isDiff: patch.isDiff,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class TimelineTurnActionsBar extends StatefulWidget {
  const TimelineTurnActionsBar({super.key, required this.action});

  final TimelineTurnAction action;

  @override
  State<TimelineTurnActionsBar> createState() => _TimelineTurnActionsBarState();
}

class _TimelineTurnActionsBarState extends State<TimelineTurnActionsBar> {
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.action.copyText));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _share() async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    await SharePlus.instance.share(
      ShareParams(
        text: widget.action.copyText,
        subject: '回复',
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = widget.action.hasReplyText;
    return Transform.translate(
      offset: const Offset(-10, 0),
      child: Row(
        key: const ValueKey<String>('chat.turn.actions'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Tooltip(
              message: _copied ? '已复制' : '复制回复',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: enabled ? () => unawaited(_copy()) : null,
                child: Center(
                  child: AppSymbol(
                    _copied ? 'checkmark' : 'doc.on.doc',
                    size: 15,
                    color: enabled
                        ? palette.secondaryText
                        : palette.secondaryText.withValues(alpha: 0.38),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: Tooltip(
              message: '分享回复',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: enabled ? () => unawaited(_share()) : null,
                child: Center(
                  child: AppSymbol(
                    'square.and.arrow.up',
                    size: 15,
                    color: enabled
                        ? palette.secondaryText
                        : palette.secondaryText.withValues(alpha: 0.38),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
