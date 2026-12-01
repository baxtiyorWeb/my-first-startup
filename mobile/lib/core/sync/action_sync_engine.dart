import 'dart:async';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../../features/feed/data/post_action_repository.dart';
import '../network/api_client.dart';
import 'offline_action_queue.dart';
import 'pending_action.dart';

typedef ActionSyncedCallback = void Function(
  PendingAction action,
  PostActionOutcome outcome,
);
typedef ActionFailedCallback = void Function(
  PendingAction action,
  String error,
  bool isNotFound,
);

/// Reliable offline synchronization engine featuring:
/// - debounce coalescing
/// - exponential backoff + jitter
/// - batch sync with per-item fallback
/// - app lifecycle resume auto-flush
/// - zero dangling timers when idle or disposed
class ActionSyncEngine with WidgetsBindingObserver {
  final OfflineActionQueue queue;
  final PostActionRepository repository;
  final ActionSyncedCallback? onActionSynced;
  final ActionFailedCallback? onActionPermanentlyFailed;
  final VoidCallback? onQueueChanged;
  final Random _random;

  Timer? _debounceTimer;
  Timer? _retryTimer;
  bool _isSyncing = false;
  bool _resyncRequested = false;
  bool _isDisposed = false;
  bool _observerAttached = false;

  ActionSyncEngine({
    required this.queue,
    required this.repository,
    this.onActionSynced,
    this.onActionPermanentlyFailed,
    this.onQueueChanged,
    Random? random,
  }) : _random = random ?? Random() {
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    } catch (_) {}
  }

  bool get isSyncing => _isSyncing;

  /// Computes capped exponential backoff with +/-20% jitter.
  Duration calculateBackoffDelay(int retryNumber) {
    final safeRetry = retryNumber.clamp(1, 10);
    final expSeconds = min(60, 2 * (1 << (safeRetry - 1)));
    final jitterFactor = 0.8 + (_random.nextDouble() * 0.4);
    final ms = (expSeconds * 1000 * jitterFactor).round().clamp(500, 72000);
    return Duration(milliseconds: ms);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isDisposed) return;
    if (state == AppLifecycleState.resumed) {
      if (queue.activeCount > 0) {
        syncNow();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
  }

  void scheduleSync({Duration debounce = const Duration(milliseconds: 180)}) {
    if (_isDisposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      if (!_isDisposed) {
        syncNow();
      }
    });
  }

  Future<void> syncNow({bool ignoreBackoff = false}) async {
    if (_isDisposed) return;
    if (_isSyncing) {
      _resyncRequested = true;
      return;
    }

    _isSyncing = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;

    bool queueMutated = false;

    try {
      await queue.ensureLoaded();
      final scopeAtStart = queue.userScope;
      final ready = queue.takeReadyActions(
        limit: 50,
        ignoreBackoff: ignoreBackoff,
      );
      if (ready.isEmpty) {
        _scheduleNextBackoffIfNeeded();
        return;
      }

      await queue.markSyncing(ready.map((e) => e.idempotencyKey));
      queueMutated = true;
      onQueueChanged?.call();

      List<PostActionOutcome> outcomes;
      try {
        outcomes = await repository.syncBatch(ready);
      } catch (e) {
        if (e is ApiException && (e.statusCode == 404 || e.statusCode == 501)) {
          outcomes = await _replayIndividually(ready, scopeAtStart: scopeAtStart);
        } else {
          await _handleBatchTransportError(ready, e, scopeAtStart: scopeAtStart);
          return;
        }
      }

      if (_isDisposed || scopeAtStart != queue.userScope) return;

      final byKey = {for (final o in outcomes) o.idempotencyKey: o};
      final succeededKeys = <String>[];
      final retryUpdates = <({String key, Duration delay, String error})>[];
      final failedUpdates = <({String key, String error})>[];
      final syncedCallbacks = <({PendingAction item, PostActionOutcome outcome})>[];
      final failedCallbacks = <({PendingAction item, String error, bool notFound})>[];

      for (final item in ready) {
        final outcome = byKey[item.idempotencyKey];
        if (outcome == null) {
          retryUpdates.add((
            key: item.idempotencyKey,
            delay: calculateBackoffDelay(item.retryCount + 1),
            error: 'Server javobi to\'liq emas',
          ));
          continue;
        }

        if (outcome.isSynced) {
          succeededKeys.add(item.idempotencyKey);
          syncedCallbacks.add((item: item, outcome: outcome));
        } else if (outcome.isNotFound) {
          succeededKeys.add(item.idempotencyKey);
          failedCallbacks.add((
            item: item,
            error: outcome.error ?? 'Post topilmadi',
            notFound: true,
          ));
        } else {
          final err = outcome.error ?? 'Amalni sinxronizatsiya qilib bo\'lmadi';
          if (item.retryCount + 1 >= OfflineActionQueue.maxRetries) {
            failedUpdates.add((key: item.idempotencyKey, error: err));
            failedCallbacks.add((item: item, error: err, notFound: false));
          } else {
            retryUpdates.add((
              key: item.idempotencyKey,
              delay: calculateBackoffDelay(item.retryCount + 1),
              error: err,
            ));
          }
        }
      }

      if (_isDisposed || scopeAtStart != queue.userScope) return;
      if (retryUpdates.isNotEmpty) {
        await queue.markRetryBatch(retryUpdates);
      }
      if (failedUpdates.isNotEmpty) {
        await queue.markFailedBatch(failedUpdates);
      }
      if (succeededKeys.isNotEmpty) {
        await queue.markSucceeded(succeededKeys);
      }
      if (_isDisposed || scopeAtStart != queue.userScope) return;

      for (final cb in syncedCallbacks) {
        onActionSynced?.call(cb.item, cb.outcome);
      }
      for (final cb in failedCallbacks) {
        onActionPermanentlyFailed?.call(cb.item, cb.error, cb.notFound);
      }
    } finally {
      _isSyncing = false;
      if (queueMutated) {
        onQueueChanged?.call();
      }
      if (_resyncRequested && !_isDisposed) {
        _resyncRequested = false;
        await syncNow();
      } else {
        _scheduleNextBackoffIfNeeded();
      }
    }
  }

  Future<List<PostActionOutcome>> _replayIndividually(
    List<PendingAction> items, {
    required String scopeAtStart,
  }) async {
    final results = <PostActionOutcome>[];
    final remaining = <PendingAction>[];

    for (var idx = 0; idx < items.length; idx++) {
      if (_isDisposed || scopeAtStart != queue.userScope) break;
      final item = items[idx];
      try {
        late final PostActionOutcome res;
        switch (item.type) {
          case SocialActionType.like:
            res = await repository.applyLike(
              item.postId,
              desiredState: item.desiredState,
              idempotencyKey: item.idempotencyKey,
            );
            break;
          case SocialActionType.bookmark:
            res = await repository.applyBookmark(
              item.postId,
              desiredState: item.desiredState,
              idempotencyKey: item.idempotencyKey,
            );
            break;
          case SocialActionType.share:
            res = await repository.recordShare(
              item.postId,
              idempotencyKey: item.idempotencyKey,
            );
            break;
        }
        if (_isDisposed || scopeAtStart != queue.userScope) break;
        results.add(res);
      } catch (e) {
        if (_isDisposed || scopeAtStart != queue.userScope) break;
        if (e is ApiException && e.statusCode == 404) {
          results.add(
            PostActionOutcome(
              idempotencyKey: item.idempotencyKey,
              postId: item.postId,
              type: item.type,
              status: 'not_found',
              error: e.message,
            ),
          );
        } else {
          remaining.addAll(items.sublist(idx));
          if (remaining.isNotEmpty) {
            await _handleBatchTransportError(
              remaining,
              e,
              scopeAtStart: scopeAtStart,
            );
          }
          break;
        }
      }
    }
    return results;
  }

  Future<void> _handleBatchTransportError(
    List<PendingAction> items,
    Object error, {
    required String scopeAtStart,
  }) async {
    if (_isDisposed || scopeAtStart != queue.userScope) return;
    if (error is ApiException && error.statusCode == 401) {
      await queue.markRetryBatch([
        for (final item in items)
          (
            key: item.idempotencyKey,
            delay: const Duration(seconds: 30),
            error: error.message,
          ),
      ]);
      return;
    }

    if (error is ApiException && error.isPermanentRejection) {
      await queue.markFailedBatch([
        for (final item in items)
          (key: item.idempotencyKey, error: error.message),
      ]);
      for (final item in items) {
        onActionPermanentlyFailed?.call(
          item,
          error.message,
          error.statusCode == 404,
        );
      }
      return;
    }

    final retryErr = isConnectivityFailure(error)
        ? 'Internet aloqasi yo\'q, keyinroq qayta uriniladi'
        : error.toString();
    await queue.markRetryBatch([
      for (final item in items)
        (
          key: item.idempotencyKey,
          delay: calculateBackoffDelay(item.retryCount + 1),
          error: retryErr,
        ),
    ]);
  }

  void _scheduleNextBackoffIfNeeded() {
    if (_isDisposed) return;
    _retryTimer?.cancel();
    _retryTimer = null;

    final nextAt = queue.earliestNextRetryAt();
    if (nextAt == null) return;

    final delay = nextAt.difference(DateTime.now());
    if (delay <= Duration.zero) {
      scheduleSync(debounce: const Duration(milliseconds: 50));
      return;
    }

    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!_isDisposed) syncNow();
    });
  }

  void cancelScheduledTimers() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void dispose() {
    _isDisposed = true;
    cancelScheduledTimers();
    if (_observerAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
    }
  }
}
