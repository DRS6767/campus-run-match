import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../domain/lan_room_protocol.dart';
import 'lan_room_finder.dart';
import 'lan_transport.dart';

/// mDNS / DNS-SD 服务名：`_campusrun._udp.local`。
const String mdnsServiceType = '_campusrun._udp.local';

final InternetAddress _mdnsGroupV4 = InternetAddress('224.0.0.251');
const int _mdnsPort = 5353;
const MethodChannel _multicastChannel = MethodChannel(
  'campus_run_match/multicast',
);

Future<void> _acquireMulticast() async {
  try {
    await _multicastChannel.invokeMethod<void>('acquire');
  } catch (_) {}
}

Future<void> _releaseMulticast() async {
  try {
    await _multicastChannel.invokeMethod<void>('release');
  } catch (_) {}
}

// ---------------------------------------------------------------------------
// 极简 DNS 报文编解码（仅支持 PTR / SRV / TXT / A，够 DNS-SD 发现用）
// ---------------------------------------------------------------------------

List<int> _encodeName(String name) {
  final out = <int>[];
  for (final label in name.split('.').where((l) => l.isNotEmpty)) {
    final bytes = label.codeUnits;
    out.add(bytes.length);
    out.addAll(bytes);
  }
  out.add(0);
  return out;
}

