import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

Future<DashboardProject?> showProjectEditorSheet(
  BuildContext context, {
  required AppController app,
  DashboardProject? project,
  String initialConnectorId = '',
}) {
  final palette = context.palette;
  return showModalBottomSheet<DashboardProject>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.86,
          child: Material(
            color: palette.elevatedFill,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: ProjectEditorSheet(
              app: app,
              project: project,
              initialConnectorId: initialConnectorId,
            ),
          ),
        ),
      );
    },
  );
}

class ProjectEditorSheet extends StatefulWidget {
  const ProjectEditorSheet({
    super.key,
    required this.app,
    this.project,
    this.initialConnectorId = '',
  });

  final AppController app;
  final DashboardProject? project;
  final String initialConnectorId;

  @override
  State<ProjectEditorSheet> createState() => _ProjectEditorSheetState();
}

class _ProjectEditorSheetState extends State<ProjectEditorSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _pathController;
  late String _connectorId;
  bool _nameEdited = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.project != null;

  @override
  void initState() {
    super.initState();
    final online = widget.app.dashboard.connectors
        .where((connector) => connector.online)
        .toList(growable: false);
    _connectorId =
        widget.project?.connectorId ??
        (online.any((item) => item.id == widget.initialConnectorId)
            ? widget.initialConnectorId
            : online.firstOrNull?.id ??
                  widget.app.dashboard.connectors.firstOrNull?.id ??
                  '');
    _nameController = TextEditingController(text: widget.project?.name ?? '');
    _pathController = TextEditingController(
      text: widget.project?.workspacePath ?? '',
    );
    _nameController.addListener(() {
      if (_nameController.text.trim().isNotEmpty) _nameEdited = true;
    });
    _pathController.addListener(_suggestName);
  }

  void _suggestName() {
    if (_editing || _nameEdited) return;
    final parts = _pathController.text
        .trim()
        .split(RegExp(r'[/\\]'))
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return;
    final next = parts.last;
    if (_nameController.text == next) return;
    _nameController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _nameEdited = false;
  }

  bool get _valid {
    if (_saving || _connectorId.isEmpty) return false;
    if (_nameController.text.trim().isEmpty) return false;
    if (_editing) return true;
    final path = _pathController.text.trim();
    return path == '~' ||
        path.startsWith('~/') ||
        path.startsWith(r'~\') ||
        (path.startsWith('/') && path.length > 1);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_valid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final name = _nameController.text.trim();
    final path = _pathController.text.trim();
    DashboardProject? saved;
    if (_editing) {
      saved = await widget.app.updateProject(widget.project!.id, name: name);
    } else {
      final existing = widget.app.dashboard.projects
          .where(
            (project) =>
                project.connectorId == _connectorId &&
                project.workspacePath == path,
          )
          .firstOrNull;
      if (existing != null) {
        saved = await widget.app.updateProject(existing.id, name: name);
      } else {
        saved = await widget.app.createProject(
          connectorId: _connectorId,
          name: name,
          workspacePath: path,
        );
      }
    }
    if (!mounted) return;
    if (saved == null) {
      setState(() {
        _saving = false;
        _error = widget.app.error ?? '无法保存项目，请稍后重试。';
      });
      return;
    }
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final connectors = widget.app.dashboard.connectors
        .where((connector) => connector.online)
        .toList(growable: false);
    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 52,
                child: Tooltip(
                  message: '关闭',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Center(child: AppSymbol('xmark', size: 19)),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  _editing ? '编辑项目' : '创建项目',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton(
                  onPressed: _valid ? _save : null,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        )
                      : Text(_editing ? '保存' : '创建'),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 0.7, color: palette.stroke),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
            children: <Widget>[
              const _FieldLabel('运行设备'),
              const SizedBox(height: 8),
              if (_editing)
                _StaticField(
                  value:
                      widget.app.dashboard.connectors
                          .where(
                            (connector) =>
                                connector.id == widget.project!.connectorId,
                          )
                          .firstOrNull
                          ?.name ??
                      widget.project!.connectorId,
                )
              else
                DropdownButtonFormField<String>(
                  initialValue:
                      connectors.any(
                        (connector) => connector.id == _connectorId,
                      )
                      ? _connectorId
                      : null,
                  items: connectors
                      .map(
                        (connector) => DropdownMenuItem<String>(
                          value: connector.id,
                          child: Text(connector.name),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _connectorId = value ?? ''),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: palette.groupedFill,
                    hintText: '选择在线设备',
                  ),
                ),
              const SizedBox(height: 20),
              const _FieldLabel('工作目录'),
              const SizedBox(height: 8),
              if (_editing)
                _StaticField(
                  value: widget.project!.workspacePath,
                  monospace: true,
                  selectable: true,
                )
              else
                TextField(
                  controller: _pathController,
                  enabled: _connectorId.isNotEmpty && !_saving,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: const TextStyle(fontFamily: 'Menlo', fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '设备上的完整路径',
                    filled: true,
                    fillColor: palette.groupedFill,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                _editing ? '编辑项目时，设备和工作目录保持不变。' : '项目关联这个目录，不会在设备上新建文件夹。',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
              const SizedBox(height: 20),
              const _FieldLabel('项目名称'),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                enabled: !_saving,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) {
                  _nameEdited = true;
                  setState(() {});
                },
                decoration: InputDecoration(
                  hintText: '例如 Agents Anywhere',
                  filled: true,
                  fillColor: palette.groupedFill,
                ),
              ),
              const SizedBox(height: 8),
              if (!_editing)
                Text(
                  '按目录自动填写名称，重名时添加数字后缀。也可以自行修改。',
                  style: TextStyle(
                    color: palette.secondaryText,
                    fontSize: 12.5,
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Text(
                    _error!,
                    style: TextStyle(color: palette.danger, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: context.palette.secondaryText,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _StaticField extends StatelessWidget {
  const _StaticField({
    required this.value,
    this.monospace = false,
    this.selectable = false,
  });

  final String value;
  final bool monospace;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: monospace ? 'Menlo' : null,
      fontSize: 14,
      height: 1.4,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: context.palette.groupedFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: selectable
          ? SelectableText(value, style: style)
          : Text(value, style: style),
    );
  }
}
