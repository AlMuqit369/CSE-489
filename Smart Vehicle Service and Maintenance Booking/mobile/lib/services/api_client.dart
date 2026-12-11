import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// An error the UI can show directly to the user.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.fieldErrors = const {}});

  final String message;

  /// HTTP status, or null when the server could not be reached.
  final int? statusCode;

  /// Per-field messages from the API, keyed by field name (e.g. "email").
  final Map<String, String> fieldErrors;

  bool get isUnauthorized => statusCode == 401;
  bool get isNetworkError => statusCode == null;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Small JSON-over-HTTP helper used by the feature APIs.
class ApiClient {
  ApiClient({http.Client? httpClient, String? baseUrl})
      : _http = httpClient ?? http.Client(),
        _baseUrl = baseUrl ?? ApiConfig.baseUrl;

  final http.Client _http;
  final String _baseUrl;

  /// Supplies the signed-in user's token for requests that don't pass one.
  String? Function()? tokenProvider;

  /// Called when the server rejects the token (HTTP 401) on a signed-in request.
  void Function()? onUnauthorized;

  /// The branch a garage owner with several garages is working on. Sent as
  /// X-Garage-Id; the API uses the owner's first garage when it is null.
  int? garageId;

  Future<Map<String, dynamic>> get(String path, {String? token, Map<String, String>? query}) {
    return _send(() => _http.get(_uri(path, query), headers: _headers(token)), token);
  }

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body, {String? token}) {
    return _send(
      () => _http.post(_uri(path), headers: _headers(token), body: jsonEncode(body)),
      token,
    );
  }

  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body, {String? token}) {
    return _send(
      () => _http.put(_uri(path), headers: _headers(token), body: jsonEncode(body)),
      token,
    );
  }

  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body, {String? token}) {
    return _send(
      () => _http.patch(_uri(path), headers: _headers(token), body: jsonEncode(body)),
      token,
    );
  }

  /// Sends raw bytes (e.g. a photo) with the given content type.
  Future<Map<String, dynamic>> upload(String path, List<int> bytes, String contentType, {String? token}) {
    return _send(
      () => _http.post(
        _uri(path),
        headers: {..._headers(token), 'Content-Type': contentType},
        body: bytes,
      ),
      token,
    );
  }

  Future<Map<String, dynamic>> delete(String path, {String? token}) {
    return _send(() => _http.delete(_uri(path), headers: _headers(token)), token);
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    final params = {...?query}..removeWhere((_, v) => v.isEmpty);
    return params.isEmpty ? uri : uri.replace(queryParameters: params);
  }

  String? _tokenFor(String? explicit) => explicit ?? tokenProvider?.call();

  Map<String, String> _headers(String? explicitToken) {
    final token = _tokenFor(explicitToken);
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
      if (garageId != null) 'X-Garage-Id': '$garageId',
    };
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
    String? explicitToken,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(ApiConfig.timeout);
    } on TimeoutException {
      throw const ApiException('The server took too long to respond. Please try again.');
    } on http.ClientException {
      throw const ApiException(
        'Cannot reach the server. Check your internet connection and that the API is running.',
      );
    }

    Map<String, dynamic> data = const {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } on FormatException {
        // Non-JSON body (e.g. an HTML error page); handled below.
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) return data;

    // Session expired while using the app -> sign out everywhere.
    if (response.statusCode == 401 && explicitToken == null && tokenProvider?.call() != null) {
      onUnauthorized?.call();
    }

    final rawErrors = data['errors'];
    throw ApiException(
      data['message'] as String? ?? 'Request failed (${response.statusCode}). Please try again.',
      statusCode: response.statusCode,
      fieldErrors: rawErrors is Map
          ? rawErrors.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
    );
  }
}
