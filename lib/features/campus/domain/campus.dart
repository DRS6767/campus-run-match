import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/geo/geo_utils.dart';

enum CampusStatus { pending, verified, rejected }

enum CampusSourceType { sample, manual, osm, pr }

@immutable
class CampusSource {
  const CampusSource({required this.type, this.ref = '', this.updatedAt = ''});

  final CampusSourceType type;
  final String ref;
  final String updatedAt;

  factory CampusSource.fromJson(Map<String, dynamic> json) {
    return CampusSource(
      type: _enumValue(CampusSourceType.values, json['type'], 'source.type'),
      ref: _optionalString(json['ref'], 'source.ref'),
      updatedAt: _optionalString(json['updated_at'], 'source.updated_at'),
    );
  }
}

/// 集合点：只存名称和粗略坐标。
@immutable
class MeetingSpot {
  const MeetingSpot({
    required this.id,
    required this.name,
    required this.coordinate,
    this.status = CampusStatus.pending,
  });

  final String id;
  final String name;
  final Coordinate coordinate;
  final CampusStatus status;

  factory MeetingSpot.fromJson(Map<String, dynamic> json) {
    final lat = json['lat'];
    final lon = json['lon'];
    if (lat is! num || lon is! num) {
      throw const FormatException('spot 缺少 lat / lon');
    }
    final coordinate = Coordinate(lat.toDouble(), lon.toDouble());
    if (!coordinate.isValid) {
      throw FormatException('spot 坐标非法: $coordinate');
    }
    return MeetingSpot(
      id: _requiredString(json['id'], 'spot.id'),
      name: _requiredString(json['name'], 'spot.name'),
      coordinate: coordinate,
      status: json['status'] == null
          ? CampusStatus.pending
          : _enumValue(CampusStatus.values, json['status'], 'spot.status'),
    );
  }
}

/// 最小的校区单位：学校 + 具体校区。
@immutable
class Campus {
  const Campus({
    required this.id,
    required this.school,
    required this.campusName,
    required this.province,
    required this.city,
    required this.district,
    required this.center,
    required this.radiusM,
    required this.status,
    required this.source,
    this.spots = const <MeetingSpot>[],
  });

  final String id;
  final String school;
  final String campusName;
  final String province;
  final String city;
  final String district;

  /// 校区中心（WGS-84）。
  final Coordinate center;

  /// 粗略半径（米），只用来算边缘距离与画圈，不参与精确判断。
  final double radiusM;

  final CampusStatus status;
  final CampusSource source;
  final List<MeetingSpot> spots;

  String get displayName => '$school · $campusName';

  factory Campus.fromJson(Map<String, dynamic> json) {
    final centerJson = json['center'];
    if (centerJson is! Map<String, dynamic>) {
      throw const FormatException('campus 缺少 center');
    }
    final lat = centerJson['lat'];
    final lon = centerJson['lon'];
    if (lat is! num || lon is! num) {
      throw const FormatException('campus.center 缺少 lat / lon');
    }
    final center = Coordinate(lat.toDouble(), lon.toDouble());
    if (!center.isValid) {
      throw FormatException('campus.center 坐标非法: $center');
    }

    final radius = json['radius_m'];
    if (radius is! num || radius <= 0) {
      throw const FormatException('radius_m 必须是正数');
    }

    final regionJson = json['region'];
    if (regionJson is! Map<String, dynamic>) {
      throw const FormatException('campus 缺少 region');
    }

    final sourceJson = json['source'];
    if (sourceJson is! Map<String, dynamic>) {
      throw const FormatException('campus 缺少 source');
    }

    final rawSpots = json['spots'];
    final spots = <MeetingSpot>[];
    if (rawSpots != null) {
      if (rawSpots is! List) {
        throw const FormatException('spots 必须是数组');
      }
      for (final raw in rawSpots) {
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('spot 不是对象');
        }
        spots.add(MeetingSpot.fromJson(raw));
      }
    }

    return Campus(
      id: _requiredString(json['id'], 'campus.id'),
      school: _requiredString(json['school'], 'campus.school'),
      campusName: _requiredString(json['campus'], 'campus.campus'),
      province: _optionalString(regionJson['province'], 'region.province'),
      city: _optionalString(regionJson['city'], 'region.city'),
      district: _optionalString(regionJson['district'], 'region.district'),
      center: center,
      radiusM: radius.toDouble(),
      status: _enumValue(CampusStatus.values, json['status'], 'campus.status'),
      source: CampusSource.fromJson(sourceJson),
      spots: List.unmodifiable(spots),
    );
  }
}

/// 内置 / 远程的 campuses.json 整体。
@immutable
class CampusDataset {
  const CampusDataset({
    required this.schemaVersion,
    required this.updatedAt,
    required this.campuses,
    this.note = '',
  });

  static const int supportedSchemaVersion = 1;

  final int schemaVersion;
  final String updatedAt;
  final List<Campus> campuses;
  final String note;

  factory CampusDataset.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != supportedSchemaVersion) {
      throw FormatException('不支持的 schema_version: $version');
    }
    final rawCampuses = json['campuses'];
    if (rawCampuses is! List) {
      throw const FormatException('缺少 campuses 数组');
    }
    final ids = <String>{};
    final list = <Campus>[];
    for (final raw in rawCampuses) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('campuses 元素不是对象');
      }
      final campus = Campus.fromJson(raw);
      if (!ids.add(campus.id)) {
        throw FormatException('重复的校区 id: ${campus.id}');
      }
      list.add(campus);
    }
    return CampusDataset(
      schemaVersion: version,
      updatedAt: _optionalString(json['updated_at'], 'updated_at'),
      campuses: List.unmodifiable(list),
      note: _optionalString(json['note'], 'note'),
    );
  }

  static CampusDataset decode(String source) {
    final dynamic decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('数据根节点必须是对象');
    }
    return CampusDataset.fromJson(decoded);
  }
}

String _requiredString(Object? value, String field) {
  if (value is! String || value.isEmpty) {
    throw FormatException('字段 $field 缺失或不是字符串');
  }
  return value;
}

String _optionalString(Object? value, String field) {
  if (value == null) return '';
  if (value is! String) {
    throw FormatException('字段 $field 不是字符串');
  }
  return value;
}

T _enumValue<T extends Enum>(List<T> values, Object? raw, String field) {
  if (raw is! String) {
    throw FormatException('字段 $field 缺失');
  }
  for (final value in values) {
    if (value.name == raw) return value;
  }
  throw FormatException('字段 $field 取值非法: $raw');
}