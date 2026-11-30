import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../feed/models/post.dart';
import '../models/user_profile.dart';

class PublicProfilePayload {
  final UserProfile profile;
  final bool isFollowing;
  final List<Post> posts;
  final List<Post> discussions;

  const PublicProfilePayload({
    required this.profile,
    required this.isFollowing,
    required this.posts,
    required this.discussions,
  });
}

class ProfileRepository {
  final ApiClient _apiClient;

  ProfileRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  Future<PublicProfilePayload> getProfileByHandle(String rawHandle) async {
    final cleanHandle = rawHandle.replaceFirst('@', '').trim();
    final encoded = Uri.encodeComponent(cleanHandle);
    final decoded = await _apiClient.get('${ApiConstants.usersEndpoint}/$encoded');
    final data = decoded['data'] as Map<String, dynamic>? ?? const {};

    final rawPosts = data['posts'] as List<dynamic>? ?? const [];
    final rawDiscussions = data['discussions'] as List<dynamic>? ?? const [];

    return PublicProfilePayload(
      profile: UserProfile.fromJson(data),
      isFollowing: data['isFollowing'] as bool? ?? false,
      posts: rawPosts
          .whereType<Map<String, dynamic>>()
          .map(Post.fromJson)
          .toList(growable: false),
      discussions: rawDiscussions
          .whereType<Map<String, dynamic>>()
          .map(Post.fromJson)
          .toList(growable: false),
    );
  }

  Future<void> blockUser(String userId) async {
    await _apiClient.post(
      ApiConstants.settingsBlocksEndpoint,
      body: {'userId': userId},
    );
  }
}
