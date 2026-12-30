import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

const double _composerHorizontalInset = AppMetrics.composerHorizontalInset;
const double _maximumContentWidth = AppMetrics.maximumContentWidth;
const double _diameter = AppMetrics.composerDiameter;
const double _touchTarget = AppMetrics.composerTouchTarget;
const double _sendDiameter = AppMetrics.composerSendDiameter;
const double _controlIconSize = AppMetrics.composerIconSize;
const double _stopIconSize = AppMetrics.composerStopIconSize;
const double _collapsedInset = AppMetrics.composerCollapsedInset;
const double _collapsedRadius = AppMetrics.composerCollapsedRadius;
const double _expandedRadius = AppMetrics.composerExpandedRadius;
const double _textInset = AppMetrics.composerTextInset;
const double _textToActions = AppMetrics.composerTextToActions;
const double _expandedBottomInset = AppMetrics.composerExpandedBottomInset;
const double _collapsedTextGap = AppMetrics.composerCollapsedTextGap;
const double _maximumAttachmentBytes = 25 * 1024 * 1024;
const int _maximumAttachments = 5;

typedef ComposerSelectionUpdate =
    Future<bool> Function({
      String? modelSelectionId,
      String? permissionSelectionId,
    });
typedef ComposerSendHandler =
    Future<bool> Function(
      String text,
      RuntimeCommand? command,
      List<ComposerAttachmentDraft> attachments,
    );

/// Shared state for the composer, its attachment tray and the options drawer.
/// The page renders the drawer as a sibling overlay, matching SwiftUI's
/// composer-anchored ZStack instead of floating the drawer over the composer.
class SessionComposerController extends ChangeNotifier {
  final List<ComposerAttachmentDraft> _attachments =
      <ComposerAttachmentDraft>[];
  bool _optionsOpen = false;
  bool _importing = false;
  String? _error;
  String? _rejectedSubmissionText;
  List<String> _rejectedSubmissionAttachmentIds = const <String>[];
  int _clearRevision = 0;

  bool get optionsOpen => _optionsOpen;
  bool get importing => _importing;
  String? get error => _error;
  int get clearRevision => _clearRevision;
  String? get submissionTextToClear => _rejectedSubmissionText;
  List<String> get submissionAttachmentIdsToClear =>
      _rejectedSubmissionAttachmentIds;
  List<ComposerAttachmentDraft> get attachments =>
      List<ComposerAttachmentDraft>.unmodifiable(_attachments);

  void openOptions() {
    if (_optionsOpen) return;
    _optionsOpen = true;
    notifyListeners();
  }

  void closeOptions() {
    if (!_optionsOpen) return;
    _optionsOpen = false;
    notifyListeners();
  }

  void toggleOptions() {
    _optionsOpen = !_optionsOpen;
    notifyListeners();
  }

  void removeAttachment(String id) {
    final before = _attachments.length;
    _attachments.removeWhere((item) => item.id == id);
    if (_attachments.length != before) notifyListeners();
  }

