enum CallType {
  audio,
  video;

  static CallType parse(String? raw) =>
      raw == 'video' ? CallType.video : CallType.audio;

  String get wire => name;
}

enum CallStatus {
  ringing,
  active,
  ended,
  rejected,
  cancelled,
  missed,
  failed;

  static CallStatus parse(String? raw) {
    return CallStatus.values.firstWhere(
      (s) => s.name == raw,
      orElse: () => CallStatus.failed,
    );
  }
}

class CallPeer {
  final String id;
  final String name;
  final String handle;
  final String? avatarUrl;
  final bool verified;

  const CallPeer({
    required this.id,
    required this.name,
    required this.handle,
    this.avatarUrl,
    this.verified = false,
  });

  factory CallPeer.fromJson(Map<String, dynamic> json) => CallPeer(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Geters foydalanuvchisi',
    handle: json['handle']?.toString() ?? '',
    avatarUrl: json['avatarUrl']?.toString(),
    verified: json['verified'] == true,
  );

  String get formattedHandle {
    if (handle.isEmpty) return '';
    return handle.startsWith('@') ? handle : '@$handle';
  }
}

class CallSession {
  final String id;
  final String conversationId;
  final CallType type;
  final CallStatus status;
  final bool isCaller;
  final CallPeer peer;
  final DateTime startedAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;
  final int durationSeconds;
  final int maxDurationSeconds;
  final DateTime expiresAt;
  final String? endedReason;

  const CallSession({
    required this.id,
    required this.conversationId,
    required this.type,
    required this.status,
    required this.isCaller,
    required this.peer,
    required this.startedAt,
    required this.expiresAt,
    this.answeredAt,
    this.endedAt,
    this.durationSeconds = 0,
    this.maxDurationSeconds = 60,
    this.endedReason,
  });

  factory CallSession.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(Object? value) {
      if (value is! String || value.isEmpty) return null;
      return DateTime.tryParse(value)?.toLocal();
    }

    return CallSession(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      type: CallType.parse(json['type']?.toString()),
      status: CallStatus.parse(json['status']?.toString()),
      isCaller: json['role']?.toString() != 'callee',
      peer: CallPeer.fromJson(
        (json['peer'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      startedAt: parseDate(json['startedAt']) ?? DateTime.now(),
      answeredAt: parseDate(json['answeredAt']),
      endedAt: parseDate(json['endedAt']),
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      maxDurationSeconds:
          ((json['maxDurationSeconds'] as num?)?.toInt() ?? 60).clamp(1, 60),
      expiresAt:
          parseDate(json['expiresAt']) ??
          DateTime.now().add(const Duration(seconds: 45)),
      endedReason: json['endedReason']?.toString(),
    );
  }

  bool get isVideo => type == CallType.video;
  bool get isRinging => status == CallStatus.ringing;
  bool get isActive => status == CallStatus.active;
  bool get isTerminal =>
      status == CallStatus.ended ||
      status == CallStatus.rejected ||
      status == CallStatus.cancelled ||
      status == CallStatus.missed ||
      status == CallStatus.failed;
}

class CallCredentials {
  final CallSession call;
  final String livekitUrl;
  final String token;

  const CallCredentials({
    required this.call,
    required this.livekitUrl,
    required this.token,
  });

  factory CallCredentials.fromJson(Map<String, dynamic> json) =>
      CallCredentials(
        call: CallSession.fromJson(
          (json['call'] as Map?)?.cast<String, dynamic>() ?? const {},
        ),
        livekitUrl: json['livekitUrl']?.toString() ?? '',
        token: json['token']?.toString() ?? '',
      );
}
