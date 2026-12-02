import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../../core/network/api_client.dart';
import '../models/call_session.dart';
import 'calls_repository.dart';

enum CallPhase {
  idle,
  outgoing,
  incoming,
  connecting,
  active,
  reconnecting,
  ended,
  failed,
}

/// Owns exactly one 1:1 LiveKit session at a time.
///
/// The backend is the single source of truth for call state; this controller
/// only mirrors it. Media tokens are requested on demand and never persisted.
class CallsController extends ChangeNotifier {
  static const Duration _pollInterval = Duration(seconds: 2);
  static const Duration _connectTimeout = Duration(seconds: 22);

  final CallsRepository? repository;

  CallSession? _call;
  CallPhase _phase = CallPhase.idle;
  String? _error;
  String? _activeUserId;

  Room? _room;
  bool _muted = false;
  bool _cameraEnabled = false;
  bool _speakerOn = false;
  bool _frontCamera = true;
  bool _ending = false;
  bool _expirySyncInFlight = false;
  bool _disposed = false;

  Timer? _pollTimer;
  Timer? _durationTimer;
  Timer? _connectTimeoutTimer;
  DateTime? _connectedAt;
  int _connectAttempts = 0;

  /// Set by the app so an incoming call can open the native-style call screen.
  void Function(CallSession call)? onCallUi;

  CallsController({this.repository});

  CallSession? get call => _call;
  CallPhase get phase => _phase;
  String? get error => _error;
  Room? get room => _room;
  bool get isMuted => _muted;
  bool get isCameraEnabled => _cameraEnabled;
  bool get isSpeakerOn => _speakerOn;
  bool get hasSession =>
      _call != null && _phase != CallPhase.idle && _phase != CallPhase.ended;
  bool get isTerminalPhase =>
      _phase == CallPhase.ended || _phase == CallPhase.failed;

  bool get isIncoming => _phase == CallPhase.incoming;
  bool get isActiveCall =>
      _phase == CallPhase.active || _phase == CallPhase.reconnecting;