  void clearAttachments() {
    if (_attachments.isEmpty) return;
    _attachments.clear();
    notifyListeners();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  void recordRejectedSubmission(
    String text,
    List<ComposerAttachmentDraft> attachments,
  ) {
    _rejectedSubmissionText = text;
    _rejectedSubmissionAttachmentIds = attachments
        .map((attachment) => attachment.id)
        .toList(growable: false);
  }

  void clearRecordedSubmission() {
    _clearRevision += 1;
    notifyListeners();
  }

  Future<void> pickAttachments({required bool imagesOnly}) async {
    if (_importing) return;
    _optionsOpen = false;
    _error = null;
    _importing = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 340));
    try {
      final result = await FilePicker.pickFiles(
        allowMultiple: true,
        type: imagesOnly ? FileType.image : FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      var exceededCount = result.files.length > _maximumAttachments;
      for (final file in result.files) {
        if (_attachments.length >= _maximumAttachments) {
          exceededCount = true;
          break;
        }
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) {
          _error = '文件为空。';
          continue;
        }
        if (bytes.length > _maximumAttachmentBytes) {
          _error = '单个附件请控制在 25 MiB 以内。';
          continue;
        }
        _attachments.add(
          ComposerAttachmentDraft(
            id: _attachmentId(),
            name: file.name,
            mediaType: _mediaTypeFor(file.name, imagesOnly: imagesOnly),
            bytes: bytes,
            previewBytes: imagesOnly ? bytes : null,
          ),
        );
      }
      if (exceededCount) {
        _error = '每条消息最多添加 5 个附件。';
      }
    } catch (error) {
      _error = '无法添加附件：$error';
    } finally {
      _importing = false;
      notifyListeners();
    }
  }

  static int _sequence = 0;

  static String _attachmentId() {
    _sequence += 1;
    return 'composer-${DateTime.now().microsecondsSinceEpoch}-$_sequence';
  }

  static String _mediaTypeFor(String name, {required bool imagesOnly}) {
    final extension = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : '';
    return switch (extension) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'heic' || 'heif' => 'image/heic',
      'pdf' => 'application/pdf',
      'txt' || 'md' || 'log' => 'text/plain',
      'json' => 'application/json',
      _ => imagesOnly ? 'image/jpeg' : 'application/octet-stream',
    };
  }
}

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
    this.controller,
    this.canAttach = true,
    this.canInterrupt = true,
    this.canChangeTakeover = true,
    this.showTakeover = true,
    this.goalMode = false,
    this.onCancelGoalMode,
    this.placeholder = '询问 Agents',
    this.maximumEditorHeight = 160,
    this.onExpansionChanged,
    this.initialText = '',
    this.enabled = true,
  });

  final SessionSummary session;
  final List<RuntimeCommand> commands;
  final bool sending;
  final bool switchingTakeover;
  final bool canQueueWhileBusy;
  final ComposerSendHandler onSend;
  final ValueChanged<bool> onTakeover;
  final VoidCallback onInterrupt;
  final Future<void> Function() onRefresh;
  final SessionComposerController? controller;
  final bool canAttach;
  final bool canInterrupt;
  final bool canChangeTakeover;
  final bool showTakeover;
  final bool goalMode;
  final VoidCallback? onCancelGoalMode;
  final String placeholder;
  final double maximumEditorHeight;
  final ValueChanged<bool>? onExpansionChanged;
  final String initialText;
  final bool enabled;

  @override
  State<SessionComposer> createState() => _SessionComposerState();
}

