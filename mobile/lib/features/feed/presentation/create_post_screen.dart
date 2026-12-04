import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/upload_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../auth/data/auth_controller.dart';
import '../../tags/data/tags_controller.dart';
import '../../tags/data/tags_repository.dart';
import '../../tags/models/tag_item.dart';
import '../../tags/presentation/widgets/dynamic_tag_selector.dart';
import '../data/feed_controller.dart';
import '../models/post.dart';
import 'widgets/create_post_bottom_toolbar.dart';
import 'widgets/create_post_format_toolbar.dart';
import 'widgets/create_post_header_bar.dart';
import 'widgets/create_post_media_section.dart';
import 'widgets/formatted_text_editing_controller.dart';

class CreatePostScreen extends StatefulWidget {
  final FeedController feedController;
  final AuthController authController;
  final TagsController? tagsController;
  final UploadService? uploadService;
  final Post? editingPost;
  final bool openImagePickerOnStart;
  final bool openVideoPickerOnStart;

  const CreatePostScreen({
    super.key,
    required this.feedController,
    required this.authController,
    this.tagsController,
    this.uploadService,
    this.editingPost,
    this.openImagePickerOnStart = false,
    this.openVideoPickerOnStart = false,
  });

  static Future<bool?> open(
    BuildContext context, {
    required FeedController feedController,
    required AuthController authController,
    TagsController? tagsController,
    UploadService? uploadService,
    Post? editingPost,
    bool openImagePickerOnStart = false,
    bool openVideoPickerOnStart = false,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CreatePostScreen(
          feedController: feedController,
          authController: authController,
          tagsController: tagsController,
          uploadService: uploadService,
          editingPost: editingPost,
          openImagePickerOnStart: openImagePickerOnStart,
          openVideoPickerOnStart: openVideoPickerOnStart,
        ),
      ),
    );
  }

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final FormattedTextEditingController _contentController =
      FormattedTextEditingController();
  final FocusNode _contentFocusNode = FocusNode();
  final FocusNode _tagFocusNode = FocusNode();
  late final Listenable _composerFocusListenable =
      Listenable.merge([_contentFocusNode, _tagFocusNode]);
  final ImagePicker _picker = ImagePicker();
  late final UploadService _uploadService;
  late final TagsController _tagsController;
  late final bool _ownsTagsController;

  final ValueNotifier<List<DraftMediaItem>> _mediaItemsNotifier =
      ValueNotifier<List<DraftMediaItem>>(const []);
  final ValueNotifier<List<TagItem>> _selectedTagsNotifier =
      ValueNotifier<List<TagItem>>(const []);
  final ValueNotifier<PostVisibilityOption> _visibilityNotifier =
      ValueNotifier<PostVisibilityOption>(AppConstants.postVisibilities.first);
  final ValueNotifier<bool> _isSubmittingNotifier = ValueNotifier<bool>(false);
  bool _focusScheduled = false;
  VoidCallback? _routeStatusRemover;

  bool get _isEditing => widget.editingPost != null;
  int get _maxContentLength =>
      _isEditing ? AppConstants.maxArticleContentLength : AppConstants.maxPostContentLength;
  List<DraftMediaItem> get _mediaItems => _mediaItemsNotifier.value;
  List<TagItem> get _selectedTags => _selectedTagsNotifier.value;
  bool get _isSubmitting => _isSubmittingNotifier.value;

  @override
  void initState() {
    super.initState();
    _uploadService = widget.uploadService ??
        UploadServiceImpl(apiClient: widget.authController.apiClient);
    unawaited(
      _uploadService.fetchPolicy(authToken: widget.authController.authToken),
    );
    _ownsTagsController = widget.tagsController == null;
    _tagsController = widget.tagsController ??
        TagsController(
          repository: TagsRepositoryImpl(apiClient: widget.authController.apiClient),
          cacheStore: widget.feedController.cacheStore,
        );
    if (_tagsController.trendingTags.isEmpty && !_tagsController.isLoadingTrending) {
      _tagsController.loadTrending();
    }
    final edit = widget.editingPost;
    if (edit != null) {
      if (edit.contentDoc != null) {
        _contentController.loadDocument(edit.contentDoc!);
      } else {
        _contentController.loadHtml(edit.content);
      }
      _selectedTagsNotifier.value = List<TagItem>.unmodifiable(initialTagsForPost(edit));
      _mediaItemsNotifier.value = List<DraftMediaItem>.unmodifiable(
        edit.mediaUrls.take(AppConstants.maxPostMediaCount).map((u) => DraftMediaItem(source: u)),
      );
    } else if (widget.openImagePickerOnStart || widget.openVideoPickerOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.openImagePickerOnStart ? _pickFromGallery() : _pickVideo();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_focusScheduled || _isEditing || widget.openImagePickerOnStart || widget.openVideoPickerOnStart) {
      return;
    }
    _focusScheduled = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isSubmitting) _contentFocusNode.requestFocus();
      });
      return;
    }
    void onStatusChanged(AnimationStatus status) {
      if (status == AnimationStatus.completed) {
        anim.removeStatusListener(onStatusChanged);
        _routeStatusRemover = null;
        if (mounted && !_isSubmitting) {
          _contentFocusNode.requestFocus();
        }
      }
    }
    _routeStatusRemover = () => anim.removeStatusListener(onStatusChanged);
    anim.addStatusListener(onStatusChanged);
  }

  @override
  void dispose() {
    _routeStatusRemover?.call();
    _routeStatusRemover = null;
    _contentController.dispose();
    _contentFocusNode.dispose();
    _tagFocusNode.dispose();
    _mediaItemsNotifier.dispose();
    _selectedTagsNotifier.dispose();
    _visibilityNotifier.dispose();
    _isSubmittingNotifier.dispose();
    if (_ownsTagsController) _tagsController.dispose();
    super.dispose();
  }

  Future<void> _pickFromGallery() async {
    if (_mediaItems.length >= AppConstants.maxPostMediaCount) {
      _showSnack('Ko\'pi bilan ${AppConstants.maxPostMediaCount} ta rasm biriktirish mumkin');
      return;
    }
    try {
      final picked = await _picker.pickMultiImage(
        imageQuality: 85,
        limit: AppConstants.maxPostMediaCount - _mediaItems.length,
      );
      if (picked.isNotEmpty) await _stageSelectedFiles(picked);
    } catch (_) {
      _showSnack('Galereyadan rasm tanlashda xatolik yuz berdi');
    }
  }

  Future<void> _pickFromCamera() async {
    if (_mediaItems.length >= AppConstants.maxPostMediaCount) {
      _showSnack('Ko\'pi bilan ${AppConstants.maxPostMediaCount} ta rasm biriktirish mumkin');
      return;
    }
    try {
      final photo = await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      if (photo != null) await _stageSelectedFiles([photo]);
    } catch (_) {
      _showSnack('Kamerani ishga tushirishda xatolik yuz berdi');
    }
  }

  Future<void> _pickVideo() async {
    if (_mediaItems.length >= AppConstants.maxPostMediaCount) {
      _showSnack('Ko\'pi bilan ${AppConstants.maxPostMediaCount} ta fayl biriktirish mumkin');
      return;
    }
    try {
      final video = await _picker.pickVideo(source: ImageSource.gallery);
      if (video == null || !mounted) return;
      await _uploadService.validateVideo(
        video,
        authToken: widget.authController.authToken,
      );
      if (!mounted) return;
      _mediaItemsNotifier.value = [
        ..._mediaItems,
        DraftMediaItem(source: video.path, pendingFile: video, isVideo: true),
      ];
    } on UploadException catch (e) {
      _showSnack(e.message);
    } catch (_) {
      _showSnack('Video tanlashda xatolik yuz berdi');
    }
  }

  Future<void> _stageSelectedFiles(List<XFile> files) async {
    try {
      final added = <DraftMediaItem>[];
      for (final file in files) {
        if (_mediaItems.length + added.length >= AppConstants.maxPostMediaCount) break;
        await _uploadService.validateImage(
          file,
          authToken: widget.authController.authToken,
        );
        if (!mounted) return;
        added.add(DraftMediaItem(source: file.path, pendingFile: file));
      }
      if (added.isNotEmpty) {
        _mediaItemsNotifier.value = [..._mediaItems, ...added];
      }
    } on UploadException catch (e) {
      _showSnack(e.message);
    } catch (_) {
      _showSnack('Rasmni tanlashda xatolik yuz berdi');
    }
  }

  void _showSnack(String message, {Color? bg}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: bg == AppColors.success
                ? const TextStyle(
                    color: AppColors.onSuccess,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: bg,
        ),
      );
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    final content = _contentController.text.trim();
    final hasMedia = _mediaItems.isNotEmpty;
    if (_isEditing && content.isEmpty) {
      _showSnack('Post matni bo\'sh bo\'lishi mumkin emas');
      return;
    }
    if (!_isEditing && !hasMedia && content.length < 5) {
      _showSnack('Post matni kamida 5 ta belgidan iborat bo\'lishi kerak');
      return;
    }
    _contentFocusNode.unfocus();
    _tagFocusNode.unfocus();
    _isSubmittingNotifier.value = true;
    try {
      final doc = _contentController.toDocument();
      final serializedContent =
          _contentController.hasFormatting ? _contentController.toHtml() : content;
      await submitCreateOrEditPost(
        feedController: widget.feedController,
        authController: widget.authController,
        uploadService: _uploadService,
        editingPost: widget.editingPost,
        content: serializedContent,
        contentDoc: doc.blocks.isNotEmpty ? doc.toJson() : null,
        selectedTags: _selectedTags,
        mediaItems: _mediaItems,
      );
      await _tagsController.loadTrending(forceRefresh: true);
      if (mounted) {
        Navigator.of(context).pop(true);
        _showSnack(
          _isEditing ? 'Post yangilandi!' : 'Postingiz muvaffaqiyatli chop etildi!',
          bg: AppColors.success,
        );
      }
    } on UploadException catch (e) {
      _showSnack(e.message);
    } catch (e) {
      _showSnack(e.toString());
    } finally {
      if (mounted) _isSubmittingNotifier.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentUser = widget.authController.currentUser;

    return Scaffold(
      // Let KeyboardInsetPadding adjust only the bottom toolbar so Scaffold/AppBar
      // do not rebuild on every frame of the IME open/close animation.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () {
            _contentFocusNode.unfocus();
            _tagFocusNode.unfocus();
            Navigator.of(context).maybePop();
          },
          icon: const Icon(Icons.arrow_back_rounded, size: 22),
        ),
        titleSpacing: 4,
        title: Text(_isEditing ? 'Postni tahrirlash' : 'Post yaratish'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: _isSubmittingNotifier,
                builder: (context, isSubmitting, _) {
                  return CreatePostSubmitButton(
                    controller: _contentController,
                    mediaItemsListenable: _mediaItemsNotifier,
                    isEditing: _isEditing,
                    isSubmitting: isSubmitting,
                    onSubmit: _handleSubmit,
                  );
                },
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
                    children: [
                      const SizedBox(height: 8),
                      ValueListenableBuilder<PostVisibilityOption>(
                        valueListenable: _visibilityNotifier,
                        builder: (context, visibility, _) {
                          return CreatePostAuthorRow(
                            userName: currentUser.name,
                            userAvatarUrl: currentUser.avatarUrl,
                            userHandle: currentUser.handle,
                            selectedVisibility: visibility,
                            isDark: isDark,
                            onVisibilityChanged: (opt) =>
                                _visibilityNotifier.value = opt,
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        key: const ValueKey('create_post_content_field'),
                        controller: _contentController,
                        focusNode: _contentFocusNode,
                        maxLines: null,
                        minLines: 7,
                        maxLength: _maxContentLength,
                        cursorColor: AppColors.primary,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.5,
                          color: isDark
                              ? AppColors.textPrimaryDark
                              : AppColors.textPrimaryLight,
                        ),
                        decoration: InputDecoration(
                          hintText:
                              'Nima haqida ulashmoqchisiz? (fikrlar, yangiliklar, g\'oyalar...)',
                          hintStyle: TextStyle(
                            fontSize: 16,
                            color: isDark
                                ? AppColors.textMutedDark
                                : AppColors.textMutedLight,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          counterText: '',
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 12),
                          child: ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _contentController,
                            builder: (context, value, _) {
                              final count = value.text.length;
                              final atLimit = count >= _maxContentLength;
                              return Text(
                                '$count / $_maxContentLength',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: atLimit
                                      ? AppColors.danger
                                      : (isDark
                                          ? AppColors.textMutedDark
                                          : AppColors.textMutedLight),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      Divider(
                        color: AppColors.hairline(isDark),
                        height: AppSizes.borderHairline,
                        thickness: AppSizes.borderHairline,
                      ),
                      const SizedBox(height: 18),
                      ValueListenableBuilder<List<DraftMediaItem>>(
                        valueListenable: _mediaItemsNotifier,
                        builder: (context, mediaItems, _) {
                          return ValueListenableBuilder<bool>(
                            valueListenable: _isSubmittingNotifier,
                            builder: (context, isSubmitting, _) {
                              return CreatePostMediaSection(
                                mediaItems: mediaItems,
                                isSubmitting: isSubmitting,
                                isDark: isDark,
                                onPickGallery: _pickFromGallery,
                                onPickCamera: _pickFromCamera,
                                onPickVideo: _pickVideo,
                                onRemoveAt: (idx) {
                                  final next =
                                      List<DraftMediaItem>.from(mediaItems)
                                        ..removeAt(idx);
                                  _mediaItemsNotifier.value = next;
                                },
                              );
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                      ValueListenableBuilder<List<TagItem>>(
                        valueListenable: _selectedTagsNotifier,
                        builder: (context, selectedTags, _) {
                          return DynamicTagSelector(
                            controller: _tagsController,
                            selectedTags: selectedTags,
                            focusNode: _tagFocusNode,
                            onChanged: (next) =>
                                _selectedTagsNotifier.value = List.of(next),
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ],
            ),
          ),
          KeyboardInsetPadding(
            includeBottomSafeArea: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CreatePostFormatToolbar(
                  controller: _contentController,
                  isDark: isDark,
                  editorFocusNode: _contentFocusNode,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: _isSubmittingNotifier,
                  builder: (context, isSubmitting, _) {
                    return CreatePostBottomToolbar(
                      isDark: isDark,
                      isSubmitting: isSubmitting,
                      focusListenable: _composerFocusListenable,
                      hasFocusCheck: () =>
                          _contentFocusNode.hasFocus || _tagFocusNode.hasFocus,
                      onPickGallery: _pickFromGallery,
                      onPickCamera: _pickFromCamera,
                      onPickVideo: _pickVideo,
                      onAddCustomTopic: () => _tagFocusNode.requestFocus(),
                      onDismissKeyboard: () {
                        _contentFocusNode.unfocus();
                        _tagFocusNode.unfocus();
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
