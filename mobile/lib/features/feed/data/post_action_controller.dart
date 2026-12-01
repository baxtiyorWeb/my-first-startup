import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../../core/sync/action_sync_engine.dart';
import '../../../core/sync/offline_action_queue.dart';
import '../../../core/sync/pending_action.dart';
import '../models/post.dart';
import 'post_action_repository.dart';
import 'post_action_service.dart';

class PostInteractionState {
  final bool isLiked;
  final int likesCount;
  final bool isSaved;
  final int sharesCount;
  final int commentsCount;
  final int viewsCount;

  const PostInteractionState({
    required this.isLiked,
    required this.likesCount,
    required this.isSaved,
    required this.sharesCount,
    required this.commentsCount,
    required this.viewsCount,
  });

  factory PostInteractionState.fromPost(Post p) {
    return PostInteractionState(
      isLiked: p.isLiked,
      likesCount: p.likesCount,
      isSaved: p.isSaved,
      sharesCount: p.sharesCount,
      commentsCount: p.commentsCount,
      viewsCount: p.viewsCount,
    );
  }

  bool sameAs(PostInteractionState other) =>
      isLiked == other.isLiked &&
      likesCount == other.likesCount &&
      isSaved == other.isSaved &&
      sharesCount == other.sharesCount &&
      commentsCount == other.commentsCount &&
      viewsCount == other.viewsCount;

  PostInteractionState copyWith({
    bool? isLiked,
    int? likesCount,
    bool? isSaved,
    int? sharesCount,
    int? commentsCount,
    int? viewsCount,
  }) {
    return PostInteractionState(
      isLiked: isLiked ?? this.isLiked,
      likesCount: likesCount ?? this.likesCount,
      isSaved: isSaved ?? this.isSaved,
      sharesCount: sharesCount ?? this.sharesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      viewsCount: viewsCount ?? this.viewsCount,
    );
  }
}

class _ManagedPostNotifier extends ValueNotifier<PostInteractionState?> {
  _ManagedPostNotifier(super.value);

  bool get isObserved => hasListeners;
}

/// Unified, offline-first social interaction controller shared across
/// General Feed, Shorts, PostDetail, Bookmarks, Explore, Search, and Profile.
class PostActionController extends ChangeNotifier {
  static const int _maxStateEntries = 400;
  static const int _maxNotifierEntries = 200;
  static const int _maxBookmarkedSnapshots = 100;

  final PostActionRepository repository;
  final PostActionService service;
  final OfflineActionQueue queue;
  late final ActionSyncEngine syncEngine;

  final LinkedHashMap<String, PostInteractionState> _states =
      LinkedHashMap<String, PostInteractionState>();
  final Map<String, PostInteractionState> _rollbackSnapshots = {};
  final LinkedHashMap<String, Post> _bookmarkedSnapshots =
      LinkedHashMap<String, Post>();
  final LinkedHashMap<String, _ManagedPostNotifier> _postNotifiers =
      LinkedHashMap<String, _ManagedPostNotifier>();

  final ValueNotifier<int> pendingSyncCountListenable = ValueNotifier<int>(0);
  final ValueNotifier<int> bookmarksVersion = ValueNotifier<int>(0);

  int _seqCounter = 0;
  int _interactionRevision = 0;
  String? _lastFeedbackMessage;
  bool _disposed = false;

  PostActionController({
    required this.repository,
    PostActionService? service,
    OfflineActionQueue? queue,
  })  : service = service ?? PostActionService(),
        queue = queue ?? OfflineActionQueue() {
    syncEngine = ActionSyncEngine(
      queue: this.queue,
      repository: repository,
      onActionSynced: _handleActionSynced,
      onActionPermanentlyFailed: _handleActionFailed,
      onQueueChanged: _handleQueueChanged,
    );
  }

  int get interactionRevision => _interactionRevision;
  int get pendingSyncCount => queue.activeCount;
  List<PendingAction> get failedActions => queue.failedItems;
  String? get lastFeedbackMessage => _lastFeedbackMessage;
  List<Post> get offlineBookmarkedPosts =>
      _bookmarkedSnapshots.values.map(resolvePost).toList();

