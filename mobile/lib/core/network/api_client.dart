import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import '../constants/api_constants.dart';

class ApiException implements Exception {
  final String message;
  final int statusCode;
  final String? code;

  const ApiException(this.message, {this.statusCode = 0, this.code});

  bool get isRetryableNetworkError =>
      statusCode == 0 ||
      statusCode == 408 ||
      statusCode == 429 ||
      statusCode >= 500;

  bool get isPermanentRejection =>
      statusCode == 400 ||
      statusCode == 403 ||
      statusCode == 404 ||
      statusCode == 422;

  @override
  String toString() => message;
}

bool isConnectivityFailure(Object error) {
  if (error is ApiException) return error.isRetryableNetworkError;
  return error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException ||
      error is HandshakeException;
}

/// Centralized authenticated HTTP client for all Geters mobile repositories.
class ApiClient {
  static const int _isolateDecodeThresholdBytes = 24 * 1024;

  final http.Client _client;
  final bool _ownsClient;
  final String baseUrl;
  String? authToken;
  void Function()? onUnauthorized;

  ApiClient({
    http.Client? client,
    this.baseUrl = ApiConstants.baseUrl,
    this.authToken,
    this.onUnauthorized,
  })  : _ownsClient = client == null,
        _client = client ?? http.Client();

  void setAuthToken(String? token) {
    authToken = token;
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Map<String, String> _buildHeaders([Map<String, String>? extra]) {
    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (authToken != null && authToken!.isNotEmpty)
        'Authorization': 'Bearer $authToken',
      ...?extra,
    };
  }

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$normalized');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      return uri.replace(queryParameters: queryParameters);
    }
    return uri;
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final usedToken = authToken;
    final response = await _client
        .get(_buildUri(path, queryParameters), headers: _buildHeaders(headers))
        .timeout(timeout);
    return _decodeResponse(response, usedToken: usedToken);
  }

  /// Fetches an un-enveloped response body (such as GDPR JSON export) while
  /// preserving auth headers, 401 session handling, and error decoding.
  Future<String> getRaw(
    String path, {
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final usedToken = authToken;
    final response = await _client
        .get(_buildUri(path, queryParameters), headers: _buildHeaders(headers))
        .timeout(timeout);
    if (response.statusCode == 401 &&
        usedToken != null &&
        usedToken.isNotEmpty &&
        usedToken == authToken) {
      onUnauthorized?.call();
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.body;
    }
    await _decodeResponse(response, usedToken: usedToken);
    throw ApiException(
      'Server xatoligi (HTTP ${response.statusCode})',
      statusCode: response.statusCode,
    );
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final usedToken = authToken;
    final response = await _client
        .post(
          _buildUri(path),
          headers: _buildHeaders(headers),
          body: body != null ? json.encode(body) : null,
        )
        .timeout(timeout);
    return _decodeResponse(response, usedToken: usedToken);
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final usedToken = authToken;
    final response = await _client
        .patch(
          _buildUri(path),
          headers: _buildHeaders(headers),
          body: body != null ? json.encode(body) : null,
        )
        .timeout(timeout);
    return _decodeResponse(response, usedToken: usedToken);
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final usedToken = authToken;
    final response = await _client
        .delete(_buildUri(path), headers: _buildHeaders(headers))
        .timeout(timeout);
    return _decodeResponse(response, usedToken: usedToken);
  }

  /// Sends a multipart request reusing the persistent HTTP client with an
  /// end-to-end timeout covering both headers and response body streaming.
  Future<http.Response> sendMultipart(
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (authToken != null &&
        authToken!.isNotEmpty &&
        !request.headers.containsKey('Authorization')) {
      request.headers['Authorization'] = 'Bearer $authToken';
    }
    return Future<http.Response>(() async {
      final streamed = await _client.send(request);
      return http.Response.fromStream(streamed);
    }).timeout(timeout);
  }

  Future<Map<String, dynamic>> _decodeResponse(
    http.Response response, {
    required String? usedToken,
  }) async {
    Map<String, dynamic>? decoded;
    final body = response.body;
    if (body.isNotEmpty) {
      try {
        final dynamic raw = body.length > _isolateDecodeThresholdBytes
            ? await Isolate.run(() => json.decode(body))
            : json.decode(body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      } catch (_) {
        // Non-JSON response
      }
    }

    if (response.statusCode == 401 &&
        usedToken != null &&
        usedToken.isNotEmpty &&
        usedToken == authToken) {
      onUnauthorized?.call();
    }

    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        decoded?['success'] == true) {
      return decoded!;
    }

    final errorObj = decoded?['error'];
    String? detailIssue;
    if (errorObj is Map &&
        errorObj['details'] is List &&
        (errorObj['details'] as List).isNotEmpty) {
      final firstDetail = (errorObj['details'] as List).first;
      if (firstDetail is Map && firstDetail['issue'] is String) {
        detailIssue = firstDetail['issue'] as String;
      }
    }
    final message = detailIssue ??
        (errorObj is Map
            ? errorObj['message']?.toString()
            : errorObj is String && errorObj.isNotEmpty
                ? errorObj
                : null) ??
        'Server xatoligi (HTTP ${response.statusCode})';
    final code = errorObj is Map ? errorObj['code']?.toString() : null;
    throw ApiException(message, statusCode: response.statusCode, code: code);
  }
}
