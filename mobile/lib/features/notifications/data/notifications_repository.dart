import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../models/notification_item.dart';

abstract class NotificationsRepository {
  Future<List<NotificationItem>> getNotifications();
  Future<int> getUnreadCount();
  Future<void> markAllAsRead();
  Future<void> markAsRead(String id);
}

class NotificationsRepositoryImpl implements NotificationsRepository {
  final ApiClient _apiClient;

  NotificationsRepositoryImpl({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient();

  @override
  Future<List<NotificationItem>> getNotifications() async {
    try {
      final decoded = await _apiClient.get(ApiConstants.notificationsEndpoint);
      final data = decoded['data'];
      final List<dynamic> rawList;
      if (data is Map<String, dynamic>) {
        rawList = data['items'] as List<dynamic>? ?? const [];
      } else if (data is List<dynamic>) {
        rawList = data;
      } else {
        rawList = const [];
      }
      return rawList
          .whereType<Map<String, dynamic>>()
          .map(NotificationItem.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<int> getUnreadCount() async {
    try {
      final decoded = await _apiClient.get('${ApiConstants.notificationsEndpoint}/unread-count');
      final data = decoded['data'] as Map<String, dynamic>? ?? const {};
      return (data['unreadCount'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<void> markAllAsRead() async {
    await _apiClient.patch('${ApiConstants.notificationsEndpoint}/read', body: {});
  }

  @override
  Future<void> markAsRead(String id) async {
    await _apiClient.patch(
      '${ApiConstants.notificationsEndpoint}/read',
      body: {'notificationId': id},
    );
  }
}
