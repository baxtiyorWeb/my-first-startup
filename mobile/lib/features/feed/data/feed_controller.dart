import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/cache/local_cache_store.dart';
import '../../../core/network/api_client.dart';
import '../models/author.dart';
import '../models/feed_category.dart';
import '../models/post.dart';
import 'feed_cache_helper.dart';
import 'feed_repository.dart';
import 'post_action_controller.dart';
import 'post_action_repository.dart';
import 'post_action_service.dart';

class FeedController extends ChangeNotifier {
  static const int _maxInMemoryItems = 240;

  final FeedRepository _repository;
  final LocalCacheStore _cacheStore;
  final PostActionController actionController;
  final bool _ownsActionController;
  final ApiClient? _ownedDefaultApiClient;

  List<Post> _rawPosts = [];
  List<Post> _rawShorts = [];
  List<Post> _rawBookmarks = [];

  int _structuralRevision = 0;
  List<Post>? _cachedResolvedPosts;
  int _cachedPostsRevision = -1;
  List<Post>? _cachedVisiblePosts;
  String? _cachedVisibleTopic;
  int _cachedVisibleRevision = -1;
  Map<String, int>? _cachedVisibleIndexById;
  int _cachedVisibleIndexRevision = -1;
  List<Post>? _cachedResolvedShorts;
  int _cachedShortsRevision = -1;
  List<Post>? _cachedBookmarkedPosts;
  int _cachedBookmarksRevision = -1;
  Map<String, Post>? _postIndexById;
  int _postIndexRevision = -1;

  /// Granular notifiers so Home Feed slivers only rebuild when feed data or
  /// filter controls actually change (ignoring Shorts/Bookmarks/single-post
  /// bookmark updates).
  final ValueNotifier<int> _feedVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> _filterVersion = ValueNotifier<int>(0);

  ValueListenable<int> get feedListenable => _feedVersion;
  ValueListenable<int> get filterListenable => _filterVersion;

  String? _postsNextCursor;
  String? _shortsNextCursor;

  int _postsLoadSeq = 0;
  int _categoriesLoadSeq = 0;
  int _shortsLoadSeq = 0;
  int _bookmarksLoadSeq = 0;
  final Map<String, Future<void>> _postsInFlight = {};
  final Map<String, Future<void>> _shortsInFlight = {};
  Future<void>? _bookmarksInFlight;
  final Set<String> _followInFlight = <String>{};
  bool _disposed = false;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isShortsLoading = false;
  bool _isLoadingMoreShorts = false;
  bool _isBookmarksLoading = false;
  String? _errorMessage;
  String? _shortsErrorMessage;
  String _activeTab = 'all';
  String _activeSort = 'latest';
  String _activeShortsFilter = 'for_you';
  String? _selectedTopicFilter;
  String? _selectedCategoryFilter;
  List<FeedCategory> _categories = const [];

  FeedController._internal(
    this._repository,
    this._cacheStore,
    this.actionController,
    this._ownsActionController,
    this._ownedDefaultApiClient,
    bool autoLoad,
  ) {
    actionController.bookmarksVersion.addListener(_onBookmarksChanged);
    if (autoLoad) {
      loadPosts();
      loadCategories();
    } else {
      _isLoading = false;
    }
  }

  factory FeedController(
    FeedRepository repository, {
    LocalCacheStore? cacheStore,
    PostActionController? actionController,
    bool autoLoad = true,
  }) {
    final resolvedCache = cacheStore ?? LocalCacheStore();
    final ownsAction = actionController == null;
    ApiClient? ownedDefaultApiClient;
    late final PostActionController resolvedAction;
    if (actionController != null) {
      resolvedAction = actionController;
    } else {
      final apiClient = repository is FeedRepositoryImpl
          ? repository.apiClient
          : (ownedDefaultApiClient = ApiClient());
      resolvedAction = PostActionController(
        repository: PostActionRepository(apiClient: apiClient),
      );
    }
    return FeedController._internal(
      repository,
      resolvedCache,
      resolvedAction,
      ownsAction,
      ownedDefaultApiClient,
      autoLoad,
    );
  }

  FeedRepository get repository => _repository;
  LocalCacheStore get cacheStore => _cacheStore;

