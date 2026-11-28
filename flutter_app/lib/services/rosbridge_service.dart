import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

typedef MsgHandler = void Function(Map<String, dynamic> msg);

/// Thin rosbridge v2 protocol client (JSON over WebSocket).
class RosbridgeService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;

  final Map<String, MsgHandler> _handlers = {};
  final Map<String, Map<String, dynamic>> _subscriptions = {};
  final Map<String, Map<String, dynamic>> _adverts = {};

  /// Called when an open connection drops unexpectedly.
  void Function()? onClosed;

  bool get isOpen => _channel != null;

  Future<void> connect(String url) async {
    await disconnect();
    final ch = WebSocketChannel.connect(Uri.parse(url));
    try {
      await ch.ready.timeout(const Duration(seconds: 5));
    } catch (e) {
      try {
        await ch.sink.close();
      } catch (_) {}
      rethrow;
    }
    _channel = ch;
    _sub = ch.stream.listen(
      _onData,
      onDone: _handleClosed,
      onError: (_) => _handleClosed(),
    );
    // (Re)send every registered advert and subscription.
    for (final m in _adverts.values) {
      _send(m);
    }
    for (final m in _subscriptions.values) {
      _send(m);
    }
  }

  Future<void> disconnect() async {
    final sub = _sub;
    final ch = _channel;
    _sub = null;
    _channel = null; // cleared first so onDone does not fire onClosed
    await sub?.cancel();
    try {
      await ch?.sink.close();
    } catch (_) {}
  }

  void _handleClosed() {
    if (_channel == null) return;
    _channel = null;
    _sub?.cancel();
    _sub = null;
    onClosed?.call();
  }

  void _onData(dynamic raw) {
    try {
      final decoded = jsonDecode(raw as String);
      if (decoded is Map<String, dynamic> && decoded['op'] == 'publish') {
        final handler = _handlers[decoded['topic']];
        final msg = decoded['msg'];
        if (handler != null && msg is Map<String, dynamic>) handler(msg);
      }
    } catch (_) {
      // Ignore malformed or unexpected packets.
    }
  }

  void subscribe(
    String topic,
    String type,
    MsgHandler handler, {
    int throttleMs = 0,
    int queueLength = 1,
  }) {
    _handlers[topic] = handler;
    final m = <String, dynamic>{
      'op': 'subscribe',
      'topic': topic,
      'type': type,
      'throttle_rate': throttleMs,
      'queue_length': queueLength,
    };
    _subscriptions[topic] = m;
    _send(m);
  }

  void unsubscribe(String topic) {
    _handlers.remove(topic);
    _subscriptions.remove(topic);
    _send({'op': 'unsubscribe', 'topic': topic});
  }

  void advertise(String topic, String type) {
    final m = <String, dynamic>{'op': 'advertise', 'topic': topic, 'type': type};
    _adverts[topic] = m;
    _send(m);
  }

  void publish(String topic, Map<String, dynamic> msg) {
    _send({'op': 'publish', 'topic': topic, 'msg': msg});
  }

  void _send(Map<String, dynamic> m) {
    final ch = _channel;
    if (ch == null) return;
    ch.sink.add(jsonEncode(m));
  }
}
