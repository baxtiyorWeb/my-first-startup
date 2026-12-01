import '../../../core/network/api_client.dart';
import '../models/call_session.dart';

abstract class CallsRepository {
  ApiClient? get apiClient;

  Future<CallCredentials> startCall(String conversationId, CallType type);
  Future<CallSession?> getActiveCall();
  Future<CallSession> getCall(String callId);
  Future<CallCredentials> acceptCall(String callId);
  Future<CallSession> rejectCall(String callId);
  Future<CallSession> cancelCall(String callId);
  Future<CallSession> endCall(String callId);
  Future<CallCredentials> refreshToken(String callId);
}

class CallsRepositoryImpl implements CallsRepository {
  @override
  final ApiClient apiClient;

  CallsRepositoryImpl({required this.apiClient});

  Map<String, dynamic> _data(Map<String, dynamic> response) =>
      (response['data'] as Map?)?.cast<String, dynamic>() ?? const {};

  @override
  Future<CallCredentials> startCall(
    String conversationId,
    CallType type,
  ) async {
    final response = await apiClient.post(
      '/calls',
      body: {'conversationId': conversationId, 'type': type.wire},
    );
    return CallCredentials.fromJson(_data(response));
  }

  @override
  Future<CallSession?> getActiveCall() async {
    final response = await apiClient.get('/calls/active');
    final call = _data(response)['call'];
    if (call is! Map) return null;
    return CallSession.fromJson(call.cast<String, dynamic>());
  }

  @override
  Future<CallSession> getCall(String callId) async {
    final response = await apiClient.get('/calls/$callId');
    return CallSession.fromJson(
      (_data(response)['call'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  @override
  Future<CallCredentials> acceptCall(String callId) async {
    final response = await apiClient.post('/calls/$callId/accept');
    return CallCredentials.fromJson(_data(response));
  }

  @override
  Future<CallSession> rejectCall(String callId) async {
    final response = await apiClient.post('/calls/$callId/reject');
    return CallSession.fromJson(
      (_data(response)['call'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  @override
  Future<CallSession> cancelCall(String callId) async {
    final response = await apiClient.post('/calls/$callId/cancel');
    return CallSession.fromJson(
      (_data(response)['call'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  @override
  Future<CallSession> endCall(String callId) async {
    final response = await apiClient.post('/calls/$callId/end');
    return CallSession.fromJson(
      (_data(response)['call'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }

  @override
  Future<CallCredentials> refreshToken(String callId) async {
    final response = await apiClient.post('/calls/$callId/token');
    return CallCredentials.fromJson(_data(response));
  }
}
