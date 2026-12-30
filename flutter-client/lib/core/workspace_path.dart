import 'dart:math' as math;

String? workspaceWindowsAnchor(String value) {
  final path = value.trim();
  final drive = RegExp(r'^[A-Za-z]:[/\\]').firstMatch(path);
  if (drive != null) return '${path.substring(0, 2)}\\';
  if (!path.startsWith(r'\\')) return null;
  final parts = path
      .replaceAll('\\', '/')
      .split('/')
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  return parts.length >= 2 ? '\\\\${parts[0]}\\${parts[1]}\\' : null;
}

String workspaceRequestRoot(String root, String path) {
  if (workspaceWindowsAnchor(root) != null) return root;
  return workspaceWindowsAnchor(path) ?? root;
}

String? workspaceParentPath(String value) {
  final normalized = value.replaceAll('\\', '/');
  final windows =
      RegExp(r'^[a-z]:/', caseSensitive: false).hasMatch(normalized) ||
      value.startsWith(r'\\');
  final parts = normalized.split('/').where((part) => part.isNotEmpty).toList();
  if (windows && parts.length == 1) return '';
  if (normalized.startsWith('//') && parts.length <= 2) return null;
  if (parts.isEmpty) return null;
  parts.removeLast();
  if (windows) {
    final prefix = normalized.startsWith('//') ? '//' : '';
    return '$prefix${parts.join('/')}${parts.length == 1 ? '/' : ''}';
  }
  final prefix = normalized.startsWith('//') ? '//' : '/';
  return '$prefix${parts.join('/')}';
}

String workspaceName(String value) {
  final trimmed = value.trim();
  final windows =
      RegExp(r'^[A-Za-z]:[/\\]').hasMatch(trimmed) || trimmed.startsWith(r'\\');
  final normalized = windows ? trimmed.replaceAll('\\', '/') : trimmed;
  final parts = normalized.split('/').where((part) => part.isNotEmpty).toList();
  if (parts.isEmpty ||
      (windows &&
          (parts.length == 1 ||
              (trimmed.startsWith(r'\\') && parts.length == 2)))) {
    return 'Workspace';
  }
  return parts.last;
}

