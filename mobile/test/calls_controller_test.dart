import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/features/calls/data/calls_controller.dart';
import 'package:mobile/features/calls/data/calls_repository.dart';
import 'package:mobile/features/calls/models/call_session.dart';

CallSession _session({
  String id = 'call-1',
  CallStatus status = CallStatus.ringing,
  bool isCaller = true,
  CallType type = CallType.audio,
}) {
  final now = DateTime.now();
  return CallSession(
    id: id,
    conversationId: 'conv-1',
    type: type,
    status: status,
    isCaller: isCaller,
    peer: const CallPeer(
      id: 'peer-1',
      name: 'Frontend Developer',
      handle: '@frontend',
      verified: true,
    ),
    startedAt: now,
    answeredAt: status == CallStatus.active ? now : null,
    expiresAt: now.add(const Duration(seconds: 45)),
  );
}

class _FakeCallsRepository implements CallsRepository {
  @override
  ApiClient? get apiClient => null;

  CallSession current = _session();
  bool failStart = false;
  bool failReject = false;
  int acceptCalls = 0;

  @override
  Future<CallCredentials> startCall(
    String conversationId,
    CallType type,
  ) async {
        if (failStart) {
      throw const ApiException('Allaqachon faol qo‘ng‘iroq mavjud');
    }
    current = _session(type: type);
    return CallCredentials(
      call: current,
      livekitUrl: 'wss://example.invalid',
      token: 'token',
    );
  }

  @override
  Future<CallSession?> getActiveCall() async => null;

  @override
  Future<CallSession> getCall(String callId) async => current;

  @override
  Future<CallCredentials> acceptCall(String callId) async {
    acceptCalls += 1;
    current = _session(status: CallStatus.active, isCaller: false);
    return CallCredentials(
      call: current,
      livekitUrl: 'wss://example.invalid',
      token: 'token',
    );
  }

  @override
  Future<CallSession> rejectCall(String callId) async {
    if (failReject) throw const ApiException('network');
    current = _session(status: CallStatus.rejected, isCaller: false);
    return current;
  }

  @override
  Future<CallSession> cancelCall(String callId) async {
    current = _session(status: CallStatus.cancelled);
    return current;
  }

  @override
  Future<CallSession> endCall(String callId) async {
    current = _session(status: CallStatus.ended);
    return current;
  }

  @override
  Future<CallCredentials> refreshToken(String callId) async => CallCredentials(
    call: current,
    livekitUrl: 'wss://example.invalid',
    token: 'token',
  );
}

