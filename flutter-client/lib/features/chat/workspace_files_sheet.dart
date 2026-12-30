import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/workspace_path.dart';
import '../../widgets/app_symbol.dart';
import 'workspace_file_preview.dart';

class WorkspaceFilesSheet extends StatefulWidget {
  const WorkspaceFilesSheet({
    super.key,
    required this.api,
    required this.connectorId,
    required this.root,
    required this.deviceName,
    this.canRead = true,
    this.onSelectDirectory,
    this.initialPath = '.',
  });

  final ApiClient api;
  final String connectorId;
  final String root;
  final String deviceName;
  final bool canRead;
  final ValueChanged<String>? onSelectDirectory;
  final String initialPath;

  @override
  State<WorkspaceFilesSheet> createState() => _WorkspaceFilesSheetState();
}

class _WorkspaceFilesSheetState extends State<WorkspaceFilesSheet> {
  final List<String> _paths = <String>[];
  final TextEditingController _address = TextEditingController();
  List<Map<String, dynamic>> _entries = const <Map<String, dynamic>>[];
  String? _resolvedPath;
  String? _editedAddress;
  String? _error;
  bool _loading = true;
  bool _truncated = false;
  _WorkspaceTransfer? _transfer;
  int _transferGeneration = 0;

  @override
  void initState() {
    super.initState();
    _paths.add(widget.initialPath);
    unawaited(_load());
  }

  @override
  void dispose() {
    _transferGeneration += 1;
    _address.dispose();
    super.dispose();
  }

  String get _requestedPath => _paths.last;

  String get _currentDirectoryPath {
    final resolved = _resolvedPath;
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return _requestedPath == '.' ? widget.root : _requestedPath;
  }

  String get _currentDirectoryLabel {
    final value = _currentDirectoryPath;
    return value.isEmpty ? '所有盘符' : value;
  }

  bool get _canSelect {
    if (!widget.canRead || _loading || _resolvedPath == null) return false;
    final address = _editedAddress;
    return address == null || address == _resolvedPath;
  }

