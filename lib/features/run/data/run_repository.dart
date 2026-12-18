import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../domain/run_session.dart';

typedef RunsDirectoryProvider = Future<Directory> Function();

/// 跑步记录仓库：`<app documents>/runs/<runId>.json`，一条一个文件。
class RunRepository {
  RunRepository({RunsDirectoryProvider? directoryProvider})
    : _directoryProvider = directoryProvider ?? _defaultRunsDirectory;

  final RunsDirectoryProvider _directoryProvider;

  static Future<Directory> _defaultRunsDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}runs');
  }

  static final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

  Future<Directory> _directory() => _directoryProvider();

  File _fileFor(Directory dir, String id) {
    if (!_safeId.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', '非法跑步记录 id');
    }
    return File('${dir.path}${Platform.pathSeparator}$id.json');
  }

  Future<void> save(RunSession session) async {
    final dir = await _directory();
    await dir.create(recursive: true);
    final file = _fileFor(dir, session.id);
    await file.writeAsString(jsonEncode(session.toJson()), flush: true);
  }

  /// 每次并发读取的记录文件数，避免记录多时一次性打开过多文件句柄。
  static const int _listReadConcurrency = 8;

  /// 按 startedAt 倒序返回；损坏的单个文件跳过，不拖垮整个列表。
  Future<List<RunSession>> list() async {
    final dir = await _directory();
    if (!await dir.exists()) return const <RunSession>[];
    final files = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.json')) files.add(entity);
    }
    final sessions = <RunSession>[];
    for (var i = 0; i < files.length; i += _listReadConcurrency) {
      final end = math.min(i + _listReadConcurrency, files.length);
      final parsed = await Future.wait([
        for (var j = i; j < end; j++) _readSession(files[j]),
      ]);
      for (final session in parsed) {
        if (session != null) sessions.add(session);
      }
    }
    sessions.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return sessions;
  }

  Future<RunSession?> _readSession(File file) async {
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      return RunSession.fromJson(decoded);
    } catch (_) {
      // 跳过坏文件。
      return null;
    }
  }

  Future<void> delete(String id) async {
    final dir = await _directory();
    final file = _fileFor(dir, id);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> clear() async {
    final dir = await _directory();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
