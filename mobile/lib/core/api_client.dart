import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'config.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  final http.Client _http;
  final Future<String?> Function()? getAccessToken;
  final Future<String?> Function()? onRefreshSession;

  ApiClient({
    http.Client? httpClient,
    this.getAccessToken,
    this.onRefreshSession,
  }) : _http = httpClient ?? http.Client();

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = AppConfig.effectiveApiBaseUrl.replaceAll(RegExp(r'/$'), '');
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$normalized').replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
  }) async {
    return _sendWithRetry(() async {
      final headers = await _headers(authenticated: authenticated);
      return _http
          .post(_uri(path), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    }, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
    bool authenticated = false,
  }) async {
    return _sendWithRetry(() async {
      final headers = await _headers(authenticated: authenticated);
      return _http
          .get(_uri(path, query), headers: headers)
          .timeout(const Duration(seconds: 15));
    }, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> putJson(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = true,
  }) async {
    return _sendWithRetry(() async {
      final headers = await _headers(authenticated: authenticated);
      return _http
          .put(_uri(path), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    }, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> patchJson(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = true,
  }) async {
    return _sendWithRetry(() async {
      final headers = await _headers(authenticated: authenticated);
      return _http
          .patch(_uri(path), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
    }, authenticated: authenticated);
  }

  Future<List<dynamic>> getList(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final res = await getJson(path, query: query, authenticated: authenticated);
    final data = res['data'];
    if (data is List<dynamic>) return data;
    return const [];
  }

  Future<Map<String, dynamic>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    return _sendWithRetry(() async {
      final headers = await _headers(authenticated: authenticated);
      return _http
          .delete(
            _uri(path),
            headers: headers,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(const Duration(seconds: 15));
    }, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    String fileField = 'file',
    required String filePath,
    Map<String, String>? fields,
    bool authenticated = false,
  }) async {
    final mediaType = await _detectImageMediaType(filePath);
    return _sendWithRetry(() async {
      final request = http.MultipartRequest('POST', _uri(path));
      final headers = await _headers(authenticated: authenticated);
      headers.remove('Content-Type');
      request.headers.addAll(headers);
      if (fields != null) {
        request.fields.addAll(fields);
      }
      request.files.add(
        await http.MultipartFile.fromPath(
          fileField,
          filePath,
          contentType: mediaType,
        ),
      );
      final streamed = await _http.send(request).timeout(const Duration(seconds: 30));
      return http.Response.fromStream(streamed);
    }, authenticated: authenticated);
  }

  Future<MediaType> _detectImageMediaType(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ApiException(400, 'Selected image file could not be found.');
    }
    final header = <int>[];
    await for (final chunk in file.openRead(0, 12)) {
      header.addAll(chunk);
      if (header.length >= 12) break;
    }

    if (header.length >= 3 && header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF) {
      return MediaType('image', 'jpeg');
    }
    if (header.length >= 8 &&
        header[0] == 0x89 &&
        header[1] == 0x50 &&
        header[2] == 0x4E &&
        header[3] == 0x47 &&
        header[4] == 0x0D &&
        header[5] == 0x0A &&
        header[6] == 0x1A &&
        header[7] == 0x0A) {
      return MediaType('image', 'png');
    }
    if (header.length >= 12 &&
        header[0] == 0x52 &&
        header[1] == 0x49 &&
        header[2] == 0x46 &&
        header[3] == 0x46 &&
        header[8] == 0x57 &&
        header[9] == 0x45 &&
        header[10] == 0x42 &&
        header[11] == 0x50) {
      return MediaType('image', 'webp');
    }

    final lower = filePath.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return MediaType('image', 'jpeg');
    }
    if (lower.endsWith('.png')) {
      return MediaType('image', 'png');
    }
    if (lower.endsWith('.webp')) {
      return MediaType('image', 'webp');
    }

    throw const ApiException(400, 'Unsupported image format. Only JPEG, PNG, and WEBP images are allowed.');
  }

  Future<Uint8List> getBytes(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    try {
      Future<http.Response> execute() async {
        final headers = await _headers(authenticated: authenticated);
        headers['Accept'] = '*/*';
        return _http.get(_uri(path, query), headers: headers).timeout(const Duration(seconds: 20));
      }

      var response = await execute();
      if (response.statusCode == 401 && authenticated && onRefreshSession != null) {
        final refreshed = await onRefreshSession!();
        if (refreshed != null && refreshed.isNotEmpty) {
          response = await execute();
        }
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      _decodeResponse(response);
      throw ApiException(response.statusCode, 'Failed to download file.');
    } on TimeoutException {
      throw const ApiException(408, 'Download timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException(503, 'Cannot reach SmartFood AI server. Check API URL and network.');
    }
  }

  Future<Map<String, String>> _headers({required bool authenticated}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (authenticated && getAccessToken != null) {
      final token = await getAccessToken!();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<Map<String, dynamic>> _sendWithRetry(
    Future<http.Response> Function() execute, {
    required bool authenticated,
  }) async {
    try {
      var response = await execute();
      if (response.statusCode == 401 && authenticated && onRefreshSession != null) {
        final refreshed = await onRefreshSession!();
        if (refreshed != null && refreshed.isNotEmpty) {
          response = await execute();
        }
      }
      return _decodeResponse(response);
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException(503, 'Cannot reach SmartFood AI server. Check API URL and network.');
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = response.body.isNotEmpty ? jsonDecode(response.body) : <String, dynamic>{};
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {'data': decoded};
    }

    String msg = 'Request failed (HTTP ${response.statusCode}).';
    if (decoded is Map<String, dynamic>) {
      final detail = decoded['detail'];
      if (detail is String) {
        msg = detail;
      } else if (detail is Map<String, dynamic> && detail['message'] is String) {
        msg = detail['message'] as String;
      } else if (detail is List && detail.isNotEmpty) {
        msg = detail.first.toString();
      }
    }
    throw ApiException(response.statusCode, msg);
  }
}