List<int> _u16(int v) => <int>[(v >> 8) & 0xff, v & 0xff];
List<int> _u32(int v) => <int>[(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

List<int> buildMdnsQuery({String service = mdnsServiceType}) {
  final out = <int>[
    0, 0, // id
    0, 0, // flags standard query
    0, 1, // qdcount
    0, 0, 0, 0, 0, 0, // an/ns/ar
    ..._encodeName(service),
    0, 12, // PTR
    0, 1, // IN
  ];
  return out;
}

List<int> buildMdnsResponse({
  required String service,
  required String code,
  required int port,
  required InternetAddress address,
}) {
  final instance = '$code.$service';
  final host = '$code.local';
  final records = <List<int>>[];

  List<int> rr(String name, int type, int cls, int ttl, List<int> rdata) {
    return <int>[
      ..._encodeName(name),
      ..._u16(type),
      ..._u16(cls),
      ..._u32(ttl),
      ..._u16(rdata.length),
      ...rdata,
    ];
  }

  // PTR: service -> instance
  records.add(rr(service, 12, 1, 120, _encodeName(instance)));
  // SRV: instance -> code.local:port
  records.add(rr(instance, 33, 0x8001, 120, <int>[
    0, 0, 0, 0, ..._u16(port), ..._encodeName(host),
  ]));
  // TXT: code=xxxxxx, v=1
  final txt = <int>[];
  void addTxt(String entry) {
    final b = entry.codeUnits;
    txt.add(b.length);
    txt.addAll(b);
  }
  addTxt('code=$code');
  addTxt('v=1');
  records.add(rr(instance, 16, 0x8001, 120, txt));
  // A: code.local -> IPv4
  records.add(rr(host, 1, 0x8001, 120, address.rawAddress));
  return <int>[
    0, 0, // id
    0x84, 0x00, // response + authoritative
    0, 0, // qd
    0, records.length, // an
    0, 0, 0, 0,
    for (final r in records) ...r,
  ];
}

String? _readName(Uint8List data, int start, List<int> nextOffset) {
  final labels = <String>[];
  var offset = start;
  var jumped = false;
  var guard = 0;
  while (offset < data.length && guard++ < 64) {
    final len = data[offset];
    if (len == 0) {
      if (!jumped) nextOffset.add(offset + 1);
      return labels.join('.');
    }
    if ((len & 0xc0) == 0xc0) {
      if (offset + 1 >= data.length) return null;
      final ptr = ((len & 0x3f) << 8) | data[offset + 1];
      if (!jumped) {
        nextOffset.add(offset + 2);
        jumped = true;
      }
      offset = ptr;
      continue;
    }
    offset += 1;
    if (offset + len > data.length) return null;
    labels.add(String.fromCharCodes(data.sublist(offset, offset + len)));
    offset += len;
  }
  return null;
}

class MdnsRecord {
  const MdnsRecord({
    required this.name,
    required this.type,
    this.target,
    this.port,
    this.txt = const <String, String>{},
    this.address,
  });

  final String name;
  final int type;
  final String? target;
  final int? port;
  final Map<String, String> txt;
  final List<int>? address;
}

class MdnsPacket {
  const MdnsPacket({required this.isResponse, required this.questions, required this.records});

  final bool isResponse;
  final List<String> questions;
  final List<MdnsRecord> records;
}

MdnsPacket? parseMdnsPacket(Uint8List data) {
  if (data.length < 12) return null;
  final flags = (data[2] << 8) | data[3];
  final qd = (data[4] << 8) | data[5];
  final an = (data[6] << 8) | data[7];
  final ns = (data[8] << 8) | data[9];
  final ar = (data[10] << 8) | data[11];
  var offset = 12;
  final questions = <String>[];
  for (var i = 0; i < qd; i++) {
    final next = <int>[];
    final name = _readName(data, offset, next);
    if (name == null || next.isEmpty) return null;
    offset = next.single;
    if (offset + 4 > data.length) return null;
    questions.add(name);
    offset += 4;
  }
  final records = <MdnsRecord>[];
  for (var i = 0; i < an + ns + ar; i++) {
    final next = <int>[];
    final name = _readName(data, offset, next);
    if (name == null || next.isEmpty) return null;
    offset = next.single;
    if (offset + 10 > data.length) return null;
    final type = (data[offset] << 8) | data[offset + 1];
    offset += 4; // type + class
    offset += 4; // ttl
    final rdlen = (data[offset] << 8) | data[offset + 1];
    offset += 2;
    if (offset + rdlen > data.length) return null;
    final rdataStart = offset;
    final rdata = data.sublist(offset, offset + rdlen);
    offset += rdlen;
    if (type == 12) {
      final n = <int>[];
      final target = _readName(data, rdataStart, n);
      records.add(MdnsRecord(name: name, type: 12, target: target));
    } else if (type == 33 && rdlen >= 6) {
      final port = (rdata[4] << 8) | rdata[5];
      final target = _readName(data, rdataStart + 6, <int>[]);
      records.add(MdnsRecord(name: name, type: 33, port: port, target: target));
    } else if (type == 16) {
      final txt = <String, String>{};
      var i = 0;
      while (i < rdata.length) {
        final len = rdata[i];
        i += 1;
        if (i + len > rdata.length) break;
        final entry = String.fromCharCodes(rdata.sublist(i, i + len));
        i += len;
        final eq = entry.indexOf('=');
        if (eq > 0) txt[entry.substring(0, eq)] = entry.substring(eq + 1);
      }
      records.add(MdnsRecord(name: name, type: 16, txt: txt));
    } else if (type == 1 && rdlen == 4) {
      records.add(MdnsRecord(name: name, type: 1, address: rdata));
    }
  }
  return MdnsPacket(
    isResponse: (flags & 0x8000) != 0,
    questions: questions,
    records: records,
  );
}

Future<RawDatagramSocket?> _openMdnsSocket() async {
  try {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      _mdnsPort,
      reuseAddress: true,
      reusePort: true,
    );
    socket.broadcastEnabled = true;
    try {
      socket.joinMulticast(_mdnsGroupV4);
    } catch (_) {}
    return socket;
  } catch (_) {
    return null;
  }
}

/// 房主侧 mDNS 广播：回应 `_campusrun._udp.local` 查询，发布房间码与服务端口。
/// 失败（组播被拦截 / 权限不足）静默降级，不影响 UDP 广播与 BLE。
class MdnsRoomAdvertiser {
  MdnsRoomAdvertiser({required this.codeProvider, required this.port});

  final String Function() codeProvider;
  final int port;
  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;
  Timer? _announceTimer;
  InternetAddress? _address;
  bool _running = false;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _acquireMulticast();
    _address = await _resolveLocalIpv4();
    final socket = await _openMdnsSocket();
    if (socket == null) return;
    _socket = socket;
    _sub = socket.listen((event) {
      if (event != RawSocketEvent.read || !_running) return;
      Datagram? datagram;
      while ((datagram = socket.receive()) != null) {
        final packet = parseMdnsPacket(datagram!.data);
        if (packet == null || packet.isResponse) continue;
        final asked = packet.questions.any(
          (q) => q == mdnsServiceType || q == '_services._dns-sd._udp.local',
        );
        if (!asked) continue;
        _announce();
      }
    }, onError: (_) {});
    _announce();
    // 5 秒周期重复公告，防止对端首包丢失。
    _announceTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_running) _announce();
    });
  }

  Future<void> _announce() async {
    final socket = _socket;
    final address = _address ?? await _resolveLocalIpv4();
    if (socket == null || address == null) return;
    final packet = buildMdnsResponse(
      service: mdnsServiceType,
      code: codeProvider(),
      port: port,
      address: address,
    );
    try {
      socket.send(packet, _mdnsGroupV4, _mdnsPort);
    } catch (_) {}
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _announceTimer?.cancel();
    _announceTimer = null;
    await _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
    await _releaseMulticast();
  }
}

