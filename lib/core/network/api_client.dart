import 'dart:async';

import 'package:dio/dio.dart';

import '../config/app_config.dart';

/// Error raised for every failed API call, carrying the backend's
/// `{ success:false, message }` text when available.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.data});

  final String message;
  final int? statusCode;
  final dynamic data;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNetwork => statusCode == null;

  @override
  String toString() => message;
}

/// Thin wrapper around Dio that mirrors Frontend/src/services/axiosBaseQuery.js:
/// attaches `Authorization: Bearer <token>` and normalises errors.
///
/// The web app keeps two cookies (webcustomertoken / panelusertoken). The
/// mobile app holds one session at a time, so a single token is enough.
class ApiClient {
  ApiClient() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 40),
        sendTimeout: const Duration(seconds: 40),
        headers: {'Accept': 'application/json'},
        responseType: ResponseType.json,
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.baseUrl = AppConfig.apiBaseUrl;
          final token = this.token;
          if (token != null &&
              token.isNotEmpty &&
              !options.headers.containsKey('Authorization')) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) {
          final status = error.response?.statusCode;
          // Only treat 401 as "session over" when we actually sent a token.
          if (status == 401 && token != null && !_isAuthEndpoint(error.requestOptions.path)) {
            onUnauthorized?.call();
          }
          handler.next(error);
        },
      ),
    );
  }

  late final Dio _dio;
  /// Bearer token for the signed-in session (null when signed out).
  String? token;

  /// Called when an authenticated request is rejected with 401.
  void Function()? onUnauthorized;


  static bool _isAuthEndpoint(String path) =>
      path.contains('/auth/customer/login') ||
      path.contains('/auth/user/login') ||
      path.contains('/auth/login') ||
      path.contains('/auth/logout');

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => _dio.get(path, queryParameters: _clean(query)));

  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) =>
      _send(
        () => _dio.post(
          path,
          data: body,
          queryParameters: _clean(query),
          options: headers == null ? null : Options(headers: headers),
        ),
      );

  Future<dynamic> put(String path, {Object? body}) =>
      _send(() => _dio.put(path, data: body));

  Future<dynamic> patch(String path, {Object? body}) =>
      _send(() => _dio.patch(path, data: body));

  Future<dynamic> delete(String path, {Object? body}) =>
      _send(() => _dio.delete(path, data: body));

  /// Drops null / empty-string query values so filters can be passed blindly.
  static Map<String, dynamic>? _clean(Map<String, dynamic>? query) {
    if (query == null) return null;
    final out = <String, dynamic>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is String && value.trim().isEmpty) return;
      out[key] = value;
    });
    return out;
  }

  Future<dynamic> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final response = await call();
      return response.data;
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  static ApiException _toApiException(DioException e) {
    final response = e.response;
    if (response == null) {
      final msg = switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout =>
          'The server took too long to respond. Please try again.',
        DioExceptionType.connectionError =>
          'Unable to reach the server. Check your internet connection.',
        _ => 'Network error. Please try again.',
      };
      return ApiException(msg);
    }
    final data = response.data;
    String? message;
    if (data is Map) {
      final m = data['message'] ?? data['error'];
      if (m is String && m.trim().isNotEmpty) message = m;
    } else if (data is String && data.trim().isNotEmpty && data.length < 300) {
      message = data;
    }
    message ??= switch (response.statusCode) {
      400 => 'The request was invalid.',
      401 => 'Your session has expired. Please sign in again.',
      403 => 'You do not have permission to do that.',
      404 => 'Not found.',
      _ => 'Something went wrong (${response.statusCode}).',
    };
    return ApiException(message, statusCode: response.statusCode, data: data);
  }
}
