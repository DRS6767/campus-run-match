import 'dart:convert';
import 'dart:math';

import 'package:campus_run_match/core/config/app_config.dart';
import 'package:campus_run_match/features/room/data/local_room_repository.dart';
import 'package:campus_run_match/features/room/domain/run_room.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

RunRoom _sampleRoom({
  String id = 'room_1',
  String code = '123456',
  DateTime? createdAt,
  DateTime? expiresAt,
}) {
  final created = createdAt ?? DateTime.utc(2026, 12, 17, 8);
  return RunRoom(
    id: id,
    code: code,
    campusId: 'gzdx-dxc',
    spotId: 'north-track',
    spotName: '北区运动场主场',
    startAt: DateTime.utc(2026, 12, 17, 10),
    distanceKm: 3.5,
    paceText: '6\'00"',
    maxMembers: 4,
    note: '慢跑',
    hostDeviceId: 'device-1',
    createdAt: created,
    expiresAt: expiresAt ?? created.add(const Duration(hours: 24)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('RoomCode', () {
    test('normalize 去掉空白，isValid 只接受 6 位数字', () {
      expect(RoomCode.normalize(' 123 456\n'), '123456');
      expect(RoomCode.isValid('123456'), isTrue);
      expect(RoomCode.isValid(' 12 34 56 '), isTrue);
      expect(RoomCode.isValid('12345'), isFalse);
      expect(RoomCode.isValid('1234567'), isFalse);
      expect(RoomCode.isValid('12345a'), isFalse);
      expect(RoomCode.isValid(''), isFalse);
    });

    test('generate 返回 6 位数字且随随机源变化', () {
      final first = RoomCode.generate(Random(1));
      final second = RoomCode.generate(Random(2));
      expect(RegExp(r'^\d{6}$').hasMatch(first), isTrue);
      expect(RegExp(r'^\d{6}$').hasMatch(second), isTrue);
      expect(first, isNot(second));
    });
  });

  group('RunRoom JSON', () {
    test('toJson 使用 snake_case，fromJson 往返一致', () {
      final room = _sampleRoom();
      final json = room.toJson();
      expect(json['schema_version'], 1);
      expect(json['campus_id'], 'gzdx-dxc');
      expect(json['spot_id'], 'north-track');
      expect(json['spot_name'], '北区运动场主场');
      expect(json['distance_km'], 3.5);
      expect(json['pace_text'], '6\'00"');
      expect(json['max_members'], 4);
      expect(json['note'], '慢跑');
      expect(json['host_device_id'], 'device-1');
      expect(json.containsKey('campusId'), isFalse);

      final parsed = RunRoom.fromJson(json);
      expect(parsed.id, room.id);
      expect(parsed.code, room.code);
      expect(parsed.campusId, room.campusId);
      expect(parsed.spotId, room.spotId);
      expect(parsed.spotName, room.spotName);
      expect(parsed.startAt.toUtc(), room.startAt.toUtc());
      expect(parsed.distanceKm, room.distanceKm);
      expect(parsed.paceText, room.paceText);
      expect(parsed.maxMembers, room.maxMembers);
      expect(parsed.note, room.note);
      expect(parsed.hostDeviceId, room.hostDeviceId);
      expect(parsed.createdAt.toUtc(), room.createdAt.toUtc());
      expect(parsed.expiresAt.toUtc(), room.expiresAt.toUtc());
    });

    test('可选字段为空 / 空白字符串时解析为 null', () {
      final json = _sampleRoom().toJson()
        ..['distance_km'] = null
        ..['pace_text'] = '   '
        ..['note'] = '';
      final parsed = RunRoom.fromJson(json);
      expect(parsed.distanceKm, isNull);
      expect(parsed.paceText, isNull);
      expect(parsed.note, isNull);
    });

    test('fromJson 拒绝非法数据', () {
      Map<String, dynamic> base() => _sampleRoom().toJson();

      expect(
        () => RunRoom.fromJson(base()..['schema_version'] = 2),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['code'] = '12345'),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['max_members'] = 1),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['max_members'] = 21),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['max_members'] = 4.0),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['distance_km'] = 0),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['distance_km'] = -1),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['distance_km'] = double.nan),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['campus_id'] = '  '),
        throwsFormatException,
      );
      expect(
        () => RunRoom.fromJson(base()..['start_at'] = 'not-a-date'),
        throwsFormatException,
      );
      final created = DateTime.utc(2026, 12, 17, 8);
      expect(
        () => RunRoom.fromJson(
          base()
            ..['created_at'] = created.toIso8601String()
            ..['expires_at'] = created.toIso8601String(),
        ),
        throwsFormatException,
      );
    });
  });

  group('RunRoom.isExpiredAt', () {
    test('到期前 false；等于到期时刻与之后 true', () {
      final created = DateTime.utc(2026, 12, 17, 8);
      final expires = created.add(const Duration(hours: 24));
      final room = _sampleRoom(createdAt: created, expiresAt: expires);

      expect(
        room.isExpiredAt(expires.subtract(const Duration(milliseconds: 1))),
        isFalse,
      );
      expect(room.isExpiredAt(expires), isTrue);
      expect(room.isExpiredAt(expires.add(const Duration(seconds: 1))), isTrue);
      // 同一时刻的本地时区表示也判为已过期。
      expect(room.isExpiredAt(expires.toLocal()), isTrue);
    });
  });

  group('LocalRoomRepository', () {
    Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

    test('create 生成 6 位码且字段齐全，24 小时过期', () async {
      final p = await prefs();
      final now = DateTime.utc(2026, 12, 17, 8);
      final repo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_test',
        codeGenerator: () => '123456',
        clock: () => now,
      );

      final room = await repo.create(
        campusId: 'gzdx-dxc',
        spotId: 'north-track',
        spotName: ' 北区运动场主场 ',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
        distanceKm: 3.5,
        paceText: ' 6\'00" ',
        note: '  慢跑  ',
      );

      expect(room.id, 'room_test');
      expect(room.code, '123456');
      expect(RoomCode.isValid(room.code), isTrue);
      expect(room.campusId, 'gzdx-dxc');
      expect(room.spotId, 'north-track');
      expect(room.spotName, '北区运动场主场');
      expect(room.startAt.toUtc(), DateTime.utc(2026, 12, 17, 10));
      expect(room.distanceKm, 3.5);
      expect(room.paceText, '6\'00"');
      expect(room.maxMembers, 4);
      expect(room.note, '慢跑');
      expect(room.createdAt, now);
      expect(room.expiresAt, now.add(const Duration(hours: 24)));
      expect(room.expiresAt.difference(room.createdAt), AppConfig.roomTtl);
      expect(room.hostDeviceId, isNotEmpty);
      expect(p.getString(LocalRoomRepository.deviceIdKey), room.hostDeviceId);

      final byCode = await repo.findByCode(' 123 456 ');
      expect(byCode, isNotNull);
      expect(byCode!.id, 'room_test');
      expect(await repo.findByCode('654321'), isNull);
      expect(await repo.findByCode('12345'), isNull);
      expect(await repo.findByCode('abcdef'), isNull);
      expect((await repo.listAll()).map((r) => r.id), ['room_test']);
    });

    test('房间码冲突时重试，直到拿到未占用的码', () async {
      final p = await prefs();
      final generated = ['111111', '111111', '222222', '333333'];
      var index = 0;
      final repo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_${index + 1}',
        codeGenerator: () => generated[index++ % generated.length],
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );

      final first = await repo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      final second = await repo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );

      expect(first.code, '111111');
      expect(second.code, '222222');
      expect((await repo.listAll()).length, 2);
    });

    test('生成的码非法或一直重复时抛 StateError', () async {
      final p = await prefs();
      final badRepo = LocalRoomRepository(
        preferences: p,
        codeGenerator: () => '12ab56',
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );
      await expectLater(
        badRepo.create(
          campusId: 'gzdx-dxc',
          spotId: 's1',
          spotName: '点 1',
          startAt: DateTime.utc(2026, 12, 17, 10),
          maxMembers: 4,
        ),
        throwsStateError,
      );

      var n = 0;
      final dupRepo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_${n++}',
        codeGenerator: () => '111111',
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );
      await dupRepo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      await expectLater(
        dupRepo.create(
          campusId: 'gzdx-dxc',
          spotId: 's1',
          spotName: '点 1',
          startAt: DateTime.utc(2026, 12, 17, 10),
          maxMembers: 4,
        ),
        throwsStateError,
      );
    });

    test('匿名设备 ID 持久化，跨仓库实例复用', () async {
      final p = await prefs();
      final firstRepo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_a',
        codeGenerator: () => '111111',
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );
      final first = await firstRepo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      final deviceId = p.getString(LocalRoomRepository.deviceIdKey);
      expect(deviceId, isNotNull);
      expect(deviceId, isNotEmpty);

      final secondRepo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_b',
        codeGenerator: () => '222222',
        clock: () => DateTime.utc(2026, 12, 17, 9),
      );
      final second = await secondRepo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      expect(second.hostDeviceId, first.hostDeviceId);
      expect(p.getString(LocalRoomRepository.deviceIdKey), deviceId);
    });

    test('create 校验参数，空白可选字段转 null', () async {
      final p = await prefs();
      final repo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_x',
        codeGenerator: () => '123456',
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );

      Future<RunRoom> create({
        String campusId = 'gzdx-dxc',
        String spotId = 's1',
        String spotName = '点 1',
        int maxMembers = 4,
        double? distanceKm,
      }) => repo.create(
        campusId: campusId,
        spotId: spotId,
        spotName: spotName,
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: maxMembers,
        distanceKm: distanceKm,
        paceText: '   ',
        note: '',
      );

      await expectLater(create(campusId: ' '), throwsArgumentError);
      await expectLater(create(spotId: ''), throwsArgumentError);
      await expectLater(create(spotName: '  '), throwsArgumentError);
      await expectLater(create(maxMembers: 1), throwsArgumentError);
      await expectLater(create(maxMembers: 21), throwsArgumentError);
      await expectLater(create(distanceKm: 0), throwsArgumentError);
      await expectLater(create(distanceKm: -2), throwsArgumentError);
      await expectLater(
        create(distanceKm: double.infinity),
        throwsArgumentError,
      );

      final room = await create();
      expect(room.paceText, isNull);
      expect(room.note, isNull);
      expect(room.distanceKm, isNull);
    });

    test('过期房间 findByCode 仍能查到，由调用方按时间判断', () async {
      final p = await prefs();
      final created = DateTime.utc(2026, 12, 17, 8);
      final repo = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_old',
        codeGenerator: () => '123456',
        clock: () => created,
      );
      final room = await repo.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: created.add(const Duration(hours: 2)),
        maxMembers: 4,
      );

      final found = await repo.findByCode('123456');
      expect(found, isNotNull);
      expect(
        found!.isExpiredAt(created.add(const Duration(hours: 23, minutes: 59))),
        isFalse,
      );
      expect(found.isExpiredAt(room.expiresAt), isTrue);
      expect(found.isExpiredAt(created.add(const Duration(hours: 25))), isTrue);
    });

    test('leave 删除指定房间，clear 清空房间与设备 ID', () async {
      final p = await prefs();
      final codes = ['111111', '222222'];
      var idCounter = 0;
      var codeIndex = 0;
      final seeded = LocalRoomRepository(
        preferences: p,
        idGenerator: () => 'room_${++idCounter}',
        codeGenerator: () => codes[codeIndex++ % codes.length],
        clock: () => DateTime.utc(2026, 12, 17, 8),
      );
      final a = await seeded.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      final b = await seeded.create(
        campusId: 'gzdx-dxc',
        spotId: 's1',
        spotName: '点 1',
        startAt: DateTime.utc(2026, 12, 17, 10),
        maxMembers: 4,
      );
      expect(a.code, '111111');
      expect(b.code, '222222');
      expect((await seeded.listAll()).length, 2);

      await seeded.leave(a.id);
      expect((await seeded.listAll()).map((r) => r.id), [b.id]);
      expect(await seeded.findByCode('111111'), isNull);
      expect(await seeded.findByCode('222222'), isNotNull);

      // 删除不存在的 id 不报错。
      await seeded.leave('no_such_room');
      expect((await seeded.listAll()).length, 1);

      expect(p.getString(LocalRoomRepository.deviceIdKey), isNotNull);
      await seeded.clear();
      expect(await seeded.listAll(), isEmpty);
      expect(p.getString(LocalRoomRepository.roomsKey), isNull);
      expect(p.getString(LocalRoomRepository.deviceIdKey), isNull);
    });

    test('损坏的 JSON / 条目被跳过，不影响合法房间', () async {
      final p = await prefs();
      final repo = LocalRoomRepository(preferences: p);
      final valid = _sampleRoom().toJson();

      await p.setString(LocalRoomRepository.roomsKey, 'not-json');
      expect(await repo.listAll(), isEmpty);

      await p.setString(
        LocalRoomRepository.roomsKey,
        jsonEncode({
          'rooms': [valid],
        }),
      );
      expect(await repo.listAll(), isEmpty);

      await p.setString(
        LocalRoomRepository.roomsKey,
        jsonEncode([
          'bad',
          {'schema_version': 1},
          valid,
        ]),
      );
      final rooms = await repo.listAll();
      expect(rooms.length, 1);
      expect(rooms.single.id, 'room_1');
      expect((await repo.findByCode('123456'))?.id, 'room_1');
    });
  });
}
