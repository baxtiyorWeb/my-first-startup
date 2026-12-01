import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/report_bottom_sheet.dart';
import '../../auth/data/auth_controller.dart';
import '../../feed/data/feed_controller.dart';
import '../../feed/models/author.dart';
import '../../feed/models/post.dart';
import '../../feed/presentation/widgets/post_card.dart';
import '../../messages/data/messages_controller.dart';
import '../../messages/presentation/chat_detail_screen.dart';
import '../data/profile_repository.dart';
import '../models/user_profile.dart';
import 'profile_edit_sheet.dart';
import 'widgets/profile_qr_sheet.dart';
import 'widgets/profile_sliver_header.dart';
import 'widgets/profile_tabs_content.dart';

class ProfileScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final ThemeController themeController;
  final MessagesController messagesController;
  final Author? targetAuthor;
  final String? targetHandle;
  final ProfileRepository? profileRepository;
  final ValueChanged<String>? onPostTap;
  final ValueChanged<Author>? onAuthorTap;

  const ProfileScreen({
    super.key,
    required this.feedController,
    required this.authController,
    required this.themeController,
    required this.messagesController,
    this.targetAuthor,
    this.targetHandle,
    this.profileRepository,
    this.onPostTap,
    this.onAuthorTap,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;

  final ValueNotifier<int> _peerStateVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> _profileFeedVersion = ValueNotifier<int>(0);

  bool? _peerFollowingOverride;
  bool _isTogglingFollow = false;
  bool _isOpeningChat = false;
  bool _isBlockingPeer = false;
  bool _isLoadingPeer = false;
  int _peerLoadGeneration = 0;
  PublicProfilePayload? _peerPayload;

  int _lastAuthorPostsSig = 0;
  int _lastSavedPostsSig = 0;
  bool _lastFeedFollowing = false;

  ProfileRepository get _repository =>
      widget.profileRepository ??
      ProfileRepository(apiClient: widget.authController.apiClient);

  String get _targetHandleClean {
    final raw = widget.targetAuthor?.handle ?? widget.targetHandle ?? '';
    return raw.replaceFirst('@', '').trim();
  }

  bool get _isSelf {
    if (widget.targetAuthor == null && _targetHandleClean.isEmpty) return true;
    final targetHandle = _targetHandleClean.toLowerCase();
    final selfHandle = widget.authController.currentUser.handle
        .replaceFirst('@', '')
        .trim()
        .toLowerCase();
    if (targetHandle.isNotEmpty && targetHandle == selfHandle) {
      return true;
    }
    return widget.targetAuthor != null &&
        widget.targetAuthor!.id == widget.authController.currentUser.id;
  }

  String _currentCleanHandle() {
    final selfUser = widget.authController.currentUser;
    final peerProfile = _isSelf ? null : _peerPayload?.profile;
    return (_isSelf
            ? selfUser.handle
            : (peerProfile?.handle ?? _targetHandleClean))
        .replaceFirst('@', '')
        .trim();
  }

  static int _postsSignature(List<Post> list) {
    var sig = list.length;
    for (final p in list) {
      sig = Object.hash(sig, p.id, p.title, p.content, p.viewsCount, p.isProject);
    }
    return sig;
  }

  void _captureFeedBaseline() {
    final cleanHandle = _currentCleanHandle();
    final feedAuthorPosts = widget.feedController.postsByAuthor(cleanHandle);
    _lastAuthorPostsSig = _postsSignature(feedAuthorPosts);
    _lastSavedPostsSig = _isSelf
        ? _postsSignature(widget.feedController.bookmarkedPosts)
        : 0;
    final lowerHandle = cleanHandle.toLowerCase();
    _lastFeedFollowing = !_isSelf &&
        widget.feedController.posts.any(
          (p) =>
              p.author.handle.replaceFirst('@', '').toLowerCase() ==
                  lowerHandle &&
              p.author.isFollowing,
        );
  }

  void _syncFromFeed() {
    final cleanHandle = _currentCleanHandle();
    final feedAuthorPosts = widget.feedController.postsByAuthor(cleanHandle);
    final nextAuthorSig = _postsSignature(feedAuthorPosts);
    final nextSavedSig = _isSelf
        ? _postsSignature(widget.feedController.bookmarkedPosts)
        : 0;
    final lowerHandle = cleanHandle.toLowerCase();
    final nextFeedFollowing = !_isSelf &&
        widget.feedController.posts.any(
          (p) =>
              p.author.handle.replaceFirst('@', '').toLowerCase() ==
                  lowerHandle &&
              p.author.isFollowing,
        );

    if (nextAuthorSig != _lastAuthorPostsSig ||
        nextSavedSig != _lastSavedPostsSig ||
        nextFeedFollowing != _lastFeedFollowing) {
      _lastAuthorPostsSig = nextAuthorSig;
      _lastSavedPostsSig = nextSavedSig;
      _lastFeedFollowing = nextFeedFollowing;
      _profileFeedVersion.value++;
    }
  }

  @override
  void initState() {
    super.initState();
    widget.feedController.addListener(_syncFromFeed);
    _captureFeedBaseline();
    if (!_isSelf && _targetHandleClean.isNotEmpty) {
      _loadPeerProfile();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_tabController == null) {
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      _tabController = TabController(
        length: 4,
        vsync: this,
        animationDuration: disableAnimations ? Duration.zero : null,
      );
    }
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feedController != widget.feedController) {
      oldWidget.feedController.removeListener(_syncFromFeed);
      widget.feedController.addListener(_syncFromFeed);
      _captureFeedBaseline();
    }
    final oldHandle =
        (oldWidget.targetAuthor?.handle ?? oldWidget.targetHandle ?? '')
            .replaceFirst('@', '')
            .trim()
            .toLowerCase();
    final nextHandle = _targetHandleClean.toLowerCase();
    if (oldHandle != nextHandle) {
      _peerPayload = null;
      _peerFollowingOverride = null;
      _captureFeedBaseline();
      if (!_isSelf && nextHandle.isNotEmpty) {
        _loadPeerProfile();
      } else {
        _peerStateVersion.value++;
      }
    }
  }

  Future<void> _loadPeerProfile() async {
    final handle = _targetHandleClean;
    if (handle.isEmpty) return;
    final gen = ++_peerLoadGeneration;
    _isLoadingPeer = true;
    _peerStateVersion.value++;
    try {
      final payload = await _repository.getProfileByHandle(handle);
      if (!mounted || gen != _peerLoadGeneration) return;
      final combined = <Post>[...payload.posts, ...payload.discussions];
      if (combined.isNotEmpty) {
        widget.feedController.actionController.ingestPosts(
          combined,
          notify: false,
        );
      }
      _peerPayload = payload;
      _isLoadingPeer = false;
      _captureFeedBaseline();
      _peerStateVersion.value++;
    } catch (_) {
      if (!mounted || gen != _peerLoadGeneration) return;
      _isLoadingPeer = false;
      _peerStateVersion.value++;
    }
  }

  @override
  void dispose() {
    widget.feedController.removeListener(_syncFromFeed);
    _tabController?.dispose();
    _peerStateVersion.dispose();
    _profileFeedVersion.dispose();
    super.dispose();
  }

  void _copyProfileLink(String cleanHandle) {
    Clipboard.setData(
      ClipboardData(text: ApiConstants.profileUrl(cleanHandle)),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Profil havolasi nusxalandi'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Author _resolvePeerAuthor(
    UserProfile? peerProfile, {
    required String displayName,
    required String cleanHandle,
    required String displayRole,
    required String? displayAvatar,
    required bool isVerified,
    required bool isFollowingPeer,
  }) {
    if (widget.targetAuthor != null &&
        (peerProfile == null || peerProfile.id == widget.targetAuthor!.id)) {
      return widget.targetAuthor!;
    }
    return Author(
      id: peerProfile?.id ?? widget.targetAuthor?.id ?? cleanHandle,
      name: displayName,
      handle: '@$cleanHandle',
      role: displayRole,
      avatarUrl: displayAvatar,
      verified: isVerified,
      isFollowing: isFollowingPeer,
    );
  }

  Future<void> _handleBlockPeer(Author peer) async {
    if (_isBlockingPeer) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: '${peer.name}ni bloklash',
      message:
          'Bloklangan foydalanuvchining postlari va xabarlari sizga ko\'rinmaydi. Keyinchalik Sozlamalar orqali blokdan chiqarishingiz mumkin.',
      confirmLabel: 'Bloklash',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;
    _isBlockingPeer = true;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await _repository.blockUser(peer.id);
      if (!mounted) return;
      await widget.feedController.loadPosts(forceRefresh: true);
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${peer.name} bloklandi'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      if (navigator.canPop()) {
        navigator.pop();
      }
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
      _isBlockingPeer = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeAccent = AppColors.accent(isDark);
    final surfaceBg = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.authController,
        _peerStateVersion,
        _profileFeedVersion,
      ]),
      builder: (context, _) {
        final selfUser = widget.authController.currentUser;
        final peerProfile = _isSelf ? null : _peerPayload?.profile;
        final displayProfile = _isSelf ? selfUser : peerProfile;
        final cleanHandle =
            (_isSelf ? selfUser.handle : (peerProfile?.handle ?? _targetHandleClean))
                .replaceFirst('@', '')
                .trim();
        final displayName = _isSelf
            ? selfUser.name
            : (peerProfile?.name.isNotEmpty == true
                ? peerProfile!.name
                : (widget.targetAuthor?.name ??
                    (cleanHandle.isNotEmpty ? cleanHandle : 'Foydalanuvchi')));
        final displayHandle = '@$cleanHandle';
        final displayRole = _isSelf
            ? selfUser.role
            : (peerProfile?.role ?? widget.targetAuthor?.role ?? 'A\'zo');
        final displayBio = _isSelf
            ? selfUser.bio
            : (peerProfile?.bio ?? '');
        final displayAvatar = _isSelf
            ? selfUser.avatarUrl
            : (peerProfile?.avatarUrl ?? widget.targetAuthor?.avatarUrl);
        final displayCover = _isSelf
            ? selfUser.coverPhotoUrl
            : peerProfile?.coverPhotoUrl;
        final isVerified = _isSelf
            ? selfUser.verified
            : (peerProfile?.verified ?? widget.targetAuthor?.verified ?? false);

        final feedAuthorPosts = widget.feedController.postsByAuthor(cleanHandle);
        final List<Post> authorPosts;
        if (_isSelf) {
          authorPosts = feedAuthorPosts;
        } else {
          final seenIds = <String>{};
          final merged = <Post>[];
          for (final p in _peerPayload?.posts ?? const <Post>[]) {
            if (seenIds.add(p.id)) {
              merged.add(widget.feedController.resolvePost(p));
            }
          }
          for (final p in feedAuthorPosts) {
            if (seenIds.add(p.id)) {
              merged.add(p);
            }
          }
          authorPosts = merged;
        }
        final savedPosts =
            _isSelf ? widget.feedController.bookmarkedPosts : const <Post>[];
        final totalAuthorViews = authorPosts.fold<int>(
          0,
          (sum, p) => sum + p.viewsCount,
        );
        final isFollowingPeer = _peerFollowingOverride ??
            (_peerPayload?.isFollowing ??
                widget.targetAuthor?.isFollowing ??
                false) ||
            widget.feedController.posts.any(
              (p) =>
                  p.author.handle.replaceFirst('@', '').toLowerCase() ==
                      cleanHandle.toLowerCase() &&
                  p.author.isFollowing,
            );
        final peerAuthor = _isSelf
            ? null
            : _resolvePeerAuthor(
                peerProfile,
                displayName: displayName,
                cleanHandle: cleanHandle,
                displayRole: displayRole,
                displayAvatar: displayAvatar,
                isVerified: isVerified,
                isFollowingPeer: isFollowingPeer,
              );

        return Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor:
              isDark ? AppColors.backgroundDark : AppColors.backgroundLight,
          body: NestedScrollView(
            physics: const BouncingScrollPhysics(),
            headerSliverBuilder: (context, innerBoxIsScrolled) {
              return [
                ProfileSliverHeader(
                  innerBoxIsScrolled: innerBoxIsScrolled,
                  isSelf: _isSelf,
                  isDark: isDark,
                  isVerified: isVerified,
                  isFollowingPeer: isFollowingPeer,
                  displayName: displayName,
                  cleanHandle: cleanHandle,
                  displayAvatar: displayAvatar,
                  coverPhotoUrl: displayCover,
                  activeAccent: activeAccent,
                  surfaceBg: surfaceBg,
                  authController: widget.authController,
                  themeController: widget.themeController,
                  onCopyLink: () => _copyProfileLink(cleanHandle),
                  onEditProfile: () => ProfileEditSheet.show(
                    context,
                    authController: widget.authController,
                  ),
                  onShowQr: () => ProfileQrSheet.show(
                    context,
                    displayName: displayName,
                    cleanHandle: cleanHandle,
                    isDark: isDark,
                    onCopyLink: () => _copyProfileLink(cleanHandle),
                  ),
                  onToggleFollow: () async {
                    if (_isTogglingFollow) return;
                    _isTogglingFollow = true;
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final next = await widget.feedController
                          .toggleFollowAuthor(cleanHandle);
                      if (!mounted) return;
                      _peerFollowingOverride = next;
                      _peerStateVersion.value++;
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              next
                                  ? '$displayName obunalarga qo\'shildi'
                                  : '$displayName obunadan chiqarildi',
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
                      _isTogglingFollow = false;
                    }
                  },
                  onMessage: () async {
                    if (_isOpeningChat || peerAuthor == null) return;
                    _isOpeningChat = true;
                    final messenger = ScaffoldMessenger.of(context);
                    final navigator = Navigator.of(context);
                    try {
                      final conv = await widget.messagesController
                          .startOrOpenConversation(peerAuthor);
                      if (!mounted) return;
                      navigator.push(
                        MaterialPageRoute(
                          builder: (_) => ChatDetailScreen(
                            conversation: conv,
                            controller: widget.messagesController,
                          ),
                        ),
                      );
                    } catch (e) {
                      if (!mounted) return;
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(e.toString()),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } finally {
                      _isOpeningChat = false;
                    }
                  },
                  onReportPeer: peerAuthor == null
                      ? null
                      : () => ReportBottomSheet.show(
                            context,
                            targetId: peerAuthor.id,
                            targetType: 'user',
                            authorName: displayName,
                            snippet: displayHandle,
                            apiClient: widget.authController.apiClient,
                          ),
                  onBlockPeer: peerAuthor == null
                      ? null
                      : () => _handleBlockPeer(peerAuthor),
                ),
                if (_isLoadingPeer && _peerPayload == null)
                  SliverToBoxAdapter(
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: activeAccent,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ProfileInfoSection(
                  displayName: displayName,
                  displayHandle: displayHandle,
                  displayRole: displayRole,
                  displayBio: displayBio,
                  isVerified: isVerified,
                  isSelf: _isSelf,
                  isDark: isDark,
                  activeAccent: activeAccent,
                  surfaceBg: surfaceBg,
                  profile: displayProfile,
                  postsCount: displayProfile?.postsCount ?? authorPosts.length,
                ),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: ProfileTabBarDelegate(
                    TabBar(
                      controller: _tabController,
                      indicatorColor: activeAccent,
                      indicatorWeight: 2.5,
                      dividerColor:
                          isDark ? AppColors.borderDark : AppColors.borderLight,
                      labelColor: activeAccent,
                      unselectedLabelColor: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      labelStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                      tabs: [
                        _buildProfileTab(Icons.layers_outlined, 'Postlar'),
                        _buildProfileTab(
                          _isSelf
                              ? Icons.bookmark_border_rounded
                              : Icons.rocket_launch_outlined,
                          _isSelf ? 'Saqlanganlar' : 'Loyihalar',
                        ),
                        _buildProfileTab(Icons.bar_chart_rounded, 'Faollik'),
                        _buildProfileTab(Icons.info_outline_rounded, 'Haqida'),
                      ],
                    ),
                    backgroundColor: surfaceBg,
                  ),
                ),
              ];
            },
            body: TabBarView(
              controller: _tabController,
              children: [
                _buildPostListTab(
                  authorPosts,
                  emptyIcon: Icons.article_outlined,
                  emptyTitle: 'Hozircha postlar yo\'q',
                  emptyDesc: 'Foydalanuvchi hali birorta post joylamagan.',
                ),
                _buildPostListTab(
                  _isSelf
                      ? savedPosts
                      : authorPosts.where((p) => p.isProject).toList(),
                  emptyIcon: _isSelf
                      ? Icons.bookmark_border_rounded
                      : Icons.rocket_launch_outlined,
                  emptyTitle: _isSelf
                      ? 'Saqlangan postlar yo\'q'
                      : 'Loyihalar yo\'q',
                  emptyDesc: _isSelf
                      ? 'Keyin o\'qish uchun postlarni saqlab qo\'ying.'
                      : 'Ushbu muallif hali startap loyihasini joylamagan.',
                ),
                ProfileActivityTab(
                  totalViews: totalAuthorViews,
                  discussionsCount: displayProfile?.discussionsCount ?? 0,
                  savedCount: savedPosts.length,
                  isDark: isDark,
                ),
                ProfileAboutTab(
                  displayName: displayName,
                  displayHandle: displayHandle,
                  displayRole: displayRole,
                  displayBio: displayBio,
                  selfUser: displayProfile,
                  isDark: isDark,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPostListTab(
    List<Post> list, {
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptyDesc,
  }) {
    if (list.isEmpty) {
      return EmptyStateWidget(
        icon: emptyIcon,
        title: emptyTitle,
        description: emptyDesc,
      );
    }
    final bottomClearance = MediaQuery.viewPaddingOf(context).bottom +
        (_isSelf && widget.targetAuthor == null ? 96 : 24);
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(0, 8, 0, bottomClearance),
      scrollCacheExtent: const ScrollCacheExtent.pixels(500),
      physics: const BouncingScrollPhysics(),
      addAutomaticKeepAlives: false,
      itemCount: list.length,
      itemBuilder: (context, index) {
        final p = list[index];
        return PostCard(
          key: ValueKey('profile_${p.id}'),
          post: p,
          feedController: widget.feedController,
          authController: widget.authController,
          onPostTap: () => widget.onPostTap?.call(p.id),
          onAuthorTap: widget.onAuthorTap,
        );
      },
    );
  }

  Widget _buildProfileTab(IconData icon, String label) {
    return Tab(
      height: 44,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 15),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
