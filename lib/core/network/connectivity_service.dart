import 'package:connectivity_plus/connectivity_plus.dart';

/// Abstraction over platform connectivity so the sync engine and repository
/// can be tested without a plugin.
///
/// "Online" only means a network interface is up; a request can still fail,
/// which is why every network call also maps transport errors to typed
/// failures.
abstract interface class ConnectivityService {
  Future<bool> get isOnline;

  /// Emits whenever reachability flips.
  Stream<bool> get onStatusChanged;
}

class ConnectivityPlusService implements ConnectivityService {
  ConnectivityPlusService([Connectivity? connectivity])
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> get isOnline async =>
      _hasConnection(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get onStatusChanged =>
      _connectivity.onConnectivityChanged.map(_hasConnection).distinct();

  static bool _hasConnection(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
