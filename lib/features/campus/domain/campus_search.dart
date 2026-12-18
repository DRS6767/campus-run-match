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
      cities = List<String>.unmodifiable(_collectCities(campuses)),
      provinces = List<String>.unmodifiable(_collectProvinces(campuses)),
      _citiesByProvince = _groupCitiesByProvince(campuses);

  /// 原始校区列表引用，用来判断远程数据刷新后是否需要重建索引。
  final List<Campus> source;

  final List<CampusSearchEntry> entries;

  /// 按数据出现顺序去重的城市列表。
  final List<String> cities;

  /// 按数据出现顺序去重的省份列表。
  final List<String> provinces;

  final Map<String, List<String>> _citiesByProvince;

  /// 某省下属城市；传 null 返回全部城市。
  List<String> citiesIn(String? province) => province == null
      ? cities
      : (_citiesByProvince[province] ?? const <String>[]);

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
    '广西大学': ['西大', 'gxu'],
    '广西师范大学': ['广西师大', 'gxnu'],
    '桂林电子科技大学': ['桂电', 'guet'],
    '海南大学': ['海大', 'hnu'],
    '海南师范大学': ['海师', 'hainnu'],
    '中南大学': ['中南', 'csu'],
    '湖南大学': ['湖大', 'hnu'],
    '湖南师范大学': ['湖南师大', 'hunnu'],
    '湘潭大学': ['湘大', 'xtu'],
    '南昌大学': ['昌大', 'ncu'],
    '江西师范大学': ['江西师大', 'jxnu'],
    '江西财经大学': ['江财', 'jxufe'],
    '厦门大学': ['厦大', 'xmu'],
    '福州大学': ['福大', 'fzu'],
    '福建师范大学': ['福建师大', 'fjnu'],
    '华侨大学': ['华大', 'hqu'],
    '复旦大学': ['复旦', 'fudan'],
    '上海交通大学': ['上海交大', '上交', 'sjtu'],
    '南京大学': ['南大', 'nju'],
    '东南大学': ['东南', 'seu'],
    '浙江大学': ['浙大', 'zju'],
    '中国科学技术大学': ['中科大', 'ustc'],
    '武汉大学': ['武大', 'whu'],
    '华中科技大学': ['华科', '华中大', 'hust'],
    '华中师范大学': ['华中师大', 'ccnu'],
    '四川大学': ['川大', 'scu'],
    '重庆大学': ['重大', 'cqu'],
    '云南大学': ['云大', 'ynu'],
    '北京大学': ['北大', 'pku'],
    '清华大学': ['清华', 'thu'],
    '中国人民大学': ['人大', 'ruc'],
    '南开大学': ['南开', 'nku'],
    '大连理工大学': ['大工', 'dlut'],
    '吉林大学': ['吉大', 'jlu'],
    '西安交通大学': ['西安交大', '西交', 'xjtu'],
    '西北工业大学': ['西工大', 'nwpu'],
    '燕山大学': ['燕大', 'ysu'],
    '太原理工大学': ['太理', '太原理工', 'tyut'],
    '内蒙古大学': ['内大', 'imu'],
    '山东大学': ['山大', 'sdu'],
    '郑州大学': ['郑大', 'zzu'],
    '贵州大学': ['贵大', 'gzu'],
    '西藏大学': ['藏大', 'xzu'],
    '兰州大学': ['兰大', 'lzu'],
    '青海大学': ['青大', 'qhu'],
    '宁夏大学': ['宁大', 'nxu'],
    '新疆大学': ['新大', 'xju'],
    '北京航空航天大学': ['北航', 'buaa'],
    '中国农业大学': ['中国农大', 'cau'],
    '中央民族大学': ['中央民大', 'muc'],
    '天津大学': ['天大', 'tju'],
    '东北大学': ['东大', 'neu'],
    '同济大学': ['同济', 'tongji'],
    '华东师范大学': ['华东师大', 'ecnu'],
    '南京航空航天大学': ['南航', 'nuaa'],
    '河海大学': ['河海', 'hhu'],
    '合肥工业大学': ['合工大', 'hfut'],
    '中国海洋大学': ['中国海大', 'ouc'],
    '武汉理工大学': ['武理工', '武汉理工', 'whut'],
    '华中农业大学': ['华中农大', 'hzau'],
    '中国地质大学（武汉）': ['中国地大', '地大', 'cug'],
    '西南交通大学': ['西南交大', 'swjtu'],
    '西南大学': ['西南大', 'swu'],
    '哈尔滨工程大学': ['哈工程', 'heu'],
    '北京交通大学': ['北交大', '北京交大', 'bjtu'],
    '北京科技大学': ['北科大', '北京科大', 'ustb'],
    '北京林业大学': ['北林', 'bjfu'],
    '上海大学': ['上大', 'shu'],
    '华东理工大学': ['华理', 'ecust'],
    '东华大学': ['东华', 'dhu'],
    '南京理工大学': ['南理工', 'njust'],
    '南京农业大学': ['南农', 'njau'],
    '苏州大学': ['苏大', 'suda'],
    '江南大学': ['江大', 'jiangnan'],
    '南京师范大学': ['南师大', 'njnu'],
    '中国矿业大学': ['矿大', 'cumt'],
    '中国石油大学（华东）': ['中石大', 'upc'],
    '西安电子科技大学': ['西电', 'xidian'],
    '西北大学': ['西北大', 'nwu'],
    '陕西师范大学': ['陕师大', '陕西师大', 'snnu'],
    '西南财经大学': ['西财', 'swufe'],
    '四川农业大学': ['川农', 'sicau'],
    '大连海事大学': ['大连海大', 'dmu'],
    '东北师范大学': ['东北师大', '东师', 'nenu'],
    '北京工业大学': ['北工大', 'bjut'],
    '北京化工大学': ['北化', 'buct'],
    '北京外国语大学': ['北外', 'bfsu'],
    '中国传媒大学': ['中传', 'cuc'],
    '中央财经大学': ['央财', '中财', '中财大', 'cufe'],
    '对外经济贸易大学': ['贸大', '对外经贸', 'uibe'],
    '华北电力大学': ['华电', '华北电力', 'ncepu'],
    '中国政法大学': ['法大', 'cupl'],
    '河北工业大学': ['河工大', 'hebut'],
    '辽宁大学': ['辽大'],
    '延边大学': ['延大', 'ybu'],
    '哈尔滨医科大学': ['哈医大', 'hmu'],
    '东北林业大学': ['东北林大', '东林', 'nefu'],
    '上海财经大学': ['上财', '上海财大', 'sufe'],
    '上海外国语大学': ['上外', 'sisu'],
    '南京邮电大学': ['南邮', 'njupt'],
    '安徽大学': ['安大', 'ahu'],
    '西北农林科技大学': ['西北农林', '西农', 'nwafu'],
    '石河子大学': ['石大', 'shzu'],
    '东北农业大学': ['东北农大', 'neau'],
    '中国矿业大学（北京）': ['矿大北京', 'cumtb'],
    '中国石油大学（北京）': ['石油大学北京', '石大北京', 'cupb'],
    '北京中医药大学': ['北中医', 'bucm'],
    '首都师范大学': ['首师大', 'cnu'],
    '北京体育大学': ['北体', '北体大', 'bsu'],
    '中央音乐学院': ['央音', '中央音院', 'ccom'],
    '天津医科大学': ['天医大', '天医', 'tmu'],
    '中国药科大学': ['中国药大', '药大', 'cpu'],
    '南京信息工程大学': ['南信大', '南信', 'nuist'],
    '南京林业大学': ['南林', 'njfu'],
    '南京中医药大学': ['南中医', 'njucm'],
    '上海海洋大学': ['上海海大', 'shou'],
    '上海中医药大学': ['上中医', 'shutcm'],
    '上海体育大学': ['上体', '上体大', 'sus'],
    '上海音乐学院': ['上音', 'shcm'],
    '中南财经政法大学': ['中南财大', '中南财经', 'zuel'],
    '长安大学': ['长大', 'chd'],
    '宁波大学': ['甬大', 'nbu'],
    '山西大学': ['sxu'],
    '河南大学': ['河大', 'henu'],
  };

  /// 省份筛选胶囊用的短名，未收录的省份自动去掉行政区划后缀。
  static String provinceShortName(String province) {
    const known = <String, String>{
      '广东省': '广东',
      '广西壮族自治区': '广西',
      '海南省': '海南',
      '湖南省': '湖南',
      '江西省': '江西',
      '福建省': '福建',
      '上海市': '上海',
      '江苏省': '江苏',
      '浙江省': '浙江',
      '安徽省': '安徽',
      '湖北省': '湖北',
      '四川省': '四川',
      '云南省': '云南',
      '北京市': '北京',
      '天津市': '天津',
      '辽宁省': '辽宁',
      '吉林省': '吉林',
      '黑龙江省': '黑龙江',
      '陕西省': '陕西',
      '重庆市': '重庆',
      '河北省': '河北',
      '山西省': '山西',
      '内蒙古自治区': '内蒙古',
      '山东省': '山东',
      '河南省': '河南',
      '贵州省': '贵州',
      '西藏自治区': '西藏',
      '甘肃省': '甘肃',
      '青海省': '青海',
      '宁夏回族自治区': '宁夏',
      '新疆维吾尔自治区': '新疆',
    };
    return known[province] ??
        province.replaceFirst(
          RegExp(r'(壮族自治区|回族自治区|维吾尔自治区|自治区|特别行政区|省|市)$'),
          '',
        );
  }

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

  static List<String> _collectProvinces(Iterable<Campus> campuses) {
    final result = <String>[];
    for (final campus in campuses) {
      if (campus.status == CampusStatus.rejected) continue;
      if (campus.province.isNotEmpty && !result.contains(campus.province)) {
        result.add(campus.province);
      }
    }
    return result;
  }

  static Map<String, List<String>> _groupCitiesByProvince(
    Iterable<Campus> campuses,
  ) {
    final grouped = <String, List<String>>{};
    for (final campus in campuses) {
      if (campus.status == CampusStatus.rejected) continue;
      if (campus.province.isEmpty || campus.city.isEmpty) continue;
      final list = grouped.putIfAbsent(campus.province, () => <String>[]);
      if (!list.contains(campus.city)) list.add(campus.city);
    }
    return {
      for (final entry in grouped.entries)
        entry.key: List<String>.unmodifiable(entry.value),
    };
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
      exactAliases: Set<String>.unmodifiable(aliases.map(normalize)),
    );
  }

  /// 按省份 + 城市 + 关键词过滤；关键词为空时返回该范围内的全部校区。
  ///
  /// 完整命中高校简称（如「南大」「华科」）时优先只返回简称命中的校区，
  /// 避免「东南大学」「湖南大学」等校名里的子串把结果撑爆。
  List<Campus> search({String query = '', String? province, String? city}) {
    final q = normalize(query);
    Iterable<CampusSearchEntry> pool = entries;
    if (q.isNotEmpty) {
      final aliasMatches = entries
          .where((entry) => entry.exactAliases.contains(q))
          .toList(growable: false);
      pool = aliasMatches.isNotEmpty
          ? aliasMatches
          : entries.where((entry) => entry.haystack.contains(q));
    }
    if (province != null) {
      pool = pool.where((entry) => entry.campus.province == province);
    }
    if (city != null) {
      pool = pool.where((entry) => entry.campus.city == city);
    }
    return pool.map((entry) => entry.campus).toList(growable: false);
  }
}

@immutable
class CampusSearchEntry {
  const CampusSearchEntry({
    required this.campus,
    required this.haystack,
    required this.exactAliases,
  });

  final Campus campus;
  final String haystack;
  final Set<String> exactAliases;
}
