/// Typed failures surfaced by the data layer. Widgets and controllers never see
/// `DioException` or `DatabaseException`, only these.
sealed class AppFailure implements Exception {
  const AppFailure(this.message);

  /// Human readable, safe to show to the user.
  final String message;

  /// Permanent failures will not succeed on retry (e.g. HTTP 400), so the sync
  /// queue parks them as failed immediately instead of backing off.
  bool get isPermanent => false;

  @override
  String toString() => '$runtimeType: $message';
}

final class OfflineFailure extends AppFailure {
  const OfflineFailure() : super('No internet connection.');
}

final class TimeoutFailure extends AppFailure {
  const TimeoutFailure() : super('The server took too long to respond.');
}

final class ServerFailure extends AppFailure {
  const ServerFailure(this.statusCode)
      : super('The server returned an unexpected response.');

  final int? statusCode;

  @override
  bool get isPermanent {
    final code = statusCode;
    return code != null &&
        code >= 400 &&
        code < 500 &&
        code != 408 &&
        code != 429;
  }
}

final class ParseFailure extends AppFailure {
  const ParseFailure() : super('The server sent data we could not read.');

  @override
  bool get isPermanent => true;
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure() : super('The request was cancelled.');
}

final class ContactNotFoundFailure extends AppFailure {
  const ContactNotFoundFailure() : super('This contact no longer exists.');

  @override
  bool get isPermanent => true;
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message);

  @override
  bool get isPermanent => true;
}

final class UnknownFailure extends AppFailure {
  const UnknownFailure([super.message = 'Something went wrong.']);
}
