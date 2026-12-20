import 'dart:io' show SocketException;

import 'package:dio/dio.dart';

import '../../../../core/error/app_failure.dart';
import '../../../../core/utils/cancellation_token.dart';
import '../models/contact_dto.dart';
import 'contacts_remote_data_source.dart';

/// DummyJSON implementation (https://dummyjson.com/docs/users).
class DioContactsRemoteDataSource implements ContactsRemoteDataSource {
  DioContactsRemoteDataSource(this._dio);

  final Dio _dio;

  /// Keeps list payloads small; `id` is always included by the API.
  static const String _fields =
      'firstName,lastName,email,phone,image,address,company';

  @override
  Future<RemoteUserPage> fetchUsers({required int limit, required int skip}) {
    return _guard(() async {
      final response = await _dio.get<Object?>(
        '/users',
        queryParameters: <String, Object?>{
          'limit': limit,
          'skip': skip,
          'select': _fields,
        },
      );
      return _parsePage(response.data);
    });
  }

  @override
  Future<RemoteUserPage> searchUsers({
    required String query,
    required int limit,
    required int skip,
    CancellationToken? cancel,
  }) {
    return _guard(() async {
      final response = await _dio.get<Object?>(
        '/users/search',
        queryParameters: <String, Object?>{
          'q': query,
          'limit': limit,
          'skip': skip,
          'select': _fields,
        },
        cancelToken: _link(cancel),
      );
      return _parsePage(response.data);
    });
  }

  @override
  Future<ContactDto> fetchUser(int id) {
    return _guard(() async {
      final response = await _dio.get<Object?>('/users/$id');
      return _parseUser(response.data);
    });
  }

  @override
  Future<ContactDto> createUser(ContactDto user) {
    return _guard(() async {
      final response = await _dio.post<Object?>(
        '/users/add',
        data: user.toRequestBody(),
      );
      return _parseUser(response.data);
    });
  }

  @override
  Future<ContactDto> updateUser(int id, ContactDto user) {
    return _guard(() async {
      final response = await _dio.put<Object?>(
        '/users/$id',
        data: user.toRequestBody(),
      );
      return _parseUser(response.data);
    });
  }

  @override
  Future<void> deleteUser(int id) {
    return _guard(() async {
      await _dio.delete<Object?>('/users/$id');
    });
  }

  CancelToken? _link(CancellationToken? token) {
    if (token == null) return null;
    final dioToken = CancelToken();
    token.onCancel(() => dioToken.cancel('superseded'));
    return dioToken;
  }

  RemoteUserPage _parsePage(Object? data) {
    if (data is! Map<String, dynamic>) throw const ParseFailure();
    final users = (data['users'] as List<dynamic>)
        .map((json) => ContactDto.fromJson(json as Map<String, dynamic>))
        .toList(growable: false);
    return RemoteUserPage(
      users: users,
      total: data['total'] as int,
      skip: data['skip'] as int,
    );
  }

  ContactDto _parseUser(Object? data) {
    if (data is! Map<String, dynamic>) throw const ParseFailure();
    return ContactDto.fromJson(data);
  }

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on AppFailure {
      rethrow;
    } on FormatException {
      throw const ParseFailure();
    } on TypeError {
      throw const ParseFailure();
    }
  }

 AppFailure _mapDioException(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const TimeoutFailure();
    case DioExceptionType.badResponse:
      return ServerFailure(error.response?.statusCode);
    case DioExceptionType.cancel:
      return const CancelledFailure();
    case DioExceptionType.connectionError:
      return const OfflineFailure();
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      return error.error is SocketException
          ? const OfflineFailure()
          : UnknownFailure(error.message ?? 'Unexpected network error.');
  }
}
}