class _SessionComposerState extends State<SessionComposer> {
  late SessionComposerController _attachments;
  late final bool _ownsController;
  late final TextEditingController _text;
  late final FocusNode _focus;
  RuntimeCommand? _selectedCommand;
  String? _suggestionsDismissedFor;
  bool _sendingRequest = false;
  bool? _lastExpanded;
  int _seenClearRevision = 0;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _attachments = widget.controller ?? SessionComposerController();
    _attachments.addListener(_onAttachmentsChanged);
    _text = TextEditingController(text: widget.initialText);
    _focus = FocusNode();
    _focus.addListener(_onFocusChanged);
    _text.addListener(_onTextChanged);
    _seenClearRevision = _attachments.clearRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportExpansionIfNeeded();
    });
  }

  @override
  void didUpdateWidget(covariant SessionComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _attachments.removeListener(_onAttachmentsChanged);
      _attachments = widget.controller ?? SessionComposerController();
      _attachments.addListener(_onAttachmentsChanged);
      _seenClearRevision = _attachments.clearRevision;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportExpansionIfNeeded();
    });
  }

  @override
  void dispose() {
    _attachments.removeListener(_onAttachmentsChanged);
    if (_ownsController) _attachments.dispose();
    _focus
      ..removeListener(_onFocusChanged)
      ..dispose();
    _text
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  bool get _expanded =>
      _focus.hasFocus ||
      _text.text.isNotEmpty ||
      _attachments.attachments.isNotEmpty ||
      _selectedCommand != null ||
      widget.goalMode;

  bool get _hasSendableContent =>
      _text.text.trim().isNotEmpty ||
      _attachments.attachments.isNotEmpty ||
      _selectedCommand != null;

  bool get _isRunning => widget.session.status.isBusy;

  bool get _queueMode => widget.canQueueWhileBusy;

  bool get _showsStop => _isRunning && !(_queueMode && _hasSendableContent);

  bool get _sendEnabled {
    if (!widget.enabled ||
        widget.sending ||
        _sendingRequest ||
        _attachments.importing ||
        !widget.session.takeover) {
      return false;
    }
    if (_showsStop) return widget.canInterrupt;
    if (!_hasSendableContent) return false;
    if (_isRunning && !_queueMode) return false;
    if (_selectedCommand != null && _attachments.attachments.isNotEmpty) {
      return false;
    }
    if (_resolvedCommandForCurrentDraft() != null &&
        _attachments.attachments.isNotEmpty) {
      return false;
    }
    return true;
  }

  void _onFocusChanged() {
    if (_focus.hasFocus && _attachments.optionsOpen) {
      _attachments.closeOptions();
    }
    if (mounted) setState(() {});
    _reportExpansionIfNeeded();
  }

  void _onTextChanged() {
    if (_suggestionsDismissedFor != null && !_text.text.startsWith('/')) {
      _suggestionsDismissedFor = null;
    }
    if (_selectedCommand != null && _text.text.startsWith('/')) {
      _selectedCommand = null;
    }
    if (mounted) setState(() {});
    _reportExpansionIfNeeded();
  }

  void _onAttachmentsChanged() {
    if (_seenClearRevision != _attachments.clearRevision) {
      _seenClearRevision = _attachments.clearRevision;
      scheduleMicrotask(_clearRecordedSubmissionIfUnchanged);
    }
    if (mounted) setState(() {});
    _reportExpansionIfNeeded();
  }

  void _clearRecordedSubmissionIfUnchanged() {
    if (!mounted) return;
    final expectedText = _attachments.submissionTextToClear;
    final expectedAttachments = _attachments.submissionAttachmentIdsToClear;
    if (expectedText == null) return;
    final currentAttachments = _attachments.attachments
        .map((attachment) => attachment.id)
        .toList(growable: false);
    if (_text.text != expectedText ||
        !_listEquals(currentAttachments, expectedAttachments)) {
      return;
    }
    _text.clear();
    _attachments.clearAttachments();
  }

  void _reportExpansionIfNeeded() {
    final expanded = _expanded;
    if (_lastExpanded == expanded) return;
    _lastExpanded = expanded;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onExpansionChanged?.call(expanded);
    });
  }

  String? get _slashQuery {
    if (!_text.text.startsWith('/')) return null;
    final suffix = _text.text.substring(1);
    if (suffix.contains('\n') || suffix.contains(RegExp(r'\s'))) {
      return null;
    }
    return suffix.toLowerCase();
  }

  List<RuntimeCommand> get _suggestions {
    final query = _slashQuery;
    if (query == null) return const <RuntimeCommand>[];
    return widget.commands
        .where(
          (command) =>
              command.enabled &&
              (command.id.toLowerCase().contains(query) ||
                  command.title.toLowerCase().contains(query)),
        )
        .toList(growable: false);
  }

  bool get _showSuggestions {
    if (!widget.enabled ||
        _attachments.optionsOpen ||
        _attachments.attachments.isNotEmpty ||
        _selectedCommand != null) {
      return false;
    }
    if (_slashQuery == null) return false;
    if (_suggestionsDismissedFor == _text.text) return false;
    return true;
  }

  RuntimeCommand? _resolvedCommandForCurrentDraft() {
    if (_selectedCommand != null) return _selectedCommand;
    final raw = _text.text.trim();
    if (!raw.startsWith('/')) return null;
    final firstSpace = raw.indexOf(RegExp(r'\s'));
    final token =
        (firstSpace < 0 ? raw.substring(1) : raw.substring(1, firstSpace))
            .toLowerCase();
    if (token.isEmpty) return null;
    for (final command in widget.commands) {
      if (command.enabled && command.id.toLowerCase() == token) {
        return command;
      }
    }
    return null;
  }

  String _commandArguments(RuntimeCommand command, String raw) {
    final trimmed = raw.trimLeft();
    final expected = '/${command.id}';
    if (!trimmed.toLowerCase().startsWith(expected.toLowerCase())) {
      return raw.trim();
    }
    return trimmed.substring(expected.length).trim();
  }

  void _chooseCommand(RuntimeCommand command) {
    if (!widget.enabled) return;
    if (command.acceptsArgs) {
      setState(() {
        _selectedCommand = command;
        _text.clear();
        _suggestionsDismissedFor = null;
      });
      _focus.requestFocus();
      return;
    }
    final args = _commandArguments(command, _text.text);
    setState(() {
      _selectedCommand = command;
      _text.text = args;
      _suggestionsDismissedFor = null;
    });
    _focus.unfocus();
    unawaited(_submit());
  }

  Future<void> _submit() async {
    if (!_sendEnabled || _sendingRequest) return;
    final command = _resolvedCommandForCurrentDraft();
    if (command != null && _attachments.attachments.isNotEmpty) {
      _showNotice('运行指令前请移除附件；草稿会保留。');
      return;
    }
    final rawText = _text.text;
    final content = command == null
        ? rawText.trim()
        : _selectedCommand != null
        ? rawText.trim()
        : _commandArguments(command, rawText);
    final hadSelection = _selectedCommand != null;
    final submittedText = _text.text;
    final submittedAttachments = _attachments.attachments
        .map((attachment) => attachment.id)
        .toList(growable: false);
    setState(() => _sendingRequest = true);
    final accepted = await widget.onSend(
      content,
      command,
      _attachments.attachments,
    );
    if (!mounted) return;
    setState(() => _sendingRequest = false);
    if (!accepted) {
      _attachments.recordRejectedSubmission(rawText, _attachments.attachments);
      return;
    }
    final draftUnchanged =
        _text.text == submittedText &&
        _listEquals(
          _attachments.attachments.map((attachment) => attachment.id).toList(),
          submittedAttachments,
        );
    if (draftUnchanged) {
      _text.clear();
      _attachments.clearAttachments();
    }
    setState(() {
      _selectedCommand = null;
      _suggestionsDismissedFor = null;
      final opensGoalMode =
          !hadSelection && rawText.trim().toLowerCase() == '/goal';
      if (!hadSelection && !opensGoalMode) _focus.unfocus();
    });
  }

  static bool _listEquals(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  Future<void> _interrupt() async {
    if (!widget.canInterrupt) return;
    FocusManager.instance.primaryFocus?.unfocus();
    widget.onInterrupt();
  }

  void _removeSelectedCommand() {
    setState(() => _selectedCommand = null);
    _focus.requestFocus();
  }

  void _showNotice(String message) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('无法添加附件'),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  String get _resolvedPlaceholder {
    if (!widget.session.takeover) return '请先接管';
    if (_isRunning && _queueMode) {
      return 'Agent 运行中，点发送排队，任务结束后自动发送';
    }
    return widget.placeholder;
  }

  double _editorHeight(double availableWidth) {
    final style = const TextStyle(fontSize: 17, height: 22 / 17);
    final painter = TextPainter(
      text: TextSpan(
        text: _text.text.isEmpty ? _resolvedPlaceholder : _text.text,
        style: style,
      ),
      textDirection: Directionality.of(context),
      maxLines: null,
    )..layout(maxWidth: math.max(1, availableWidth));
    return painter.height.clamp(22, widget.maximumEditorHeight);
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _suggestions;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_showSuggestions)
          _CommandSuggestionPanel(
            key: const ValueKey<String>('composer-suggestions'),
            suggestions: suggestions,
            onClose: () {
              setState(() => _suggestionsDismissedFor = _text.text);
              _focus.unfocus();
            },
            onChoose: _chooseCommand,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _composerHorizontalInset,
            8,
            _composerHorizontalInset,
            10,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maximumContentWidth),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return _buildSurface(context, constraints.maxWidth);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSurface(BuildContext context, double width) {
    final palette = context.palette;
    final expanded = _expanded;
    final radius = BorderRadius.circular(
      expanded ? _expandedRadius : _collapsedRadius,
    );
    final textWidth = expanded ? width - _textInset * 2 : width - 100;
    final editorHeight = _editorHeight(math.max(1, textWidth));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AppGlassSurface(
          borderRadius: radius,
          fill: palette.composerFill,
          blur: 24,
          child: AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (widget.goalMode)
                  _GoalDraftTag(onCancel: widget.onCancelGoalMode),
                if (_attachments.attachments.isNotEmpty)
                  _AttachmentTray(
                    attachments: _attachments.attachments,
                    onRemove: _attachments.removeAttachment,
                  ),
                if (_selectedCommand != null)
                  _SelectedCommandChip(
                    command: _selectedCommand!,
                    onRemove: _removeSelectedCommand,
                  ),
                if (expanded)
                  _buildExpanded(context, editorHeight)
                else
                  _buildCollapsed(context),
              ],
            ),
          ),
        ),
        if (_attachments.importing)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                ),
                const SizedBox(width: 8),
                Text(
                  '正在添加附件…',
                  style: TextStyle(color: palette.secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCollapsed(BuildContext context) {
    return SizedBox(
      height: _diameter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _collapsedInset),
        child: Row(
          children: <Widget>[
            _buildOptionsButton(context),
            const SizedBox(width: _collapsedTextGap),
            Expanded(child: _buildEditor(context, collapsed: true)),
            const SizedBox(width: _collapsedTextGap),
            _buildTrailingControl(context, includeTakeover: false),
          ],
        ),
      ),
    );
  }

  Widget _buildExpanded(BuildContext context, double editorHeight) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _textInset,
            _textInset,
            _textInset,
            0,
          ),
          child: SizedBox(
            height: editorHeight,
            child: _buildEditor(context, collapsed: false),
          ),
        ),
        const SizedBox(height: _textToActions),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _collapsedInset,
            0,
            _collapsedInset,
            _expandedBottomInset,
          ),
          child: SizedBox(
            height: _touchTarget,
            child: Row(
              children: <Widget>[
                _buildOptionsButton(context),
                const Spacer(),
                _buildTrailingControl(context, includeTakeover: true),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditor(BuildContext context, {required bool collapsed}) {
    final palette = context.palette;
    return TextField(
      key: const ValueKey<String>('composer-input'),
      controller: _text,
      focusNode: _focus,
      enabled: widget.enabled,
      maxLines: collapsed ? 1 : null,
      minLines: 1,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textAlignVertical: TextAlignVertical.top,
      style: const TextStyle(
        color: null,
        fontSize: 17,
        height: 22 / 17,
        fontWeight: FontWeight.w400,
      ).copyWith(color: palette.foreground),
      cursorColor: palette.foreground,
      decoration: InputDecoration.collapsed(
        hintText: _resolvedPlaceholder,
        hintStyle: TextStyle(
          color: palette.secondaryText,
          fontSize: 17,
          height: 22 / 17,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  Widget _buildOptionsButton(BuildContext context) {
    final palette = context.palette;
    final open = _attachments.optionsOpen;
    return Semantics(
      button: true,
      label: open ? '关闭' : '附件与对话选项',
      child: SizedBox(
        key: const ValueKey<String>('composer-add'),
        width: _touchTarget,
        height: _touchTarget,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _attachments.importing
                ? null
                : () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    _attachments.toggleOptions();
                  },
            child: Center(
              child: Container(
                width: _sendDiameter,
                height: _sendDiameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: open ? palette.sidebarSelection : palette.groupedFill,
                  border: Border.all(color: palette.stroke, width: 0.8),
                ),
                child: Center(
                  child: AppSymbol(
                    open ? 'xmark' : 'plus',
                    size: _controlIconSize,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTrailingControl(
    BuildContext context, {
    required bool includeTakeover,
  }) {
    final palette = context.palette;
    final showTakeover = includeTakeover && widget.showTakeover && _expanded;
    final showStop = _showsStop;
    final canActivate = showStop ? _sendEnabled : _sendEnabled;
    final label = showStop ? '停止生成' : '发送消息';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showTakeover) ...<Widget>[
          SizedBox(
            key: const ValueKey<String>('composer-takeover-switch'),
            width: 38,
            height: _touchTarget,
            child: Center(
              child: Transform.scale(
                scale: 0.72,
                alignment: Alignment.center,
                child: CupertinoSwitch(
                  value: widget.session.takeover,
                  activeTrackColor: palette.positive,
                  onChanged:
                      widget.canChangeTakeover &&
                          !widget.switchingTakeover &&
                          widget.enabled
                      ? (value) {
                          FocusManager.instance.primaryFocus?.unfocus();
                          _focus.unfocus();
                          widget.onTakeover(value);
                        }
                      : null,
                ),
              ),
            ),
          ),
          Text(
            '接管',
            style: TextStyle(
              color: palette.foreground,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 1,
            height: 24,
            color: palette.secondaryText.withValues(alpha: 0.24),
          ),
          const SizedBox(width: 8),
        ],
        Semantics(
          button: true,
          label: label,
          child: SizedBox(
            key: ValueKey<String>(
              showStop ? 'composer-interrupt' : 'composer-send',
            ),
            width: _touchTarget,
            height: _touchTarget,
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: canActivate ? (showStop ? _interrupt : _submit) : null,
                child: Center(
                  child: Opacity(
                    opacity: _sendEnabled ? 1 : 0.42,
                    child: Container(
                      width: _sendDiameter,
                      height: _sendDiameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.strongFill,
                      ),
                      child: Center(
                        child: AppSymbol(
                          showStop ? 'stop.fill' : 'arrow.up',
                          size: showStop ? _stopIconSize : _controlIconSize,
                          color: palette.strongForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CommandSuggestionPanel extends StatelessWidget {
  const _CommandSuggestionPanel({
    super.key,
    required this.suggestions,
    required this.onClose,
    required this.onChoose,
  });

  final List<RuntimeCommand> suggestions;
  final VoidCallback onClose;
  final ValueChanged<RuntimeCommand> onChoose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final maxHeight = math.min(240.0, 58.0 + suggestions.length * 58.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maximumContentWidth),
          child: AppGlassSurface(
            borderRadius: BorderRadius.circular(22),
            fill: palette.composerFill,
            child: SizedBox(
              height: suggestions.isEmpty ? 104 : maxHeight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: <Widget>[
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            '指令',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: Tooltip(
                            message: '关闭',
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: onClose,
                              child: const Center(
                                child: AppSymbol('xmark', size: 18),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                  if (suggestions.isEmpty)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              LucideIcons.search,
                              size: 14,
                              color: palette.secondaryText,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '没有匹配的指令',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 8),
                        itemCount: suggestions.length,
                        itemBuilder: (context, index) {
                          final command = suggestions[index];
                          final detail = switch (command.id) {
                            'compact' => '压缩会话上下文。',
                            'goal' => '持续执行直到目标完成',
                            'plan' => '进入原生规划：先出计划、确认后执行',
                            _ =>
                              command.description?.trim().isNotEmpty == true
                                  ? command.description!
                                  : command.title == command.id
                                  ? ''
                                  : command.title,
                          };
                          return InkWell(
                            key: ValueKey<String>(
                              'composer-command-${command.id}',
                            ),
                            onTap: () => onChoose(command),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 54),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  5,
                                  16,
                                  5,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '/${command.id}',
                                      style: const TextStyle(
                                        fontFamily: 'Menlo',
                                        fontSize: 15,
                                      ),
                                    ),
                                    if (detail.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 2),
                                      Text(
                                        detail,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.secondaryText,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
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
}

class _SelectedCommandChip extends StatelessWidget {
  const _SelectedCommandChip({required this.command, required this.onRemove});

  final RuntimeCommand command;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: const ValueKey<String>('composer-command-chip'),
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            color: palette.groupedFill,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const AppSymbol('target', size: 14),
              const SizedBox(width: 5),
              Text(
                '/${command.id}',
                style: const TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(
                key: const ValueKey<String>('composer-command-remove'),
                width: 44,
                height: 44,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: Center(
                    child: AppSymbol(
                      'xmark',
                      size: 17,
                      color: palette.secondaryText,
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
}

class _AttachmentTray extends StatelessWidget {
  const _AttachmentTray({required this.attachments, required this.onRemove});

  final List<ComposerAttachmentDraft> attachments;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        itemCount: attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final attachment = attachments[index];
          return _ComposerAttachmentTile(
            attachment: attachment,
            onRemove: () => onRemove(attachment.id),
          );
        },
      ),
    );
  }
}

class _ComposerAttachmentTile extends StatelessWidget {
  const _ComposerAttachmentTile({
    required this.attachment,
    required this.onRemove,
  });

  final ComposerAttachmentDraft attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final preview = attachment.previewBytes;
    return SizedBox(
      width: attachment.isImage ? 72 : 176,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: attachment.isImage
                  ? preview != null
                        ? Image.memory(
                            Uint8List.fromList(preview),
                            fit: BoxFit.cover,
                          )
                        : ColoredBox(
                            color: palette.groupedFill,
                            child: const Center(child: AppSymbol('image')),
                          )
                  : ColoredBox(
                      color: palette.groupedFill,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 28, 0),
                        child: Row(
                          children: <Widget>[
                            const Icon(LucideIcons.file, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    attachment.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _formatBytes(attachment.bytes.length),
                                    style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          Positioned(
            right: -10,
            top: -10,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Tooltip(
                message: '移除 ${attachment.name}',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: Center(
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Icon(
                          LucideIcons.circleX,
                          size: 20,
                          color: Colors.white.withValues(alpha: 0.92),
                        ),
                        Icon(
                          LucideIcons.circleX,
                          size: 18,
                          color: Colors.black.withValues(alpha: 0.72),
                        ),
                      ],
                    ),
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

class _GoalDraftTag extends StatelessWidget {
  const _GoalDraftTag({required this.onCancel});

  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.secondaryText.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const AppSymbol('target', size: 14),
                const SizedBox(width: 4),
                const Text(
                  '目标',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
                SizedBox(
                  key: const ValueKey<String>('chat.composer.goal.cancel'),
                  width: 44,
                  height: 44,
                  child: Tooltip(
                    message: '退出目标输入',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onCancel,
                      child: const Center(child: AppSymbol('xmark', size: 16)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