  int get _combinedRevision =>
      (_structuralRevision * 1000003) ^ actionController.interactionRevision;

  List<Post> get posts {
    final rev = _combinedRevision;
    if (_cachedResolvedPosts != null && _cachedPostsRevision == rev) {
      return _cachedResolvedPosts!;
    }
    _cachedPostsRevision = rev;
    return _cachedResolvedPosts =
        _rawPosts.map(actionController.resolvePost).toList();
  }

  List<Post> get shorts {
    final rev = _combinedRevision;
    if (_cachedResolvedShorts != null && _cachedShortsRevision == rev) {
      return _cachedResolvedShorts!;
    }
    _cachedShortsRevision = rev;
    return _cachedResolvedShorts =
        _rawShorts.map(actionController.resolvePost).toList();
  }

  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMorePosts =>
      _postsNextCursor != null && _postsNextCursor!.isNotEmpty;
  bool get isShortsLoading => _isShortsLoading;
  bool get isLoadingMoreShorts => _isLoadingMoreShorts;
  bool get hasMoreShorts =>
      _shortsNextCursor != null && _shortsNextCursor!.isNotEmpty;
  bool get isBookmarksLoading => _isBookmarksLoading;
  String? get errorMessage => _errorMessage;
  String? get shortsErrorMessage => _shortsErrorMessage;
  String get activeTab => _activeTab;
  String get activeSort => _activeSort;
  String get activeShortsFilter => _activeShortsFilter;
  String? get selectedTopicFilter => _selectedTopicFilter;
  String? get selectedCategoryFilter => _selectedCategoryFilter;
  List<FeedCategory> get categories => _categories;
  int get pendingSyncCount => actionController.pendingSyncCount;

  Post resolvePost(Post post) => actionController.resolvePost(post);

  Map<String, Post> _ensurePostIndex() {
    if (_postIndexById != null && _postIndexRevision == _structuralRevision) {
      return _postIndexById!;
    }
    final map = <String, Post>{};
    for (final list in [_rawBookmarks, _rawShorts, _rawPosts]) {
      for (final p in list) {
        map[p.id] = p;
      }
    }
    _postIndexRevision = _structuralRevision;
    return _postIndexById = map;
  }

  Post? findPostById(String postId) {
    final raw = _ensurePostIndex()[postId];
    return raw == null ? null : actionController.resolvePost(raw);
  }

  List<Post> get visiblePosts {
    final rev = _combinedRevision;
    if (_cachedVisiblePosts != null &&
        _cachedVisibleRevision == rev &&
        _cachedVisibleTopic == _selectedTopicFilter) {
      return _cachedVisiblePosts!;
    }
    _cachedVisibleTopic = _selectedTopicFilter;
    _cachedVisibleRevision = rev;
    _cachedVisibleIndexById = null;
    return _cachedVisiblePosts =
        FeedCacheHelper.filterByTopic(posts, _selectedTopicFilter);
  }