/// 发现侧 mDNS 查询 + 单播探测：拿到 SRV/A 后用现有 UDP probe 向房主端口要 offer。
class MdnsNearbyRoomFinder implements NearbyRoomFinder {
  MdnsNearbyRoomFinder({
    this.timeout = const Duration(milliseconds: 2500),
    this.transportFactory = UdpLanTransport.bind,
    this.clock,
  });

  final Duration timeout;
  final LanTransportFactory transportFactory;
  final DateTime Function()? clock;

  @override
  Future<List<LanRoom>> find() async {
    await _acquireMulticast();
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    LanTransport? transport;
    StreamSubscription<LanDatagram>? probeSub;
    final results = <String, LanRoom>{};
    try {
      socket = await _openMdnsSocket();
      if (socket == null) return const <LanRoom>[];
      transport = await transportFactory(0);
      probeSub = transport.datagrams.listen((datagram) {
        final message = decodeLanMessage(datagram.bytes);
        if (message is! LanOffer) return;
        if (message.room.isExpiredAt((clock ?? DateTime.now)())) return;
        results[message.room.code] = LanRoom(
          room: message.room,
          campusName: message.campusName,
          source: NearbyRoomSource.mdns,
          hostAddress: datagram.address,
          hostPort: datagram.port,
          hostSummary: message.hostSummary,
        );
      }, onError: (_) {});

      final targets = <String, ({InternetAddress address, int port})>{};
      sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = socket!.receive()) != null) {
          final packet = parseMdnsPacket(d!.data);
          if (packet == null || !packet.isResponse) continue;
          final hosts = <String, List<int>>{};
          final ports = <String, int>{};
          final codes = <String, String>{};
          for (final r in packet.records) {
            if (r.type == 1 && r.address != null && r.address!.length == 4) {
              hosts[r.name.toLowerCase()] = r.address!;
            } else if (r.type == 33 && r.target != null && r.port != null) {
              ports[r.name.toLowerCase()] = r.port!;
            } else if (r.type == 16 && r.txt['code'] != null) {
              codes[r.name.toLowerCase()] = r.txt['code']!;
            }
          }
          for (final entry in codes.entries) {
            final host = entry.key.replaceFirst(RegExp(r'^[^.]+\.'), '');
            final raw = hosts[host];
            final port = ports[entry.key];
            if (raw == null || port == null) continue;
            final key = '${entry.value}:${raw.join('.')}:$port';
            final address = InternetAddress.fromRawAddress(Uint8List.fromList(raw));
            targets[key] = (address: address, port: port);
          }
        }
      }, onError: (_) {});

      final query = buildMdnsQuery();
      try {
        socket.send(query, _mdnsGroupV4, _mdnsPort);
      } catch (_) {}
      final started = DateTime.now();
      var sentProbes = 0;
      while (DateTime.now().difference(started) < timeout) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        // 新发现的 mDNS 目标发单播 UDP probe。
        if (targets.length > sentProbes) {
          final list = targets.values.toList();
          for (var i = sentProbes; i < list.length; i++) {
            try {
              transport.send(encodeLanProbe(), list[i].address, list[i].port);
            } catch (_) {}
          }
          sentProbes = targets.length;
        }
      }
    } catch (_) {
      // mDNS 不可用时静默降级，由其它发现通道兜底。
    } finally {
      await probeSub?.cancel();
      await transport?.close();
      await sub?.cancel();
      socket?.close();
      await _releaseMulticast();
    }
    final rooms = results.values.toList()
      ..sort((a, b) {
        final byStart = a.room.startAt.compareTo(b.room.startAt);
        return byStart != 0 ? byStart : a.room.code.compareTo(b.room.code);
      });
    return rooms;
  }
}

Future<InternetAddress?> _resolveLocalIpv4() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback) return addr;
      }
    }
  } catch (_) {}
  return null;
}

/// 供二维码 / 邀请文字使用的本机 IPv4（局域网直连地址，取不到时返回 null）。
Future<String?> localLanIpv4() async => (await _resolveLocalIpv4())?.address;