  /// Returns a per-post [ValueListenable] so UI cards only rebuild the affected
  /// post's counters/icons rather than triggering global list rebuilds.
  ///
  /// Uses LRU promotion + idle-notifier eviction so unbounded scrolling never
  /// leaks [ValueNotifier] instances or blocks [_states] eviction.
  ValueListenable<PostInteractionState?> notifierFor(String postId) {
    final existing = _postNotifiers.remove(postId);
    if (existing != null) {
      _postNotifiers[postId] = existing;
      return existing;
    }
    final created = _ManagedPostNotifier(_states[postId]);
    _postNotifiers[postId] = created;
    _evictIdleNotifiers();
    return created;
  }

  void _evictIdleNotifiers() {
    if (_postNotifiers.length <= _maxNotifierEntries) return;
    final toDispose = <String>[];
    for (final entry in _postNotifiers.entries) {
      if (_postNotifiers.length - toDispose.length <= _maxNotifierEntries) {
        break;
      }
      if (!entry.value.isObserved) {
        toDispose.add(entry.key);
      }
    }
    for (final key in toDispose) {
      _postNotifiers.remove(key)?.dispose();
    }
  }

  void _syncPendingCount() {
    if (_disposed) return;
    final next = queue.activeCount;
    if (pendingSyncCountListenable.value != next) {
      pendingSyncCountListenable.value = next;
    }
  }

