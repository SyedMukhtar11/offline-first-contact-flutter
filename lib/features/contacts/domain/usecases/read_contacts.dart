import '../../../../core/utils/cancellation_token.dart';
import '../entities/contact.dart';
import '../entities/contact_results.dart';
import '../repositories/contact_repository.dart';

class WatchContacts {
  const WatchContacts(this._repository);
  final ContactRepository _repository;

  Stream<ContactsSnapshot> call({
    String query = '',
    required int limit,
    ContactSort sort = ContactSort.defaultOrder,
  }) =>
      _repository.watchContacts(query: query, limit: limit, sort: sort);
}

class WatchContact {
  const WatchContact(this._repository);
  final ContactRepository _repository;

  Stream<Contact?> call(String id) => _repository.watchContact(id);
}

class GetContact {
  const GetContact(this._repository);
  final ContactRepository _repository;

  Future<Contact?> call(String id) => _repository.getContact(id);
}

class HasMoreContacts {
  const HasMoreContacts(this._repository);
  final ContactRepository _repository;

  Future<bool> call() => _repository.hasMoreRemotePages();
}

class RefreshContacts {
  const RefreshContacts(this._repository);
  final ContactRepository _repository;

  Future<PageResult> call() => _repository.refresh();
}

class LoadNextContactsPage {
  const LoadNextContactsPage(this._repository);
  final ContactRepository _repository;

  Future<PageResult> call() => _repository.fetchNextPage();
}

class SearchContactsRemotely {
  const SearchContactsRemotely(this._repository);
  final ContactRepository _repository;

  Future<PageResult> call(
    String query, {
    required int skip,
    CancellationToken? cancel,
  }) =>
      _repository.searchRemote(query, skip: skip, cancel: cancel);
}

class RefreshContactDetail {
  const RefreshContactDetail(this._repository);
  final ContactRepository _repository;

  Future<void> call(String id) => _repository.refreshContact(id);
}
