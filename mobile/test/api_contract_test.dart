import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/network/upload_service.dart';
import 'package:mobile/features/feed/models/post.dart';
import 'package:mobile/features/messages/models/conversation.dart';

void main() {
  group('Post.fromJson', () {
    test('maps the backend category field onto the topic filter', () {
      final post = Post.fromJson(const {
        'id': 'p1',
        'content': 'Salom dunyo',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'category': 'dasturlash',
        'tags': ['flutter'],
      });

      expect(post.topic, 'dasturlash');
      expect(post.tags, ['flutter']);
    });

    test('keeps a legacy cached topic when category is absent', () {
      final post = Post.fromJson(const {
        'id': 'p2',
        'content': 'Eski kesh',
        'topic': 'ai',
      });

      expect(post.topic, 'ai');
    });

    test('reads interaction and short-video flags from the API payload', () {
      final post = Post.fromJson(const {
        'id': 'p3',
        'content': 'Video',
        'videoUrl': 'https://cdn.example/v.mp4',
        'videoDurationSeconds': 42,
        'isShort': true,
        'isLiked': true,
        'isSaved': true,
        'likesCount': 7,
        'author': {
          'id': 'u1',
          'name': 'Sardor',
          'handle': '@sardor',
          'role': 'Dev',
          'isFollowing': true,
        },
      });

      expect(post.isShort, isTrue);
      expect(post.isLiked, isTrue);
      expect(post.isSaved, isTrue);
      expect(post.likesCount, 7);
      expect(post.author.isFollowing, isTrue);
    });
  });

  group('Conversation.fromJson', () {
    test('maps ConversationDTO including last message and unread count', () {
      final conv = Conversation.fromJson(const {
        'id': 'c1',
        'peerUser': {
          'id': 'u2',
          'name': 'Madina',
          'handle': '@madina',
          'role': 'Designer',
          'verified': true,
          'isOnline': true,
        },
        'lastMessage': {
          'id': 'm1',
          'content': 'Salom!',
          'senderId': 'u2',
          'createdAt': '2026-02-01T10:00:00.000Z',
          'isFromMe': false,
        },
        'unreadCount': 3,
        'updatedAt': '2026-02-01T10:00:00.000Z',
      });

      expect(conv.id, 'c1');
      expect(conv.peer.name, 'Madina');
      expect(conv.peer.handle, '@madina');
      expect(conv.peer.verified, isTrue);
      expect(conv.lastMessageText, 'Salom!');
      expect(conv.unreadCount, 3);
      expect(conv.isOnline, isTrue);
      expect(conv.lastMessageAt.toUtc().year, 2026);
    });

    test('handles a brand new conversation with no last message', () {
      final conv = Conversation.fromJson(const {
        'id': 'c2',
        'peerUser': {'id': 'u3', 'name': 'Aziz', 'handle': '@aziz'},
        'lastMessage': null,
        'unreadCount': 0,
        'updatedAt': '2026-02-02T09:30:00.000Z',
      });

      expect(conv.lastMessageText, '');
      expect(conv.unreadCount, 0);
      expect(conv.peer.verified, isFalse);
    });
  });

  group('DirectMessage.fromJson', () {
    test('maps content to text and keeps the server timestamp', () {
      final msg = DirectMessage.fromJson(const {
        'id': 'm9',
        'conversationId': 'c1',
        'senderId': 'u2',
        'content': 'Xabar matni',
        'createdAt': '2026-03-01T08:15:00.000Z',
      });

      expect(msg.id, 'm9');
      expect(msg.text, 'Xabar matni');
      expect(msg.senderId, 'u2');
      expect(msg.createdAt.toUtc().month, 3);
    });
  });

  group('UploadPolicy.fromJson', () {
    test('parses 60 MB cap for standard accounts', () {
      final policy = UploadPolicy.fromJson(const {
        'tier': 'standard',
        'isUnlimited': false,
        'maxFileSizeBytes': 62914560,
        'maxFileSizeLabel': '60 MB',
        'directVideoThresholdBytes': 4194304,
        'supportsDirectVideoUpload': true,
      });

      expect(policy.tier, 'standard');
      expect(policy.isUnlimited, isFalse);
      expect(policy.maxFileSizeBytes, 60 * 1024 * 1024);
      expect(policy.maxFileSizeLabel, '60 MB');
      expect(policy.directVideoThresholdBytes, 4 * 1024 * 1024);
      expect(policy.supportsDirectVideoUpload, isTrue);
    });

    test('parses unlimited quota with null maxFileSizeBytes for VIP emails', () {
      final policy = UploadPolicy.fromJson(const {
        'tier': 'unlimited',
        'isUnlimited': true,
        'maxFileSizeBytes': null,
        'maxFileSizeLabel': 'Cheksiz',
        'directVideoThresholdBytes': 4194304,
        'supportsDirectVideoUpload': true,
      });

      expect(policy.tier, 'unlimited');
      expect(policy.isUnlimited, isTrue);
      expect(policy.maxFileSizeBytes, isNull);
      expect(policy.maxFileSizeLabel, 'Cheksiz');
      expect(policy.supportsDirectVideoUpload, isTrue);
    });
  });

  group('UploadServiceImpl.validateVideo policy resolution', () {
    test('allows >60MB video without explicit policy when server returns unlimited', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/upload/policy')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'tier': 'unlimited',
                'isUnlimited': true,
                'maxFileSizeBytes': null,
                'maxFileSizeLabel': 'Cheksiz',
                'directVideoThresholdBytes': 4194304,
                'supportsDirectVideoUpload': true,
              },
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });
      final apiClient = ApiClient(
        client: mockHttp,
        baseUrl: 'https://example.test/api',
        authToken: 'vip-token',
      );
      final service = UploadServiceImpl(apiClient: apiClient);
      final bigVideo = _FakeSizedXFile('big.mp4', 150 * 1024 * 1024);

      final validated = await service.validateVideo(bigVideo);

      expect(validated.size, 150 * 1024 * 1024);
      expect(validated.mimeType, 'video/mp4');
    });

    test('rejects >60MB video when server returns standard 60 MB policy', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/upload/policy')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'tier': 'standard',
                'isUnlimited': false,
                'maxFileSizeBytes': 62914560,
                'maxFileSizeLabel': '60 MB',
                'directVideoThresholdBytes': 4194304,
                'supportsDirectVideoUpload': true,
              },
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });
      final apiClient = ApiClient(
        client: mockHttp,
        baseUrl: 'https://example.test/api',
        authToken: 'std-token',
      );
      final service = UploadServiceImpl(apiClient: apiClient);
      final bigVideo = _FakeSizedXFile('big.mp4', 150 * 1024 * 1024);

      await expectLater(
        service.validateVideo(bigVideo),
        throwsA(
          isA<UploadException>().having(
            (e) => e.message,
            'message',
            contains('60 MB'),
          ),
        ),
      );
    });
  });
}

class _FakeSizedXFile extends XFile {
  final int _size;
  _FakeSizedXFile(super.path, this._size);

  @override
  Future<int> length() async => _size;
}
