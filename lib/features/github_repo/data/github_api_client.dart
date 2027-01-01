import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:yaml/yaml.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/github_repo/models/repo_models.dart';

class CommitPushResult {
  final String commitSha;
  final String htmlUrl;
  final int filesCount;
  final String branch;

  const CommitPushResult({
    required this.commitSha,
    required this.htmlUrl,
    required this.filesCount,
    required this.branch,
  });
}

class GithubApiClient {
  final Dio _dio;

  GithubApiClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: 'https://api.github.com',
                connectTimeout: const Duration(seconds: 25),
                receiveTimeout: const Duration(seconds: 60),
                headers: const <String, dynamic>{
                  'Accept': 'application/vnd.github+json',
                  'X-GitHub-Api-Version': '2022-11-28',
                },
              ),
            );

  Options _authOptions(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      throw const AppException(
        code: 'MISSING_GITHUB_PAT',
        category: AppErrorCategory.auth,
        userMessage: 'GitHub PAT mancante.',
        suggestion:
            'Inserisci un Fine-Grained PAT con permessi Contents e Actions in Impostazioni.',
      );
    }
    return Options(
      headers: <String, dynamic>{
        'Authorization': 'Bearer $trimmed',
      },
    );
  }

  void _validateRepo(String owner, String repo) {
    if (owner.trim().isEmpty || repo.trim().isEmpty) {
      throw const AppException(
        code: 'REPO_NOT_CONFIGURED',
        category: AppErrorCategory.validation,
        userMessage: 'Repository GitHub non configurato.',
        suggestion: 'Imposta Owner e Repo nelle Impostazioni.',
      );
    }
  }

  Future<List<BranchInfo>> listBranches({
    required String owner,
    required String repo,
    required String token,
  }) async {
    _validateRepo(owner, repo);
    try {
      final res = await _dio.get<List<dynamic>>(
        '/repos/$owner/$repo/branches',
        queryParameters: const <String, dynamic>{'per_page': 100},
        options: _authOptions(token),
      );
      final list = res.data ?? const <dynamic>[];
      return list
          .whereType()
          .map<BranchInfo>(
            (item) => BranchInfo.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<String> createBranchFromRef({
    required String owner,
    required String repo,
    required String token,
    required String sourceBranch,
    required String newBranch,
  }) async {
    _validateRepo(owner, repo);
    final source = sourceBranch.trim();
    final target = newBranch.trim().replaceFirst(RegExp(r'^refs/heads/'), '');
    if (source.isEmpty || target.isEmpty) {
      throw const AppException(
        code: 'INVALID_BRANCH_NAME',
        category: AppErrorCategory.validation,
        userMessage: 'Nome branch sorgente o destinazione non valido.',
      );
    }

    try {
      final auth = _authOptions(token);
      final sourceRefRes = await _dio.get(
        '/repos/$owner/$repo/git/ref/heads/$source',
        options: auth,
      );
      final refData = sourceRefRes.data ?? const <String, dynamic>{};
      final obj = refData['object'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      final sha = obj['sha'] as String? ?? '';
      if (sha.isEmpty) {
        throw const AppException(
          code: 'SOURCE_BRANCH_SHA_MISSING',
          category: AppErrorCategory.parsing,
          userMessage: 'Impossibile leggere lo SHA del branch sorgente.',
        );
      }

      await _dio.post(
        '/repos/$owner/$repo/git/refs',
        data: <String, dynamic>{
          'ref': 'refs/heads/$target',
          'sha': sha,
        },
        options: auth,
      );
      return target;
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<void> deleteBranch({
    required String owner,
    required String repo,
    required String token,
    required String branch,
  }) async {
    _validateRepo(owner, repo);
    final target = branch.trim().replaceFirst(RegExp(r'^refs/heads/'), '');
    if (target.isEmpty) {
      throw const AppException(
        code: 'INVALID_BRANCH_NAME',
        category: AppErrorCategory.validation,
        userMessage: 'Nome branch da eliminare non valido.',
      );
    }

    try {
      await _dio.delete<void>(
        '/repos/$owner/$repo/git/refs/heads/$target',
        options: _authOptions(token),
      );
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<List<CommitInfo>> listCommits({
    required String owner,
    required String repo,
    required String token,
    required String branch,
    int limit = 20,
  }) async {
    _validateRepo(owner, repo);
    try {
      final res = await _dio.get<List<dynamic>>(
        '/repos/$owner/$repo/commits',
        queryParameters: <String, dynamic>{
          'sha': branch,
          'per_page': limit,
        },
        options: _authOptions(token),
      );
      final list = res.data ?? const <dynamic>[];
      return list
          .whereType()
          .map<CommitInfo>(
            (item) => CommitInfo.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<List<TreeEntry>> fetchTreeRecursive({
    required String owner,
    required String repo,
    required String token,
    required String branch,
  }) async {
    _validateRepo(owner, repo);
    try {
      final res = await _dio.get(
        '/repos/$owner/$repo/git/trees/$branch',
        queryParameters: const <String, dynamic>{'recursive': '1'},
        options: _authOptions(token),
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawTree = data['tree'] as List<dynamic>? ?? const <dynamic>[];
      return rawTree
          .whereType()
          .map<TreeEntry>(
            (item) => TreeEntry.fromJson(Map<String, dynamic>.from(item)),
          )
          .where((TreeEntry e) => e.type == RepoEntryType.blob)
          .toList();
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<List<TreeEntry>> getRecursiveTree({
    required String token,
    required String owner,
    required String repo,
    required String treeShaOrBranch,
  }) {
    return fetchTreeRecursive(
      owner: owner,
      repo: repo,
      token: token,
      branch: treeShaOrBranch,
    );
  }

  Future<String> getFileContent({
    required String owner,
    required String repo,
    required String token,
    required String path,
    required String ref,
  }) async {
    _validateRepo(owner, repo);
    try {
      final res = await _dio.get(
        '/repos/$owner/$repo/contents/$path',
        queryParameters: <String, dynamic>{'ref': ref},
        options: _authOptions(token),
      );
      final data = res.data ?? const <String, dynamic>{};
      final encoding = (data['encoding'] as String? ?? '').toLowerCase();
      final rawContent =
          (data['content'] as String? ?? '').replaceAll('\n', '');

      if (encoding == 'base64' && rawContent.isNotEmpty) {
        return utf8.decode(base64.decode(rawContent), allowMalformed: true);
      }
      return data['content'] as String? ?? '';
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<List<WorkflowFile>> listDispatchWorkflows({
    required String owner,
    required String repo,
    required String token,
    required String ref,
  }) async {
    _validateRepo(owner, repo);
    try {
      final res = await _dio.get(
        '/repos/$owner/$repo/actions/workflows',
        options: _authOptions(token),
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawWorkflows =
          data['workflows'] as List<dynamic>? ?? const <dynamic>[];

      final results = <WorkflowFile>[];
      for (final rawItem in rawWorkflows.whereType()) {
        final item = Map<String, dynamic>.from(rawItem);
        final path = item['path'] as String? ?? '';
        final name = item['name'] as String? ?? path;
        final id = (item['id'] as num?)?.toInt() ?? 0;
        final state = item['state'] as String? ?? 'active';
        if (path.isEmpty || state != 'active') continue;

        try {
          final yamlText = await getFileContent(
            owner: owner,
            repo: repo,
            token: token,
            path: path,
            ref: ref,
          );
          final parsed = _parseWorkflowDispatchInputs(yamlText);
          if (parsed != null) {
            results.add(
              WorkflowFile(
                id: id,
                name: name,
                path: path,
                state: state,
                rawYaml: yamlText,
                supportsDispatch: true,
                inputs: parsed,
              ),
            );
          }
        } catch (_) {}
      }
      return results;
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  List<WorkflowInputSpec>? _parseWorkflowDispatchInputs(String yamlContent) {
    final doc = loadYaml(yamlContent);
    if (doc is! YamlMap) return null;

    final onNode = doc['on'] ?? doc[true];
    if (onNode is! YamlMap) return null;

    final dispatchNode = onNode['workflow_dispatch'];
    if (!onNode.containsKey('workflow_dispatch')) return null;

    final specs = <WorkflowInputSpec>[];
    if (dispatchNode is YamlMap) {
      final inputsNode = dispatchNode['inputs'];
      if (inputsNode is YamlMap) {
        for (final entry in inputsNode.entries) {
          final key = entry.key.toString();
          final val = entry.value;
          if (val is YamlMap) {
            final options = <String>[];
            final rawOpts = val['options'];
            if (rawOpts is YamlList) {
              for (final o in rawOpts) {
                options.add(o.toString());
              }
            }
            specs.add(
              WorkflowInputSpec(
                name: key,
                description: val['description']?.toString() ?? '',
                required: val['required'] == true,
                defaultValue: val['default']?.toString() ?? '',
                type: val['type']?.toString() ?? 'string',
                options: options,
              ),
            );
          } else {
            specs.add(WorkflowInputSpec(name: key));
          }
        }
      }
    }
    return specs;
  }

  Future<void> dispatchWorkflow({
    required String owner,
    required String repo,
    required String token,
    required String workflowPath,
    required String ref,
    Map<String, String> inputs = const <String, String>{},
  }) async {
    _validateRepo(owner, repo);
    final fileName = workflowPath.split('/').last;
    try {
      await _dio.post<void>(
        '/repos/$owner/$repo/actions/workflows/$fileName/dispatches',
        data: <String, dynamic>{
          'ref': ref,
          'inputs': inputs,
        },
        options: _authOptions(token),
      );
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<List<WorkflowRunInfo>> listWorkflowRuns({
    required String owner,
    required String repo,
    required String token,
    String? branch,
    int perPage = 10,
  }) async {
    _validateRepo(owner, repo);
    try {
      final query = <String, dynamic>{'per_page': perPage};
      if (branch != null && branch.trim().isNotEmpty) {
        query['branch'] = branch.trim();
      }
      final res = await _dio.get<Map<String, dynamic>>(
        '/repos/$owner/$repo/actions/runs',
        queryParameters: query,
        options: _authOptions(token),
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawRuns =
          data['workflow_runs'] as List<dynamic>? ?? const <dynamic>[];
      return rawRuns
          .whereType<Map>()
          .map<WorkflowRunInfo>(
            (item) => WorkflowRunInfo.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<CommitPushResult> atomicCommitFiles({
    required String owner,
    required String repo,
    required String token,
    required String branch,
    required String message,
    required Map<String, String> files,
  }) async {
    _validateRepo(owner, repo);
    if (files.isEmpty) {
      throw const AppException(
        code: 'NO_FILES_SELECTED',
        category: AppErrorCategory.validation,
        userMessage: 'Nessun file selezionato per il commit.',
        isRetryable: false,
      );
    }

    try {
      final auth = _authOptions(token);

      final refRes = await _dio.get(
        '/repos/$owner/$repo/git/ref/heads/$branch',
        options: auth,
      );
      final refData = refRes.data ?? const <String, dynamic>{};
      final obj = refData['object'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      final latestCommitSha = obj['sha'] as String? ?? '';

      final commitRes = await _dio.get(
        '/repos/$owner/$repo/git/commits/$latestCommitSha',
        options: auth,
      );
      final commitData = commitRes.data ?? const <String, dynamic>{};
      final treeObj = commitData['tree'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      final baseTreeSha = treeObj['sha'] as String? ?? '';

      final treeEntries = [];
      for (final entry in files.entries) {
        final blobRes = await _dio.post(
          '/repos/$owner/$repo/git/blobs',
          data: <String, dynamic>{
            'content': entry.value,
            'encoding': 'utf-8',
          },
          options: auth,
        );
        final blobSha =
            (blobRes.data ?? const <String, dynamic>{})['sha'] as String? ??
                '';
        treeEntries.add(<String, dynamic>{
          'path': entry.key,
          'mode': '100644',
          'type': 'blob',
          'sha': blobSha,
        });
      }

      final newTreeRes = await _dio.post(
        '/repos/$owner/$repo/git/trees',
        data: <String, dynamic>{
          'base_tree': baseTreeSha,
          'tree': treeEntries,
        },
        options: auth,
      );
      final newTreeSha =
          (newTreeRes.data ?? const <String, dynamic>{})['sha'] as String? ??
              '';

      final newCommitRes = await _dio.post(
        '/repos/$owner/$repo/git/commits',
        data: <String, dynamic>{
          'message': message,
          'tree': newTreeSha,
          'parents': <String>[latestCommitSha],
        },
        options: auth,
      );
      final newCommitData = newCommitRes.data ?? const <String, dynamic>{};
      final newCommitSha = newCommitData['sha'] as String? ?? '';
      final htmlUrl = newCommitData['html_url'] as String? ?? '';

      await _dio.patch(
        '/repos/$owner/$repo/git/refs/heads/$branch',
        data: <String, dynamic>{
          'sha': newCommitSha,
          'force': false,
        },
        options: auth,
      );

      return CommitPushResult(
        commitSha: newCommitSha,
        htmlUrl: htmlUrl,
        filesCount: files.length,
        branch: branch,
      );
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<CommitPushResult> pushAtomicChanges({
    required String token,
    required String owner,
    required String repo,
    required String branch,
    required String message,
    required Map<String, String> fileContentsByPath,
  }) {
    return atomicCommitFiles(
      owner: owner,
      repo: repo,
      token: token,
      branch: branch,
      message: message,
      files: fileContentsByPath,
    );
  }
}
