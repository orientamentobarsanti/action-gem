class BranchInfo {
  final String name;
  final String sha;
  final bool isProtected;

  const BranchInfo({
    required this.name,
    required this.sha,
    this.isProtected = false,
  });

  factory BranchInfo.fromJson(Map<String, dynamic> json) {
    final commit = json['commit'] as Map<String, dynamic>? ?? const {};
    return BranchInfo(
      name: json['name']?.toString() ?? '',
      sha: commit['sha']?.toString() ?? '',
      isProtected: json['protected'] as bool? ?? false,
    );
  }
}

class CommitInfo {
  final String sha;
  final String message;
  final String authorName;
  final DateTime? authoredAt;
  final String? htmlUrl;

  const CommitInfo({
    required this.sha,
    required this.message,
    required this.authorName,
    this.authoredAt,
    this.htmlUrl,
  });

  String get shortSha => sha.length >= 7 ? sha.substring(0, 7) : sha;

  String get firstLine => message.split('\n').first.trim();

  factory CommitInfo.fromJson(Map<String, dynamic> json) {
    final commit = json['commit'] as Map<String, dynamic>? ?? const {};
    final author = commit['author'] as Map<String, dynamic>? ?? const {};
    final rawDate = author['date']?.toString();

    return CommitInfo(
      sha: json['sha']?.toString() ?? '',
      message: commit['message']?.toString() ?? '',
      authorName: author['name']?.toString() ?? 'unknown',
      authoredAt: rawDate != null ? DateTime.tryParse(rawDate) : null,
      htmlUrl: json['html_url']?.toString(),
    );
  }
}

enum RepoEntryType { blob, tree }

class TreeEntry {
  final String path;
  final String sha;
  final RepoEntryType type;
  final int? size;

  const TreeEntry({
    required this.path,
    required this.sha,
    required this.type,
    this.size,
  });

  bool get isFile => type == RepoEntryType.blob;
  bool get isDirectory => type == RepoEntryType.tree;

  factory TreeEntry.fromJson(Map<String, dynamic> json) {
    final rawType = json['type']?.toString();
    return TreeEntry(
      path: json['path']?.toString() ?? '',
      sha: json['sha']?.toString() ?? '',
      type: rawType == 'tree' ? RepoEntryType.tree : RepoEntryType.blob,
      size: (json['size'] as num?)?.toInt(),
    );
  }
}

class WorkflowInputSpec {
  final String name;
  final String description;
  final bool required;
  final String? defaultValue;
  final String type;
  final List<String> options;

  const WorkflowInputSpec({
    required this.name,
    this.description = '',
    this.required = false,
    this.defaultValue,
    this.type = 'string',
    this.options = const [],
  });
}

class WorkflowFile {
  final int id;
  final String name;
  final String path;
  final String state;
  final String rawYaml;
  final bool supportsDispatch;
  final List<WorkflowInputSpec> inputs;

  const WorkflowFile({
    required this.id,
    required this.name,
    required this.path,
    required this.state,
    this.rawYaml = '',
    this.supportsDispatch = false,
    this.inputs = const [],
  });

  factory WorkflowFile.fromJson(Map<String, dynamic> json) {
    return WorkflowFile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
      state: json['state']?.toString() ?? 'active',
    );
  }

  WorkflowFile copyWith({
    String? rawYaml,
    bool? supportsDispatch,
    List<WorkflowInputSpec>? inputs,
  }) {
    return WorkflowFile(
      id: id,
      name: name,
      path: path,
      state: state,
      rawYaml: rawYaml ?? this.rawYaml,
      supportsDispatch: supportsDispatch ?? this.supportsDispatch,
      inputs: inputs ?? this.inputs,
    );
  }
}

class DescriptorFileMapping {
  final String path;
  final String role;
  final List<String> features;
  final List<String> exports;

  const DescriptorFileMapping({
    required this.path,
    required this.role,
    this.features = const [],
    this.exports = const [],
  });
}

class RepoDescriptor {
  final String projectName;
  final String summary;
  final Map<String, DescriptorFileMapping> files;

  const RepoDescriptor({
    this.projectName = '',
    this.summary = '',
    this.files = const {},
  });

  bool get isEmpty => files.isEmpty;
}
