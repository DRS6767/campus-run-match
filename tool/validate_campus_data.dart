// 纯 Dart 数据校验脚本：`dart run tool/validate_campus_data.dart`。
// 守住社区 PR 改 campuses.json 的底线：schema、id 唯一且 kebab-case、
// 经纬度范围、status / source 枚举、spot 必须挂在 campus 下。
import 'dart:convert';
import 'dart:io';

const Set<String> _statuses = {'pending', 'verified', 'rejected'};
const Set<String> _sourceTypes = {'sample', 'manual', 'osm', 'pr'};
final RegExp _kebabCase = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

final List<String> _errors = [];

void _error(String message) => _errors.add(message);

bool _isFiniteNumber(Object? value) =>
    value is num && value.isFinite && value.toDouble().isFinite;

bool _isNonEmptyString(Object? value) =>
    value is String && value.trim().isNotEmpty;

bool _isValidLatLon(Object? lat, Object? lon, String path) {
  if (!_isFiniteNumber(lat) || !_isFiniteNumber(lon)) {
    _error('$path: lat / lon 必须是有限数字');
    return false;
  }
  final latValue = (lat as num).toDouble();
  final lonValue = (lon as num).toDouble();
  if (latValue < -90 || latValue > 90) {
    _error('$path: lat 超出 [-90, 90]: $latValue');
    return false;
  }
  if (lonValue < -180 || lonValue > 180) {
    _error('$path: lon 超出 [-180, 180]: $lonValue');
    return false;
  }
  return true;
}

void _validateSource(Object? raw, String path) {
  if (raw is! Map) {
    _error('$path: 缺少 source 对象');
    return;
  }
  final type = raw['type'];
  if (type is! String || !_sourceTypes.contains(type)) {
    _error('$path.type: 必须是 ${_sourceTypes.join(' | ')}，当前为 $type');
  }
  if (raw.containsKey('ref') && raw['ref'] is! String) {
    _error('$path.ref: 必须是字符串');
  }
  if (raw.containsKey('updated_at') && raw['updated_at'] is! String) {
    _error('$path.updated_at: 必须是字符串');
  }
}

void _validateStatus(Object? raw, String path, {bool required = true}) {
  if (raw == null && !required) return;
  if (raw is! String || !_statuses.contains(raw)) {
    _error('$path: 必须是 ${_statuses.join(' | ')}，当前为 $raw');
  }
}

void _validateId(Object? raw, String path, Set<String> ids) {
  if (!_isNonEmptyString(raw)) {
    _error('$path: 必须是非空字符串');
    return;
  }
  final id = raw as String;
  if (!_kebabCase.hasMatch(id)) {
    _error('$path: id "$id" 必须是 kebab-case（小写字母 / 数字 / 连字符）');
  }
  if (!ids.add(id)) {
    _error('$path: id "$id" 重复（校区 id 与 spot id 需全局唯一）');
  }
}

void validate(Object? root) {
  if (root is! Map<String, dynamic>) {
    _error('根节点必须是 JSON 对象');
    return;
  }
  final version = root['schema_version'];
  if (version is! int || version != 1) {
    _error('schema_version: 必须是整数 1，当前为 $version');
  }
  if (root.containsKey('updated_at') && root['updated_at'] is! String) {
    _error('updated_at: 必须是字符串');
  }
  if (root.containsKey('note') && root['note'] is! String) {
    _error('note: 必须是字符串');
  }
  final rawCampuses = root['campuses'];
  if (rawCampuses is! List) {
    _error('campuses: 必须是数组');
    return;
  }
  if (rawCampuses.isEmpty) {
    _error('campuses: 不能为空数组');
  }

  final ids = <String>{};
  for (var i = 0; i < rawCampuses.length; i++) {
    final raw = rawCampuses[i];
    final path = 'campuses[$i]';
    if (raw is! Map<String, dynamic>) {
      _error('$path: 必须是对象');
      continue;
    }
    _validateId(raw['id'], '$path.id', ids);
    final campusLabel = raw['id'] is String ? '${raw['id']}' : path;
    if (!_isNonEmptyString(raw['school'])) {
      _error('$campusLabel.school: 必填非空字符串');
    }
    if (!_isNonEmptyString(raw['campus'])) {
      _error('$campusLabel.campus: 必填非空字符串');
    }

    final region = raw['region'];
    if (region is! Map) {
      _error('$campusLabel.region: 必须是对象');
    } else {
      for (final key in ['province', 'city', 'district']) {
        if (region.containsKey(key) && region[key] is! String) {
          _error('$campusLabel.region.$key: 必须是字符串');
        }
      }
    }

    final center = raw['center'];
    if (center is! Map) {
      _error('$campusLabel.center: 必须是对象');
    } else {
      _isValidLatLon(center['lat'], center['lon'], '$campusLabel.center');
    }

    final radius = raw['radius_m'];
    if (!_isFiniteNumber(radius) || (radius as num) <= 0) {
      _error('$campusLabel.radius_m: 必须是大于 0 的有限数字，当前为 $radius');
    }

    _validateStatus(raw['status'], '$campusLabel.status');
    _validateSource(raw['source'], '$campusLabel.source');

    final rawSpots = raw['spots'];
    if (rawSpots == null) continue;
    if (rawSpots is! List) {
      _error('$campusLabel.spots: 必须是数组');
      continue;
    }
    for (var j = 0; j < rawSpots.length; j++) {
      final spot = rawSpots[j];
      final spotPath = '$campusLabel.spots[$j]';
      if (spot is! Map<String, dynamic>) {
        _error('$spotPath: 必须是对象');
        continue;
      }
      _validateId(spot['id'], '$spotPath.id', ids);
      if (!_isNonEmptyString(spot['name'])) {
        _error('$spotPath.name: 必填非空字符串');
      }
      _isValidLatLon(spot['lat'], spot['lon'], spotPath);
      _validateStatus(spot['status'], '$spotPath.status', required: false);
    }
  }
}

void main(List<String> args) {
  final file = File(args.isEmpty ? 'assets/data/campuses.json' : args.first);
  if (!file.existsSync()) {
    stderr.writeln('找不到数据文件: ${file.path}');
    exitCode = 1;
    return;
  }
  Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    stderr.writeln('JSON 解析失败: ${error.message}');
    exitCode = 1;
    return;
  }

  validate(decoded);
  if (_errors.isNotEmpty) {
    stderr.writeln('校区数据校验失败（${_errors.length} 处）：');
    for (final error in _errors) {
      stderr.writeln(' - $error');
    }
    exitCode = 1;
    return;
  }

  final campuses = (decoded as Map<String, dynamic>)['campuses'] as List;
  var spotCount = 0;
  for (final campus in campuses) {
    final spots = (campus as Map<String, dynamic>)['spots'];
    if (spots is List) spotCount += spots.length;
  }
  stdout.writeln('校区数据校验通过：${campuses.length} 个校区、$spotCount 个集合点。');
}
