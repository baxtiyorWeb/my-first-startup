import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_avatar.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../core/widgets/verified_badge.dart';
import '../../auth/data/auth_controller.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../feed/models/post.dart';
import '../../feed/presentation/widgets/post_card.dart';

class ExploreScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final ValueChanged<String> onPostTap;
  final ValueChanged<Author> onAuthorTap;

  const ExploreScreen({
    super.key,
    required this.feedController,
    required this.authController,
    required this.onPostTap,
    required this.onAuthorTap,
  });

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> _categoryNotifier = ValueNotifier<String>('all');
  final ValueNotifier<int> _authorsVersion = ValueNotifier<int>(0);
  Timer? _searchDebounce;
  List<Author> _recommendedAuthors = const [];
  final Map<String, bool> _followOverrides = {};
  final Set<String> _followingBusy = {};
  List<Post>? _cachedSourcePosts;
  String _cachedQuery = '';
  String _cachedCategory = '';
  List<Post> _cachedFilteredPosts = const [];
  Map<String, int> _cachedFilteredIndexById = const {};
  List<Post>? _cachedAuthorSourcePosts;
  Set<String> _cachedFollowedHandles = const {};
  List<Author> _cachedDerivedAuthors = const [];

  static const List<Map<String, String>> _categories = [
    {'id': 'all', 'label': 'Barchasi'},
    {'id': 'project', 'label': 'Loyihalar'},
    {'id': 'cofounder', 'label': 'Kofaunderlar'},
    {'id': 'discussions', 'label': 'Munozaralar'},
  ];

  @override
  void initState() {
    super.initState();
    _loadRecommendedAuthors();
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) {
      if (_queryNotifier.value.isNotEmpty) _queryNotifier.value = '';
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted && _queryNotifier.value != trimmed) {
        _queryNotifier.value = trimmed;
      }
    });
  }

  Future<void> _loadRecommendedAuthors() async {
    try {
      final decoded = await widget.authController.apiClient
          .get('${ApiConstants.usersEndpoint}/recommended');
      final data = decoded['data'];
      final rawList = data is Map<String, dynamic> && data['thinkers'] is List
          ? data['thinkers'] as List<dynamic>
          : data is List
              ? data
              : const <dynamic>[];
      final loaded = rawList
          .whereType<Map<String, dynamic>>()
          .map(Author.fromJson)
          .toList();
      if (!mounted) return;
      _recommendedAuthors = loaded;
      for (final a in loaded) {
        _followOverrides[a.handle.replaceFirst('@', '').toLowerCase()] =
            a.isFollowing;
      }
      _authorsVersion.value++;
    } catch (_) {
      // Fallback to authors already present in loaded feed posts
    }
  }

  Future<void> _handleToggleFollow(Author author) async {
    final key = author.handle.replaceFirst('@', '').toLowerCase();
    if (_followingBusy.contains(key)) return;
    _followingBusy.add(key);
    _authorsVersion.value++;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final next = await widget.feedController.toggleFollowAuthor(author.handle);
      if (!mounted) return;
      _followOverrides[key] = next;
      _authorsVersion.value++;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              next
                  ? '${author.name} obunalarga qo\'shildi'
                  : '${author.name} obunadan chiqarildi',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.dangerSurface,
          ),
        );
    } finally {
      _followingBusy.remove(key);
      if (mounted) {
        _authorsVersion.value++;
      }
    }
  }

  List<Post> _resolveFilteredPosts(
    List<Post> allPosts,
    String query,
    String category,
  ) {
    if (identical(_cachedSourcePosts, allPosts) &&
        _cachedQuery == query &&
        _cachedCategory == category) {
      return _cachedFilteredPosts;
    }
    final filtered = allPosts.where((p) {
      if (query.isNotEmpty) {
        final matchesQuery = p.content.toLowerCase().contains(query) ||
            (p.title != null && p.title!.toLowerCase().contains(query)) ||
            p.author.name.toLowerCase().contains(query) ||
            p.author.handle.toLowerCase().contains(query) ||
            (p.topic != null && p.topic!.toLowerCase().contains(query)) ||
            p.tags.any((t) => t.toLowerCase().contains(query));
        if (!matchesQuery) return false;
      }
      if (category == 'project') return p.isProject;
      if (category == 'cofounder') {
        return p.lookingFor == 'cofounder' ||
            p.author.intent == 'looking_for_cofounder';
      }
      if (category == 'discussions') return p.commentsCount >= 5;
      return true;
    }).toList(growable: false);

    final indexMap = <String, int>{};
    for (var i = 0; i < filtered.length; i++) {
      indexMap[filtered[i].id] = i;
    }

    _cachedSourcePosts = allPosts;
    _cachedQuery = query;
    _cachedCategory = category;
    _cachedFilteredPosts = filtered;
    _cachedFilteredIndexById = indexMap;
    return filtered;
  }

  void _syncDerivedAuthors(List<Post> allPosts) {
    if (identical(_cachedAuthorSourcePosts, allPosts)) return;
    final followed = <String>{};
    final selfHandle = widget.authController.currentUser.handle
        .replaceFirst('@', '')
        .toLowerCase();
    final seen = <String>{selfHandle};
    final derived = <Author>[];
    for (final post in allPosts) {
      final clean = post.author.handle.replaceFirst('@', '').toLowerCase();
      if (post.author.isFollowing) {
        followed.add(clean);
      }
      if (derived.length < 6 && clean.isNotEmpty && seen.add(clean)) {
        derived.add(post.author);
      }
    }
    _cachedAuthorSourcePosts = allPosts;
    _cachedFollowedHandles = followed;
    _cachedDerivedAuthors = derived;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _queryNotifier.dispose();
    _categoryNotifier.dispose();
    _authorsVersion.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Kashf et'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.inputSurface(isDark),
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      textInputAction: TextInputAction.search,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: isDark
                            ? AppColors.textPrimaryDark
                            : AppColors.textPrimaryLight,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Postlar, mavzular va mualliflar qidirish...',
                        filled: false,
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 20,
                          color: isDark
                              ? AppColors.textMutedDark
                              : AppColors.textMutedLight,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _searchController,
                    builder: (context, value, _) {
                      if (value.text.isEmpty) return const SizedBox.shrink();
                      return IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 38,
            child: ValueListenableBuilder<String>(
              valueListenable: _categoryNotifier,
              builder: (context, selectedCategory, _) {
                return ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _categories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final cat = _categories[idx];
                    final isSelected = selectedCategory == cat['id'];
                    final shape = RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    );
                    return Material(
                      color: isSelected
                          ? AppColors.accentSurface(isDark)
                          : AppColors.inputSurface(isDark),
                      shape: shape,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _categoryNotifier.value = cat['id']!,
                        customBorder: shape,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          child: Center(
                            child: Text(
                              cat['label']!,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: isSelected
                                    ? AppColors.accent(isDark)
                                    : (isDark
                                        ? AppColors.textSecondaryDark
                                        : AppColors.textPrimaryLight),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.feedController.feedListenable,
                _queryNotifier,
                _categoryNotifier,
              ]),
              builder: (context, _) {
                final query = _queryNotifier.value;
                final category = _categoryNotifier.value;
                final allPosts = widget.feedController.posts;
                final filtered =
                    _resolveFilteredPosts(allPosts, query, category);
                _syncDerivedAuthors(allPosts);
                final followedHandles = _cachedFollowedHandles;

                return CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    if (query.isEmpty)
                      ValueListenableBuilder<int>(
                        valueListenable: _authorsVersion,
                        builder: (context, _, _) {
                          final displayAuthors = _recommendedAuthors.isNotEmpty
                              ? _recommendedAuthors
                              : _cachedDerivedAuthors;
                          if (displayAuthors.isEmpty) {
                            return const SliverToBoxAdapter(
                              child: SizedBox.shrink(),
                            );
                          }
                          return SliverMainAxisGroup(
                            slivers: [
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 10, 16, 8),
                                  child: Text(
                                    'Tavsiya etilgan mualliflar',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? AppColors.textPrimaryDark
                                          : AppColors.textPrimaryLight,
                                    ),
                                  ),
                                ),
                              ),
                              SliverToBoxAdapter(
                                child: SizedBox(
                                  height: 168,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    itemCount: displayAuthors.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 10),
                                    itemBuilder: (context, idx) {
                                      final author = displayAuthors[idx];
                                      final cleanHandle = author.handle
                                          .replaceFirst('@', '')
                                          .toLowerCase();
                                      final isFollowing =
                                          _followOverrides[cleanHandle] ??
                                              author.isFollowing ||
                                                  followedHandles
                                                      .contains(cleanHandle);
                                      final isBusy =
                                          _followingBusy.contains(cleanHandle);
                                      return _RecommendedAuthorCard(
                                        author: author,
                                        isFollowing: isFollowing,
                                        isBusy: isBusy,
                                        isDark: isDark,
                                        onTap: () =>
                                            widget.onAuthorTap(author),
                                        onToggleFollow: () =>
                                            _handleToggleFollow(author),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 10)),
                    if (filtered.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyStateWidget(
                          icon: Icons.explore_outlined,
                          title: 'Natija topilmadi',
                          description:
                              'Boshqa kalit so\'z yoki toifani tanlab ko\'ring.',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.only(bottom: 24),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final post = filtered[index];
                              return PostCard(
                                key: ValueKey('explore_${post.id}'),
                                post: post,
                                feedController: widget.feedController,
                                authController: widget.authController,
                                onPostTap: () => widget.onPostTap(post.id),
                                onAuthorTap: widget.onAuthorTap,
                              );
                            },
                            childCount: filtered.length,
                            findChildIndexCallback: (key) {
                              if (key is! ValueKey<String>) return null;
                              const prefix = 'explore_';
                              if (!key.value.startsWith(prefix)) return null;
                              return _cachedFilteredIndexById[
                                  key.value.substring(prefix.length)];
                            },
                            addAutomaticKeepAlives: false,
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(
                      child: KeyboardInsetPadding(
                        includeBottomSafeArea: true,
                        child: SizedBox(height: 96),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendedAuthorCard extends StatelessWidget {
  final Author author;
  final bool isFollowing;
  final bool isBusy;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onToggleFollow;

  const _RecommendedAuthorCard({
    required this.author,
    required this.isFollowing,
    required this.isBusy,
    required this.isDark,
    required this.onTap,
    required this.onToggleFollow,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 158,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.cardSurface(isDark),
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            AppAvatar(imageUrl: author.avatarUrl, name: author.name, size: 44),
            Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        author.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.textPrimaryLight,
                        ),
                      ),
                    ),
                    if (author.verified) ...[
                      const SizedBox(width: 3),
                      const VerifiedBadge(size: 13),
                    ],
                  ],
                ),
                Text(
                  author.role,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color:
                        isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
                  ),
                ),
              ],
            ),
            AppButton(
              text: isFollowing ? 'Kuzatilmoqda' : 'Kuzatish',
              variant: isFollowing ? ButtonVariant.outline : ButtonVariant.primary,
              size: ButtonSize.sm,
              isFullWidth: true,
              isLoading: isBusy,
              onPressed: isBusy ? null : onToggleFollow,
            ),
          ],
        ),
      ),
    );
  }
}
