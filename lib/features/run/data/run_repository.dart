import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../domain/run_session.dart';

typedef RunsDirectoryProvider = Future<Directory> Function();

/// 每次并发读取的记录文件数，避免记录多时一次性打开过多文件句柄。
const int _runListReadConcurrency = 8;

/// 超过该数量时把历史记录的读取 / JSON 解码放到后台 isolate，避免启动卡顿。
const int _runListIsolateThreshold = 4;

/// 轨迹点达到该数量时把记录编码与写盘放到后台 isolate，避免结束跑步时卡 UI。
const int _runSaveIsolateThreshold = 128;

Future<void> _writeRunSessionFile(String path, RunSession session) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(jsonEncode(session.toJson()), flush: true);
}

Future<List<RunSession>> _readRunSessionFiles(List<String> paths) async {
  final sessions = <RunSession>[];
  for (var i = 0; i < paths.length; i += _runListReadConcurrency) {
    final end = math.min(i + _runListReadConcurrency, paths.length);
    final parsed = await Future.wait([
      for (var j = i; j < end; j++) _readRunSessionFile(paths[j]),
    ]);
    for (final session in parsed) {
      if (session != null) sessions.add(session);
    }
  }
  sessions.sort((a, b) => b.startedAt.compareTo(a.startedAt));
  return sessions;
}

Future<RunSession?> _readRunSessionFile(String path) async {
  try {
    final decoded = jsonDecode(await File(path).readAsString());
    if (decoded is! Map<String, dynamic>) return null;
    return RunSession.fromJson(decoded);
  } catch (_) {
    // 跳过坏文件。
    return null;
  }
}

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
    final file = _fileFor(dir, session.id);
    if (session.points.length >= _runSaveIsolateThreshold) {
      await Isolate.run(() => _writeRunSessionFile(file.path, session));
    } else {
      await _writeRunSessionFile(file.path, session);
    }
  }

  /// 按 startedAt 倒序返回；损坏的单个文件跳过，不拖垮整个列表。
  Future<List<RunSession>> list() async {
    final dir = await _directory();
    if (!await dir.exists()) return const <RunSession>[];
    final paths = <String>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.json')) {
        paths.add(entity.path);
      }
    }
    if (paths.isEmpty) return const <RunSession>[];
    if (paths.length > _runListIsolateThreshold) {
      return Isolate.run(() => _readRunSessionFiles(paths));
    }
    return _readRunSessionFiles(paths);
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
