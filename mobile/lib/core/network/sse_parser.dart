import 'dart:convert';

/// Minimal, dependency-free Server-Sent Events frame parser.
///
/// Kept separate from the transport so chunk-boundary and line-ending
/// behaviour can be unit tested without a socket.
class SseEvent {
  final String type;
  final String data;

  const SseEvent(this.type, this.data);

  /// Parsed JSON payload, or null when the frame is not a JSON object.
  Map<String, dynamic>? get json {
    try {
      final decoded = jsonDecode(data);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

/// Accumulates SSE chunks and yields complete events.
///
/// Handles events split across chunks, `\r\n` line endings and heartbeat
/// comment frames (`: ping`), all of which the backend emits.
class SseFrameParser {
  static const int maxBufferLength = 256 * 1024;

  String _buffer = '';

  List<SseEvent> add(String chunk) {
    if (chunk.isEmpty) return const [];
    final normalized = chunk.contains('\r')
        ? chunk.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
        : chunk;
    if (normalized.length > maxBufferLength) {
      // Single chunk exceeds the safety cap; drop it to prevent OOM.
      _buffer = '';
      return const [];
    }
    if (_buffer.length + normalized.length > maxBufferLength) {
      // Guard against unbounded memory growth from malformed streams.
      _buffer = '';
    }
    _buffer += normalized;

    final events = <SseEvent>[];
    var cursor = 0;
    while (true) {
      final boundary = _buffer.indexOf('\n\n', cursor);
      if (boundary < 0) break;
      final frame = _buffer.substring(cursor, boundary);
      cursor = boundary + 2;
      final event = parseFrame(frame);
      if (event != null) events.add(event);
    }
    if (cursor > 0) {
      _buffer = cursor >= _buffer.length ? '' : _buffer.substring(cursor);
    }
    return events;
  }

  void reset() {
    _buffer = '';
  }

  /// Parses a single frame body (`event:` / `data:` lines).
  static SseEvent? parseFrame(String frame) {
    String? type;
    final dataLines = <String>[];

    for (final rawLine in frame.split('\n')) {
      final line = rawLine.trimRight();
      if (line.isEmpty || line.startsWith(':')) continue;

      final colon = line.indexOf(':');
      final field = colon < 0 ? line : line.substring(0, colon);
      var value = colon < 0 ? '' : line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);

      if (field == 'event') {
        type = value;
      } else if (field == 'data') {
        dataLines.add(value);
      }
    }

    if (type == null || dataLines.isEmpty) return null;
    return SseEvent(type, dataLines.join('\n'));
  }
}
