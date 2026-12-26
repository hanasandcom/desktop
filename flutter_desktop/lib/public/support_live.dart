import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef OpenSupportSocket = Future<WebSocket> Function(bool Function() active);

class SupportLive {
  final OpenSupportSocket open;
  final void Function() refresh;
  final void Function() denied;
  SupportLive(this.open, this.refresh, this.denied);
  WebSocket? _socket;
  Timer? _retry, _deadline, _batch;
  int _attempt = 0;
  bool _stopped = false;
  void stop() {
    _stopped = true;
    _deadline?.cancel();
    _batch?.cancel();
    _retry?.cancel();
    _socket?.close();
  }

  Future<void> start() async {
    if (_stopped) return;
    WebSocket? socket;
    try {
      final current = await open(() => !_stopped);
      socket = current;
      if (_stopped) return;
      _socket = current;
      var ready = false;
      _deadline = Timer(const Duration(seconds: 12), () => current.close());
      await for (final message in current) {
        if (_stopped) break;
        if (message is! String || message.length > 8192) break;
        final type = (jsonDecode(message) as Map)['type'];
        if (!ready && type == 'ready') {
          _deadline?.cancel();
          ready = true;
          _attempt = 0;
        } else if (!ready || type != 'changed') {
          break;
        }
        _batch ??= Timer(const Duration(milliseconds: 180), () {
          _batch = null;
          if (!_stopped) refresh();
        });
      }
    } catch (_) {
      // Reconnect with fresh credentials. Never replay a write.
    } finally {
      _deadline?.cancel();
      _socket = null;
      final refused = socket?.closeCode == 1008;
      socket?.close();
      if (!_stopped) {
        if (refused) {
          stop();
          denied();
        } else {
          _retry = Timer(Duration(seconds: 1 << _attempt), start);
          if (_attempt < 5) _attempt++;
        }
      }
    }
  }
}
