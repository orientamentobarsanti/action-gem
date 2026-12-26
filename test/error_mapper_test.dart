import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';

void main() {
  test('mappa HTTP 429 in AppException quota retryable', () {
    final dioEx = DioException(
      requestOptions: RequestOptions(path: '/repos/a/b'),
      response: Response(
        requestOptions: RequestOptions(path: '/repos/a/b'),
        statusCode: 429,
        data: {'message': 'API rate limit exceeded'},
      ),
      type: DioExceptionType.badResponse,
    );

    final mapped = ErrorMapper.map(dioEx);
    expect(mapped.category, AppErrorCategory.quota);
    expect(mapped.isRetryable, isTrue);
  });

  test('mappa SocketException in AppException network retryable', () {
    final mapped = ErrorMapper.map(const SocketException('offline'));
    expect(mapped.category, AppErrorCategory.network);
    expect(mapped.isRetryable, isTrue);
  });
}