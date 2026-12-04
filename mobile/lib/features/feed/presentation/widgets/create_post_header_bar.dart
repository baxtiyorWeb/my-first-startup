import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/network/upload_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/liquid_glass.dart';
import '../../../auth/data/auth_controller.dart';
import '../../../tags/models/tag_item.dart';
import '../../data/feed_controller.dart';
import '../../models/post.dart';
import 'create_post_media_section.dart';

List<TagItem> initialTagsForPost(Post post) {
  if (post.tagItems.isNotEmpty) {
    return post.tagItems.take(AppConstants.maxPostTags).toList();
  }
  final raw = post.tags.isNotEmpty
      ? post.tags
      : (post.topic != null && post.topic!.trim().isNotEmpty
          ? [post.topic!.trim()]
          : const <String>[]);
  final result = <TagItem>[];
  for (final item in raw.take(AppConstants.maxPostTags)) {
    final clean = item.replaceFirst('#', '').trim();
    if (clean.isEmpty) continue;
    result.add(
      TagItem(
        id: '',
        name: clean,
        slug: clean.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      ),
    );
  }
  return result;
}

class CreatePostAuthorRow extends StatelessWidget {
  final String userName;
  final String? userAvatarUrl;
  final String userHandle;
  final PostVisibilityOption selectedVisibility;
  final bool isDark;
  final ValueChanged<PostVisibilityOption> onVisibilityChanged;