/// Mirrors the Connector's remote path comparison without depending on the
/// filesystem of the phone running the Flutter client.
String? workspaceComparisonKey(String value, {String? deviceOS}) {
  final path = value.trim();
  final drive = RegExp(r'^[A-Za-z]:[/\\]').hasMatch(path);
  final windows =
      deviceOS?.toLowerCase() == 'windows' || drive || path.startsWith(r'\\');
  if (windows) {
    final normalized = path.replaceAll('\\', '/');
    if (!drive && !normalized.startsWith('//')) return null;
    final parts = normalized
        .split('/')
        .where((part) => part.isNotEmpty && part != '.')
        .toList(growable: false);
    if (!drive && parts.length < 2) return null;
    var result = '${drive ? '' : '//'}${parts.join('/')}';
    if (drive && parts.length == 1) result += '/';
    return result.toLowerCase();
  }
  if (!path.startsWith('/')) return null;
  final parts = <String>[];
  for (final part in path.split('/').where((part) => part.isNotEmpty)) {
    if (part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  final prefix = path.startsWith('//') && !path.startsWith('///') ? '//' : '/';
  return '$prefix${parts.join('/')}';
}

class WorkspaceFileReference {
  const WorkspaceFileReference({required this.path, this.line, this.column});

  factory WorkspaceFileReference.parse(String value) {
    final pattern = RegExp(r'(?::(\d+)(?::(\d+))?|#L(\d+)(?:C(\d+))?)$');
    final match = pattern.firstMatch(value);
    if (match == null) return WorkspaceFileReference(path: value);
    final numbers = <int>[
      for (var index = 1; index <= match.groupCount; index++)
        if (match.group(index) != null) int.parse(match.group(index)!),
    ];
    return WorkspaceFileReference(
      path: value.substring(0, match.start),
      line: numbers.isEmpty ? null : math.max(1, numbers.first),
      column: numbers.length > 1 ? math.max(1, numbers[1]) : null,
    );
  }

  factory WorkspaceFileReference.fromLink(Uri url) {
    final decoded = _decodePercent(url.toString());
    if (_windowsAbsolutePath.hasMatch(decoded) || decoded.startsWith(r'\\')) {
      return WorkspaceFileReference.parse(decoded);
    }
    final parsed = WorkspaceFileReference.parse(decoded);
    if (parsed.line != null) {
      final inline = WorkspaceFileReference.inline(decoded);
      if (inline != null) return inline;
    }
    final scheme = url.scheme.toLowerCase();
    if (scheme == 'aa-workspace-file') {
      if (url.host != 'preview') {
        throw const FormatException('无效的工作区文件链接');
      }
      final path = url.queryParameters['path'];
      if (path == null || path.isEmpty) {
        throw const FormatException('工作区文件链接缺少路径');
      }
      int? parsePositive(String? value) {
        final number = value == null ? null : int.tryParse(value);
        return number != null && number > 0 ? number : null;
      }

      return WorkspaceFileReference(
        path: path,
        line: parsePositive(url.queryParameters['line']),
        column: parsePositive(url.queryParameters['column']),
      );
    }
    if (scheme.isNotEmpty && scheme != 'file' && scheme != 'sandbox') {
      throw const FormatException('不是本地文件链接');
    }
    if (url.host.isNotEmpty && url.host != 'localhost') {
      throw const FormatException('不是本机文件链接');
    }
    final raw = scheme.isEmpty
        ? url.toString()
        : '${_decodePercent(url.path)}'
              '${url.hasFragment ? '#${_decodePercent(url.fragment)}' : ''}';
    if (raw.isEmpty || raw.startsWith('#') || raw.startsWith('//')) {
      throw const FormatException('无效的文件引用');
    }
    return WorkspaceFileReference.parse(_decodePercent(raw));
  }

  static WorkspaceFileReference? referenceFrom(Uri url) {
    try {
      return WorkspaceFileReference.fromLink(url);
    } on FormatException {
      return null;
    }
  }

  static WorkspaceFileReference? inline(String text) {
    if (text.isEmpty ||
        text.contains('\n') ||
        text.contains('\r') ||
        text.contains('://') ||
        text.startsWith('//')) {
      return null;
    }
    final reference = WorkspaceFileReference.parse(text);
    final path = reference.path;
    final explicit =
        path.startsWith('/') ||
        path.startsWith('./') ||
        path.startsWith('../') ||
        path.startsWith('~/') ||
        path.startsWith(r'.\') ||
        path.startsWith(r'..\') ||
        path.startsWith(r'~\') ||
        path.startsWith(r'\\') ||
        _windowsAbsolutePath.hasMatch(path);
    final name = path.replaceAll('\\', '/').split('/').last;
    final lowerName = name.toLowerCase();
    final extension = lowerName.contains('.') ? lowerName.split('.').last : '';
    final knownFile = const <String>{
      'md',
      'txt',
      'swift',
      'ts',
      'tsx',
      'js',
      'jsx',
      'json',
      'jsonc',
      'yaml',
      'yml',
      'toml',
      'xml',
      'html',
      'css',
      'scss',
      'py',
      'rs',
      'go',
      'java',
      'kt',
      'kts',
      'c',
      'h',
      'cpp',
      'hpp',
      'm',
      'mm',
      'sh',
      'zsh',
      'sql',
      'vue',
      'svelte',
      'png',
      'jpg',
      'jpeg',
      'webp',
      'svg',
      'pdf',
      'csv',
      'log',
    }.contains(extension);
    final knownName = const <String>{
      'Dockerfile',
      'Makefile',
      'Justfile',
      'LICENSE',
      'README',
      'AGENTS.md',
      '.gitignore',
      '.env',
      '.npmrc',
      '.yarnrc',
      '.editorconfig',
    }.contains(name);
    final hasExtension =
        name.contains('.') &&
        RegExp(r'^\.[^.]+$').hasMatch(extension.isEmpty ? '' : '.$extension');
    if (!explicit &&
        !(knownName ||
            (hasExtension &&
                (path.contains('/') || path.contains(r'\') || knownFile)))) {
      return null;
    }
    if (!explicit && text.contains(RegExp(r'\s'))) return null;
    if (path.isEmpty) return null;
    return reference;
  }

  static String linkText(String path) {
    final reference = WorkspaceFileReference.parse(path);
    final query = <String, String>{'path': reference.path};
    if (reference.line != null) query['line'] = '${reference.line}';
    if (reference.column != null) query['column'] = '${reference.column}';
    return Uri(
      scheme: 'aa-workspace-file',
      host: 'preview',
      queryParameters: query,
    ).toString();
  }

  static String _decodePercent(String value) {
    try {
      return Uri.decodeComponent(value);
    } on FormatException {
      return value;
    }
  }

  final String path;
  final int? line;
  final int? column;

  String get pathWithLocation {
    if (line == null) return path;
    return column == null ? '$path:$line' : '$path:$line:$column';
  }
}

final RegExp _windowsAbsolutePath = RegExp(r'^[A-Za-z]:[/\\]');

/// Mirrors the Swift Markdown parser's automatic linking for inline code that
/// contains a file path, without touching fenced code blocks.
String linkifyWorkspaceInlineCode(String markdown) {
  if (!markdown.contains('`')) return markdown;
  final lines = markdown.split('\n');
  var fenced = false;
  final output = <String>[];
  for (final line in lines) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```')) {
      fenced = !fenced;
      output.add(line);
      continue;
    }
    if (fenced) {
      output.add(line);
      continue;
    }
    output.add(
      line.replaceAllMapped(RegExp(r'(?<!`)`([^`\n]+)`(?!`)'), (match) {
        final value = match.group(1)!;
        final reference = WorkspaceFileReference.inline(value);
        if (reference == null) return match.group(0)!;
        return '[`$value`](${WorkspaceFileReference.linkText(value)})';
      }),
    );
  }
  return output.join('\n');
}
