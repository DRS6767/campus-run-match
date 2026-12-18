import 'package:flutter/foundation.dart';

import 'campus.dart';

/// 校区搜索索引：把展示字段、城市和常用简称预先拼成小写检索串，
/// 输入关键词时只做字符串匹配，不再每次按键重新拼接 / 转小写。
@immutable
class CampusSearchIndex {
  CampusSearchIndex(Iterable<Campus> campuses)
    : source = campuses is List<Campus>
          ? campuses
          : List<Campus>.unmodifiable(campuses),
      entries = List<CampusSearchEntry>.unmodifiable(
        campuses
            .where((campus) => campus.status != CampusStatus.rejected)
            .map(_buildEntry),
      ),
      cities = List<String>.unmodifiable(_collectCities(campuses));

  /// 原始校区列表引用，用来判断远程数据刷新后是否需要重建索引。
  final List<Campus> source;

  final List<CampusSearchEntry> entries;

  /// 按数据出现顺序去重的城市列表。
  final List<String> cities;

  static final RegExp _whitespace = RegExp(r'\s+');

  /// 高校常用简称 / 英文缩写（按学校名匹配，同校各校区共享）。
  static const Map<String, List<String>> schoolAliases = <String, List<String>>{
    '广州大学': ['广大', 'gzhu'],
    '广州美术学院': ['广美', 'gafa'],
    '华南师范大学': ['华师', '华南师范', 'scnu'],
    '广东工业大学': ['广工', 'gdut'],
    '中山大学': ['中大', 'sysu'],
    '华南理工大学': ['华工', 'scut'],
    '广东外语外贸大学': ['广外', 'gdufs'],
    '广州中医药大学': ['广中医', 'gzucm'],
    '广东药科大学': ['广药', 'gdpu'],
    '广州医科大学': ['广医', 'gzhmu'],
    '星海音乐学院': ['星海', 'xhcm'],
    '华南农业大学': ['华农', 'scau'],
    '南方医科大学': ['南医大', '南医', 'smu'],
    '广东财经大学': ['广财', 'gdufe'],
    '广东技术师范大学': ['广师大', '广技师', 'gpnu'],
    '广州体育学院': ['广体', 'gzsport'],
    '广东第二师范学院': ['广二师', '广东二师', 'gdei'],
    '广州航海学院': ['广航', 'gzmtu'],
    '深圳大学': ['深大', 'szu'],
    '南方科技大学': ['南科大', 'sustech'],
    '哈尔滨工业大学': ['哈工大', '哈工大深圳', 'hitsz'],
    '香港中文大学': ['港中大', '港中深', 'cuhksz'],
    '深圳技术大学': ['深技大', 'sztu'],
    '深圳职业技术大学': ['深职大', '深职院', 'szpu'],
    '深圳信息职业技术大学': ['深信院', '深信', 'sziit'],
    '北京师范大学': ['北师大', '北师珠', 'bnu'],
    '暨南大学': ['暨大', 'jnu'],
    '北京理工大学': ['北理工', '北理珠', 'bit'],
    '佛山大学': ['佛大', '佛科院', 'fosu'],
    '东莞理工学院': ['莞工', 'dgut'],
    '广东医科大学': ['广东医大', 'gdmu'],
    '广东海洋大学': ['广海', 'gdou'],
    '岭南师范学院': ['岭师', 'lnu'],
    '汕头大学': ['汕大', 'stu'],
    '广东以色列理工学院': ['广以', 'gtiit'],
    '惠州学院': ['惠院', 'hzu'],
    '电子科技大学': ['电子科大', '中山学院', 'uestc'],
    '五邑大学': ['五邑', 'wyu'],
    '肇庆学院': ['肇院', 'zqu'],
    '韶关学院': ['韶院', 'sgu'],
    '嘉应学院': ['嘉应', 'jyu'],
    '广东石油化工学院': ['广油', 'gdupt'],
    '广东金融学院': ['广金', 'gduf'],
    '韩山师范学院': ['韩师', 'hstc'],
  };

  static String normalize(String value) =>
      value.toLowerCase().replaceAll(_whitespace, '').trim();

  static List<String> _collectCities(Iterable<Campus> campuses) {
    final result = <String>[];
    for (final campus in campuses) {
      if (campus.status == CampusStatus.rejected) continue;
      if (campus.city.isNotEmpty && !result.contains(campus.city)) {
        result.add(campus.city);
      }
    }
    return result;
  }

  static CampusSearchEntry _buildEntry(Campus campus) {
    final aliases = schoolAliases[campus.school] ?? const <String>[];
    final parts = <String>[
      campus.school,
      campus.campusName,
      campus.city,
      campus.district,
      campus.province,
      campus.displayName,
      for (final alias in aliases) ...[
        alias,
        '$alias${campus.campusName}',
        '$alias${campus.city}',
      ],
    ];
    return CampusSearchEntry(
      campus: campus,
      haystack: normalize(parts.join(' ')),
    );
  }

  /// 按城市 + 关键词过滤；关键词为空时返回该城市全部校区。
  List<Campus> search({String query = '', String? city}) {
    final q = normalize(query);
    return entries
        .where((entry) {
          if (city != null && entry.campus.city != city) return false;
          return q.isEmpty || entry.haystack.contains(q);
        })
        .map((entry) => entry.campus)
        .toList(growable: false);
  }
}

@immutable
class CampusSearchEntry {
  const CampusSearchEntry({required this.campus, required this.haystack});

  final Campus campus;
  final String haystack;
}