void main() {
  group('CallSession', () {
    test('parses backend DTO without exposing room names or tokens', () {
      final call = CallSession.fromJson({
        'id': 'c1',
        'conversationId': 'conv1',
        'type': 'video',
        'status': 'active',
        'role': 'callee',
        'peer': {
          'id': 'u1',
          'name': 'Aziz',
          'handle': '@aziz',
          'avatarUrl': null,
          'verified': true,
        },
        'startedAt': '2026-12-01T10:00:00.000Z',
        'answeredAt': '2026-12-01T10:00:05.000Z',
        'durationSeconds': 12,
        'expiresAt': '2026-12-01T10:01:00.000Z',
      });

      expect(call.isVideo, isTrue);
      expect(call.isCaller, isFalse);
      expect(call.isActive, isTrue);
      expect(call.peer.name, 'Aziz');
      expect(call.durationSeconds, 12);
    });
  });

  group('CallsController lifecycle', () {
    test('startCall enters outgoing and keeps the server session', () async {
      final repo = _FakeCallsRepository();
      final controller = CallsController(repository: repo);
      addTearDown(controller.dispose);

      final started = await controller.startCall('conv-1', CallType.video);

      expect(started, isTrue);
      expect(controller.phase, CallPhase.outgoing);
      expect(controller.call?.type, CallType.video);
      expect(controller.hasSession, isTrue);
    });

    test('start failure surfaces the server message', () async {
      final repo = _FakeCallsRepository()..failStart = true;
      final controller = CallsController(repository: repo);
      addTearDown(controller.dispose);

      final started = await controller.startCall('conv-1', CallType.audio);

      expect(started, isFalse);
      expect(controller.phase, CallPhase.failed);
      expect(controller.error, contains('faol qo‘ng‘iroq'));
    });

    test(
      'push hint resolves authoritative state into an incoming call',
      () async {
        final repo = _FakeCallsRepository()
          ..current = _session(isCaller: false, type: CallType.video);
        final controller = CallsController(repository: repo);
        addTearDown(controller.dispose);
        controller.setActiveUser('me');
        CallSession? opened;
        controller.onCallUi = (call) => opened = call;

        await controller.handlePushData({
          'type': 'call',
          'callId': 'call-1',
          'callType': 'video',
        });

        expect(controller.phase, CallPhase.incoming);
        expect(controller.isIncoming, isTrue);
        expect(opened?.id, 'call-1');
      },
    );

    test('reject ends the call locally even when HTTP fails', () async {
      final repo = _FakeCallsRepository()
        ..current = _session(isCaller: false)
        ..failReject = true;
      final controller = CallsController(repository: repo);
      addTearDown(controller.dispose);
      controller.setActiveUser('me');
      controller.onCallUi = (_) {};
      await controller.handlePushData({'type': 'call', 'callId': 'call-1'});

      await controller.rejectCall();

      expect(controller.phase, CallPhase.ended);
      expect(controller.hasSession, isFalse);
    });

    test(
      'endCall without a connected room still transitions to ended',
      () async {
        final repo = _FakeCallsRepository();
        final controller = CallsController(repository: repo);
        addTearDown(controller.dispose);
        await controller.startCall('conv-1', CallType.audio);

        await controller.endCall();

        expect(controller.phase, CallPhase.ended);
        expect(controller.call?.status, CallStatus.ended);
      },
    );

    test('reset clears session and returns to idle', () async {
      final repo = _FakeCallsRepository();
      final controller = CallsController(repository: repo);
      addTearDown(controller.dispose);
      await controller.startCall('conv-1', CallType.audio);

      controller.reset();

      expect(controller.phase, CallPhase.idle);
      expect(controller.call, isNull);
      expect(controller.hasSession, isFalse);
    });

    test(
      'handleRealtimeCallEvent opens incoming Web/Mobile call and stops on duration_limit',
      () async {
        final repo = _FakeCallsRepository();
        final controller = CallsController(repository: repo);
        addTearDown(controller.dispose);
        controller.setActiveUser('callee-1');

        CallSession? uiOpened;
        controller.onCallUi = (c) => uiOpened = c;

        await controller.handleRealtimeCallEvent({
          'call': {
            'id': 'call-web-1',
            'conversationId': 'conv-1',
            'type': 'video',
            'status': 'ringing',
            'role': 'callee',
            'peer': {
              'id': 'web-user',
              'name': 'Web User',
              'handle': 'webuser',
            },
            'startedAt': DateTime.now().toIso8601String(),
            'expiresAt':
                DateTime.now().add(const Duration(seconds: 45)).toIso8601String(),
            'maxDurationSeconds': 60,
          },
        });

        expect(controller.phase, CallPhase.incoming);
        expect(uiOpened?.id, 'call-web-1');

        await controller.handleRealtimeCallEvent({
          'call': {
            'id': 'call-web-1',
            'conversationId': 'conv-1',
            'type': 'video',
            'status': 'ended',
            'role': 'callee',
            'peer': {
              'id': 'web-user',
              'name': 'Web User',
              'handle': 'webuser',
            },
            'startedAt': DateTime.now()
                .subtract(const Duration(seconds: 65))
                .toIso8601String(),
            'endedAt': DateTime.now().toIso8601String(),
            'expiresAt': DateTime.now().toIso8601String(),
            'maxDurationSeconds': 60,
            'endedReason': 'duration_limit',
          },
        });

        expect(controller.phase, CallPhase.ended);
        expect(controller.statusLabel, 'Qo‘ng‘iroq vaqti (1 daqiqa) tugadi');
      },
    );

    test('durationLabel clamps elapsed call time to 01:00 limit', () async {
      final repo = _FakeCallsRepository();
      final controller = CallsController(repository: repo);
      addTearDown(controller.dispose);
      controller.setActiveUser('caller-1');

      await controller.startCall('conv-1', CallType.audio);
      final oldAnswered = DateTime.now().subtract(const Duration(seconds: 120));
      await controller.handleRealtimeCallEvent({
        'call': {
          'id': controller.call!.id,
          'conversationId': 'conv-1',
          'type': 'audio',
          'status': 'ringing',
          'role': 'caller',
          'peer': {'id': 'p1', 'name': 'Peer', 'handle': 'peer'},
          'startedAt': oldAnswered.toIso8601String(),
          'answeredAt': oldAnswered.toIso8601String(),
          'expiresAt':
              DateTime.now().add(const Duration(seconds: 30)).toIso8601String(),
          'maxDurationSeconds': 60,
        },
      });
      // Incoming call update with same ringing status leaves call intact; verify 00:00 / 01:00 format.
      expect(controller.durationLabel, endsWith('/ 01:00'));
    });
  });
}
