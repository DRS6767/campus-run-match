import 'dart:convert';

import 'package:campus_run_match/features/campus/data/campus_repository.dart';
import 'package:campus_run_match/features/campus/domain/campus.dart';
import 'package:campus_run_match/features/campus/domain/campus_search.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _baseCampus() => <String, dynamic>{
  'id': 'demo-univ',
  'school': '示例大学',
  'campus': '主校区',
  'region': {'province': '广东省', 'city': '广州市', 'district': '番禺区'},
  'center': {'lat': 23.04, 'lon': 113.36},
  'radius_m': 500,
  'status': 'pending',
  'source': {'type': 'sample', 'ref': '', 'updated_at': '2026-12-17'},
  'spots': <Map<String, dynamic>>[],
};

Map<String, dynamic> _baseDataset() => <String, dynamic>{
  'schema_version': 1,
  'updated_at': '2026-12-17',
  'campuses': [_baseCampus()],
};

Map<String, dynamic> _clone(Map<String, dynamic> map) =>
    jsonDecode(jsonEncode(map)) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('内置 campuses.json', () {
    test('CampusRepository 读取内置资产', () async {
      final dataset = await const CampusRepository().loadBundled();

      expect(dataset.schemaVersion, 1);
      expect(dataset.campuses.length, greaterThanOrEqualTo(191));
      expect(
        dataset.campuses.map((c) => c.id).toSet(),
        containsAll({
          'gzdx-dxc',
          'gafa-dxc',
          'scnu-dxc',
          'gdut-dxc',
          'sysu-dxc',
          'scut-dxc',
          'gdufs-dxc',
          'gzucm-dxc',
          'gdpu-dxc',
          'xhcm-dxc',
          'gzhmu-panyu',
          'szu-yuehai',
          'sustech',
          'hitsz',
          'cuhksz',
          'sztu',
          'sysu-zhuhai',
          'bnu-zhuhai',
          'jnu-zhuhai',
          'bit-zhuhai',
          'fosu-xianxi',
          'scnu-nanhai',
          'fosu-jiangwan',
          'dgut-songshanhu',
          'gdmu-dongguan',
          'gdou-huguang',
          'gdmu-zhanjiang',
          'lnu-zhanjiang',
          'stu',
          'gtiit',
          'hzu',
          'uestc-zs',
          'wyu',
          'zqu',
          'sgu',
          'jyu',
          'gdupt-guandu',
          'scau-wushan',
          'smu-baiyun',
          'gdufe-guangzhou',
          'gpnu-east',
          'gzsport-tianhe',
          'gdei-haizhu',
          'gzmtu-huangpu',
          'gzucm-sanyuanli',
          'scut-gzic',
          'szu-lihu',
          'szpu-liuxiandong',
          'sziit-longgang',
          'gdut-jieyang',
          'scnu-shanwei',
          'gpnu-heyuan',
          'gdou-yangjiang',
          'gdpu-yunfu',
          'gduf-qingyuan',
          'hstc-xiangqiao',
          'gdufe-foshan',
          'gxu-main',
          'gxnu-yanshan',
          'guet-huajiang',
          'hainu-haidian',
          'hainnu-longkunnan',
          'csu-yuelushan',
          'hnu-nan',
          'hunnu-erliban',
          'xtu-main',
          'ncu-qianhu',
          'jxnu-yaohu',
          'jxufe-jiaoqiao',
          'xmu-siming',
          'fzu-qishan',
          'fjnu-qishan',
          'hqu-xiamen',
          'fudan-handan',
          'sjtu-minhang',
          'nju-gulou',
          'seu-sipailou',
          'zju-zijingang',
          'ustc-east',
          'whu-main',
          'hust-main',
          'ccnu-guizishan',
          'scu-wangjiang',
          'uestc-qingshuihe',
          'cqu-a',
          'ynu-chenggong',
          'pku-yanyuan',
          'thu-main',
          'ruc-zhongguancun',
          'nankai-balitai',
          'dlut-lingnshui',
          'jlu-center',
          'hit-main',
          'xjtu-xingqing',
          'nwpu-youyi',
          'ysu-main',
          'tyut-yingxi',
          'imu-north',
          'sdu-center',
          'zzu-main',
          'gzu-huaxi',
          'utibet-hebalin',
          'lzu-chengguan',
          'qhu-main',
          'nxu-helanshan',
          'xju-honghu',
          'buaa-xueyuanlu',
          'bit-zhongguancun',
          'bnu-haidian',
          'cau-east',
          'muc-haidian',
          'tju-weijinlu',
          'neu-nanhu',
          'tongji-sipinglu',
          'ecnu-minhang',
          'nuaa-minggugong',
          'hhu-xikanglu',
          'hfut-tunxilu',
          'ouc-laoshan',
          'whut-mafangshan',
          'hzau-main',
          'cug-nanwangshan',
          'jnu-shipai',
          'swjtu-xipu',
          'swu-beibei',
          'heu-main',
          'bjtu-haidian',
          'ustb-haidian',
          'bjfu-haidian',
          'shu-baoshan',
          'ecust-xuhui',
          'dhu-songjiang',
          'njust-xuanwu',
          'njau-weigang',
          'suda-tiancizhuang',
          'jiangnan-lihu',
          'njnu-suiyuan',
          'cumt-nanhu',
          'upc-tangdaowan',
          'xidian-bei',
          'nwu-taibai',
          'snnu-yanta',
          'swufe-liulin',
          'sicau-chengdu',
          'dlmu-main',
          'nenu-renmin',
          'bjut-pingleyuan',
          'buct-east',
          'bfsu-haidian',
          'cuc-chaoyang',
          'cufe-xueyuannan',
          'uibe-main',
          'ncepu-beijing',
          'cupl-changping',
          'hebut-beichen',
          'lnu-chongshan',
          'ybu-yanji',
          'hrbmu-main',
          'nefu-main',
          'sufe-guoding',
          'sisu-songjiang',
          'njupt-xianlin',
          'ahu-qingyuan',
          'nwafu-north',
          'shzu-main',
          'neau-main',
          'cumtb-xueyuanlu',
          'cupb-changping',
          'bucm-hepingjie',
          'cnu-haidian',
          'bsu-haidian',
          'ccom-xicheng',
          'tmu-heping',
          'cpu-jiangning',
          'nuist-pukou',
          'njfu-xinzhuang',
          'njucm-xianlin',
          'shou-lingang',
          'shutcm-zhangjiang',
          'sus-yangpu',
          'shcm-fenyang',
          'zuel-nanhu',
          'chd-weishui',
          'nbu-jiangbei',
          'sxu-wucheng',
          'henu-minglun',
        }),
      );
      expect(dataset.note, contains('OpenStreetMap'));

      const guangdongCities = {
        '广州市',
        '深圳市',
        '珠海市',
        '佛山市',
        '东莞市',
        '湛江市',
        '汕头市',
        '惠州市',
        '中山市',
        '江门市',
        '肇庆市',
        '韶关市',
        '梅州市',
        '茂名市',
        '揭阳市',
        '汕尾市',
        '河源市',
        '阳江市',
        '云浮市',
        '清远市',
        '潮州市',
      };
      final provinces = <String>{};
      final cities = <String>{};
      for (final campus in dataset.campuses) {
        expect(campus.status, CampusStatus.pending);
        expect(
          campus.source.type,
          anyOf(CampusSourceType.osm, CampusSourceType.manual),
        );
        expect(campus.center.isValid, isTrue);
        expect(campus.radiusM, greaterThan(0));
        expect(campus.displayName, contains(' · '));
        expect(campus.city, isNotEmpty);
        provinces.add(campus.province);
        cities.add(campus.city);
      }
      expect(
        provinces,
        containsAll({
          '广东省',
          '广西壮族自治区',
          '海南省',
          '湖南省',
          '江西省',
          '福建省',
          '上海市',
          '江苏省',
          '浙江省',
          '安徽省',
          '湖北省',
          '四川省',
          '重庆市',
          '云南省',
          '北京市',
          '天津市',
          '辽宁省',
          '吉林省',
          '黑龙江省',
          '陕西省',
          '河北省',
          '山西省',
          '内蒙古自治区',
          '山东省',
          '河南省',
          '贵州省',
          '西藏自治区',
          '甘肃省',
          '青海省',
          '宁夏回族自治区',
          '新疆维吾尔自治区',
        }),
      );
      expect(
        cities,
        containsAll({
          ...guangdongCities,
          '南宁市',
          '桂林市',
          '海口市',
          '长沙市',
          '湘潭市',
          '南昌市',
          '厦门市',
          '福州市',
          '上海市',
          '南京市',
          '杭州市',
          '合肥市',
          '武汉市',
          '成都市',
          '重庆市',
          '昆明市',
          '北京市',
          '天津市',
          '大连市',
          '长春市',
          '哈尔滨市',
          '西安市',
          '秦皇岛市',
          '太原市',
          '呼和浩特市',
          '济南市',
          '郑州市',
          '贵阳市',
          '拉萨市',
          '兰州市',
          '西宁市',
          '银川市',
          '乌鲁木齐市',
          '沈阳市',
          '青岛市',
          '苏州市',
          '无锡市',
          '徐州市',
          '延吉市',
          '咸阳市',
          '石河子市',
          '宁波市',
          '开封市',
        }),
      );
    });

    test('内置资产解码结果在进程内复用', () async {
      const repository = CampusRepository();
      final first = await repository.loadBundled();
      final second = await repository.loadBundled();

      expect(identical(first, second), isTrue);
    });

    test('内置集合点：所有校区都有待核验集合点', () async {
      final dataset = await const CampusRepository().loadBundled();

      expect(dataset.note, contains('Overpass'));
      for (final campus in dataset.campuses) {
        expect(campus.spots, isNotEmpty, reason: '${campus.id} 至少要有 1 个集合点');
        final ids = <String>{};
        for (final spot in campus.spots) {
          expect(ids.add(spot.id), isTrue, reason: '集合点 id 不能重复');
          expect(spot.name, isNotEmpty);
          expect(spot.coordinate.isValid, isTrue);
          expect(spot.status, CampusStatus.pending);
        }
      }

      final gzdx = dataset.campuses.firstWhere((c) => c.id == 'gzdx-dxc');
      expect(gzdx.spots.map((s) => s.name), contains('北区运动场主场'));
    });
  });

  group('CampusDataset 解析', () {
    test('最小合法数据', () {
      final dataset = CampusDataset.decode(jsonEncode(_baseDataset()));

      expect(dataset.schemaVersion, 1);
      expect(dataset.updatedAt, '2026-12-17');
      expect(dataset.campuses, hasLength(1));

      final campus = dataset.campuses.single;
      expect(campus.id, 'demo-univ');
      expect(campus.school, '示例大学');
      expect(campus.campusName, '主校区');
      expect(campus.province, '广东省');
      expect(campus.city, '广州市');
      expect(campus.district, '番禺区');
      expect(campus.center.lat, 23.04);
      expect(campus.center.lon, 113.36);
      expect(campus.radiusM, 500);
      expect(campus.status, CampusStatus.pending);
      expect(campus.source.type, CampusSourceType.sample);
      expect(campus.spots, isEmpty);

      // 列表不可修改。
      expect(() => dataset.campuses.clear(), throwsUnsupportedError);
    });

    test('spots 集合点解析', () {
      final map = _baseDataset();
      (map['campuses'] as List).first['spots'] = [
        {
          'id': 'track',
          'name': '田径场',
          'lat': 23.0401,
          'lon': 113.3602,
          'status': 'pending',
        },
      ];

      final dataset = CampusDataset.decode(jsonEncode(map));
      final spot = dataset.campuses.single.spots.single;

      expect(spot.id, 'track');
      expect(spot.name, '田径场');
      expect(spot.coordinate.lat, 23.0401);
      expect(spot.status, CampusStatus.pending);
    });

    test('拒绝不支持的 schema_version', () {
      final map = _baseDataset()..['schema_version'] = 2;
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝浮点 schema_version 与非整数', () {
      final map = _baseDataset()..['schema_version'] = 1.0;
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝缺少 campuses', () {
      final map = _baseDataset()..remove('campuses');
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝重复 id', () {
      final map = _baseDataset();
      final list = map['campuses'] as List;
      list.add(_baseCampus());
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝缺失必填字段', () {
      for (final field in [
        'id',
        'school',
        'campus',
        'center',
        'region',
        'source',
      ]) {
        final map = _baseDataset();
        (map['campuses'] as List).first.remove(field);
        expect(
          () => CampusDataset.decode(jsonEncode(map)),
          throwsA(isA<FormatException>()),
          reason: '缺 $field 应报 FormatException',
        );
      }
    });

    test('拒绝非法 status', () {
      final map = _baseDataset();
      (map['campuses'] as List).first['status'] = 'approved';
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝非法坐标与非正半径', () {
      final badLat = _baseDataset();
      (badLat['campuses'] as List).first['center'] = {'lat': 91, 'lon': 113.0};
      expect(
        () => CampusDataset.decode(jsonEncode(badLat)),
        throwsA(isA<FormatException>()),
      );

      final badLon = _baseDataset();
      (badLon['campuses'] as List).first['center'] = {'lat': 23.0, 'lon': 200};
      expect(
        () => CampusDataset.decode(jsonEncode(badLon)),
        throwsA(isA<FormatException>()),
      );

      final badRadius = _baseDataset();
      (badRadius['campuses'] as List).first['radius_m'] = 0;
      expect(
        () => CampusDataset.decode(jsonEncode(badRadius)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝非法 source.type', () {
      final map = _baseDataset();
      (map['campuses'] as List).first['source']['type'] = 'scraped';
      expect(
        () => CampusDataset.decode(jsonEncode(map)),
        throwsA(isA<FormatException>()),
      );
    });

    test('拒绝根节点不是对象或不是合法 JSON', () {
      expect(() => CampusDataset.decode('[]'), throwsFormatException);
      expect(() => CampusDataset.decode('{bad json'), throwsFormatException);
    });

    test('多余字段不影响解析（向前兼容）', () {
      final map = _baseDataset()..['future_field'] = true;
      final clone = _clone(map);
      (clone['campuses'] as List).first['extra'] = 123;
      final dataset = CampusDataset.decode(jsonEncode(clone));
      expect(dataset.campuses, hasLength(1));
    });
  });

  group('CampusSearchIndex', () {
    test('常用简称、组合词、空格与城市过滤', () async {
      final dataset = await const CampusRepository().loadBundled();
      final index = CampusSearchIndex(dataset.campuses);

      expect(index.cities, hasLength(64));
      expect(index.provinces, hasLength(31));
      expect(CampusSearchIndex.provinceShortName('广西壮族自治区'), '广西');
      expect(CampusSearchIndex.provinceShortName('湖南省'), '湖南');
      expect(CampusSearchIndex.provinceShortName('北京市'), '北京');
      expect(CampusSearchIndex.provinceShortName('黑龙江省'), '黑龙江');
      expect(CampusSearchIndex.provinceShortName('内蒙古自治区'), '内蒙古');
      expect(CampusSearchIndex.provinceShortName('新疆维吾尔自治区'), '新疆');
      expect(CampusSearchIndex.provinceShortName('宁夏回族自治区'), '宁夏');
      expect(index.search(query: '华农').single.id, 'scau-wushan');
      expect(
        index.search(query: '深大').map((c) => c.id),
        containsAll(['szu-yuehai', 'szu-lihu']),
      );
      expect(index.search(query: '深大丽湖').single.id, 'szu-lihu');
      expect(index.search(query: '华师 南海').single.id, 'scnu-nanhai');
      expect(index.search(query: '广财佛山').single.id, 'gdufe-foshan');
      expect(index.search(query: 'scau').single.id, 'scau-wushan');
      expect(index.search(city: '揭阳市').single.id, 'gdut-jieyang');
      expect(index.search(query: '桂电').single.id, 'guet-huajiang');
      expect(index.search(query: '厦大').single.id, 'xmu-siming');
      expect(index.search(query: '江西师大').single.id, 'jxnu-yaohu');
      expect(index.search(query: '不存在的学校'), isEmpty);
      expect(index.search(city: '揭阳市', query: '华农'), isEmpty);

      expect(index.search(province: '湖南省'), hasLength(4));
      expect(index.citiesIn('湖南省'), ['长沙市', '湘潭市']);
      expect(index.citiesIn('福建省'), ['厦门市', '福州市']);
      expect(
        index.search(province: '福建省', city: '厦门市').map((c) => c.id),
        containsAll(['xmu-siming', 'hqu-xiamen']),
      );
      expect(
        index.search(province: '广西壮族自治区', query: '师范').single.id,
        'gxnu-yanshan',
      );
      expect(index.search(province: '广东省', query: '厦大'), isEmpty);

      expect(index.search(query: '复旦').single.id, 'fudan-handan');
      expect(index.search(query: '上交').single.id, 'sjtu-minhang');
      expect(index.search(query: '南大').single.id, 'nju-gulou');
      // 简称完整命中时优先只看简称对应的学校，不被「东南大学 / 湖南大学」子串带偏。
      expect(index.search(province: '湖南省', query: '南大'), isEmpty);
      expect(index.search(query: '中科大').single.id, 'ustc-east');
      expect(index.search(query: '华科').single.id, 'hust-main');
      expect(index.search(query: '川大').single.id, 'scu-wangjiang');
      expect(index.search(query: '清华').single.id, 'thu-main');
      expect(index.search(query: '北大').single.id, 'pku-yanyuan');
      expect(index.search(query: '人大').single.id, 'ruc-zhongguancun');
      expect(index.search(query: '西工大').single.id, 'nwpu-youyi');
      expect(index.search(province: '湖北省'), hasLength(7));
      expect(index.citiesIn('湖北省'), ['武汉市']);
      expect(index.search(province: '上海市'), hasLength(13));
      expect(index.citiesIn('上海市'), ['上海市']);
      expect(index.search(province: '北京市'), hasLength(25));
      expect(index.search(province: '陕西省', city: '西安市'), hasLength(6));
      expect(index.search(province: '陕西省'), hasLength(7));
      expect(index.search(city: '咸阳市').single.id, 'nwafu-north');
      expect(index.search(province: '江苏省'), hasLength(15));
      expect(index.search(province: '湖北省'), hasLength(7));
      expect(index.search(province: '浙江省'), hasLength(2));
      expect(index.search(city: '宁波市').single.id, 'nbu-jiangbei');
      expect(index.search(province: '山西省'), hasLength(2));
      expect(index.search(province: '河南省'), hasLength(2));
      expect(index.search(city: '开封市').single.id, 'henu-minglun');

      expect(index.search(query: '燕大').single.id, 'ysu-main');
      expect(index.search(query: '太理').single.id, 'tyut-yingxi');
      expect(index.search(query: '内大').single.id, 'imu-north');
      expect(index.search(query: '山大').single.id, 'sdu-center');
      expect(index.search(query: '郑大').single.id, 'zzu-main');
      expect(index.search(query: '贵大').single.id, 'gzu-huaxi');
      expect(index.search(query: '藏大').single.id, 'utibet-hebalin');
      expect(index.search(query: '兰大').single.id, 'lzu-chengguan');
      expect(index.search(query: '青大').single.id, 'qhu-main');
      expect(index.search(query: '宁大').single.id, 'nxu-helanshan');
      expect(index.search(query: '新大').single.id, 'xju-honghu');
      expect(index.search(province: '山东省'), hasLength(3));
      expect(index.search(query: '北航').single.id, 'buaa-xueyuanlu');
      expect(index.search(query: '中国农大').single.id, 'cau-east');
      expect(index.search(query: '中央民大').single.id, 'muc-haidian');
      expect(index.search(query: '天大').single.id, 'tju-weijinlu');
      expect(index.search(query: '东大').single.id, 'neu-nanhu');
      expect(index.search(query: '同济').single.id, 'tongji-sipinglu');
      expect(index.search(query: '华东师大').single.id, 'ecnu-minhang');
      expect(index.search(query: '南航').single.id, 'nuaa-minggugong');
      expect(index.search(query: '河海').single.id, 'hhu-xikanglu');
      expect(index.search(query: '合工大').single.id, 'hfut-tunxilu');
      expect(index.search(query: '中国海大').single.id, 'ouc-laoshan');
      expect(index.search(query: '武理工').single.id, 'whut-mafangshan');
      expect(index.search(query: '华中农大').single.id, 'hzau-main');
      expect(index.search(query: '中国地大').single.id, 'cug-nanwangshan');
      expect(index.search(query: '西南交大').single.id, 'swjtu-xipu');
      expect(index.search(query: '西南大').single.id, 'swu-beibei');
      expect(index.search(query: '哈工程').single.id, 'heu-main');
      expect(index.search(query: '北交大').single.id, 'bjtu-haidian');
      expect(index.search(query: '北科大').single.id, 'ustb-haidian');
      expect(index.search(query: '北林').single.id, 'bjfu-haidian');
      expect(index.search(query: '上大').single.id, 'shu-baoshan');
      expect(index.search(query: '华理').single.id, 'ecust-xuhui');
      expect(index.search(query: '东华').single.id, 'dhu-songjiang');
      expect(index.search(query: '南理工').single.id, 'njust-xuanwu');
      expect(index.search(query: '南农').single.id, 'njau-weigang');
      expect(index.search(query: '苏大').single.id, 'suda-tiancizhuang');
      expect(index.search(query: '江大').single.id, 'jiangnan-lihu');
      expect(index.search(query: '南师大').single.id, 'njnu-suiyuan');
      expect(index.search(query: '矿大').single.id, 'cumt-nanhu');
      expect(index.search(query: '中石大').single.id, 'upc-tangdaowan');
      expect(index.search(query: '西电').single.id, 'xidian-bei');
      expect(index.search(query: '西北大').single.id, 'nwu-taibai');
      expect(index.search(query: '陕师大').single.id, 'snnu-yanta');
      expect(index.search(query: '西财').single.id, 'swufe-liulin');
      expect(index.search(query: '川农').single.id, 'sicau-chengdu');
      expect(index.search(query: '大连海大').single.id, 'dlmu-main');
      expect(index.search(query: '东北师大').single.id, 'nenu-renmin');
      expect(index.search(city: '苏州市').single.id, 'suda-tiancizhuang');
      expect(index.search(city: '无锡市').single.id, 'jiangnan-lihu');
      expect(index.search(city: '徐州市').single.id, 'cumt-nanhu');
      expect(
        index.search(province: '吉林省', query: '东师').single.id,
        'nenu-renmin',
      );
      expect(
        index.search(query: '暨大').map((c) => c.id),
        containsAll(['jnu-zhuhai', 'jnu-shipai']),
      );
      expect(
        index.search(query: '北师大').map((c) => c.id),
        contains('bnu-haidian'),
      );
      expect(
        index.search(query: '北理工').map((c) => c.id),
        contains('bit-zhongguancun'),
      );
      expect(
        index.search(city: '沈阳市').map((c) => c.id),
        containsAll(['neu-nanhu', 'lnu-chongshan']),
      );
      expect(
        index.search(city: '青岛市').map((c) => c.id),
        containsAll(['ouc-laoshan', 'upc-tangdaowan']),
      );
      expect(
        index.search(province: '黑龙江省', query: '哈工程').single.id,
        'heu-main',
      );
      expect(index.search(province: '新疆维吾尔自治区'), hasLength(2));
      expect(index.search(city: '石河子市').single.id, 'shzu-main');
      expect(index.search(city: '延吉市').single.id, 'ybu-yanji');
      expect(index.citiesIn('新疆维吾尔自治区'), ['乌鲁木齐市', '石河子市']);
      expect(index.search(province: '西藏自治区', query: '师范'), isEmpty);
      expect(index.search(query: '北工大').single.id, 'bjut-pingleyuan');
      expect(index.search(query: '北化').single.id, 'buct-east');
      expect(index.search(query: '北外').single.id, 'bfsu-haidian');
      expect(index.search(query: '中传').single.id, 'cuc-chaoyang');
      expect(index.search(query: '央财').single.id, 'cufe-xueyuannan');
      expect(index.search(query: '中财').single.id, 'cufe-xueyuannan');
      expect(index.search(query: '贸大').single.id, 'uibe-main');
      expect(index.search(query: '华电').single.id, 'ncepu-beijing');
      expect(index.search(query: '法大').single.id, 'cupl-changping');
      expect(index.search(query: '河工大').single.id, 'hebut-beichen');
      expect(index.search(query: '辽大').single.id, 'lnu-chongshan');
      expect(index.search(query: '延大').single.id, 'ybu-yanji');
      expect(index.search(query: '哈医大').single.id, 'hrbmu-main');
      expect(index.search(query: '东林').single.id, 'nefu-main');
      expect(index.search(query: '上财').single.id, 'sufe-guoding');
      expect(index.search(query: '上外').single.id, 'sisu-songjiang');
      expect(index.search(query: '南邮').single.id, 'njupt-xianlin');
      expect(index.search(query: '安大').single.id, 'ahu-qingyuan');
      expect(index.search(query: '西农').single.id, 'nwafu-north');
      expect(index.search(query: '石大').single.id, 'shzu-main');
      expect(index.search(query: '东北农大').single.id, 'neau-main');
      expect(index.search(query: '矿大北京').single.id, 'cumtb-xueyuanlu');
      expect(index.search(query: '石大北京').single.id, 'cupb-changping');
      expect(index.search(query: '北中医').single.id, 'bucm-hepingjie');
      expect(index.search(query: '首师大').single.id, 'cnu-haidian');
      expect(index.search(query: '北体').single.id, 'bsu-haidian');
      expect(index.search(query: '央音').single.id, 'ccom-xicheng');
      expect(index.search(query: '天医大').single.id, 'tmu-heping');
      expect(index.search(query: '中国药大').single.id, 'cpu-jiangning');
      expect(index.search(query: '南信大').single.id, 'nuist-pukou');
      expect(index.search(query: '南林').single.id, 'njfu-xinzhuang');
      expect(index.search(query: '南中医').single.id, 'njucm-xianlin');
      expect(index.search(query: '上海海大').single.id, 'shou-lingang');
      expect(index.search(query: '上中医').single.id, 'shutcm-zhangjiang');
      expect(index.search(query: '上体').single.id, 'sus-yangpu');
      expect(index.search(query: '上音').single.id, 'shcm-fenyang');
      expect(index.search(query: '中南财大').single.id, 'zuel-nanhu');
      expect(index.search(query: '长大').single.id, 'chd-weishui');
      expect(index.search(query: '甬大').single.id, 'nbu-jiangbei');
      expect(index.search(query: 'sxu').single.id, 'sxu-wucheng');
      expect(index.search(query: '河大').single.id, 'henu-minglun');
      // 「宁大」「山大」仍分别指向宁夏大学、山东大学。
      expect(index.search(query: '宁大').single.id, 'nxu-helanshan');
      expect(index.search(query: '山大').single.id, 'sdu-center');
      expect(index.search(query: '矿大').single.id, 'cumt-nanhu');
      expect(index.search(query: '中石大').single.id, 'upc-tangdaowan');
    });

    test('索引按原始校区列表复用', () async {
      final dataset = await const CampusRepository().loadBundled();
      final index = CampusSearchIndex(dataset.campuses);

      expect(identical(index.source, dataset.campuses), isTrue);
      expect(index.search().length, dataset.campuses.length);
    });
  });
}