  const CreatePostAuthorRow({
    super.key,
    required this.userName,
    required this.userAvatarUrl,
    required this.userHandle,
    required this.selectedVisibility,
    required this.isDark,
    required this.onVisibilityChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppAvatar(name: userName, imageUrl: userAvatarUrl, size: 38),
        const SizedBox(width: 10),
        Text(
          userHandle,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color:
                isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
          ),
        ),
        const SizedBox(width: 10),
        LiquidGlassDropdown<PostVisibilityOption>(
          selectedValue: selectedVisibility,
          onSelected: onVisibilityChanged,
          options: AppConstants.postVisibilities
              .map(
                (opt) => LiquidGlassMenuOption<PostVisibilityOption>(
                  value: opt,
                  label: opt.label,
                  icon: opt.icon,
                ),
              )
              .toList(),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.inputSurface(isDark),
              borderRadius: BorderRadius.circular(AppTheme.radiusFull),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selectedVisibility.icon,
                  size: 14,
                  color: isDark
                      ? AppColors.textSecondaryDark
                      : AppColors.textSecondaryLight,
                ),
                const SizedBox(width: 5),
                Text(
                  selectedVisibility.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textPrimaryLight,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color:
                      isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> submitCreateOrEditPost({
  required FeedController feedController,
  required AuthController authController,
  required UploadService uploadService,
  required Post? editingPost,
  required String content,
  Map<String, dynamic>? contentDoc,
  required List<TagItem> selectedTags,
  required List<DraftMediaItem> mediaItems,
}) async {
  final tagNames = selectedTags.map((t) => t.name).where((n) => n.isNotEmpty).toList();
  final tagIds = selectedTags.map((t) => t.id).where((id) => id.isNotEmpty).toList();
  final token = authController.authToken;

  final uploadedImageSlots = List<String?>.filled(mediaItems.length, null);
  String? uploadedVideoUrl;
  int? uploadedVideoDurationSeconds;

  final uploadTasks = <Future<void>>[];
  for (var i = 0; i < mediaItems.length; i++) {
    final item = mediaItems[i];
    if (item.pendingFile != null) {
      if (item.isVideo) {
        uploadTasks.add(
          uploadService
              .uploadVideo(
                item.pendingFile!,
                folder: 'shorts',
                authToken: token,
              )
              .then((res) {
                uploadedVideoUrl ??= res.url;
                uploadedVideoDurationSeconds ??= res.durationSeconds;
              }),
        );
      } else {
        uploadTasks.add(
          uploadService
              .uploadImage(
                item.pendingFile!,
                folder: 'posts',
                authToken: token,
              )
              .then((res) {
                uploadedImageSlots[i] = res.url;
              }),
        );
      }
    } else {
      uploadedImageSlots[i] = item.source;
    }
  }
  if (uploadTasks.isNotEmpty) {
    await Future.wait(uploadTasks);
  }
  final uploadedImageUrls =
      uploadedImageSlots.whereType<String>().toList(growable: false);

  final resolvedContent = (contentDoc != null)
      ? content
      : ((editingPost != null ||
              content.contains('##') ||
              content.contains('**') ||
              content.contains('*') ||
              content.contains('> ') ||
              content.contains('• ') ||
              content.contains('`') ||
              content.contains('['))
          ? ContentUtils.markdownToHtml(content)
          : content);

  if (editingPost != null) {
    await feedController.updatePost(
      editingPost.id,
      title: editingPost.title,
      content: resolvedContent,
      contentDoc: contentDoc,
      tags: tagNames,
      tagIds: tagIds,
      mediaUrls: uploadedImageUrls,
    );
    return;
  }

  await feedController.createPost(
    author: authController.currentAuthor,
    content: resolvedContent,
    contentDoc: contentDoc,
    postType: 'thought',
    contentKind: uploadedVideoUrl != null ? 'video' : 'thought',
    topic: tagNames.isNotEmpty ? tagNames.first : null,
    videoUrl: uploadedVideoUrl,
    videoDurationSeconds: uploadedVideoDurationSeconds,
    mediaUrls: uploadedImageUrls,
    tags: tagNames,
    tagIds: tagIds,
  );
}

class CreatePostSubmitButton extends StatefulWidget {
  final TextEditingController controller;
  final ValueListenable<List<DraftMediaItem>>? mediaItemsListenable;
  final bool isEditing;
  final bool isSubmitting;
  final VoidCallback onSubmit;

  const CreatePostSubmitButton({
    super.key,
    required this.controller,
    this.mediaItemsListenable,
    required this.isEditing,
    required this.isSubmitting,
    required this.onSubmit,
  });

  @override
  State<CreatePostSubmitButton> createState() => _CreatePostSubmitButtonState();
}

class _CreatePostSubmitButtonState extends State<CreatePostSubmitButton> {
  late bool _isReady;

  bool _computeReady() {
    final hasMedia = (widget.mediaItemsListenable?.value.isNotEmpty ?? false);
    if (widget.isEditing) {
      return widget.controller.text.trim().isNotEmpty;
    }
    return hasMedia || widget.controller.text.trim().length >= 5;
  }

  void _onStateChanged() {
    final next = _computeReady();
    if (next != _isReady) {
      setState(() => _isReady = next);
    }
  }

  @override
  void initState() {
    super.initState();
    _isReady = _computeReady();
    widget.controller.addListener(_onStateChanged);
    widget.mediaItemsListenable?.addListener(_onStateChanged);
  }

  @override
  void didUpdateWidget(covariant CreatePostSubmitButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.mediaItemsListenable != widget.mediaItemsListenable) {
      oldWidget.controller.removeListener(_onStateChanged);
      oldWidget.mediaItemsListenable?.removeListener(_onStateChanged);
      _isReady = _computeReady();
      widget.controller.addListener(_onStateChanged);
      widget.mediaItemsListenable?.addListener(_onStateChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStateChanged);
    widget.mediaItemsListenable?.removeListener(_onStateChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = _isReady || widget.isSubmitting;
    final baseColor = isDark ? AppColors.primary : AppColors.primaryActive;
    final tint = active ? baseColor : baseColor.withAlpha(155);
    const fg = Colors.white;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
    );

    return Material(
      color: tint,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.isSubmitting ? null : widget.onSubmit,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.isSubmitting)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              else ...[
                Icon(
                  widget.isEditing ? Icons.check_rounded : Icons.send_outlined,
                  size: 15,
                  color: fg,
                ),
                const SizedBox(width: 6),
                Text(
                  widget.isEditing ? 'Saqlash' : 'Chop etish',
                  style: const TextStyle(
                    color: fg,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
