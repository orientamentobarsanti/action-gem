import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'package:action_gem/core/errors/app_exception.dart';

import '../models/repo_models.dart';

class DescriptorParser {
  const DescriptorParser._();

  static RepoDescriptor parse({
    required String path,
    required String rawContent,
  }) {
    if (rawContent.trim().isEmpty) {
      throw const AppException(
        category: AppErrorCategory.parsing,
        code: 'EMPTY_DESCRIPTOR',
        userMessage: 'Il file descrittore del repository e vuoto.',
        suggestion:
            'Aggiungi una mappa JSON o YAML dei file e delle funzionalita.',
      );
    }

    dynamic decoded;
    final lower = path.toLowerCase();

    try {
      if (lower.endsWith('.json')) {
        decoded = jsonDecode(rawContent);
      } else if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
        decoded = _yamlToPlain(loadYaml(rawContent));
      } else {
        try {
          decoded = jsonDecode(rawContent);
        } catch (_) {
          decoded = _yamlToPlain(loadYaml(rawContent));
        }
      }
    } catch (e) {
      throw AppException(
        category: AppErrorCategory.parsing,
        code: 'DESCRIPTOR_PARSE_ERROR',
        userMessage: 'Impossibile parsare il descrittore "$path".',
        suggestion: 'Verifica la sintassi JSON/YAML del file descrittore.',
        cause: e,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const AppException(
        category: AppErrorCategory.parsing,
        code: 'DESCRIPTOR_INVALID_ROOT',
        userMessage: 'Il file descrittore deve avere un oggetto radice.',
        suggestion:
            'Usa la chiave "files" con mapping percorso -> ruolo/funzionalita.',
      );
    }

    final projectName =
        decoded['project']?.toString() ?? decoded['name']?.toString() ?? '';
    final summary = decoded['summary']?.toString() ??
        decoded['description']?.toString() ??
        '';

    final rawFiles = decoded['files'];
    if (rawFiles is! Map<String, dynamic>) {
      return RepoDescriptor(
        projectName: projectName,
        summary: summary,
        files: const {},
      );
    }

    final mappings = <String, DescriptorFileMapping>{};
    for (final entry in rawFiles.entries) {
      final filePath = entry.key.trim();
      if (filePath.isEmpty) continue;

      final val = entry.value;
      if (val is String) {
        mappings[filePath] = DescriptorFileMapping(
          path: filePath,
          role: val,
        );
      } else if (val is Map<String, dynamic>) {
        final role =
            val['role']?.toString() ?? val['description']?.toString() ?? '';
        final features =
            _toStringList(val['features'] ?? val['responsibilities']);
        final exports = _toStringList(val['exports'] ?? val['symbols']);
        mappings[filePath] = DescriptorFileMapping(
          path: filePath,
          role: role,
          features: features,
          exports: exports,
        );
      }
    }

    return RepoDescriptor(
      projectName: projectName,
      summary: summary,
      files: mappings,
    );
  }

  static dynamic _yamlToPlain(dynamic node) {
    if (node is YamlMap) {
      final map = <String, dynamic>{};
      for (final entry in node.entries) {
        map[entry.key.toString()] = _yamlToPlain(entry.value);
      }
      return map;
    }
    if (node is YamlList) {
      return node.map(_yamlToPlain).toList();
    }
    return node;
  }

  static List<String> _toStringList(dynamic value) {
    if (value is List) {
      return value.where((e) => e != null).map((e) => e.toString()).toList();
    }
    return const [];
  }
}