  VideoTrack? get remoteVideoTrack {
    final room = _room;
    if (room == null) return null;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (!publication.muted && track is VideoTrack) return track;
      }
    }
    return null;
  }

  VideoTrack? get localVideoTrack {
    final participant = _room?.localParticipant;
    if (participant == null) return null;
    for (final publication in participant.videoTrackPublications) {
      final track = publication.track;
      if (!publication.muted && track is VideoTrack) return track;
    }
    return null;
  }

  String get durationLabel {
    final call = _call;
    final limit = (call?.maxDurationSeconds ?? 60).clamp(1, 60);
    final limitMin = (limit ~/ 60).toString().padLeft(2, '0');
    final limitSec = (limit % 60).toString().padLeft(2, '0');
    final base = call?.answeredAt ?? _connectedAt;
    if (base == null) return '00:00 / $limitMin:$limitSec';
    final seconds = DateTime.now().difference(base).inSeconds.clamp(0, limit);
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final rest = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$rest / $limitMin:$limitSec';
  }

  String get statusLabel {
    switch (_phase) {
      case CallPhase.idle:
        return '';
      case CallPhase.outgoing:
        return 'Qo‘ng‘iroq qilinmoqda...';
      case CallPhase.incoming:
        return _call?.isVideo == true
            ? 'Kiruvchi video qo‘ng‘iroq'
            : 'Kiruvchi audio qo‘ng‘iroq';
      case CallPhase.connecting:
        return 'Ulanmoqda...';
      case CallPhase.active:
        return durationLabel;
      case CallPhase.reconnecting:
        return 'Qayta ulanmoqda...';
      case CallPhase.ended:
        return _endedLabel;
      case CallPhase.failed:
        return _error ?? 'Qo‘ng‘iroq amalga oshmadi';
    }
  }

  String get _endedLabel {
    if (_call?.endedReason == 'duration_limit') {
      return 'Qo‘ng‘iroq vaqti (1 daqiqa) tugadi';
    }
    switch (_call?.status) {
      case CallStatus.rejected:
        return _call?.isCaller == true
            ? 'Qo‘ng‘iroq rad etildi'
            : 'Qo‘ng‘iroq rad etildi';
      case CallStatus.cancelled:
        return 'Qo‘ng‘iroq bekor qilindi';
      case CallStatus.missed:
        return 'Javob berilmadi';
      case CallStatus.failed:
        return _error ?? 'Qo‘ng‘iroq amalga oshmadi';
      default:
        return 'Qo‘ng‘iroq yakunlandi';
    }
  }

  void setActiveUser(String? userId) {
    if (_activeUserId == userId) return;
    _activeUserId = userId;
    if (userId == null) reset();
  }

  /// Reconciles authoritative server state after login, resume or a push tap.
  Future<void> resumeActiveCall() async {
    if (_activeUserId == null || _phase != CallPhase.idle) return;
    final repo = repository;
    if (repo == null) return;

    try {
      final call = await repo.getActiveCall();
      if (call == null) return;
      if (call.isRinging && !call.isCaller) {
        _showIncoming(call);
      } else if (call.isRinging) {
        _call = call;
        _phase = CallPhase.outgoing;
        _startPolling();
        _notify();
        onCallUi?.call(call);
      } else if (call.isActive) {
        _call = call;
        _phase = CallPhase.connecting;
        _notify();
        onCallUi?.call(call);
        final credentials = await repo.refreshToken(call.id);
        await _connect(credentials);
      }
    } catch (_) {
      // Resume is best effort; a stale push must not disturb the app.
    }
  }

  /// Handles SSE `call:update` events emitted by `/api/messages/stream` so
  /// Web <-> Mobile and Mobile <-> Mobile calls react without polling delay.
  Future<void> handleRealtimeCallEvent(Map<String, dynamic> data) async {
    if (_activeUserId == null || _disposed) return;
    final rawCall = data['call'];
    if (rawCall is! Map) return;
    final incoming = CallSession.fromJson(rawCall.cast<String, dynamic>());
    if (incoming.id.isEmpty) return;

    if (incoming.isTerminal) {
      if (_call?.id == incoming.id) {
        _stopPolling();
        _stopDuration();
        _cancelConnectTimeout();
        _call = incoming;
        _phase = CallPhase.ended;
        await _disposeRoom();
        _notify();
      }
      return;
    }

    if (incoming.isRinging && !incoming.isCaller) {
      if (!hasSession) {
        _showIncoming(incoming);
      } else if (_call?.id == incoming.id) {
        _call = incoming;
        _notify();
      }
      return;
    }

    if (incoming.isActive && incoming.isCaller) {
      if (_call?.id == incoming.id && _phase == CallPhase.outgoing) {
        final repo = repository;
        if (repo == null) return;
        _stopPolling();
        _call = incoming;
        _phase = CallPhase.connecting;
        _notify();
        try {
          final credentials = await repo.refreshToken(incoming.id);
          await _connect(credentials);
        } catch (error) {
          _phase = CallPhase.failed;
          _error = _message(error);
          _notify();
        }
      }
      return;
    }

    if (incoming.isActive && !incoming.isCaller) {
      if (_call?.id == incoming.id && _phase == CallPhase.incoming) {
        _stopPolling();
        _call = incoming;
        _phase = CallPhase.ended;
        _notify();
      }
    }
  }

  /// Handles only the opaque identifiers from a call push. The payload is a
  /// hint: the server remains the authority for whether this call is joinable.
  Future<void> handlePushData(Map<String, dynamic> data) async {
    if (_activeUserId == null) return;
    final isCall =
        data['type']?.toString() == 'call' ||
        data['event']?.toString() == 'incoming_call';
    if (!isCall) return;

    final callId = data['callId']?.toString();
    final repo = repository;
    if (callId == null || callId.isEmpty || repo == null) return;

    if (hasSession && _call?.id == callId) return;

    try {
      final call = await repo.getCall(callId);
      if (call.isTerminal) return;
      if (call.isRinging && !call.isCaller) {
        _showIncoming(call);
      } else if (call.isActive) {
        _call = call;
        _phase = CallPhase.connecting;
        _notify();
        onCallUi?.call(call);
        final credentials = await repo.refreshToken(call.id);
        await _connect(credentials);
      }
    } catch (_) {
      // Invalid, expired or already-answered invitations are ignored.
    }
  }

  void _showIncoming(CallSession call) {
    if (hasSession && _call?.id != call.id) return;
    _call = call;
    _phase = CallPhase.incoming;
    _error = null;
    _startPolling();
    _notify();
    onCallUi?.call(call);
  }

  Future<bool> startCall(String conversationId, CallType type) async {
    final repo = repository;
    if (repo == null) return false;
    if (hasSession) {
      _error = 'Allaqachon faol qo‘ng‘iroq bor';
      _notify();
      return false;
    }

    _ending = false;
    _call = null;
    _phase = CallPhase.outgoing;
    _error = null;
    _notify();

    try {
      final credentials = await repo.startCall(conversationId, type);
      _call = credentials.call;
      _phase = CallPhase.outgoing;
      _startPolling();
      _notify();
      return true;
    } catch (error) {
      _phase = CallPhase.failed;
      _error = _message(error);
      _notify();
      return false;
    }
  }

  Future<void> acceptCall() async {
    final repo = repository;
    final call = _call;
    if (repo == null || call == null || _phase != CallPhase.incoming) return;

    _stopPolling();
    _phase = CallPhase.connecting;
    _error = null;
    _notify();

    try {
      final credentials = await repo.acceptCall(call.id);
      _call = credentials.call;
      await _connect(credentials);
    } catch (error) {
      _phase = CallPhase.failed;
      _error = _message(error);
      _notify();
    }
  }

  Future<void> rejectCall() async {
    final repo = repository;
    final call = _call;
    if (repo == null || call == null) return;

    _stopPolling();
    try {
      _call = await repo.rejectCall(call.id);
    } catch (_) {
      // Local teardown must still happen if the network drops mid-action.
    }
    await _finishLocal(CallStatus.rejected);
  }

  Future<void> cancelCall() async {
    final repo = repository;
    final call = _call;
    if (repo == null || call == null) return;

    _stopPolling();
    try {
      _call = call.isActive
          ? await repo.endCall(call.id)
          : await repo.cancelCall(call.id);
    } catch (_) {
      // Ignore; teardown below is authoritative for this device.
    }
    await _finishLocal(CallStatus.cancelled);
  }

  Future<void> endCall() async {
    final repo = repository;
    final call = _call;
    _ending = true;
    _stopPolling();
    _stopDuration();

    if (repo != null && call != null && !call.isTerminal) {
      try {
        _call = await repo.endCall(call.id);
      } catch (_) {
        // Already-ended calls are reconciled on next resume.
      }
    }

    try {
      await AudioManager.instance.setSpeakerOutputPreferred(false);
    } catch (_) {}
    await _disposeRoom();
    _call = _call ?? call;
    _phase = CallPhase.ended;
    _notify();
  }

  Future<void> _finishLocal(CallStatus status) async {
    await _disposeRoom();
    _phase = CallPhase.ended;
    _notify();
    if (_call != null && _call!.status != status) {
      // Keep the terminal status visible even if the HTTP action failed.
      _phase = CallPhase.ended;
    }
  }

  Future<void> toggleMute() async {
    final participant = _room?.localParticipant;
    if (participant == null) return;
    final next = !_muted;
    try {
      await participant.setMicrophoneEnabled(!next);
      _muted = next;
    } catch (error) {
      _error = _message(error);
    }
    _notify();
  }

  Future<void> toggleCamera() async {
    final participant = _room?.localParticipant;
    if (participant == null) return;
    final next = !_cameraEnabled;
    try {
      await participant.setCameraEnabled(
        next,
        cameraCaptureOptions: _cameraOptions(),
      );
      _cameraEnabled = next;
    } catch (error) {
      _error = _message(error);
    }
    _notify();
  }

  Future<void> switchCamera() async {
    final participant = _room?.localParticipant;
    if (participant == null || !_cameraEnabled) return;
    _frontCamera = !_frontCamera;
    try {
      // Restarting the track is the portable front/back switch across Android
      // and iOS; LiveKit keeps the same publication slot.
      await participant.setCameraEnabled(false);
      await participant.setCameraEnabled(
        true,
        cameraCaptureOptions: _cameraOptions(),
      );
    } catch (error) {
      _error = _message(error);
    }
    _notify();
  }

  Future<void> toggleSpeaker() async {
    final next = !_speakerOn;
    try {
      await AudioManager.instance.setSpeakerOutputPreferred(next);
      _speakerOn = next;
    } catch (error) {
      _error = _message(error);
    }
    _notify();
  }

  CameraCaptureOptions _cameraOptions() => CameraCaptureOptions(
    cameraPosition: _frontCamera ? CameraPosition.front : CameraPosition.back,
    maxFrameRate: 24,
    params: VideoParametersPresets.h720_169,
  );

  Future<void> _connect(CallCredentials credentials) async {
    if (credentials.livekitUrl.isEmpty || credentials.token.isEmpty) {
      _phase = CallPhase.failed;
      _error = 'Media tokeni olinmadi';
      _notify();
      return;
    }

    _phase = CallPhase.connecting;
    _error = null;
    _notify();
    _startConnectTimeout();

    for (_connectAttempts = 1; _connectAttempts <= 2; _connectAttempts++) {
      try {
        await _disposeRoom();
        final room = Room(
          roomOptions: RoomOptions(
            adaptiveStream: true,
            dynacast: true,
            defaultCameraCaptureOptions: _cameraOptions(),
            defaultAudioCaptureOptions: const AudioCaptureOptions(
              echoCancellation: true,
              noiseSuppression: true,
              autoGainControl: true,
            ),
          ),
        );
        _room = room;
        room.addListener(_onRoomChanged);

        await room.connect(credentials.livekitUrl, credentials.token);
        await room.localParticipant?.setMicrophoneEnabled(true);
        _muted = false;

        if (credentials.call.isVideo) {
          try {
            await room.localParticipant?.setCameraEnabled(
              true,
              cameraCaptureOptions: _cameraOptions(),
            );
            _cameraEnabled = true;
          } catch (error) {
            // A camera failure must not drop a working audio call.
            _cameraEnabled = false;
            _error = 'Kamera ochilmadi';
            if (kDebugMode) debugPrint('[call] camera failed: $error');
          }
        }

        _speakerOn = credentials.call.isVideo;
        try {
          await AudioManager.instance.setSpeakerOutputPreferred(_speakerOn);
        } catch (_) {}

        _connectedAt = DateTime.now();
        _phase = room.connectionState == ConnectionState.connected
            ? CallPhase.active
            : CallPhase.connecting;
        _cancelConnectTimeout();
        _startDuration();
        _notify();
        return;
      } catch (error) {
        if (_connectAttempts >= 2) {
          _phase = CallPhase.failed;
          _error = 'Media serverga ulanib bo‘lmadi';
          _cancelConnectTimeout();
          await _disposeRoom();
          _notify();
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }
  }

  void _onRoomChanged() {
    if (_disposed) return;
    final room = _room;
    if (room == null) return;

    switch (room.connectionState) {
      case ConnectionState.reconnecting:
        if (_phase == CallPhase.active) {
          _phase = CallPhase.reconnecting;
          _notify();
        }
        break;
      case ConnectionState.connected:
        if (_phase != CallPhase.active) {
          _phase = CallPhase.active;
          _connectedAt ??= DateTime.now();
          _startDuration();
        }
        _notify();
        break;
      case ConnectionState.disconnected:
        if (!_ending &&
            (_phase == CallPhase.active || _phase == CallPhase.reconnecting)) {
          _phase = CallPhase.failed;
          _error = 'Aloqa uzildi. Qayta qo‘ng‘iroq qiling.';
          _stopDuration();
          _notify();
        }
        break;
      case ConnectionState.connecting:
        break;
    }
  }

  void _startPolling() {
    _stopPolling();
    _pollTimer = Timer.periodic(_pollInterval, (_) => _poll());
  }

  Future<void> _poll() async {
    final repo = repository;
    final call = _call;
    if (repo == null || call == null) return;
    if (_phase != CallPhase.outgoing && _phase != CallPhase.incoming) {
      _stopPolling();
      return;
    }

    try {
      final latest = await repo.getCall(call.id);
      _call = latest;

      if (latest.isTerminal) {
        _stopPolling();
        _phase = CallPhase.ended;
        await _disposeRoom();
        _notify();
        return;
      }

      if (latest.isActive && latest.isCaller) {
        _stopPolling();
        _phase = CallPhase.connecting;
        _notify();
        final credentials = await repo.refreshToken(latest.id);
        await _connect(credentials);
        return;
      }

      if (latest.isActive && !latest.isCaller) {
        // Answered on another device; this device must not publish a duplicate.
        _stopPolling();
        _phase = CallPhase.ended;
        _notify();
        return;
      }

      _notify();
    } catch (_) {
      // Transient polling failures are expected; the next tick retries.
    }
  }

  void _startDuration() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final call = _call;
      if (_phase == CallPhase.active) {
        if (call != null && DateTime.now().isAfter(call.expiresAt)) {
          unawaited(_syncExpiredCall(call.id));
        }
        _notify();
      }
    });
  }

  Future<void> _syncExpiredCall(String callId) async {
    final repo = repository;
    if (repo == null || _expirySyncInFlight || _disposed) return;
    _expirySyncInFlight = true;
    try {
      final latest = await repo.getCall(callId);
      if (_call?.id != callId || _disposed) return;
      _call = latest;
      if (latest.isTerminal) {
        _stopPolling();
        _stopDuration();
        _cancelConnectTimeout();
        _phase = CallPhase.ended;
        await _disposeRoom();
        _notify();
      } else if (DateTime.now().difference(latest.expiresAt).inSeconds >= 2) {
        await repo.endCall(callId);
      }
    } catch (_) {
      // Transient failures will retry on next tick or SSE update.
    } finally {
      _expirySyncInFlight = false;
    }
  }

  void _stopDuration() {
    _durationTimer?.cancel();
    _durationTimer = null;
  }

  void _startConnectTimeout() {
    _cancelConnectTimeout();
    _connectTimeoutTimer = Timer(_connectTimeout, () {
      if (_phase == CallPhase.connecting) {
        _phase = CallPhase.failed;
        _error = 'Ulanish vaqti tugadi';
        _notify();
      }
    });
  }

  void _cancelConnectTimeout() {
    _connectTimeoutTimer?.cancel();
    _connectTimeoutTimer = null;
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _disposeRoom() async {
    final room = _room;
    _room = null;
    if (room == null) return;
    room.removeListener(_onRoomChanged);
    try {
      await room.disconnect();
    } catch (_) {}
    try {
      await room.dispose();
    } catch (_) {}
    _cameraEnabled = false;
    _muted = false;
  }

  Future<void> dismiss() async {
    if (_room != null) await _disposeRoom();
    _call = null;
    _phase = CallPhase.idle;
    _error = null;
    _ending = false;
    _expirySyncInFlight = false;
    _connectedAt = null;
    _stopPolling();
    _stopDuration();
    _cancelConnectTimeout();
    _notify();
  }

  void reset() {
    _ending = true;
    _expirySyncInFlight = false;
    _stopPolling();
    _stopDuration();
    _cancelConnectTimeout();
    unawaited(_disposeRoom());
    _call = null;
    _phase = CallPhase.idle;
    _error = null;
    _muted = false;
    _cameraEnabled = false;
    _speakerOn = false;
    _connectedAt = null;
    _notify();
  }

  String _message(Object error) {
    if (error is ApiException) return error.message;
    return 'Qo‘ng‘iroq xatosi. Qayta urinib ko‘ring.';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopPolling();
    _stopDuration();
    _cancelConnectTimeout();
    unawaited(_disposeRoom());
    super.dispose();
  }
}