  void _handleQueueChanged() {
    _syncPendingCount();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _setPostState(
    String postId,
    PostInteractionState next, {
    bool? bookmarkChanged,
  }) {
    final prev = _states.remove(postId);
    _states[postId] = next;
    final changed = prev == null || !prev.sameAs(next);

    if (_states.length > _maxStateEntries) {
      final activeKeys = queue.activeOverrideKeys();
      final toRemove = <String>[];
      for (final key in _states.keys) {
        if (_states.length - toRemove.length <= _maxStateEntries) break;
        final notifier = _postNotifiers[key];
        if ((notifier != null && notifier.isObserved) ||
            _bookmarkedSnapshots.containsKey(key) ||
            activeKeys.any((k) => k.startsWith('$key:'))) {
          continue;
        }
        toRemove.add(key);
      }
      for (final key in toRemove) {
        _states.remove(key);
        final idle = _postNotifiers[key];
        if (idle != null && !idle.isObserved) {
          _postNotifiers.remove(key)?.dispose();
        }
      }
    }

    if (changed) {
      _interactionRevision++;
      if (!_disposed) {
        _postNotifiers[postId]?.value = next;
        if (bookmarkChanged == true ||
            (bookmarkChanged == null && prev != null && prev.isSaved != next.isSaved)) {
          bookmarksVersion.value++;
        }
      }
    }
    return changed;
  }

  void clearLastFeedback() {
    _lastFeedbackMessage = null;
  }

  Future<void> setActiveUser(String? userId) async {
    syncEngine.cancelScheduledTimers();
    _states.clear();
    _rollbackSnapshots.clear();
    _bookmarkedSnapshots.clear();
    _lastFeedbackMessage = null;
    _interactionRevision++;
    if (!_disposed) {
      for (final n in _postNotifiers.values) {
        n.value = null;
      }
    }
    await queue.setUserScope(userId);
    if (_disposed) return;
    _syncPendingCount();
    bookmarksVersion.value++;
    _notify();
    if (queue.activeCount > 0) {
      syncEngine.scheduleSync(debounce: const Duration(milliseconds: 250));
    }
  }

  Future<void> clearUserState(String? userId) async {
    syncEngine.cancelScheduledTimers();
    _states.clear();
    _rollbackSnapshots.clear();
    _bookmarkedSnapshots.clear();
    _lastFeedbackMessage = null;
    _interactionRevision++;
    if (!_disposed) {
      for (final n in _postNotifiers.values) {
        n.value = null;
      }
    }
    await queue.clearScope(userId);
    if (_disposed) return;
    _syncPendingCount();
    bookmarksVersion.value++;
    _notify();
  }

  void removePost(String postId) {
    final removed = _states.remove(postId);
    _rollbackSnapshots.remove('$postId:like');
    _rollbackSnapshots.remove('$postId:bookmark');
    _rollbackSnapshots.remove('$postId:share');
    final hadBookmark = _bookmarkedSnapshots.remove(postId) != null;
    if (removed != null) {
      _interactionRevision++;
    }
    if (!_disposed) {
      _postNotifiers[postId]?.value = null;
      if (hadBookmark) bookmarksVersion.value++;
    }
  }

  String _nextIdempotencyKey(String postId, SocialActionType type) {
    _seqCounter += 1;
    final now = DateTime.now().microsecondsSinceEpoch;
    return '${type.name}_${postId}_${now}_$_seqCounter';
  }

  void _putBookmarkedSnapshot(Post post) {
    _bookmarkedSnapshots.remove(post.id);
    _bookmarkedSnapshots[post.id] = post;
    while (_bookmarkedSnapshots.length > _maxBookmarkedSnapshots) {
      _bookmarkedSnapshots.remove(_bookmarkedSnapshots.keys.first);
    }
  }

  /// Merges server/cached posts without overriding active un-synced user actions.
  void ingestPosts(List<Post> incoming, {bool notify = true}) {
    if (incoming.isEmpty) return;
    final activeOverrides = queue.activeOverrideKeys();
    bool changed = false;
    bool bookmarkChanged = false;

    for (final post in incoming) {
      final existing = _states[post.id];
      final hasLikePending = activeOverrides.contains('${post.id}:like');
      final hasSavePending = activeOverrides.contains('${post.id}:bookmark');
      final hasSharePending = activeOverrides.contains('${post.id}:share');

      final next = PostInteractionState(
        isLiked:
            hasLikePending && existing != null ? existing.isLiked : post.isLiked,
        likesCount: hasLikePending && existing != null
            ? existing.likesCount
            : post.likesCount,
        isSaved:
            hasSavePending && existing != null ? existing.isSaved : post.isSaved,
        sharesCount: hasSharePending && existing != null
            ? existing.sharesCount
            : post.sharesCount,
        commentsCount:
            existing != null && existing.commentsCount > post.commentsCount
                ? existing.commentsCount
                : post.commentsCount,
        viewsCount: existing != null && existing.viewsCount > post.viewsCount
            ? existing.viewsCount
            : post.viewsCount,
      );

      if (_setPostState(post.id, next, bookmarkChanged: false)) {
        changed = true;
      }

      if (next.isSaved) {
        final hadBookmark = _bookmarkedSnapshots.containsKey(post.id);
        _putBookmarkedSnapshot(
          post.copyWith(
            isLiked: next.isLiked,
            likesCount: next.likesCount,
            isSaved: true,
            sharesCount: next.sharesCount,
            commentsCount: next.commentsCount,
            viewsCount: next.viewsCount,
          ),
        );
        if (!hadBookmark) bookmarkChanged = true;
      } else if (!hasSavePending) {
        if (_bookmarkedSnapshots.remove(post.id) != null) {
          bookmarkChanged = true;
        }
      }
    }

    if (bookmarkChanged && !_disposed) {
      bookmarksVersion.value++;
    }
    if (notify && changed) _notify();
  }

  Post resolvePost(Post post) {
    final s = _states[post.id];
    if (s == null) return post;
    if (post.isLiked == s.isLiked &&
        post.likesCount == s.likesCount &&
        post.isSaved == s.isSaved &&
        post.sharesCount == s.sharesCount &&
        post.commentsCount == s.commentsCount &&
        post.viewsCount == s.viewsCount) {
      return post;
    }
    return post.copyWith(
      isLiked: s.isLiked,
      likesCount: s.likesCount,
      isSaved: s.isSaved,
      sharesCount: s.sharesCount,
      commentsCount: s.commentsCount,
      viewsCount: s.viewsCount,
    );
  }

  Future<bool> toggleLike(Post post) async {
    final resolved = resolvePost(post);
    final current = _states[post.id] ?? PostInteractionState.fromPost(resolved);
    final key = '${post.id}:like';
    _rollbackSnapshots.putIfAbsent(key, () => current);

    final nextLiked = !current.isLiked;
    final nextCount = nextLiked
        ? current.likesCount + 1
        : (current.likesCount > 0 ? current.likesCount - 1 : 0);

    _setPostState(
      post.id,
      current.copyWith(isLiked: nextLiked, likesCount: nextCount),
    );
    _notify();

    final now = DateTime.now();
    await queue.enqueue(
      PendingAction(
        idempotencyKey: _nextIdempotencyKey(post.id, SocialActionType.like),
        postId: post.id,
        type: SocialActionType.like,
        desiredState: nextLiked,
        createdAt: now,
        nextRetryAt: now,
      ),
    );
    _syncPendingCount();
    syncEngine.scheduleSync();
    return nextLiked;
  }

  Future<bool> toggleBookmark(Post post) async {
    final resolved = resolvePost(post);
    final current = _states[post.id] ?? PostInteractionState.fromPost(resolved);
    final key = '${post.id}:bookmark';
    _rollbackSnapshots.putIfAbsent(key, () => current);

    final nextSaved = !current.isSaved;
    final updated = current.copyWith(isSaved: nextSaved);
    if (nextSaved) {
      _putBookmarkedSnapshot(resolved.copyWith(isSaved: true));
    } else {
      _bookmarkedSnapshots.remove(post.id);
    }
    _setPostState(post.id, updated, bookmarkChanged: true);
    _notify();

    final now = DateTime.now();
    await queue.enqueue(
      PendingAction(
        idempotencyKey: _nextIdempotencyKey(post.id, SocialActionType.bookmark),
        postId: post.id,
        type: SocialActionType.bookmark,
        desiredState: nextSaved,
        createdAt: now,
        nextRetryAt: now,
      ),
    );
    _syncPendingCount();
    syncEngine.scheduleSync();
    return nextSaved;
  }

  Future<ShareDispatchResult> sharePost(Post post) async {
    final resolved = resolvePost(post);
    final dispatch = await service.sharePost(resolved);

    final current = _states[post.id] ?? PostInteractionState.fromPost(resolved);
    final key = '${post.id}:share';
    _rollbackSnapshots.putIfAbsent(key, () => current);

    _setPostState(
      post.id,
      current.copyWith(sharesCount: current.sharesCount + 1),
    );
    _notify();

    final now = DateTime.now();
    await queue.enqueue(
      PendingAction(
        idempotencyKey: _nextIdempotencyKey(post.id, SocialActionType.share),
        postId: post.id,
        type: SocialActionType.share,
        createdAt: now,
        nextRetryAt: now,
      ),
    );
    _syncPendingCount();
    syncEngine.scheduleSync();
    return dispatch;
  }

  void incrementCommentCount(String postId) {
    final current = _states[postId];
    if (current == null) return;
    _setPostState(
      postId,
      current.copyWith(commentsCount: current.commentsCount + 1),
    );
    _notify();
  }

  void updateViewsCount(String postId, int viewsCount) {
    final current = _states[postId];
    if (current == null || viewsCount <= current.viewsCount) return;
    _setPostState(postId, current.copyWith(viewsCount: viewsCount));
    _notify();
  }

  void _handleActionSynced(PendingAction action, PostActionOutcome outcome) {
    final current = _states[action.postId];
    // Do not overwrite optimistic state if another newer action is queued behind it
    final hasTrailingOverride = action.type != SocialActionType.share &&
        queue.hasPendingOverride(action.postId, action.type);
    if (current == null || hasTrailingOverride) return;

    _rollbackSnapshots.remove('${action.postId}:${action.type.name}');
    final next = current.copyWith(
      isLiked: outcome.isLiked ?? current.isLiked,
      likesCount: outcome.likesCount ?? current.likesCount,
      isSaved: outcome.isSaved ?? current.isSaved,
      sharesCount: outcome.sharesCount ?? current.sharesCount,
    );
    if (_setPostState(action.postId, next)) {
      _notify();
    }
  }

  void _handleActionFailed(
    PendingAction action,
    String error,
    bool isNotFound,
  ) {
    final snapshotKey = '${action.postId}:${action.type.name}';
    final rollback = _rollbackSnapshots.remove(snapshotKey);
    final current = _states[action.postId];
    bool bookmarkChanged = false;

    if (rollback != null && current != null) {
      switch (action.type) {
        case SocialActionType.like:
          _setPostState(
            action.postId,
            current.copyWith(
              isLiked: rollback.isLiked,
              likesCount: rollback.likesCount,
            ),
          );
          break;
        case SocialActionType.bookmark:
          if (!rollback.isSaved) _bookmarkedSnapshots.remove(action.postId);
          bookmarkChanged = current.isSaved != rollback.isSaved;
          _setPostState(
            action.postId,
            current.copyWith(isSaved: rollback.isSaved),
            bookmarkChanged: bookmarkChanged,
          );
          break;
        case SocialActionType.share:
          _setPostState(
            action.postId,
            current.copyWith(sharesCount: rollback.sharesCount),
          );
          break;
      }
    }
    _lastFeedbackMessage = isNotFound
        ? 'Post o\'chirilgan yoki topilmadi'
        : 'Sinxronizatsiya amalga oshmadi: $error';
    _syncPendingCount();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    syncEngine.dispose();
    for (final notifier in _postNotifiers.values) {
      notifier.dispose();
    }
    _postNotifiers.clear();
    pendingSyncCountListenable.dispose();
    bookmarksVersion.dispose();
    super.dispose();
  }
}