  Future<void> _load() async {
    if (!widget.canRead) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final requested = _requestedPath;
    final previousAddress = _editedAddress;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.workspaceDirectory(
        connectorId: widget.connectorId,
        root: widget.root,
        path: requested,
      );
      if (!mounted) return;
      final entries =
          asJsonList(result['entries'])
              .map(asJsonMap)
              .where((item) => stringValue(item['name'])?.isNotEmpty == true)
              .toList(growable: false)
            ..sort((left, right) {
              final leftDirectory = stringValue(left['type']) == 'directory';
              final rightDirectory = stringValue(right['type']) == 'directory';
              if (leftDirectory != rightDirectory) {
                return leftDirectory ? -1 : 1;
              }
              return (stringValue(left['name']) ?? '').compareTo(
                stringValue(right['name']) ?? '',
              );
            });
      final resolved = stringValue(result['path']);
      setState(() {
        _loading = false;
        _resolvedPath = resolved;
        _entries = entries;
        _truncated = boolValue(result['truncated']);
        _error = null;
        if (_editedAddress == previousAddress) {
          _editedAddress = null;
          _address.text = resolved ?? _currentDirectoryPath;
        }
      });
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '无法读取目录：$error';
      });
    }
  }

  void _navigate(String raw) {
    if (!widget.canRead) return;
    var path = raw.trim();
    if (RegExp(r'^[A-Za-z]:$').hasMatch(path)) path = '$path\\';
    final reloadsCurrent = _requestedPath == path;
    setState(() {
      _editedAddress = path;
      _address.text = path;
      if (!reloadsCurrent) _paths.add(path);
    });
    if (reloadsCurrent) {
      unawaited(_load());
    } else {
      unawaited(_load());
    }
  }

  void _goBack() {
    if (_paths.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _paths.removeLast();
      _editedAddress = null;
      _resolvedPath = null;
    });
    unawaited(_load());
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('路径已复制'),
        duration: Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openPreview(Map<String, dynamic> entry) async {
    if (!widget.canRead) {
      _showError('设备或网络已离线，请恢复连接后重试。');
      return;
    }
    if (stringValue(entry['type']) != 'file') return;
    final path = stringValue(entry['path']);
    if (path == null || path.isEmpty) return;
    await showWorkspaceFilePreview(
      context,
      api: widget.api,
      connectorId: widget.connectorId,
      root: widget.root,
      path: path,
      canRead: widget.canRead,
    );
  }

  Future<void> _showEntryMenu(Map<String, dynamic> entry) async {
    final palette = context.palette;
    final path = stringValue(entry['path']) ?? '';
    final isFile = stringValue(entry['type']) == 'file';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _WorkspaceMenuRow(
                  symbol: 'doc.on.doc',
                  title: '复制路径',
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_copyPath(path));
                  },
                ),
                if (isFile) ...<Widget>[
                  _WorkspaceMenuRow(
                    symbol: 'arrow.down',
                    title: '下载',
                    enabled: widget.canRead && _transfer == null,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(
                        _startTransfer(
                          entry,
                          _WorkspaceTransferAction.download,
                        ),
                      );
                    },
                  ),
                  _WorkspaceMenuRow(
                    symbol: 'square.and.arrow.up',
                    title: '其他打开方式…',
                    enabled: widget.canRead && _transfer == null,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(
                        _startTransfer(entry, _WorkspaceTransferAction.openIn),
                      );
                    },
                  ),
                ],
                Divider(height: 0.7, color: palette.stroke),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _startTransfer(
    Map<String, dynamic> entry,
    _WorkspaceTransferAction action,
  ) async {
    if (!widget.canRead ||
        _transfer != null ||
        stringValue(entry['type']) != 'file') {
      return;
    }
    final path = stringValue(entry['path']);
    if (path == null || path.isEmpty) return;
    final name = stringValue(entry['name']) ?? workspaceName(path);
    final generation = ++_transferGeneration;
    setState(() {
      _transfer = _WorkspaceTransfer(generation: generation, name: name);
    });
    try {
      final downloaded = await widget.api.downloadWorkspaceFile(
        connectorId: widget.connectorId,
        root: widget.root,
        path: path,
      );
      if (!mounted || generation != _transferGeneration) return;
      final bytes = Uint8List.fromList(downloaded.bytes);
      if (action == _WorkspaceTransferAction.download) {
        await FilePicker.saveFile(
          dialogTitle: '下载文件',
          fileName: downloaded.name,
          bytes: bytes,
        );
      } else {
        final box = context.findRenderObject() as RenderBox?;
        final origin = box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size;
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[
              XFile.fromData(
                bytes,
                name: downloaded.name,
                mimeType: 'application/octet-stream',
              ),
            ],
            sharePositionOrigin: origin,
          ),
        );
      }
    } on AppException catch (error) {
      if (mounted && generation == _transferGeneration) {
        await _showError(error.message);
      }
    } catch (error) {
      if (mounted && generation == _transferGeneration) {
        await _showError('$error');
      }
    } finally {
      if (mounted && generation == _transferGeneration) {
        setState(() => _transfer = null);
      }
    }
  }

  Future<void> _showError(String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('文件操作失败'),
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

  void _cancelTransfer() {
    _transferGeneration += 1;
    setState(() => _transfer = null);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            SizedBox(
              height: 52,
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 52,
                    child: Tooltip(
                      message: _paths.length <= 1 ? '关闭' : '返回',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _goBack,
                        child: Center(
                          child: AppSymbol(
                            _paths.length <= 1 ? 'xmark' : 'chevron.left',
                            size: 19,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      widget.deviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 52),
                ],
              ),
            ),
            Divider(height: 0.7, color: palette.stroke),
            if (widget.onSelectDirectory != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: '上一级目录',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap:
                              widget.canRead &&
                                  !_loading &&
                                  workspaceParentPath(
                                        _resolvedPath ?? _currentDirectoryPath,
                                      ) !=
                                      null
                              ? () => _navigate(
                                  workspaceParentPath(
                                    _resolvedPath ?? _currentDirectoryPath,
                                  )!,
                                )
                              : null,
                          child: const Center(
                            child: AppSymbol('arrow.up', size: 17),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _address,
                        enabled: widget.canRead,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        onChanged: (value) {
                          setState(() {
                            _editedAddress = value.trim().isEmpty
                                ? null
                                : value.trim();
                          });
                        },
                        onSubmitted: (value) => _navigate(value),
                        style: const TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 12.5,
                        ),
                        decoration: InputDecoration(
                          hintText: '设备上的完整路径',
                          isDense: true,
                          filled: true,
                          fillColor: palette.groupedFill,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(color: palette.stroke),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(color: palette.stroke),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: '打开目录',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: widget.canRead
                              ? () => _navigate(
                                  _editedAddress ?? _currentDirectoryPath,
                                )
                              : null,
                          child: const Center(
                            child: AppSymbol('arrow.right', size: 17),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: () => unawaited(_copyPath(_currentDirectoryPath)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: SelectableText(
                    _currentDirectoryLabel,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontFamily: 'Menlo',
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
            if (!widget.canRead)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: <Widget>[
                    AppSymbol(
                      'wifi.slash',
                      size: 14,
                      color: palette.secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '设备或网络已离线，已加载的目录仍可查看。',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_error != null && _entries.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                  ),
                ),
              ),
            Expanded(child: _buildDirectoryBody(context)),
            if (widget.onSelectDirectory != null)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: _canSelect
                          ? () {
                              final selected =
                                  _resolvedPath ?? _currentDirectoryPath;
                              widget.onSelectDirectory!(selected);
                              Navigator.of(context).pop(selected);
                            }
                          : null,
                      child: const Text('使用此目录'),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_transfer != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.elevatedFill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.stroke, width: 0.7),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              '正在下载 ${_transfer!.name}…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: _cancelTransfer,
                            child: const Text('取消'),
                          ),
                        ],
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

  Widget _buildDirectoryBody(BuildContext context) {
    final palette = context.palette;
    if (_loading && _entries.isEmpty) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.7),
            ),
            const SizedBox(width: 12),
            Text('正在加载文件…', style: TextStyle(color: palette.secondaryText)),
          ],
        ),
      );
    }
    if (_error != null && _entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppSymbol(
                'exclamationmark.triangle',
                size: 28,
                color: palette.secondaryText,
              ),
              const SizedBox(height: 10),
              const Text(
                '无法加载文件',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: widget.canRead ? () => unawaited(_load()) : null,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            SizedBox(
              height: 300,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppSymbol('folder', size: 30, color: palette.secondaryText),
                    const SizedBox(height: 10),
                    Text(
                      '空文件夹',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _entries.length + (_truncated ? 1 : 0),
        separatorBuilder: (_, _) =>
            Divider(height: 0.7, indent: 54, color: palette.stroke),
        itemBuilder: (context, index) {
          if (index == _entries.length) {
            return Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: <Widget>[
                  AppSymbol(
                    'info.circle',
                    size: 14,
                    color: palette.secondaryText,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '部分文件未显示。',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            );
          }
          final entry = _entries[index];
          final name = stringValue(entry['name']) ?? '';
          final path = stringValue(entry['path']) ?? name;
          final type = stringValue(entry['type']) ?? 'file';
          final size = entry['size'] is num
              ? (entry['size'] as num).toInt()
              : null;
          final isDirectory = type == 'directory';
          return InkWell(
            onTap: isDirectory
                ? () => _navigate(path)
                : stringValue(entry['type']) == 'file'
                ? () => unawaited(_openPreview(entry))
                : null,
            onLongPress: () => unawaited(_showEntryMenu(entry)),
            child: SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 24,
                      child: Center(
                        child: AppSymbol(
                          isDirectory ? 'folder' : _fileSymbol(name),
                          size: 19,
                          color: palette.secondaryText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15),
                          ),
                          if (!isDirectory && size != null) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              _formatWorkspaceSize(size),
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isDirectory)
                      AppSymbol(
                        'chevron.right',
                        size: 13,
                        color: palette.secondaryText,
                      )
                    else
                      const SizedBox(width: 13),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _fileSymbol(String name) {
    final extension = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : '';
    return switch (extension) {
      'png' ||
      'jpg' ||
      'jpeg' ||
      'gif' ||
      'webp' ||
      'heic' ||
      'svg' => 'photo.on.rectangle',
      'md' ||
      'txt' ||
      'log' ||
      'csv' ||
      'json' ||
      'yaml' ||
      'yml' => 'doc.text',
      _ => 'doc',
    };
  }
}

enum _WorkspaceTransferAction { download, openIn }

class _WorkspaceTransfer {
  const _WorkspaceTransfer({required this.generation, required this.name});

  final int generation;
  final String name;
}

class _WorkspaceMenuRow extends StatelessWidget {
  const _WorkspaceMenuRow({
    required this.symbol,
    required this.title,
    required this.onTap,
    this.enabled = true,
  });

  final String symbol;
  final String title;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: SizedBox(
        height: 50,
        child: Opacity(
          opacity: enabled ? 1 : 0.42,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: <Widget>[
                AppSymbol(symbol, size: 19),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(title, style: const TextStyle(fontSize: 16)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatWorkspaceSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

Future<String?> showWorkspaceFilesSheet(
  BuildContext context, {
  required ApiClient api,
  required String connectorId,
  required String root,
  required String deviceName,
  bool canRead = true,
  String initialPath = '.',
  ValueChanged<String>? onSelectDirectory,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 0.9,
        child: Material(
          color: sheetContext.palette.elevatedFill,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: WorkspaceFilesSheet(
            api: api,
            connectorId: connectorId,
            root: root,
            deviceName: deviceName,
            canRead: canRead,
            initialPath: initialPath,
            onSelectDirectory: onSelectDirectory,
          ),
        ),
      );
    },
  );
}
