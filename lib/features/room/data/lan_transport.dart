import 'dart:async';
import 'dart:io';

/// 一条收到的 UDP 数据报（含发送方地址与端口，用于单播回复）。
class LanDatagram {
  const LanDatagram({
    required this.bytes,
    required this.address,
    required this.port,
  });

  final List<int> bytes;
  final InternetAddress address;
  final int port;
}

/// 局域网 UDP 传输抽象：默认实现用 dart:io，测试可注入内存实现。
abstract interface class LanTransport {
  int get boundPort;
  Stream<LanDatagram> get datagrams;
  void setBroadcastEnabled(bool enabled);
  void send(List<int> bytes, InternetAddress address, int port);
  Future<void> close();
}

typedef LanTransportFactory = Future<LanTransport> Function(int port);

class UdpLanTransport implements LanTransport {
  UdpLanTransport._(this._socket) {
    _subscription = _socket.listen((event) {
      if (event != RawSocketEvent.read || _closed) return;
      final datagram = _socket.receive();
      if (datagram == null) return;
      _controller.add(
        LanDatagram(
          bytes: datagram.data,
          address: datagram.address,
          port: datagram.port,
        ),
      );
    });
  }

  /// 绑定 IPv4 UDP 端口；port 为 0 时由系统分配临时端口。
  static Future<UdpLanTransport> bind(int port) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    return UdpLanTransport._(socket);
  }

  final RawDatagramSocket _socket;
  final StreamController<LanDatagram> _controller =
      StreamController<LanDatagram>.broadcast();
  late final StreamSubscription<RawSocketEvent> _subscription;
  bool _closed = false;

  @override
  int get boundPort => _socket.port;

  @override
  Stream<LanDatagram> get datagrams => _controller.stream;

  @override
  void setBroadcastEnabled(bool enabled) {
    if (_closed) return;
    _socket.broadcastEnabled = enabled;
  }

  @override
  void send(List<int> bytes, InternetAddress address, int port) {
    if (_closed) return;
    _socket.send(bytes, address, port);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _subscription.cancel();
    _socket.close();
    await _controller.close();
  }
}
