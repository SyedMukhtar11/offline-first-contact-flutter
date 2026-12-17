import '../../../../core/utils/cancellation_token.dart';
import '../models/contact_dto.dart';

/// Remote API boundary. Implementations translate transport errors into
/// `AppFailure` subtypes; nothing else leaks out.
abstract interface class ContactsRemoteDataSource {
  Future<RemoteUserPage> fetchUsers({required int limit, required int skip});

  Future<RemoteUserPage> searchUsers({
    required String query,
    required int limit,
    required int skip,
    CancellationToken? cancel,
  });

  Future<ContactDto> fetchUser(int id);

  /// Returns the created user including its server-assigned id.
  Future<ContactDto> createUser(ContactDto user);

  /// Throws `ServerFailure(404)` when the server does not know [id].
  Future<ContactDto> updateUser(int id, ContactDto user);

  /// Throws `ServerFailure(404)` when the server does not know [id].
  Future<void> deleteUser(int id);
}
