import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

typedef MsgHandler = void Function(Map<String, dynamic> msg);

/// How many messages arrived on a topic, and when the last one came.
class TopicStat {
  int count = 0;
  DateTime? last;
}

/// Thin rosbridge v2 protocol client (JSON over WebSocket).
class RosbridgeService {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;

  final Map<String, MsgHandler> _handlers = {};
  final Map<String, Map<String, dynamic>> _subscriptions = {};
  final Map<String, Map<String, dynamic>> _adverts = {};
  final Map<String, Completer<Map<String, dynamic>>> _calls = {};
  final Map<String, TopicStat> stats = {};

  /// rosbridge reports problems (wrong message type, etc.) as status messages.
  void Function(String level, String msg)? onStatus;
  int _callId = 0;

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
    stats.clear();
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
      if (decoded is Map<String, dynamic> && decoded['op'] == 'status') {
        onStatus?.call('${decoded['level']}', '${decoded['msg']}');
        return;
      }
      if (decoded is Map<String, dynamic> && decoded['op'] == 'service_response') {
        final c = _calls.remove(decoded['id']);
        final v = decoded['values'];
        if (c != null && !c.isCompleted) {
          c.complete(decoded['result'] == true && v is Map
              ? Map<String, dynamic>.from(v)
              : <String, dynamic>{});
        }
        return;
      }
      if (decoded is Map<String, dynamic> && decoded['op'] == 'publish') {
        final st = stats.putIfAbsent('${decoded['topic']}', () => TopicStat());
        st.count++;
        st.last = DateTime.now();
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

  /// Calls a ROS service through rosbridge. Returns null on timeout/failure.
  Future<Map<String, dynamic>?> callService(
    String service,
    String? type, {
    Map<String, dynamic> args = const {},
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_channel == null) return null;
    final id = 'call_${_callId++}';
    final c = Completer<Map<String, dynamic>>();
    _calls[id] = c;
    _send({
      'op': 'call_service',
      'id': id,
      'service': service,
      if (type != null) 'type': type,
      'args': args,
    });
    try {
      return await c.future.timeout(timeout);
    } catch (_) {
      _calls.remove(id);
      return null;
    }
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