  /// O(1) index lookup for [SliverChildBuilderDelegate.findChildIndexCallback],
  /// letting Flutter reuse post elements cleanly on refresh, sort, or delete.
  Map<String, int> get visiblePostIndexById {
    final list = visiblePosts;
    final rev = _combinedRevision;
    if (_cachedVisibleIndexById != null && _cachedVisibleIndexRevision == rev) {
      return _cachedVisibleIndexById!;
    }
    final indexMap = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      indexMap[list[i].id] = i;
    }
    _cachedVisibleIndexRevision = rev;
    return _cachedVisibleIndexById = indexMap;
  }

  List<Post> get bookmarkedPosts {
    final rev = _combinedRevision;
    if (_cachedBookmarkedPosts != null && _cachedBookmarksRevision == rev) {
      return _cachedBookmarkedPosts!;
    }
    _cachedBookmarksRevision = rev;
    return _cachedBookmarkedPosts = FeedCacheHelper.collectBookmarked(
      sources: [
        ..._rawBookmarks,
        ..._rawPosts,
        ..._rawShorts,
        ...actionController.offlineBookmarkedPosts,
      ],
      resolve: actionController.resolvePost,
    );
  }

  List<Post> get projectPosts => posts.where((p) => p.isProject).toList();

  List<Post> postsByAuthor(String handle) {
    final clean = handle.replaceFirst('@', '').toLowerCase();
    return posts
        .where((p) =>
            p.author.handle.replaceFirst('@', '').toLowerCase() == clean)
        .toList();
  }

  void _onBookmarksChanged() {
    _cachedBookmarkedPosts = null;
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _notify({bool feedChanged = true, bool filterChanged = false}) {
    if (!_disposed) {
      _structuralRevision++;
      _cachedResolvedPosts = null;
      _cachedVisiblePosts = null;
      _cachedVisibleIndexById = null;
      _cachedResolvedShorts = null;
      _cachedBookmarkedPosts = null;
      _postIndexById = null;
      if (filterChanged) _filterVersion.value++;
      if (feedChanged) _feedVersion.value++;
      notifyListeners();
    }
  }

  Future<void> setActiveUser(String? userId) async {
    final nextScope = (userId == null || userId.isEmpty) ? 'guest' : userId;
    final switching = _cacheStore.userScope != nextScope;
    _cacheStore.setUserScope(nextScope);
    if (switching) {
      _postsLoadSeq++;
      _shortsLoadSeq++;
      _categoriesLoadSeq++;
      _bookmarksLoadSeq++;
      _isLoadingMore = false;
      _isLoadingMoreShorts = false;
      _resetInMemoryLists();
      _notify(feedChanged: true, filterChanged: true);
    }
    await actionController.setActiveUser(nextScope);
  }

  Future<void> clearUserData(String? userId) async {
    final scope =
        (userId == null || userId.isEmpty) ? _cacheStore.userScope : userId;
    _postsLoadSeq++;
    _shortsLoadSeq++;
    _categoriesLoadSeq++;
    _bookmarksLoadSeq++;
    _isLoadingMore = false;
    _isLoadingMoreShorts = false;
    _resetInMemoryLists();
    await _cacheStore.clearUserScope(scope);
    _cacheStore.setUserScope('guest');
    await actionController.clearUserState(scope);
    _notify(feedChanged: true, filterChanged: true);
  }

  void _resetInMemoryLists() {
    _rawPosts = [];
    _rawShorts = [];
    _rawBookmarks = [];
    _postsNextCursor = null;
    _shortsNextCursor = null;
  }

  String get _categoryKind => _activeTab == 'articles' ? 'article' : 'all';

  Future<void> loadCategories() async {
    final seq = ++_categoriesLoadSeq;
    try {
      final list = await _repository.getCategories(kind: _categoryKind);
      if (_disposed || seq != _categoriesLoadSeq) return;
      _categories = list;
      if (_selectedCategoryFilter != null &&
          !list.any((c) => c.slug == _selectedCategoryFilter)) {
        _selectedCategoryFilter = null;
      }
      _notify(feedChanged: false, filterChanged: true);
    } catch (_) {
      // Categories are optional UI: keep whatever we already have on failure.
    }
  }

  Future<void> loadPosts({bool forceRefresh = false}) {
    final cacheKey =
        'posts_${_activeTab}_${_activeSort}_${_selectedTopicFilter ?? 'all'}_${_selectedCategoryFilter ?? 'all'}';
    if (!forceRefresh && _postsInFlight.containsKey(cacheKey)) {
      return _postsInFlight[cacheKey]!;
    }
    _isLoadingMore = false;
    final seq = ++_postsLoadSeq;
    final future = _doLoadPosts(
      cacheKey: cacheKey,
      seq: seq,
      forceRefresh: forceRefresh,
    );
    _postsInFlight[cacheKey] = future;
    future.whenComplete(() {
      if (identical(_postsInFlight[cacheKey], future)) {
        _postsInFlight.remove(cacheKey);
      }
    });
    return future;
  }

  Future<void> _doLoadPosts({
    required String cacheKey,
    required int seq,
    required bool forceRefresh,
  }) async {
    var handledFromFreshCache = false;
    if (!forceRefresh && _rawPosts.isEmpty) {
      // Fast synchronous memory-cache hit prevents skeleton flash on tab/filter switches.
      final memHit = _cacheStore.peekMemory(cacheKey, allowStale: true);
      if (memHit != null && memHit.data is List) {
        final decoded = (memHit.data as List)
            .whereType<Map<String, dynamic>>()
            .map(Post.fromJson)
            .toList();
        if (decoded.isNotEmpty) {
          actionController.ingestPosts(decoded, notify: false);
          _rawPosts = _sortPostsList(decoded, _activeSort);
          _isLoading = false;
          _notify();
          if (!memHit.isStale) {
            handledFromFreshCache = true;
            return;
          }
        }
      }
    }
    if (!forceRefresh && _rawPosts.isEmpty) {
      final cached =
          await FeedCacheHelper.readCachedPostsWithMeta(_cacheStore, cacheKey);
      if (_disposed || seq != _postsLoadSeq) return;
      if (cached != null) {
        actionController.ingestPosts(cached.posts, notify: false);
        _rawPosts = _sortPostsList(cached.posts, _activeSort);
        _isLoading = false;
        _notify();
        if (!cached.isStale) {
          handledFromFreshCache = true;
          return;
        }
      }
    }
    if (_rawPosts.isEmpty && !_isLoading) {
      _isLoading = true;
      _notify();
    } else if (_rawPosts.isEmpty) {
      _isLoading = true;
    }
    _errorMessage = null;
    try {
      final page = await _repository.getPostsPage(
        filterTab: _activeTab,
        sortBy: _activeSort,
        tag: _selectedTopicFilter,
        category: _selectedCategoryFilter,
        limit: 20,
      );
      if (_disposed || seq != _postsLoadSeq) return;
      actionController.ingestPosts(page.posts, notify: false);
      _rawPosts = page.posts;
      _postsNextCursor = page.nextCursor;
      await FeedCacheHelper.writeCachedPosts(
        _cacheStore,
        cacheKey,
        page.posts,
      );
      if (actionController.pendingSyncCount > 0) {
        actionController.syncEngine.syncNow();
      }
    } catch (e) {
      if (_disposed || seq != _postsLoadSeq) return;
      _errorMessage = e.toString();
    } finally {
      if (!_disposed && seq == _postsLoadSeq && !handledFromFreshCache) {
        _isLoading = false;
        _notify();
      }
    }
  }

  Future<void> loadMorePosts() async {
    if (_isLoadingMore ||
        _postsNextCursor == null ||
        _postsNextCursor!.isEmpty) {
      return;
    }
    if (_rawPosts.length >= _maxInMemoryItems) {
      _postsNextCursor = null;
      _notify();
      return;
    }
    final seq = _postsLoadSeq;
    _isLoadingMore = true;
    _notify();
    try {
      final page = await _repository.getPostsPage(
        filterTab: _activeTab,
        sortBy: _activeSort,
        tag: _selectedTopicFilter,
        category: _selectedCategoryFilter,
        cursor: _postsNextCursor,
        limit: 20,
      );
      if (_disposed || seq != _postsLoadSeq) return;
      actionController.ingestPosts(page.posts, notify: false);
      final merged = FeedCacheHelper.mergePaginated(_rawPosts, page.posts);
      if (merged.length >= _maxInMemoryItems) {
        _rawPosts = merged.take(_maxInMemoryItems).toList();
        _postsNextCursor = null;
      } else {
        _rawPosts = merged;
        _postsNextCursor = page.nextCursor;
      }
    } catch (_) {
    } finally {
      if (!_disposed && seq == _postsLoadSeq) {
        _isLoadingMore = false;
        _notify();
      }
    }
  }

  Future<void> loadShorts({String? filter, bool forceRefresh = false}) {
    if (filter != null && filter != _activeShortsFilter) {
      _activeShortsFilter = filter;
      _rawShorts = [];
      _shortsNextCursor = null;
      _isLoadingMoreShorts = false;
    }
    final cacheKey = 'shorts_$_activeShortsFilter';
    if (!forceRefresh && _shortsInFlight.containsKey(cacheKey)) {
      return _shortsInFlight[cacheKey]!;
    }
    _isLoadingMoreShorts = false;
    final seq = ++_shortsLoadSeq;
    final future = _doLoadShorts(
      filter: _activeShortsFilter,
      cacheKey: cacheKey,
      seq: seq,
      forceRefresh: forceRefresh,
    );
    _shortsInFlight[cacheKey] = future;
    future.whenComplete(() {
      if (identical(_shortsInFlight[cacheKey], future)) {
        _shortsInFlight.remove(cacheKey);
      }
    });
    return future;
  }

  Future<void> _doLoadShorts({
    required String filter,
    required String cacheKey,
    required int seq,
    required bool forceRefresh,
  }) async {
    var handledFromFreshCache = false;
    if (!forceRefresh && _rawShorts.isEmpty) {
      final memHit = _cacheStore.peekMemory(cacheKey, allowStale: true);
      if (memHit != null && memHit.data is List) {
        final decoded = (memHit.data as List)
            .whereType<Map<String, dynamic>>()
            .map(Post.fromJson)
            .toList();
        if (decoded.isNotEmpty) {
          actionController.ingestPosts(decoded, notify: false);
          _rawShorts = decoded;
          _isShortsLoading = false;
          _notify(feedChanged: false);
          if (!memHit.isStale) {
            handledFromFreshCache = true;
            return;
          }
        }
      }
    }
    if (_rawShorts.isEmpty) {
      _isShortsLoading = true;
      _notify(feedChanged: false);
      if (!forceRefresh) {
        final cached =
            await FeedCacheHelper.readCachedPostsWithMeta(_cacheStore, cacheKey);
        if (_disposed || seq != _shortsLoadSeq) return;
        if (cached != null) {
          actionController.ingestPosts(cached.posts, notify: false);
          _rawShorts = cached.posts;
          _isShortsLoading = false;
          _notify(feedChanged: false);
          if (!cached.isStale) {
            handledFromFreshCache = true;
            return;
          }
        }
      }
    }
    _shortsErrorMessage = null;
    try {
      final page =
          await _repository.getShortsPage(filter: filter, limit: 20);
      if (_disposed || seq != _shortsLoadSeq) return;
      actionController.ingestPosts(page.posts, notify: false);
      _rawShorts = page.posts;
      _shortsNextCursor = page.nextCursor;
      await FeedCacheHelper.writeCachedPosts(
        _cacheStore,
        cacheKey,
        page.posts,
      );
      if (actionController.pendingSyncCount > 0) {
        actionController.syncEngine.syncNow();
      }
    } catch (e) {
      if (_disposed || seq != _shortsLoadSeq) return;
      _shortsErrorMessage = e.toString();
    } finally {
      if (!_disposed && seq == _shortsLoadSeq && !handledFromFreshCache) {
        _isShortsLoading = false;
        _notify(feedChanged: false);
      }
    }
  }

  Future<void> loadMoreShorts() async {
    if (_isLoadingMoreShorts ||
        _shortsNextCursor == null ||
        _shortsNextCursor!.isEmpty) {
      return;
    }
    if (_rawShorts.length >= _maxInMemoryItems) {
      _shortsNextCursor = null;
      _notify(feedChanged: false);
      return;
    }
    final seq = _shortsLoadSeq;
    _isLoadingMoreShorts = true;
    _notify(feedChanged: false);
    try {
      final page = await _repository.getShortsPage(
        filter: _activeShortsFilter,
        cursor: _shortsNextCursor,
        limit: 20,
      );
      if (_disposed || seq != _shortsLoadSeq) return;
      actionController.ingestPosts(page.posts, notify: false);
      final merged = FeedCacheHelper.mergePaginated(_rawShorts, page.posts);
      if (merged.length >= _maxInMemoryItems) {
        _rawShorts = merged.take(_maxInMemoryItems).toList();
        _shortsNextCursor = null;
      } else {
        _rawShorts = merged;
        _shortsNextCursor = page.nextCursor;
      }
    } catch (_) {
    } finally {
      if (!_disposed && seq == _shortsLoadSeq) {
        _isLoadingMoreShorts = false;
        _notify(feedChanged: false);
      }
    }
  }

  Future<void> loadBookmarks({bool forceRefresh = false}) {
    if (!forceRefresh && _bookmarksInFlight != null) {
      return _bookmarksInFlight!;
    }
    final seq = ++_bookmarksLoadSeq;
    final future = _doLoadBookmarks(seq: seq, forceRefresh: forceRefresh);
    _bookmarksInFlight = future;
    future.whenComplete(() {
      if (identical(_bookmarksInFlight, future)) {
        _bookmarksInFlight = null;
      }
    });
    return future;
  }

  Future<void> _doLoadBookmarks({
    required int seq,
    required bool forceRefresh,
  }) async {
    const cacheKey = 'bookmarks_list';
    var handledFromFreshCache = false;
    if (!forceRefresh && _rawBookmarks.isEmpty) {
      final cached =
          await FeedCacheHelper.readCachedPostsWithMeta(_cacheStore, cacheKey);
      if (_disposed || seq != _bookmarksLoadSeq) return;
      if (cached != null) {
        actionController.ingestPosts(cached.posts, notify: false);
        _rawBookmarks = cached.posts;
        _notify(feedChanged: false);
        if (!cached.isStale) {
          handledFromFreshCache = true;
          return;
        }
      }
    }
    _isBookmarksLoading = true;
    _notify(feedChanged: false);
    try {
      final saved = await _repository.getBookmarks(limit: 40);
      if (_disposed || seq != _bookmarksLoadSeq) return;
      actionController.ingestPosts(saved, notify: false);
      _rawBookmarks = saved;
      await FeedCacheHelper.writeCachedPosts(_cacheStore, cacheKey, saved);
    } catch (_) {
    } finally {
      if (!_disposed && seq == _bookmarksLoadSeq && !handledFromFreshCache) {
        _isBookmarksLoading = false;
        _notify(feedChanged: false);
      }
    }
  }

  void setFilterTab(String tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    _rawPosts = [];
    _postsNextCursor = null;
    _isLoadingMore = false;
    _notify(feedChanged: false, filterChanged: true);
    loadCategories();
    loadPosts();
  }

  void setCategoryFilter(String? category) {
    final next = _selectedCategoryFilter == category ? null : category;
    if (_selectedCategoryFilter == next) return;
    _selectedCategoryFilter = next;
    _rawPosts = [];
    _postsNextCursor = null;
    _isLoadingMore = false;
    _notify(feedChanged: false, filterChanged: true);
    loadPosts();
  }

  List<Post> _sortPostsList(List<Post> source, String sortBy) {
    final sorted = List<Post>.from(source);
    if (sortBy == 'popular') {
      sorted.sort((a, b) => b.likesCount.compareTo(a.likesCount));
    } else if (sortBy == 'views') {
      sorted.sort((a, b) => b.viewsCount.compareTo(a.viewsCount));
    } else {
      sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return sorted;
  }

  void setSortBy(String sort) {
    if (_activeSort == sort) return;
    _activeSort = sort;
    if (_rawPosts.isNotEmpty) {
      _rawPosts = _sortPostsList(_rawPosts, sort);
      _notify(feedChanged: true, filterChanged: true);
    } else {
      _notify(feedChanged: false, filterChanged: true);
      loadPosts();
    }
  }

  void setTopicFilter(String? topic) {
    final next = _selectedTopicFilter == topic ? null : topic;
    if (_selectedTopicFilter == next) return;
    _selectedTopicFilter = next;
    _rawPosts = [];
    _postsNextCursor = null;
    _isLoadingMore = false;
    _notify(feedChanged: false, filterChanged: true);
    loadPosts();
  }

  Future<Post> createPost({
    required Author author,
    required String content,
    Map<String, dynamic>? contentDoc,
    String? title,
    String postType = 'thought',
    String? contentKind,
    String? topic,
    String? projectStage,
    String? lookingFor,
    String? projectUrl,
    String? videoUrl,
    int? videoDurationSeconds,
    List<String> mediaUrls = const [],
    List<String> tags = const [],
    List<String> tagIds = const [],
  }) async {
    final created = await _repository.createPost(
      author: author,
      content: content,
      contentDoc: contentDoc,
      title: title,
      postType: postType,
      contentKind: contentKind,
      topic: topic,
      projectStage: projectStage,
      lookingFor: lookingFor,
      projectUrl: projectUrl,
      videoUrl: videoUrl,
      videoDurationSeconds: videoDurationSeconds,
      mediaUrls: mediaUrls,
      tags: tags,
      tagIds: tagIds,
    );
    await _cacheStore.invalidatePrefix('posts_');
    final refreshes = <Future<void>>[
      loadPosts(forceRefresh: true),
      loadCategories(),
    ];
    if (created.isShort) {
      await _cacheStore.invalidatePrefix('shorts_');
      refreshes.add(loadShorts(forceRefresh: true));
    }
    await Future.wait(refreshes);
    return created;
  }

  Future<void> updatePost(
    String postId, {
    String? title,
    required String content,
    Map<String, dynamic>? contentDoc,
    List<String>? tags,
    List<String>? tagIds,
    List<String>? mediaUrls,
  }) async {
    await _repository.updatePost(
      postId,
      title: title,
      content: content,
      contentDoc: contentDoc,
      tags: tags,
      tagIds: tagIds,
      mediaUrls: mediaUrls,
    );
    await Future.wait([
      _cacheStore.invalidatePrefix('posts_'),
      _cacheStore.invalidatePrefix('shorts_'),
    ]);
    await loadPosts(forceRefresh: true);
  }

  Future<void> deletePost(String postId) async {
    await _repository.deletePost(postId);
    _rawPosts.removeWhere((p) => p.id == postId);
    _rawShorts.removeWhere((p) => p.id == postId);
    _rawBookmarks.removeWhere((p) => p.id == postId);
    actionController.removePost(postId);
    await Future.wait([
      _cacheStore.invalidatePrefix('posts_'),
      _cacheStore.invalidatePrefix('shorts_'),
      _cacheStore.invalidatePrefix('bookmarks_'),
    ]);
    _notify();
  }

  Future<bool> toggleLike(String postId) async {
    final target = findPostById(postId);
    if (target == null) return false;
    return actionController.toggleLike(target);
  }

  Future<bool> toggleBookmark(String postId) async {
    final target = findPostById(postId);
    if (target == null) return false;
    final nextSaved = await actionController.toggleBookmark(target);
    await _cacheStore.invalidatePrefix('bookmarks_');
    return nextSaved;
  }

  Future<ShareDispatchResult> sharePost(Post post) =>
      actionController.sharePost(post);

  void incrementCommentCount(String postId) {
    _rawPosts = FeedCacheHelper.incrementComment(_rawPosts, postId);
    _rawShorts = FeedCacheHelper.incrementComment(_rawShorts, postId);
    _structuralRevision++;
    _cachedResolvedPosts = null;
    _cachedVisiblePosts = null;
    _cachedResolvedShorts = null;
    _postIndexById = null;
    actionController.incrementCommentCount(postId);
  }

  Future<bool> toggleFollowAuthor(String handle) async {
    final clean = handle.replaceFirst('@', '').trim().toLowerCase();
    if (clean.isEmpty || !_followInFlight.add(clean)) {
      final existing = _rawPosts.cast<Post?>().firstWhere(
            (p) =>
                p!.author.handle.replaceFirst('@', '').toLowerCase() == clean,
            orElse: () => null,
          );
      return existing?.author.isFollowing ?? false;
    }
    final scopeAtCall = _cacheStore.userScope;
    try {
      final nextFollow = await _repository.toggleFollowAuthor(handle);
      if (_disposed || scopeAtCall != _cacheStore.userScope) return nextFollow;
      _rawPosts =
          FeedCacheHelper.updateAuthorFollow(_rawPosts, handle, nextFollow);
      _rawShorts =
          FeedCacheHelper.updateAuthorFollow(_rawShorts, handle, nextFollow);
      _notify();
      return nextFollow;
    } finally {
      _followInFlight.remove(clean);
    }
  }

  Future<void> recordView(String postId) async {
    final views = await _repository.recordView(postId);
    if (_disposed || views <= 0) return;
    _rawPosts = FeedCacheHelper.updateViews(_rawPosts, postId, views);
    _rawShorts = FeedCacheHelper.updateViews(_rawShorts, postId, views);
    _structuralRevision++;
    _cachedResolvedPosts = null;
    _cachedVisiblePosts = null;
    _cachedResolvedShorts = null;
    _postIndexById = null;
    actionController.updateViewsCount(postId, views);
  }

  @override
  void dispose() {
    _disposed = true;
    actionController.bookmarksVersion.removeListener(_onBookmarksChanged);
    _feedVersion.dispose();
    _filterVersion.dispose();
    if (_ownsActionController) actionController.dispose();
    _ownedDefaultApiClient?.close();
    super.dispose();
  }
}
