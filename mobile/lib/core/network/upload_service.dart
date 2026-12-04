import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import '../constants/api_constants.dart';
import 'api_client.dart';

class UploadException implements Exception {
  final String message;
  const UploadException(this.message);

  @override
  String toString() => message;
}

class UploadResult {
  final String url;
  final String? path;
  final String fileName;
  final int size;
  final String mimeType;
  final String mediaType;
  final int? durationSeconds;
  final bool isShort;

  const UploadResult({
    required this.url,
    this.path,
    required this.fileName,
    required this.size,
    required this.mimeType,
    this.mediaType = 'image',
    this.durationSeconds,
    this.isShort = false,
  });
}

class UploadPolicy {
  static const int standardMaxBytes = 60 * 1024 * 1024; // 60 MB

  final String tier;
  final bool isUnlimited;
  final int? maxFileSizeBytes;
  final String maxFileSizeLabel;
  final int directVideoThresholdBytes;
  final bool supportsDirectVideoUpload;

  const UploadPolicy({
    this.tier = 'standard',
    this.isUnlimited = false,
    this.maxFileSizeBytes = standardMaxBytes,
    this.maxFileSizeLabel = '60 MB',
    this.directVideoThresholdBytes = 4 * 1024 * 1024,
    this.supportsDirectVideoUpload = false,
  });

  const UploadPolicy.standard() : this();

  factory UploadPolicy.fromJson(Map<String, dynamic> json) {
    final isUnlimited = json['isUnlimited'] == true;
    final rawMax = json['maxFileSizeBytes'];
    final parsedMax = rawMax is num ? rawMax.toInt() : null;
    final rawThresh = json['directVideoThresholdBytes'];
    return UploadPolicy(
      tier: json['tier']?.toString() ?? (isUnlimited ? 'unlimited' : 'standard'),
      isUnlimited: isUnlimited,
      maxFileSizeBytes: isUnlimited ? null : (parsedMax ?? standardMaxBytes),
      maxFileSizeLabel:
          json['maxFileSizeLabel']?.toString() ??
          (isUnlimited ? 'Cheksiz' : '60 MB'),
      directVideoThresholdBytes:
          rawThresh is num ? rawThresh.toInt() : 4 * 1024 * 1024,
      supportsDirectVideoUpload: json['supportsDirectVideoUpload'] == true,
    );
  }
}

class ValidatedMediaFile {
  final int size;
  final String mimeType;
  const ValidatedMediaFile({required this.size, required this.mimeType});
}

abstract class UploadService {
  Future<UploadPolicy> fetchPolicy({String? authToken});
  Future<ValidatedMediaFile> validateImage(
    XFile file, {
    UploadPolicy? policy,
    String? authToken,
  });
  Future<ValidatedMediaFile> validateVideo(
    XFile file, {
    UploadPolicy? policy,
    String? authToken,
  });
  Future<UploadResult> uploadImage(
    XFile file, {
    String folder = 'posts',
    String? authToken,
  });
  Future<UploadResult> uploadVideo(
    XFile file, {
    String folder = 'shorts',
    String? authToken,
  });
}

class UploadServiceImpl implements UploadService {
  static const int maxImageSizeBytes = UploadPolicy.standardMaxBytes; // 60 MB
  static const int maxVideoSizeBytes = UploadPolicy.standardMaxBytes; // 60 MB
  static const int _tusChunkSizeBytes = 5 * 1024 * 1024; // 5 MB chunks (O(1) RAM)

