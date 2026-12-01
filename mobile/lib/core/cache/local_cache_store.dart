import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'package:shared_preferences/shared_preferences.dart';

class CacheReadResult<T> {
  final T data;
  final bool isStale;
  final DateTime updatedAt;

  const CacheReadResult({
    required this.data,
    required this.isStale,
    required this.updatedAt,
  });
}

class _MemoryCacheEntry {
  final Object data;
  final int updatedAtMs;
  final int ttlMs;

  const _MemoryCacheEntry({
    required this.data,
    required this.updatedAtMs,
    required this.ttlMs,
  });

  bool isStaleAt(int nowMs) => nowMs > updatedAtMs + ttlMs;
}

/// User-scoped two-tier (L1 LRU memory + bounded L2 SharedPreferences) cache
/// supporting stale-while-revalidate and strict user isolation on logout.
class LocalCacheStore {
  static const String _prefix = 'geters_cache_v1_';
  static const String _indexPrefix = 'geters_cache_idx_v1_';
  static const int maxDiskEntries = 24;
  static const int maxDiskPayloadChars = 256 * 1024;
  static const int _isolateJsonThresholdChars = 24 * 1024;

  final int maxMemoryEntries;
  final LinkedHashMap<String, _MemoryCacheEntry> _memory =
      LinkedHashMap<String, _MemoryCacheEntry>();
  final Future<SharedPreferences> Function() _prefsProvider;

  String _userScope;
  int _scopeEpoch = 0;
  Future<void> _diskQueue = Future<void>.value();

  LocalCacheStore({
    String userScope = 'guest',
    this.maxMemoryEntries = 80,
    Future<SharedPreferences> Function()? prefsProvider,
  })  : _userScope = _normalizeScope(userScope),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  String get userScope => _userScope;

  static String _normalizeScope(String? scope) {
    final trimmed = scope?.trim() ?? '';
    return trimmed.isEmpty ? 'guest' : trimmed;
  }

  String _diskKey(String scope, String key) => '$_prefix${scope}_$key';

  String _indexKey(String scope) => '$_indexPrefix$scope';

