import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_controls.dart';

class SessionComposer extends StatefulWidget {
  const SessionComposer({
    super.key,
    required this.session,
    required this.commands,
    required this.sending,
    required this.switchingTakeover,
    required this.canQueueWhileBusy,
    required this.onSend,
    required this.onTakeover,
    required this.onInterrupt,
    required this.onRefresh,
  });

  final SessionSummary session;
  final List<RuntimeCommand> commands;
  final bool sending;
  final bool switchingTakeover;
  final bool canQueueWhileBusy;
  final Future<bool> Function(String text, RuntimeCommand? command) onSend;
  final ValueChanged<bool> onTakeover;
  final VoidCallback onInterrupt;
  final Future<void> Function() onRefresh;

  @override
  State<SessionComposer> createState() => _SessionComposerState();
}

class _SessionComposerState extends State<SessionComposer> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  RuntimeCommand? _selectedCommand;
  bool _showSuggestions = false;

  bool get _canSend {
    if (!widget.session.takeover || widget.sending) return false;
    if (widget.session.status.isBusy && !widget.canQueueWhileBusy) return false;
    return _textController.text.trim().isNotEmpty || _selectedCommand != null;
  }

  @override
  void initState() {
    super.initState();
    _textController.addListener(_handleTextChanged);
  }

  void _handleTextChanged() {
    final text = _textController.text;
    final show =
        text.startsWith('/') &&
        !text.contains('\n') &&
        widget.commands.isNotEmpty;
    if (show != _showSuggestions && mounted) {
      setState(() => _showSuggestions = show);
    }
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.background,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_showSuggestions) _buildSuggestions(context),
            Container(
              decoration: BoxDecoration(
                color: palette.groupedFill,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: palette.stroke),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (_selectedCommand != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 9, 8, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SelectedCommandChip(
                          command: _selectedCommand!,
                          onRemove: _removeSelectedCommand,
                        ),
                      ),
                    ),
                  TextField(
                    key: const ValueKey<String>('composer-input'),
                    controller: _textController,
                    focusNode: _focusNode,
                    enabled: widget.session.takeover,
                    minLines: 1,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(fontSize: 16, height: 1.35),
                    decoration: InputDecoration(
                      hintText: widget.session.takeover
                          ? widget.session.status.isBusy &&
                                    !widget.canQueueWhileBusy
                                ? '当前任务执行中，暂不支持排队'
                                : '给 ${widget.session.runtimeName ?? '智能体'} 发送消息'
                          : '请先接管会话',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(7, 0, 7, 7),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 310;
                        return Row(
                          children: <Widget>[
                            GlassIconButton(
                              key: const ValueKey<String>('composer-add'),
                              icon: LucideIcons.plus,
                              tooltip: '添加',
                              onPressed: widget.session.takeover
                                  ? () => _showAddSheet(context)
                                  : null,
                              size: 40,
                              iconSize: 19,
                            ),
                            if (widget.session.status.isBusy) ...<Widget>[
                              const SizedBox(width: 8),
                              if (compact)
                                IconButton(
                                  key: const ValueKey<String>(
                                    'composer-interrupt',
                                  ),
                                  tooltip: '停止任务',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 40,
                                    height: 40,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(
                                    LucideIcons.square,
                                    size: 15,
                                  ),
                                  onPressed: widget.onInterrupt,
                                )
                              else
                                TextButton.icon(
                                  key: const ValueKey<String>(
                                    'composer-interrupt',
                                  ),
                                  onPressed: widget.onInterrupt,
                                  icon: const Icon(
                                    LucideIcons.square,
                                    size: 13,
                                  ),
                                  label: const Text('停止'),
                                ),
                            ],
                            const Spacer(),
                            if (!compact) ...<Widget>[
                              Text(
                                '接管',
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 2),
                            ],
                            SizedBox(
                              key: const ValueKey<String>(
                                'composer-takeover-switch',
                              ),
                              width: 44,
                              height: 40,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Semantics(
                                  label: '接管会话',
                                  child: Switch.adaptive(
                                    value: widget.session.takeover,
                                    onChanged: widget.switchingTakeover
                                        ? null
                                        : widget.onTakeover,
                                  ),
                                ),
                              ),
                            ),
                            Container(
                              width: 0.7,
                              height: 24,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              color: palette.stroke,
                            ),
                            ComposerSendButton(
                              enabled: _canSend,
                              sending: widget.sending,
                              onPressed: _send,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestions(BuildContext context) {
    final palette = context.palette;
    final query = _textController.text.substring(1).trim().toLowerCase();
    final matches = widget.commands
        .where(
          (command) =>
              query.isEmpty ||
              command.id.toLowerCase().contains(query) ||
              command.title.toLowerCase().contains(query),
        )
        .take(6)
        .toList(growable: false);
    if (matches.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey<String>('composer-suggestions'),
      constraints: const BoxConstraints(maxHeight: 250),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.stroke),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 6),
        shrinkWrap: true,
        itemCount: matches.length,
        separatorBuilder: (_, _) => Divider(
          height: 0.7,
          indent: 14,
          endIndent: 14,
          color: palette.stroke,
        ),
        itemBuilder: (context, index) {
          final command = matches[index];
          return InkWell(
            key: ValueKey<String>('composer-command-${command.id}'),
            onTap: command.enabled
                ? () {
                    setState(() {
                      _selectedCommand = command;
                      _showSuggestions = false;
                      _textController.clear();
                    });
                    _focusNode.requestFocus();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.terminal,
                    size: 17,
                    color: palette.secondaryText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '/${command.id}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (command.description?.isNotEmpty == true)
                          Text(
                            command.description!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (command.acceptsArgs)
                    Text(
                      '可带参数',
                      style: TextStyle(
                        color: palette.tertiaryText,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _removeSelectedCommand() {
    setState(() => _selectedCommand = null);
    _focusNode.requestFocus();
  }

  Future<void> _send() async {
    if (!_canSend) return;
    final text = _textController.text.trim();
    final command = _selectedCommand;
    if (text.isEmpty && command == null) return;
    final accepted = await widget.onSend(text, command);
    if (!accepted || !mounted) return;
    setState(() {
      _textController.clear();
      _selectedCommand = null;
      _showSuggestions = false;
    });
    _focusNode.requestFocus();
  }

  Future<void> _showAddSheet(BuildContext context) async {
    HapticFeedback.selectionClick();
    final palette = context.palette;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  '添加到当前会话',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                _AddSheetRow(
                  icon: LucideIcons.terminal,
                  title: '选择一个命令',
                  subtitle: '也可以直接在输入框输入斜杠',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _focusNode.requestFocus();
                    _textController.value = const TextEditingValue(
                      text: '/',
                      selection: TextSelection.collapsed(offset: 1),
                    );
                  },
                ),
                _AddSheetRow(
                  icon: widget.session.status.isBusy
                      ? LucideIcons.square
                      : LucideIcons.refreshCw,
                  title: widget.session.status.isBusy ? '停止当前任务' : '刷新会话',
                  subtitle: widget.session.status.isBusy
                      ? '保留已生成的内容'
                      : '重新同步最新状态',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    if (widget.session.status.isBusy) {
                      widget.onInterrupt();
                    } else {
                      widget.onRefresh();
                    }
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  '附件上传会在统一上传流程接入后开放。',
                  style: TextStyle(color: palette.tertiaryText, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AddSheetRow extends StatelessWidget {
  const _AddSheetRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: palette.groupedFill,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, size: 19),
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: palette.secondaryText, fontSize: 12),
      ),
      onTap: onTap,
    );
  }
}

class SelectedCommandChip extends StatelessWidget {
  const SelectedCommandChip({
    super.key,
    required this.command,
    required this.onRemove,
  });

  final RuntimeCommand command;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      key: const ValueKey<String>('composer-command-chip'),
      height: 44,
      decoration: BoxDecoration(
        color: palette.sidebarSelection,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(width: 10),
          Icon(LucideIcons.terminal, size: 14, color: palette.secondaryText),
          const SizedBox(width: 6),
          Text(
            '/${command.id}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 2),
          SizedBox(
            key: const ValueKey<String>('composer-command-remove'),
            width: 40,
            height: 40,
            child: IconButton(
              tooltip: '移除命令',
              padding: EdgeInsets.zero,
              icon: const Icon(LucideIcons.x, size: 17),
              onPressed: onRemove,
            ),
          ),
        ],
      ),
    );
  }
}

class ComposerSendButton extends StatelessWidget {
  const ComposerSendButton({
    super.key,
    required this.enabled,
    required this.sending,
    required this.onPressed,
  });

  final bool enabled;
  final bool sending;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      key: const ValueKey<String>('composer-send'),
      width: 40,
      height: 40,
      child: Material(
        color: enabled ? palette.strongFill : palette.sidebarSelection,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onPressed : null,
          child: Center(
            child: sending
                ? SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: palette.strongForeground,
                    ),
                  )
                : Icon(
                    LucideIcons.arrowUp,
                    size: 20,
                    color: enabled
                        ? palette.strongForeground
                        : palette.tertiaryText,
                  ),
          ),
        ),
      ),
    );
  }
}