  static const Set<String> allowedImageMimes = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
  };
  static const Set<String> allowedVideoMimes = {
    'video/mp4',
    'video/quicktime',
    'video/webm',
  };

  final String _baseUrl;
  final ApiClient? _apiClient;
  final http.Client? _sharedClient;

  UploadPolicy? _cachedPolicy;
  DateTime? _cachedPolicyAt;
  String? _cachedPolicyToken;

  UploadServiceImpl({
    String baseUrl = ApiConstants.baseUrl,
    ApiClient? apiClient,
  }) : _baseUrl = apiClient?.baseUrl ?? baseUrl,
       _apiClient = apiClient,
       _sharedClient = apiClient == null ? http.Client() : null;

  void close() {
    _sharedClient?.close();
  }

  @override
  Future<UploadPolicy> fetchPolicy({String? authToken}) async {
    final effectiveToken = authToken ?? _apiClient?.authToken ?? '';
    final now = DateTime.now();
    if (_cachedPolicy != null &&
        _cachedPolicyAt != null &&
        _cachedPolicyToken == effectiveToken &&
        now.difference(_cachedPolicyAt!).inSeconds < 60) {
      return _cachedPolicy!;
    }

    try {
      Map<String, dynamic>? decoded;
      if (_apiClient != null) {
        decoded = await _apiClient.get(
          ApiConstants.uploadPolicyEndpoint,
          headers: (authToken != null && authToken.isNotEmpty)
              ? {'Authorization': 'Bearer $authToken'}
              : null,
        );
      } else {
        final uri = Uri.parse('$_baseUrl${ApiConstants.uploadPolicyEndpoint}');
        final res = await _sharedClient!
            .get(
              uri,
              headers: {
                'Accept': 'application/json',
                if (effectiveToken.isNotEmpty)
                  'Authorization': 'Bearer $effectiveToken',
              },
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final parsed = json.decode(res.body);
          if (parsed is Map<String, dynamic>) decoded = parsed;
        }
      }

      if (decoded?['success'] == true && decoded?['data'] is Map) {
        final policy = UploadPolicy.fromJson(
          (decoded!['data'] as Map).cast<String, dynamic>(),
        );
        _cachedPolicy = policy;
        _cachedPolicyAt = now;
        _cachedPolicyToken = effectiveToken;
        return policy;
      }
    } catch (_) {
      // Fallback to 60MB standard policy when offline or unreachable.
    }
    return const UploadPolicy.standard();
  }

  void _enforcePolicySize(int size, UploadPolicy policy) {
    if (size <= 0) {
      throw const UploadException('Bo‘sh faylni yuklab bo‘lmaydi');
    }
    if (policy.isUnlimited) return;
    final cap = policy.maxFileSizeBytes ?? UploadPolicy.standardMaxBytes;
    if (size > cap) {
      throw UploadException(
        'Fayl hajmi ${policy.maxFileSizeLabel} dan oshmasligi kerak',
      );
    }
  }

  Duration _scaledTimeoutForBytes(int sizeBytes, {int minimumSeconds = 60}) {
    final seconds = (sizeBytes ~/ (100 * 1024)).clamp(minimumSeconds, 600);
    return Duration(seconds: seconds);
  }

  @override
  Future<ValidatedMediaFile> validateImage(
    XFile file, {
    UploadPolicy? policy,
    String? authToken,
  }) async {
    final size = await file.length();
    final effectivePolicy = policy ?? await fetchPolicy(authToken: authToken);
    _enforcePolicySize(size, effectivePolicy);

    String mimeType = lookupMimeType(file.path) ?? 'image/jpeg';
    if (mimeType == 'image/jpg') mimeType = 'image/jpeg';

    if (!allowedImageMimes.contains(mimeType)) {
      throw const UploadException(
        'Faqat JPEG, PNG, WebP yoki GIF formatdagi rasmlar qabul qilinadi',
      );
    }

    return ValidatedMediaFile(size: size, mimeType: mimeType);
  }

  @override
  Future<ValidatedMediaFile> validateVideo(
    XFile file, {
    UploadPolicy? policy,
    String? authToken,
  }) async {
    final size = await file.length();
    final effectivePolicy = policy ?? await fetchPolicy(authToken: authToken);
    _enforcePolicySize(size, effectivePolicy);

    final mimeType = lookupMimeType(file.path) ?? 'video/mp4';
    if (!allowedVideoMimes.contains(mimeType)) {
      throw const UploadException(
        'Faqat MP4, MOV yoki WebM formatdagi videolar qabul qilinadi',
      );
    }

    return ValidatedMediaFile(size: size, mimeType: mimeType);
  }

  @override
  Future<UploadResult> uploadImage(
    XFile file, {
    String folder = 'posts',
    String? authToken,
  }) async {
    final policy = await fetchPolicy(authToken: authToken);
    final validated = await validateImage(file, policy: policy);
    return _uploadMultipart(
      file: file,
      validated: validated,
      folder: folder,
      authToken: authToken,
      timeout: _scaledTimeoutForBytes(validated.size, minimumSeconds: 30),
    );
  }

  @override
  Future<UploadResult> uploadVideo(
    XFile file, {
    String folder = 'shorts',
    String? authToken,
  }) async {
    final policy = await fetchPolicy(authToken: authToken);
    final validated = await validateVideo(file, policy: policy);

    if (validated.size > policy.directVideoThresholdBytes &&
        policy.supportsDirectVideoUpload) {
      final tusResult = await _tryDirectBunnyTusUpload(
        filePath: file.path,
        fileName: file.name.isNotEmpty
            ? file.name
            : file.path.split(Platform.pathSeparator).last,
        validated: validated,
        folder: folder,
        authToken: authToken,
      );
      if (tusResult != null) return tusResult;
    }

    return _uploadMultipart(
      file: file,
      validated: validated,
      folder: folder,
      authToken: authToken,
      timeout: _scaledTimeoutForBytes(validated.size, minimumSeconds: 90),
    );
  }

  /// Uploads any file (image, video, audio, or document) respecting the user's
  /// live quota (60 MB standard / unlimited VIP) and using TUS for large videos.
  Future<UploadResult> uploadRawFile(
    File file, {
    String folder = 'uploads',
    String? authToken,
  }) async {
    if (!await file.exists()) {
      throw const UploadException('Tanlangan fayl topilmadi');
    }
    final size = await file.length();
    final policy = await fetchPolicy(authToken: authToken);
    _enforcePolicySize(size, policy);

    final mimeType = lookupMimeType(file.path) ?? 'application/octet-stream';
    final fileName = file.path.split(Platform.pathSeparator).last;
    final validated = ValidatedMediaFile(size: size, mimeType: mimeType);

    if (allowedVideoMimes.contains(mimeType) &&
        size > policy.directVideoThresholdBytes &&
        policy.supportsDirectVideoUpload) {
      final tusResult = await _tryDirectBunnyTusUpload(
        filePath: file.path,
        fileName: fileName,
        validated: validated,
        folder: folder,
        authToken: authToken,
      );
      if (tusResult != null) return tusResult;
    }

    return _uploadMultipart(
      file: XFile(file.path, name: fileName, mimeType: mimeType),
      validated: validated,
      folder: folder,
      authToken: authToken,
      timeout: _scaledTimeoutForBytes(size, minimumSeconds: 60),
    );
  }

  Future<Map<String, dynamic>?> _postJson(
    String path,
    Map<String, dynamic> body, {
    String? authToken,
  }) async {
    if (_apiClient != null) {
      return _apiClient.post(
        path,
        body: body,
        headers: (authToken != null && authToken.isNotEmpty)
            ? {'Authorization': 'Bearer $authToken'}
            : null,
        timeout: const Duration(seconds: 20),
      );
    }

    final uri = Uri.parse('$_baseUrl$path');
    final res = await _sharedClient!
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            if (authToken != null && authToken.isNotEmpty)
              'Authorization': 'Bearer $authToken',
          },
          body: json.encode(body),
        )
        .timeout(const Duration(seconds: 20));
    final decoded = json.decode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return decoded is Map<String, dynamic> ? decoded : null;
    }
    final dynamic errPayload = decoded is Map ? decoded['error'] : null;
    final errMsg = errPayload is Map
        ? errPayload['message']?.toString()
        : errPayload?.toString();
    throw UploadException(
      errMsg ?? 'Yuklash ruxsatini olishda xatolik (${res.statusCode})',
    );
  }

  Future<UploadResult?> _tryDirectBunnyTusUpload({
    required String filePath,
    required String fileName,
    required ValidatedMediaFile validated,
    required String folder,
    String? authToken,
  }) async {
    final durationSeconds = await _probeMp4DurationSeconds(filePath);
    RandomAccessFile? raf;
    final directClient = http.Client();
    try {
      final presignJson = await _postJson(
        ApiConstants.uploadPresignEndpoint,
        {
          'fileName': fileName,
          'mimeType': validated.mimeType,
          'fileSizeBytes': validated.size,
          'folder': folder,
          if (durationSeconds != null && durationSeconds > 0)
            'durationSeconds': durationSeconds,
        },
        authToken: authToken,
      );
      final presignData = presignJson?['data'] as Map<String, dynamic>?;
      if (presignData?['strategy'] != 'bunny_tus') return null;

      final tusEndpoint = presignData!['tusEndpoint']?.toString() ?? '';
      final videoId = presignData['videoId']?.toString() ?? '';
      final rawHeaders = (presignData['headers'] as Map?)?.cast<String, dynamic>();
      if (tusEndpoint.isEmpty || videoId.isEmpty || rawHeaders == null) {
        return null;
      }

      final tusHeaders = rawHeaders.map(
        (key, value) => MapEntry(key, value.toString()),
      );
      final encodedName = base64.encode(utf8.encode(fileName));
      final encodedType = base64.encode(utf8.encode(validated.mimeType));

      final createRes = await directClient
          .post(
            Uri.parse(tusEndpoint),
            headers: {
              ...tusHeaders,
              'Tus-Resumable': '1.0.0',
              'Upload-Length': '${validated.size}',
              'Upload-Metadata':
                  'filename $encodedName,filetype $encodedType',
            },
          )
          .timeout(const Duration(seconds: 20));

      if (createRes.statusCode < 200 || createRes.statusCode >= 300) {
        return null;
      }

      final location = createRes.headers['location'] ?? createRes.headers['Location'];
      final uploadUri = (location != null && location.isNotEmpty)
          ? Uri.parse(tusEndpoint).resolve(location)
          : Uri.parse(tusEndpoint);

      int offset = int.tryParse(createRes.headers['upload-offset'] ?? '0') ?? 0;
      raf = await File(filePath).open(mode: FileMode.read);

      while (offset < validated.size) {
        await raf.setPosition(offset);
        final chunkSize = (validated.size - offset).clamp(1, _tusChunkSizeBytes);
        final bytes = await raf.read(chunkSize);
        if (bytes.isEmpty) break;

        int? nextOffset;
        Object? lastError;
        for (var attempt = 1; attempt <= 3; attempt++) {
          try {
            final patchRes = await directClient
                .patch(
                  uploadUri,
                  headers: {
                    ...tusHeaders,
                    'Tus-Resumable': '1.0.0',
                    'Upload-Offset': '$offset',
                    'Content-Type': 'application/offset+octet-stream',
                  },
                  body: bytes,
                )
                .timeout(const Duration(seconds: 60));

            if (patchRes.statusCode >= 200 && patchRes.statusCode < 300) {
              nextOffset =
                  int.tryParse(patchRes.headers['upload-offset'] ?? '') ??
                  (offset + bytes.length);
              break;
            }
            lastError = UploadException(
              'TUS chunk xatoligi (${patchRes.statusCode})',
            );
          } catch (e) {
            lastError = e;
          }
          if (attempt < 3) {
            await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
          }
        }

        if (nextOffset == null) {
          throw lastError ?? const UploadException('Video bo‘lagini yuklab bo‘lmadi');
        }
        offset = nextOffset > offset ? nextOffset : offset + bytes.length;
      }

      final completeJson = await _postJson(
        ApiConstants.uploadCompleteEndpoint,
        {
          'videoId': videoId,
          'fileName': fileName,
          'mimeType': validated.mimeType,
          'fileSizeBytes': validated.size,
          'folder': presignData['folder']?.toString() ?? folder,
          if (durationSeconds != null && durationSeconds > 0)
            'durationSeconds': durationSeconds,
        },
        authToken: authToken,
      );
      final data = completeJson?['data'] as Map<String, dynamic>?;
      if (data == null || data['url'] == null) {
        throw const UploadException('Videoni yakunlab bo‘lmadi');
      }
      return UploadResult(
        url: data['url'] as String,
        path: data['path'] as String?,
        fileName: (data['fileName'] as String?) ?? fileName,
        size: (data['size'] as num?)?.toInt() ?? validated.size,
        mimeType: (data['mimeType'] as String?) ?? validated.mimeType,
        mediaType: (data['mediaType'] as String?) ?? 'video',
        durationSeconds: (data['durationSeconds'] as num?)?.toInt(),
        isShort: (data['isShort'] as bool?) ?? false,
      );
    } on UploadException {
      rethrow;
    } on ApiException catch (e) {
      if (e.statusCode >= 400 && e.statusCode < 500) {
        throw UploadException(e.message);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      await raf?.close();
      directClient.close();
    }
  }

  Future<UploadResult> _uploadMultipart({
    required XFile file,
    required ValidatedMediaFile validated,
    required String folder,
    String? authToken,
    required Duration timeout,
  }) async {
    final fileName = file.name.isNotEmpty
        ? file.name
        : file.path.split(Platform.pathSeparator).last;

    try {
      final uri = Uri.parse('$_baseUrl${ApiConstants.uploadEndpoint}');
      final request = http.MultipartRequest('POST', uri);

      if (authToken != null && authToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $authToken';
      }

      request.fields['folder'] = folder;
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path,
          filename: fileName,
          contentType: MediaType.parse(validated.mimeType),
        ),
      );

      final http.Response response;
      if (_apiClient != null) {
        response = await _apiClient.sendMultipart(request, timeout: timeout);
      } else {
        response = await Future<http.Response>(() async {
          final streamed = await _sharedClient!.send(request);
          return http.Response.fromStream(streamed);
        }).timeout(timeout);
      }
      final decoded = json.decode(response.body) as Map<String, dynamic>?;

      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded?['success'] == true &&
          decoded?['data'] != null) {
        final data = decoded!['data'] as Map<String, dynamic>;
        return UploadResult(
          url: data['url'] as String,
          path: data['path'] as String?,
          fileName: (data['fileName'] as String?) ?? fileName,
          size: (data['size'] as int?) ?? validated.size,
          mimeType: (data['mimeType'] as String?) ?? validated.mimeType,
          mediaType: (data['mediaType'] as String?) ?? 'image',
          durationSeconds: data['durationSeconds'] as int?,
          isShort: (data['isShort'] as bool?) ?? false,
        );
      }

      final errMsg = decoded?['error']?['message']?.toString() ??
          'Fayl yuklashda server xatoligi (${response.statusCode})';
      throw UploadException(errMsg);
    } on UploadException {
      rethrow;
    } catch (_) {
      throw const UploadException(
        'Serverga fayl yuklashda xatolik yuz berdi. Internet aloqasini tekshiring.',
      );
    }
  }

  /// Extracts integer video duration in seconds from an MP4/MOV `mvhd` atom
  /// using bounded head/tail file slices (O(1) RAM even on multi-GB videos).
  static Future<int?> _probeMp4DurationSeconds(String filePath) async {
    RandomAccessFile? raf;
    try {
      const int sliceBytes = 2 * 1024 * 1024;
      final file = File(filePath);
      if (!await file.exists()) return null;
      final totalLen = await file.length();
      if (totalLen < 32) return null;

      raf = await file.open(mode: FileMode.read);
      final headLen = totalLen < sliceBytes ? totalLen : sliceBytes;
      final head = await raf.read(headLen);
      final headDur = _scanMp4BytesDuration(head);
      if (headDur != null && headDur > 0) return headDur;

      if (totalLen > sliceBytes) {
        final tailStart = totalLen - sliceBytes;
        await raf.setPosition(tailStart);
        final tail = await raf.read(sliceBytes);
        final tailDur = _scanMp4BytesDuration(tail);
        if (tailDur != null && tailDur > 0) return tailDur;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      await raf?.close();
    }
  }

  static int? _scanMp4BytesDuration(Uint8List bytes) {
    if (bytes.length < 32) return null;
    final view = ByteData.sublistView(bytes);
    const maxDepth = 12;
    const maxBoxes = 4000;
    var scannedBoxes = 0;

    int? scanBox(int start, int end, int depth) {
      if (depth > maxDepth || scannedBoxes >= maxBoxes) return null;
      var offset = start;
      while (offset + 8 <= end) {
        if (++scannedBoxes > maxBoxes) return null;
        var size = view.getUint32(offset, Endian.big);
        final type = ascii.decode(
          bytes.sublist(offset + 4, offset + 8),
          allowInvalid: true,
        );
        var headerSize = 8;

        if (size == 1) {
          if (offset + 16 > end) break;
          final hi = view.getUint32(offset + 8, Endian.big);
          final lo = view.getUint32(offset + 12, Endian.big);
          size = hi * 0x100000000 + lo;
          headerSize = 16;
        } else if (size == 0) {
          size = end - offset;
        }

        if (size < headerSize || offset + size > end) break;

        if (type == 'moov' || type == 'trak' || type == 'mdia') {
          final nested = scanBox(offset + headerSize, offset + size, depth + 1);
          if (nested != null) return nested;
        } else if (type == 'mvhd') {
          final payload = offset + headerSize;
          if (payload + 20 > offset + size) return null;
          final version = bytes[payload];
          if (version == 0 && payload + 20 <= end) {
            final timescale = view.getUint32(payload + 12, Endian.big);
            final duration = view.getUint32(payload + 16, Endian.big);
            if (timescale > 0 && duration > 0) {
              return (duration / timescale).round().clamp(1, 86400);
            }
          } else if (version == 1 && payload + 32 <= end) {
            final timescale = view.getUint32(payload + 20, Endian.big);
            final hi = view.getUint32(payload + 24, Endian.big);
            final lo = view.getUint32(payload + 28, Endian.big);
            final duration = hi * 0x100000000 + lo;
            if (timescale > 0 && duration > 0) {
              return (duration / timescale).round().clamp(1, 86400);
            }
          }
          return null;
        }
        offset += size;
      }
      return null;
    }

    return scanBox(0, bytes.length, 0);
  }
}