  Future<T> _enqueueDiskOp<T>(Future<T> Function() op) {
    final next = _diskQueue.then((_) => op(), onError: (_) => op());
    _diskQueue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  static int _estimateJsonChars(Object? value, int limit) {
    if (value == null) return 4;
    if (value is bool) return 5;
    if (value is num) return 8;
    if (value is String) return value.length + 2;
    var total = 2;
    if (value is List) {
      for (final item in value) {
        total += _estimateJsonChars(item, limit - total) + 1;
        if (total > limit) return total;
      }
      return total;
    }
    if (value is Map) {
      for (final entry in value.entries) {
        total += _estimateJsonChars(entry.key, limit - total) +
            _estimateJsonChars(entry.value, limit - total) +
            2;
        if (total > limit) return total;
      }
      return total;
    }
    return 16;
  }

  void setUserScope(String? scope) {
    final normalized = _normalizeScope(scope);
    if (_userScope == normalized) return;
    _userScope = normalized;
    _scopeEpoch++;
    _memory.clear();
  }

  CacheReadResult<dynamic>? peekMemory(
    String key, {
    bool allowStale = true,
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final memEntry = _memory.remove(key);
    if (memEntry == null) return null;
    final stale = memEntry.isStaleAt(nowMs);
    if (!allowStale && stale) return null;
    _memory[key] = memEntry;
    return CacheReadResult(
      data: memEntry.data,
      isStale: stale,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(memEntry.updatedAtMs),
    );
  }

  Future<CacheReadResult<dynamic>?> readJson(
    String key, {
    bool allowStale = true,
  }) async {
    final memHit = peekMemory(key, allowStale: allowStale);
    if (memHit != null) return memHit;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final scopeAtRead = _userScope;

    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_diskKey(scopeAtRead, key));
      if (raw == null || raw.isEmpty) return null;

      final dynamic decoded = raw.length > _isolateJsonThresholdChars
          ? await Isolate.run(() => json.decode(raw))
          : json.decode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final updatedAtMs = (decoded['u'] as int?) ?? 0;
      final ttlMs = (decoded['t'] as int?) ?? 0;
      final data = decoded['d'];
      if (data == null || updatedAtMs <= 0) return null;

      final stale = nowMs > updatedAtMs + ttlMs;
      if (!allowStale && stale) return null;

      if (scopeAtRead == _userScope) {
        _putMemory(
          key,
          _MemoryCacheEntry(
            data: data as Object,
            updatedAtMs: updatedAtMs,
            ttlMs: ttlMs,
          ),
        );
      }
      return CacheReadResult(
        data: data,
        isStale: stale,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAtMs),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> writeJson(
    String key,
    Object data, {
    Duration ttl = const Duration(minutes: 5),
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ttlMs = ttl.inMilliseconds.clamp(100, 7 * 24 * 60 * 60 * 1000);
    _putMemory(
      key,
      _MemoryCacheEntry(data: data, updatedAtMs: nowMs, ttlMs: ttlMs),
    );

    final scopeAtWrite = _userScope;
    final epochAtWrite = _scopeEpoch;
    try {
      final wrapped = <String, dynamic>{'u': nowMs, 't': ttlMs, 'd': data};
      final estimatedChars = _estimateJsonChars(wrapped, _isolateJsonThresholdChars);
      final String payload = estimatedChars > _isolateJsonThresholdChars
          ? await Isolate.run(() => json.encode(wrapped))
          : json.encode(wrapped);
      if (payload.length > maxDiskPayloadChars) return;
      if (epochAtWrite != _scopeEpoch || scopeAtWrite != _userScope) return;

      await _enqueueDiskOp(() async {
        if (epochAtWrite != _scopeEpoch || scopeAtWrite != _userScope) return;
        final prefs = await _prefsProvider();
        if (epochAtWrite != _scopeEpoch || scopeAtWrite != _userScope) return;

        final idxKey = _indexKey(scopeAtWrite);
        final keys = List<String>.from(prefs.getStringList(idxKey) ?? const []);
        keys.remove(key);
        keys.add(key);

        final removals = <Future<bool>>[];
        while (keys.length > maxDiskEntries) {
          final evicted = keys.removeAt(0);
          removals.add(prefs.remove(_diskKey(scopeAtWrite, evicted)));
        }
        await Future.wait([
          ...removals,
          prefs.setString(_diskKey(scopeAtWrite, key), payload),
          prefs.setStringList(idxKey, keys),
        ]);
      });
    } catch (_) {
      // Ignore storage failures in test harness
    }
  }

  Future<void> invalidate(String key) async {
    _memory.remove(key);
    final scopeAtCall = _userScope;
    final epochAtCall = _scopeEpoch;
    try {
      await _enqueueDiskOp(() async {
        if (epochAtCall != _scopeEpoch) return;
        final prefs = await _prefsProvider();
        final idxKey = _indexKey(scopeAtCall);
        final keys = List<String>.from(prefs.getStringList(idxKey) ?? const []);
        final removedFromIndex = keys.remove(key);
        await Future.wait([
          prefs.remove(_diskKey(scopeAtCall, key)),
          if (removedFromIndex) prefs.setStringList(idxKey, keys),
        ]);
      });
    } catch (_) {}
  }

  Future<void> invalidatePrefix(String prefix) async {
    final memKeys = _memory.keys.where((k) => k.startsWith(prefix)).toList();
    for (final k in memKeys) {
      _memory.remove(k);
    }
    final scopeAtCall = _userScope;
    final epochAtCall = _scopeEpoch;
    try {
      await _enqueueDiskOp(() async {
        if (epochAtCall != _scopeEpoch) return;
        final prefs = await _prefsProvider();
        final idxKey = _indexKey(scopeAtCall);
        final keys = List<String>.from(prefs.getStringList(idxKey) ?? const []);
        final remaining = <String>[];
        final removals = <Future<bool>>[];
        for (final key in keys) {
          if (key.startsWith(prefix)) {
            removals.add(prefs.remove(_diskKey(scopeAtCall, key)));
          } else {
            remaining.add(key);
          }
        }
        if (removals.isNotEmpty) {
          await Future.wait([
            ...removals,
            prefs.setStringList(idxKey, remaining),
          ]);
        }
      });
    } catch (_) {}
  }

  Future<void> clearCurrentUser() async {
    await clearUserScope(_userScope);
  }

  Future<void> clearUserScope(String scope) async {
    final normalized = _normalizeScope(scope);
    _scopeEpoch++;
    if (normalized == _userScope) {
      _memory.clear();
    }
    try {
      await _enqueueDiskOp(() async {
        final prefs = await _prefsProvider();
        final idxKey = _indexKey(normalized);
        final diskPrefix = '$_prefix${normalized}_';
        final keysToRemove = <String>{idxKey};
        for (final key in prefs.getStringList(idxKey) ?? const []) {
          keysToRemove.add(_diskKey(normalized, key));
        }
        for (final k in prefs.getKeys()) {
          if (k.startsWith(diskPrefix)) {
            keysToRemove.add(k);
          }
        }
        if (keysToRemove.isNotEmpty) {
          await Future.wait(keysToRemove.map(prefs.remove));
        }
      });
    } catch (_) {}
  }

  Future<void> clearAll() async {
    _scopeEpoch++;
    _memory.clear();
    try {
      await _enqueueDiskOp(() async {
        final prefs = await _prefsProvider();
        final toRemove = prefs
            .getKeys()
            .where((k) => k.startsWith(_prefix) || k.startsWith(_indexPrefix))
            .toList();
        if (toRemove.isNotEmpty) {
          await Future.wait(toRemove.map(prefs.remove));
        }
      });
    } catch (_) {}
  }

  void _putMemory(String key, _MemoryCacheEntry entry) {
    _memory.remove(key);
    while (_memory.length >= maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
    _memory[key] = entry;
  }
}
